import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'screens/full_player.dart';
import 'screens/home_screen.dart';
import 'screens/music_screen.dart';
import 'screens/playlists_screen.dart';
import 'screens/search_overlay.dart';
import 'screens/settings_screen.dart';
import 'state/phoenix_controller.dart';
import 'theme/phoenix_theme.dart';
import 'widgets/compact_player.dart';
import 'widgets/dialogs.dart';
import 'widgets/phoenix_logo.dart';
import 'widgets/mini_player.dart';
import 'widgets/sidebar.dart';
import 'widgets/custom_title_bar.dart';
import 'services/settings_service.dart';
import 'services/audio_service.dart';
import 'services/crash_handler.dart';
import 'platform/platform.dart';

void main() => CrashHandler.runGuarded(_main);

Future<void> _main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Bound decoded cover-art memory below Flutter's generous defaults
  // (1000 images / ~100MB of rasters). Covers decode at 384px wide
  // (~0.6MB each), so 400 images / 64MB keeps a few hundred albums
  // instantly available while leaving the saved-from-disk bytes in
  // the scanner cache as the only other retention.
  PaintingBinding.instance.imageCache.maximumSize = 400;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 64 << 20;

  // Single instance: a second launch brings the running window to the
  // front and exits instead of opening another player. exit() (not
  // return) because the runner window/engine outlives a bare return
  // from main and would linger as a zombie process.
  if (!tryAcquireSingleInstance()) exit(0);

  // Install crash recording handlers first (logging only — the app
  // never auto-restarts and spawns no helper processes).
  CrashHandler.instance.start();

  // Load preferences before creating the window so mini mode opens at its
  // compact size (and with its own minimum size) from the very first frame.
  final settings = SettingsService.instance;
  await settings.init();

  final mini = settings.miniMode;
  // Initialize platform-specific window manager with a solid background
  // matching the theme surface (transparent windows force costly DWM
  // alpha compositing on some GPUs — see platform_windows.dart).
  final windowBrightness = switch (settings.themeMode) {
    ThemeMode.light => Brightness.light,
    ThemeMode.dark => Brightness.dark,
    ThemeMode.system =>
      WidgetsBinding.instance.platformDispatcher.platformBrightness,
  };
  await initWindowManager(
    size: mini
        ? const Size(380, 132)
        : Size(settings.windowWidth, settings.windowHeight),
    minimumSize: mini ? const Size(380, 132) : const Size(900, 560),
    backgroundColor: PhoenixPalette.resolve(
      settings.accent,
      windowBrightness,
    ).bgMain,
    // Restore the last windowed position (not in mini mode: its compact
    // bar always opens centered at its fixed size).
    position: (!mini && settings.windowX != null && settings.windowY != null)
        ? Offset(settings.windowX!, settings.windowY!)
        : null,
  );
  if (mini) {
    await setAlwaysOnTop(true);
  } else if (settings.windowMaximized) {
    await maximizeWindow();
  }

  final audio = AudioService.instance;
  try {
    await audio.init();
  } catch (_) {
    // Audio plugins are unavailable on some platforms (e.g. web);
    // the UI must still start.
  }

  runApp(const PhoenixPlayerApp());
}

class PhoenixPlayerApp extends StatefulWidget {
  const PhoenixPlayerApp({super.key});

  @override
  State<PhoenixPlayerApp> createState() => _PhoenixPlayerAppState();
}

class _PhoenixPlayerAppState extends State<PhoenixPlayerApp> {
  final PhoenixController _controller = PhoenixController();
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  Timer? _splashTimer;
  Timer? _splashMaxTimer;
  Timer? _windowSaveTimer;
  bool _splashVisible = true;
  bool _splashMinElapsed = false;
  bool _scanSeen = false;
  bool _scanDone = false;
  bool _folderPromptShown = false;
  PhoenixAccent? _lastAccent;
  ThemeMode? _lastThemeMode;

