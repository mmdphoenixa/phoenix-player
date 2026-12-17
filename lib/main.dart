import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'screens/full_player.dart';
import 'screens/home_screen.dart';
import 'screens/music_screen.dart';
import 'screens/playlists_screen.dart';
import 'screens/search_overlay.dart';
import 'screens/settings_screen.dart';
import 'state/lark_controller.dart';
import 'theme/lark_theme.dart';
import 'widgets/compact_player.dart';
import 'widgets/dialogs.dart';
import 'widgets/lark_logo.dart';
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

  // Install crash recording handlers first (logging only — the app
  // never auto-restarts and spawns no helper processes).
  CrashHandler.instance.start();

  // Load preferences before creating the window so mini mode opens at its
  // compact size (and with its own minimum size) from the very first frame.
  final settings = SettingsService.instance;
  await settings.init();

  final mini = settings.miniMode;
  // Initialize platform-specific window manager
  await initWindowManager(
    size: mini
        ? const Size(380, 132)
        : Size(settings.windowWidth, settings.windowHeight),
    minimumSize: mini ? const Size(380, 132) : const Size(900, 560),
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

  runApp(const LarkPlayerApp());
}

class LarkPlayerApp extends StatefulWidget {
  const LarkPlayerApp({super.key});

  @override
  State<LarkPlayerApp> createState() => _LarkPlayerAppState();
}

class _LarkPlayerAppState extends State<LarkPlayerApp> {
  final LarkController _controller = LarkController();
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  Timer? _splashTimer;
  bool _splashVisible = true;
  bool _folderPromptShown = false;
  LarkAccent? _lastAccent;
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
      _splashTimer = Timer(const Duration(milliseconds: 1700), () {
        if (mounted) setState(() => _splashVisible = false);
      });
    }
    // Listen to controller changes for theme/accent only
    _controller.addListener(_onControllerChange);
  }

  void _onControllerChange() {
    final accentChanged = _lastAccent != _controller.accent;
    final themeChanged = _lastThemeMode != _controller.themeMode;
    if (accentChanged || themeChanged) {
      _lastAccent = _controller.accent;
      _lastThemeMode = _controller.themeMode;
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
      theme: buildLarkTheme(
        LarkPalette.resolve(accent, Brightness.light),
        accent,
      ),
      darkTheme: buildLarkTheme(
        LarkPalette.resolve(accent, Brightness.dark),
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
            builder: (context, _) => LarkShell(controller: _controller),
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
    return Container(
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
                const LarkBird(size: 104, glow: true),
                const SizedBox(height: 26),
                LarkWordmark(height: 34, color: const Color(0xFFF0FBF6)),
                const SizedBox(height: 14),
                Text(
                  'W I N D O W S   E D I T I O N',
                  style: TextStyle(
                    fontSize: 9,
                    letterSpacing: 3.4,
                    fontWeight: FontWeight.w600,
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
                color: const Color(0xFFF0FBF6).withValues(alpha: 0.30),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class LarkShell extends StatefulWidget {
  const LarkShell({super.key, required this.controller});

  final LarkController controller;

  @override
  State<LarkShell> createState() => _LarkShellState();
}

class _LarkShellState extends State<LarkShell> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'Lark shortcuts');

  LarkController get controller => widget.controller;

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final ctrl = HardwareKeyboard.instance.isControlPressed;
    final repeat = event is KeyRepeatEvent;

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
        showLarkEqualizerDialog(context, controller);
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

  void _openEqualizer() => showLarkEqualizerDialog(context, controller);
  void _openSleepTimer() => showLarkSleepTimerDialog(context, controller);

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

  @override
  Widget build(BuildContext context) {
    final lark = context.lark;

    if (controller.miniMode) {
      return Focus(
        focusNode: _focusNode,
        autofocus: true,
        onKeyEvent: _onKey,
        child: Scaffold(
          backgroundColor: lark.bgMain,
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
      onKeyEvent: _onKey,
      child: Scaffold(
        backgroundColor: lark.bgMain,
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
                        children: [
                          LarkSidebar(
                            controller: controller,
                            rail: rail,
                            onEqualizer: _openEqualizer,
                            onSleepTimer: _openSleepTimer,
                          ),
                          Expanded(
                            child: Container(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: lark.isDark
                                      ? [
                                          Color.alphaBlend(
                                            lark.brandContent.withValues(
                                              alpha: 0.025,
                                            ),
                                            lark.bgMain,
                                          ),
                                          lark.bgMain,
                                        ]
                                      : [lark.bgOverlay, lark.bgMain],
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
                                        // Inactive pages build nothing:
                                        // IndexedStack would otherwise lay
                                        // out all four screens on every
                                        // controller notification.
                                        HomeScreen(
                                          controller: controller,
                                          onEqualizer: _openEqualizer,
                                          onSleepTimer: _openSleepTimer,
                                          active: controller.navIndex == 0,
                                        ),
                                        MusicScreen(
                                          controller: controller,
                                          active: controller.navIndex == 1,
                                        ),
                                        PlaylistsScreen(
                                          controller: controller,
                                          active: controller.navIndex == 2,
                                        ),
                                        SettingsScreen(
                                          controller: controller,
                                          onEqualizer: _openEqualizer,
                                          onSleepTimer: _openSleepTimer,
                                          active: controller.navIndex == 3,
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
                    MiniPlayer(
                      controller: controller,
                      onOpenPlayer: _openPlayer,
                      onSleepTimer: _openSleepTimer,
                      onEqualizer: _openEqualizer,
                      onToggleMini: _toggleMiniMode,
                    ),
                  ],
                ),
                if (controller.fullPlayerOpen)
                  Positioned.fill(
                    child: FullPlayer(
                      controller: controller,
                      onClose: controller.closePlayer,
                      onEqualizer: _openEqualizer,
                      onSleepTimer: _openSleepTimer,
                    ),
                  ),
                if (controller.searchOpen)
                  Positioned.fill(child: SearchOverlay(controller: controller)),
              ],
            );
          },
        ),
      ),
    );
  }
}