  @override
  void initState() {
    super.initState();
    AudioService.instance.onPlaybackError = _controller.setPlaybackError;
    _controller.bindAudioService();
    _initializeServices();
    _lastAccent = _controller.accent;
    _lastThemeMode = _controller.themeMode;
    // Mini mode opens directly into the 132px-tall compact bar: skip the
    // full-window splash, which is taller than the whole mini window.
    _splashVisible = !SettingsService.instance.miniMode;
    if (_splashVisible) {
      // Minimum brand time (1700ms), then keep the splash up until
      // the first library scan lands (hard cap 6s): the scan
      // routinely outlasted the old fixed timer, so the reveal showed
      // an empty shell with music still "scanning" for seconds.
      _splashTimer = Timer(const Duration(milliseconds: 1700), () {
        _splashMinElapsed = true;
        _maybeHideSplash();
      });
      _splashMaxTimer = Timer(const Duration(seconds: 6), () {
        if (mounted && _splashVisible) {
          setState(() => _splashVisible = false);
        }
      });
    }
    // Listen to controller changes for theme/accent only
    _controller.addListener(_onControllerChange);
    // Persist windowed bounds (size + position + maximized) so the next
    // launch reopens exactly where the user left the window.
    unawaited(
      installWindowStateHook(
        onResized: _scheduleWindowStateSave,
        onMoved: _scheduleWindowStateSave,
        onMaximizeChanged: (maximized) {
          unawaited(SettingsService.instance.setWindowMaximized(maximized));
          if (!maximized) _scheduleWindowStateSave();
        },
      ),
    );
  }

  void _scheduleWindowStateSave() {
    _windowSaveTimer?.cancel();
    _windowSaveTimer = Timer(const Duration(milliseconds: 350), () {
      unawaited(_saveWindowState());
    });
  }

  Future<void> _saveWindowState() async {
    if (!mounted || _controller.miniMode) return;
    final bounds = await getWindowBounds();
    // While maximized, getSize/getPosition report the maximized rect —
    // keep the last windowed bounds for the eventual restore.
    if (bounds == null || bounds.maximized) return;
    final settings = SettingsService.instance;
    await settings.setWindowSize(bounds.w, bounds.h);
    await settings.setWindowPosition(bounds.x, bounds.y);
  }

  /// Hides the splash once its minimum time elapsed AND the first
  /// library scan finished (or there is nothing to scan). Re-checked
  /// on every controller change; a 6s timer force-hides regardless.
  void _maybeHideSplash() {
    if (!mounted || !_splashVisible || !_splashMinElapsed) return;
    final ready =
        !_controller.autoScan || _controller.musicFolders.isEmpty || _scanDone;
    if (!ready) return;
    _splashMaxTimer?.cancel();
    setState(() => _splashVisible = false);
  }

  void _onControllerChange() {
    // Track the first scan for splash gating (see _maybeHideSplash).
    if (_controller.isScanningLibrary) {
      _scanSeen = true;
    } else if (_scanSeen) {
      _scanDone = true;
    }
    if (_splashVisible && _splashMinElapsed) _maybeHideSplash();

    final accentChanged = _lastAccent != _controller.accent;
    final themeChanged = _lastThemeMode != _controller.themeMode;
    if (accentChanged || themeChanged) {
      _lastAccent = _controller.accent;
      _lastThemeMode = _controller.themeMode;
      // Keep the native window frame (resize border outside the Flutter
      // surface) in sync with the theme; a stale startup color shows up
      // as a visible mismatched frame around the window.
      final brightness = switch (_controller.themeMode) {
        ThemeMode.light => Brightness.light,
        ThemeMode.dark => Brightness.dark,
        ThemeMode.system =>
          WidgetsBinding.instance.platformDispatcher.platformBrightness,
      };
      unawaited(
        setWindowBackgroundColor(
          PhoenixPalette.resolve(_controller.accent, brightness).bgMain,
        ),
      );
      setState(() {}); // Only rebuild for theme/accent changes
    }
  }

  Future<void> _initializeServices() async {
    final settings = SettingsService.instance;
    await settings.init();

    _controller.themeMode = settings.themeMode;
    _controller.accent = settings.accent;
    _controller.autoScan = settings.autoScan;
    _controller.miniMode = settings.miniMode;
    if (_controller.miniMode && _splashVisible) {
      _splashTimer?.cancel();
      _splashMaxTimer?.cancel();
      _splashVisible = false;
      setState(() {});
    }
    _controller.crossfade = settings.crossfade;
    _controller.normalizeVolume = settings.normalizeVolume;

    try {
      await AudioService.instance.player.setVolume(settings.volume);
      if (settings.muted) {
        await AudioService.instance.player.setVolume(0);
      }
    } catch (_) {
      // No audio device/plugin here (e.g. web): keep initializing the rest
      // (scan + first-run folder prompt) instead of aborting startup.
    }
    _controller.shuffle = settings.shuffle;
    _controller.repeat = settings.repeat;

    AudioService.instance.applyEqualizer(
      enabled: settings.eqEnabled,
      bands: settings.eqBands,
      bass: settings.eqBass,
      bassBoost: settings.bassBoost,
      virtualizer: settings.virtualizer,
    );

    // Index configured music folders in the background (no-op when none
    // are configured or auto-scan is off).
    if (_controller.autoScan) {
      unawaited(_controller.scanLibraryFolders());
    }

    // First run with no saved address: ask where the music lives.
    // Delayed past the splash screen and re-checked at show time, since
    // the user may add a folder from Settings in the meantime.
    // Mini mode has its own "Add folder" action in the compact bar, and the
    // full dialog would not fit in the 380x132 mini window.
    if (_controller.musicFolders.isEmpty &&
        !_folderPromptShown &&
        !_controller.miniMode) {
      _folderPromptShown = true;
      Future.delayed(const Duration(milliseconds: 1850), () {
        if (!mounted ||
            _controller.musicFolders.isNotEmpty ||
            _controller.miniMode) {
          return;
        }
        // The app-state context sits above MaterialApp, so it has no
        // Navigator ancestor; show dialogs via the navigator's context.
        final navContext = _navigatorKey.currentContext;
        if (navContext == null || !navContext.mounted) return;
        unawaited(showFirstRunFolderDialog(navContext, _controller));
      });
    }
  }

  @override
  void dispose() {
    CrashHandler.instance.stop();
    _splashTimer?.cancel();
    _splashMaxTimer?.cancel();
    _windowSaveTimer?.cancel();
    _controller.removeListener(_onControllerChange);
    _controller.dispose();
    // Release the audio engine (players, streams, timers) synchronously
    // during shutdown. Previously AudioService.instance was never
    // disposed, which left MediaPlayer teardown to process exit and
    // contributed to multi-second close times.
    AudioService.instance.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = _controller.accent;
    return MaterialApp(
      navigatorKey: _navigatorKey,
      title: 'Phoenix Player',
      debugShowCheckedModeBanner: false,
      theme: buildPhoenixTheme(
        PhoenixPalette.resolve(accent, Brightness.light),
        accent,
      ),
      darkTheme: buildPhoenixTheme(
        PhoenixPalette.resolve(accent, Brightness.dark),
        accent,
      ),
      themeMode: _controller.themeMode,
      home: Stack(
        children: [
          // Rebuild the shell on every controller change (nav, player,
          // search, playback state...). Without this, taps appear to lag
          // one step behind because the root widget only rebuilt for
          // theme/accent changes.
          ListenableBuilder(
            listenable: _controller,
            builder: (context, _) => PhoenixShell(controller: _controller),
          ),
          if (_splashVisible)
            IgnorePointer(
              ignoring: !_splashVisible,
              child: AnimatedOpacity(
                opacity: _splashVisible ? 1 : 0,
                duration: const Duration(milliseconds: 520),
                curve: Curves.easeInOut,
                child: const _SplashScreen(),
              ),
            ),
        ],
      ),
    );
  }
}

class _SplashScreen extends StatelessWidget {
  const _SplashScreen();

  @override
  Widget build(BuildContext context) {
    // The splash sits in the home Stack ABOVE the shell's Material, so
    // there is no ambient DefaultTextStyle: Text widgets fell back to
    // Flutter's debug default (monospace, 48px, YELLOW UNDERLINE),
    // which is where the yellow lines under the splash texts came
    // from. Provide a real ambient style (the splash texts carry
    // their own sizes/colors on top of it).
    return DefaultTextStyle(
      style: const TextStyle(
        fontFamily: kUiFont,
        decoration: TextDecoration.none,
        color: Color(0xFFF0FBF6),
      ),
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF0C1E16), Color(0xFF16271F), Color(0xFF0E2E1F)],
          ),
        ),
        child: Stack(
          children: [
            Positioned(
              left: -160,
              bottom: -220,
              child: Container(
                width: 620,
                height: 620,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      const Color(0xFF15E082).withValues(alpha: 0.16),
                      const Color(0xFF15E082).withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
            Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const PhoenixBird(size: 104, glow: true),
                  const SizedBox(height: 26),
                  PhoenixWordmark(height: 34, color: const Color(0xFFF0FBF6)),
                  const SizedBox(height: 14),
                  Text(
                    'W I N D O W S   E D I T I O N',
                    style: TextStyle(
                      fontSize: 9,
                      letterSpacing: 3.4,
                      fontWeight: FontWeight.w600,
                      // Explicit none: the splash subtree has no Material
                      // ancestor, and the inherited ambient style could
                      // otherwise paint a yellow underline under every
                      // splash text (reported on the loading screen).
                      decoration: TextDecoration.none,
                      color: const Color(0xFFF0FBF6).withValues(alpha: 0.36),
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 28,
              child: Text(
                'Your music. Your way.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: kDisplayFont,
                  fontSize: 13,
                  letterSpacing: 0.6,
                  decoration: TextDecoration.none,
                  color: const Color(0xFFF0FBF6).withValues(alpha: 0.30),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class PhoenixShell extends StatefulWidget {
  const PhoenixShell({super.key, required this.controller});

  final PhoenixController controller;

  @override
  State<PhoenixShell> createState() => _PhoenixShellState();
}

class _PhoenixShellState extends State<PhoenixShell> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'Phoenix shortcuts');

  PhoenixController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    // Global keyboard handling: shortcuts keep working even when focus
    // is lost (after dialogs close or window drags), instead of dying
    // silently until the next click. The focus-node callback below
    // remains as the bubbling path; the global handler runs first and
    // stops dispatch when it handles the key, so nothing fires twice.
    HardwareKeyboard.instance.addHandler(_globalKeyHandler);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_globalKeyHandler);
    _focusNode.dispose();
    super.dispose();
  }

  bool _globalKeyHandler(KeyEvent event) =>
      _handleShortcut(event) == KeyEventResult.handled;

  KeyEventResult _handleShortcut(KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final ctrl = HardwareKeyboard.instance.isControlPressed;
    final repeat = event is KeyRepeatEvent;

    // While typing in a text field, only global keys (Escape, media
    // keys, Ctrl chords) reach the shortcuts; the rest belong to the
    // editor. This mirrors focus-bubbling behavior for the global
    // HardwareKeyboard handler above.
    // NOTE: the focused node's context is its Focus widget, never the
    // EditableText itself (EditableText is an ANCESTOR of that Focus),
    // so `widget is EditableText` was always false and single-letter
    // shortcuts fired while typing in dialogs/fields.
    final focusContext = FocusManager.instance.primaryFocus?.context;
    final editing =
        focusContext != null &&
        (focusContext.widget is EditableText ||
            focusContext.findAncestorWidgetOfExactType<EditableText>() != null);
    if (editing && !ctrl && key != LogicalKeyboardKey.escape) {
      final isMediaKey =
          key == LogicalKeyboardKey.mediaPlayPause ||
          key == LogicalKeyboardKey.mediaTrackNext ||
          key == LogicalKeyboardKey.mediaTrackPrevious ||
          key == LogicalKeyboardKey.f7 ||
          key == LogicalKeyboardKey.f8 ||
          key == LogicalKeyboardKey.f9;
      if (!isMediaKey) return KeyEventResult.ignored;
    }

    if (ctrl) {
      if (key == LogicalKeyboardKey.keyF) {
        if (!controller.searchOpen) controller.openSearch();
        return KeyEventResult.handled;
      }
      for (var i = 0; i < 4; i++) {
        final digit = [
          LogicalKeyboardKey.digit1,
          LogicalKeyboardKey.digit2,
          LogicalKeyboardKey.digit3,
          LogicalKeyboardKey.digit4,
        ][i];
        if (key == digit) {
          controller.closeSearch();
          controller.closePlayer();
          controller.goTo(i);
          return KeyEventResult.handled;
        }
      }
    }

    if (key == LogicalKeyboardKey.escape) {
      if (controller.miniMode) {
        _toggleMiniMode();
        return KeyEventResult.handled;
      }
      if (controller.searchOpen) {
        controller.closeSearch();
        return KeyEventResult.handled;
      }
      if (controller.fullPlayerOpen) {
        controller.closePlayer();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (controller.searchOpen) return KeyEventResult.ignored;

    switch (key) {
      case LogicalKeyboardKey.mediaPlayPause:
      case LogicalKeyboardKey.f7:
        controller.togglePlay();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.mediaTrackNext:
      case LogicalKeyboardKey.f8:
        controller.next();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.mediaTrackPrevious:
      case LogicalKeyboardKey.f9:
        controller.previous();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.space:
        controller.togglePlay();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyM:
        controller.toggleMute();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyL:
        final currentSong = controller.current;
        if (currentSong != null) controller.toggleLike(currentSong);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyS:
        controller.toggleShuffle();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyR:
        controller.cycleRepeat();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyT:
        controller.toggleThemeMode();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyP:
        controller.fullPlayerOpen
            ? controller.closePlayer()
            : controller.openPlayer();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyQ:
        controller.openPlayer(tab: 1);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyE:
        showPhoenixEqualizerDialog(context, controller);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowLeft:
        if (repeat) return KeyEventResult.ignored;
        controller.seek(controller.position - const Duration(seconds: 5));
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowRight:
        if (repeat) return KeyEventResult.ignored;
        controller.seek(controller.position + const Duration(seconds: 5));
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowUp:
        controller.setVolume(controller.volume + 0.05);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowDown:
        controller.setVolume(controller.volume - 0.05);
        return KeyEventResult.handled;
      default:
        return KeyEventResult.ignored;
    }
  }

  void _openEqualizer() => showPhoenixEqualizerDialog(context, controller);
  void _openSleepTimer() => showPhoenixSleepTimerDialog(context, controller);

  void _openPlayer([int tab = 0]) => controller.openPlayer(tab: tab);

  Future<void> _toggleMiniMode() async {
    controller.setMiniMode(!controller.miniMode);
    final settings = SettingsService.instance;
    try {
      if (controller.miniMode) {
        if (await isWindowMaximized()) {
          await unmaximizeWindow();
        }
        await setWindowMinSize(380, 132);
        await setWindowSize(380, 132);
        await centerWindow();
        await setAlwaysOnTop(true);
      } else {
        await setAlwaysOnTop(false);
        await setWindowMinSize(900, 560);
        if (settings.windowMaximized) {
          await maximizeWindow();
        } else {
          await setWindowSize(settings.windowWidth, settings.windowHeight);
        }
      }
    } catch (_) {
      // No window manager on this platform (e.g. web/tests): the UI mode
      // toggle above still applies.
    }
  }

  // State for sidebar rail mode toggle
  bool _sidebarRail = false;

  void _toggleSidebar() {
    setState(() {
      _sidebarRail = !_sidebarRail;
    });
  }

  String _getPageTitle(int index) {
    switch (index) {
      case 0:
        return 'Home';
      case 1:
        return 'Music';
      case 2:
        return 'Playlists';
      case 3:
        return 'Settings';
      default:
        return 'Phoenix Player';
    }
  }

  // Identical-instance widget caches for the sidebar and mini player
  // ONLY. Their keys cover every controller field they read at build
  // time (position/volume update via their own listeners), so the
  // framework's identical-widget short-circuit safely skips them when
  // nothing they display changed.
  //
  // The four main screens must NOT be cached this way: they don't listen
  // to the controller themselves and rely on the shell rebuilding them
  // on every notification. Returning identical screen instances made
  // the framework skip their rebuilds entirely — creating a playlist,
  // opening its detail, or toggling a like then never appeared in the
  // UI until the user switched pages. Fresh widget instances are cheap
  // here (elements/State are reused); the screens' own `active` guards
  // keep inactive pages empty.
  Widget? _sidebarCache;
  String? _sidebarCacheKey;
  Widget? _miniPlayerCache;
  String? _miniPlayerCacheKey;

  Widget _sidebarWidget(bool rail) {
    final key =
        '$rail|${controller.navIndex}|${controller.sleepActive}|${controller.sleepLabel}|${controller.accent}|${controller.themeMode}';
    if (_sidebarCacheKey == key && _sidebarCache != null) {
      return _sidebarCache!;
    }
    _sidebarCacheKey = key;
    return _sidebarCache = PhoenixSidebar(
      controller: controller,
      rail: rail,
      onEqualizer: _openEqualizer,
      onSleepTimer: _openSleepTimer,
    );
  }

  // Invisible resize handles along the window edges/corners. The client
  // area extends over the whole window (see flutter_window.cpp), so
  // native border hit-testing never sees the edges; these handles drive
  // window_manager.startResizing instead. Corners come last so they win
  // over the straight edges.
  List<Widget> _resizeHandles() {
    Widget handle({
      double? left,
      double? top,
      double? right,
      double? bottom,
      double width = 0,
      double height = 0,
      required String edge,
      required SystemMouseCursor cursor,
    }) {
      return Positioned(
        left: left,
        top: top,
        right: right,
        bottom: bottom,
        width: width == 0 ? null : width,
        height: height == 0 ? null : height,
        child: MouseRegion(
          cursor: cursor,
          // Pointer-down (not pan): the native sizing loop takes over
          // from here, so no gesture-arena wait for movement slop.
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (_) => unawaited(startWindowResize(edge)),
            child: const SizedBox.expand(),
          ),
        ),
      );
    }

    const e = 10.0;
    const c = 16.0;
    return [
      handle(
        left: 0,
        top: 0,
        bottom: 0,
        width: e,
        edge: 'left',
        cursor: SystemMouseCursors.resizeLeft,
      ),
      handle(
        right: 0,
        top: 0,
        bottom: 0,
        width: e,
        edge: 'right',
        cursor: SystemMouseCursors.resizeRight,
      ),
      handle(
        top: 0,
        left: 0,
        right: 0,
        height: e,
        edge: 'top',
        cursor: SystemMouseCursors.resizeUp,
      ),
      handle(
        bottom: 0,
        left: 0,
        right: 0,
        height: e,
        edge: 'bottom',
        cursor: SystemMouseCursors.resizeDown,
      ),
      handle(
        left: 0,
        top: 0,
        width: c,
        height: c,
        edge: 'topLeft',
        cursor: SystemMouseCursors.resizeUpLeft,
      ),
      handle(
        right: 0,
        top: 0,
        width: c,
        height: c,
        edge: 'topRight',
        cursor: SystemMouseCursors.resizeUpRight,
      ),
      handle(
        left: 0,
        bottom: 0,
        width: c,
        height: c,
        edge: 'bottomLeft',
        cursor: SystemMouseCursors.resizeDownLeft,
      ),
      handle(
        right: 0,
        bottom: 0,
        width: c,
        height: c,
        edge: 'bottomRight',
        cursor: SystemMouseCursors.resizeDownRight,
      ),
    ];
  }

  Widget _miniPlayerWidget() {
    final song = controller.current;
    final liked = song != null && controller.isLiked(song);
    final key =
        '${song?.id}|${song?.title}|${song?.artist}|${controller.isPlaying}|${controller.shuffle}|${controller.repeat}|${controller.sleepActive}|${controller.sleepLabel}|$liked|${controller.playbackError}|${controller.accent}|${controller.themeMode}';
    if (_miniPlayerCacheKey == key && _miniPlayerCache != null) {
      return _miniPlayerCache!;
    }
    _miniPlayerCacheKey = key;
    return _miniPlayerCache = MiniPlayer(
      controller: controller,
      onOpenPlayer: _openPlayer,
      onSleepTimer: _openSleepTimer,
      onEqualizer: _openEqualizer,
      onToggleMini: _toggleMiniMode,
    );
  }

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;

    if (controller.miniMode) {
      return Focus(
        focusNode: _focusNode,
        autofocus: true,
        child: Scaffold(
          backgroundColor: phoenix.bgMain,
          body: CompactPlayer(
            controller: controller,
            onExpand: _toggleMiniMode,
          ),
        ),
      );
    }

    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      child: Scaffold(
        backgroundColor: phoenix.bgMain,
        body: LayoutBuilder(
          builder: (context, constraints) {
            final rail = _sidebarRail || constraints.maxWidth < 1120;

            return Stack(
              children: [
                Column(
                  children: [
                    // Custom title bar (only when not in rail mode)
                    if (!rail)
                      CustomTitleBar(
                        title: _getPageTitle(controller.navIndex),
                        onMenuPressed: _toggleSidebar,
                        onToggleMini: _toggleMiniMode,
                        showMenuButton: true,
                      ),
                    Expanded(
                      child: Row(
                        // Stretch: in rail mode the sidebar's natural
                        // height (~405px) is shorter than the window, and
                        // Row's default center alignment left bgMain bands
                        // above/below the sidebar chrome.
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _sidebarWidget(rail),
                          Expanded(
                            child: Container(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: phoenix.isDark
                                      ? [
                                          Color.alphaBlend(
                                            phoenix.brandContent.withValues(
                                              alpha: 0.025,
                                            ),
                                            phoenix.bgMain,
                                          ),
                                          phoenix.bgMain,
                                        ]
                                      : [phoenix.bgOverlay, phoenix.bgMain],
                                ),
                              ),
                              child: Column(
                                children: [
                                  if (rail)
                                    CustomTitleBar(
                                      title: _getPageTitle(controller.navIndex),
                                      onMenuPressed: _toggleSidebar,
                                      onToggleMini: _toggleMiniMode,
                                      showMenuButton: true,
                                    ),
                                  Expanded(
                                    child: IndexedStack(
                                      index: controller.navIndex,
                                      children: [
                                        // Each screen subscribes to the
                                        // controller itself: it rebuilds on
                                        // controller notifications (new
                                        // instance from the builder), but a
                                        // shell rebuild caused only by a
                                        // window resize does NOT rerun the
                                        // builder, so screens relayout
                                        // without rebuilding — the previous
                                        // identical-instance cache got this
                                        // backwards (it also swallowed
                                        // controller-driven updates).
                                        // Inactive pages build nothing via
                                        // their `active` guard.
                                        ListenableBuilder(
                                          listenable: controller,
                                          builder: (context, _) => HomeScreen(
                                            controller: controller,
                                            onEqualizer: _openEqualizer,
                                            onSleepTimer: _openSleepTimer,
                                            active: controller.navIndex == 0,
                                          ),
                                        ),
                                        ListenableBuilder(
                                          listenable: controller,
                                          builder: (context, _) => MusicScreen(
                                            controller: controller,
                                            active: controller.navIndex == 1,
                                          ),
                                        ),
                                        ListenableBuilder(
                                          listenable: controller,
                                          builder: (context, _) =>
                                              PlaylistsScreen(
                                                controller: controller,
                                                active:
                                                    controller.navIndex == 2,
                                              ),
                                        ),
                                        ListenableBuilder(
                                          listenable: controller,
                                          builder: (context, _) =>
                                              SettingsScreen(
                                                controller: controller,
                                                onEqualizer: _openEqualizer,
                                                onSleepTimer: _openSleepTimer,
                                                active:
                                                    controller.navIndex == 3,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    _miniPlayerWidget(),
                  ],
                ),
                if (controller.fullPlayerOpen)
                  Positioned.fill(
                    // Same resize-skip treatment as the main screens.
                    child: ListenableBuilder(
                      listenable: controller,
                      builder: (context, _) => FullPlayer(
                        controller: controller,
                        onClose: controller.closePlayer,
                        onEqualizer: _openEqualizer,
                        onSleepTimer: _openSleepTimer,
                      ),
                    ),
                  ),
                if (controller.searchOpen)
                  Positioned.fill(
                    child: ListenableBuilder(
                      listenable: controller,
                      builder: (context, _) =>
                          SearchOverlay(controller: controller),
                    ),
                  ),
                // Resize handles last (topmost) so window resizing works
                // over every surface, including the full player.
                ..._resizeHandles(),
              ],
            );
          },
        ),
      ),
    );
  }
}
