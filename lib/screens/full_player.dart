import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:silky_scroll/silky_scroll.dart';
import 'package:path/path.dart' as p;

import '../data/library.dart';
import '../platform/platform.dart';
import '../services/lyrics_file_loader.dart';
import '../services/lyrics_service.dart';
import '../services/online_lyrics_service.dart';
import '../services/settings_service.dart';
import '../state/phoenix_controller.dart';
import '../theme/phoenix_theme.dart';
import '../widgets/artwork.dart';
import '../widgets/common.dart';

/// The expanded "big screen" player, modelled after Phoenix's tablet experience:
/// an ambient stage with three covers, large display type, transport controls
/// and a side panel for live lyrics or the play queue.
class FullPlayer extends StatefulWidget {
  const FullPlayer({
    super.key,
    required this.controller,
    required this.onClose,
    required this.onEqualizer,
    required this.onSleepTimer,
  });

  final PhoenixController controller;
  final VoidCallback onClose;
  final VoidCallback onEqualizer;
  final VoidCallback onSleepTimer;

  @override
  State<FullPlayer> createState() => _FullPlayerState();
}

class _FullPlayerState extends State<FullPlayer> {
  late int _tab = widget.controller.playerTab;

  PhoenixController get controller => widget.controller;

  @override
  void didUpdateWidget(covariant FullPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller.playerTab != _tab) {
      _tab = widget.controller.playerTab;
    }
  }

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    final song = controller.current;
    if (song == null) {
      return _EmptyFullPlayer(controller: controller, onClose: widget.onClose);
    }

    return Material(
      color: phoenix.bgMain,
      child: Stack(
        children: [
          // Static per song/theme, but the stage has no repaint
          // boundary of its own: without one, every animated sibling
          // (marquee tickers, EQ bars, lyrics highlight) repaints the
          // three full-screen background gradients every frame — the
          // full-player lag on weaker GPUs. Isolate the background
          // into its own layer so it only repaints when it changes.
          RepaintBoundary(
            child: _AmbientStage(song: song, controller: controller),
          ),
          SafeArea(
            child: Column(
              children: [
                _PlayerTopBar(
                  controller: controller,
                  onClose: widget.onClose,
                  onEqualizer: widget.onEqualizer,
                  onSleepTimer: widget.onSleepTimer,
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final wide = constraints.maxWidth >= 1120;
                      final panelWidth = math.min(
                        430.0,
                        constraints.maxWidth * 0.36,
                      );
                      final stage = _PlayerStage(
                        controller: controller,
                        tab: _tab,
                        onLove: () => controller.toggleLike(song),
                        onQueue: () => setState(() => _tab = 1),
                        onLyrics: () => setState(() => _tab = 0),
                      );
                      final panel = _SidePanel(
                        controller: controller,
                        tab: _tab,
                        onTab: (value) => setState(() => _tab = value),
                      );
                      return Padding(
                        padding: EdgeInsets.fromLTRB(
                          wide ? 40 : 24,
                          0,
                          wide ? 40 : 24,
                          20,
                        ),
                        // Narrow windows stack the lyrics/queue panel below
                        // the stage instead of hiding it entirely.
                        child: wide
                            ? Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(child: stage),
                                  const SizedBox(width: 36),
                                  SizedBox(width: panelWidth, child: panel),
                                ],
                              )
                            : Column(
                                children: [
                                  Expanded(child: stage),
                                  const SizedBox(height: 12),
                                  SizedBox(
                                    // Short windows get a shorter panel so
                                    // the stage above keeps enough height
                                    // for the cover + transport controls.
                                    height: (constraints.maxHeight * 0.32)
                                        .clamp(
                                          constraints.maxHeight < 480
                                              ? 108.0
                                              : 160.0,
                                          260.0,
                                        ),
                                    child: panel,
                                  ),
                                ],
                              ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Shown when the player is opened with an empty library (no current track).
class _EmptyFullPlayer extends StatelessWidget {
  const _EmptyFullPlayer({required this.controller, required this.onClose});

  final PhoenixController controller;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return Material(
      color: phoenix.bgMain,
      child: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 24, 8),
                child: PhoenixIconButton(
                  icon: Icons.keyboard_arrow_down_rounded,
                  tooltip: 'Collapse player (Esc)',
                  size: 42,
                  iconSize: 24,
                  onTap: onClose,
                ),
              ),
            ),
            const Spacer(),
            Icon(Icons.music_off_rounded, size: 56, color: phoenix.contentWeak),
            const SizedBox(height: 18),
            Text(
              'Nothing to play yet',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w600,
                color: phoenix.contentMain,
              ),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                'Add a music folder and your songs will appear here.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: phoenix.contentSoft),
              ),
            ),
            const SizedBox(height: 22),
            PhoenixButton(
              label: 'Add music folder',
              icon: Icons.folder_open_rounded,
              height: 44,
              onPressed: () {
                onClose();
                controller.goTo(3);
              },
            ),
            const Spacer(flex: 2),
          ],
        ),
      ),
    );
  }
}

/// Paints the full-player background: a base layer (ambient cover
/// gradient in standard mode, a preset gradient, or a flat solid
/// colour), two soft corner glows, then the readability scrim. No
/// image layer — backgrounds are colour-only by design.
class _AmbientStage extends StatelessWidget {
  const _AmbientStage({required this.song, required this.controller});

  final Song song;
  final PhoenixController controller;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    final mode = controller.playerBackgroundMode;
    // Performance mode: solid tint only — no gradient stack, glows or
    // scrim to repaint (see the early return below).
    final perf = controller.performanceMode;
    final presetIndex = controller.backgroundGradientPreset.clamp(
      0,
      backgroundGradientPresets.length - 1,
    );
    final preset = backgroundGradientPresets[presetIndex];
    final useAmbient =
        mode == PlayerBackgroundMode.standard || presetIndex == 0;

    // Effective palette for glows/ambient stops. Palettes normally carry
    // four colors; clamp instead of indexing blindly so a shorter palette
    // can never crash the stage with a RangeError.
    final colors = useAmbient ? song.art.colors : preset.colors;
    Color colorAt(int i) => colors.isEmpty
        ? phoenix.brandMain
        : colors[i.clamp(0, colors.length - 1)];

    final BoxDecoration decoration;
    if (perf || mode == PlayerBackgroundMode.solid) {
      decoration = BoxDecoration(
        color: Color.alphaBlend(
          colorAt(0).withValues(alpha: phoenix.isDark ? 0.38 : 0.20),
          phoenix.bgMain,
        ),
      );
    } else {
      final List<Color> baseGradient;
      if (useAmbient) {
        // The original ambient treatment, unchanged.
        baseGradient = phoenix.isDark
            ? [
                Color.alphaBlend(
                  colorAt(1).withValues(alpha: 0.34),
                  phoenix.bgOverlayTop,
                ),
                Color.alphaBlend(
                  colorAt(0).withValues(alpha: 0.20),
                  phoenix.bgMain,
                ),
                phoenix.bgMain,
              ]
            : [
                Color.alphaBlend(
                  colorAt(2).withValues(alpha: 0.22),
                  phoenix.bgOverlayTop,
                ),
                phoenix.bgMain,
                phoenix.bgMain,
              ];
      } else {
        baseGradient = phoenix.isDark
            ? [
                Color.alphaBlend(
                  colorAt(0).withValues(alpha: 0.55),
                  phoenix.bgOverlayTop,
                ),
                Color.alphaBlend(
                  colorAt(1).withValues(alpha: 0.35),
                  phoenix.bgMain,
                ),
                phoenix.bgMain,
              ]
            : [
                Color.alphaBlend(
                  colorAt(0).withValues(alpha: 0.38),
                  phoenix.bgOverlayTop,
                ),
                phoenix.bgMain,
                phoenix.bgMain,
              ];
      }
      decoration = BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: baseGradient,
        ),
      );
    }

    if (perf) return Container(decoration: decoration);

    return Container(
      decoration: decoration,
      child: Stack(
        children: [
          Positioned(
            left: -120,
            top: -160,
            child: _Glow(color: colorAt(2).withValues(alpha: 0.20), size: 520),
          ),
          Positioned(
            right: -80,
            bottom: -120,
            child: _Glow(color: colorAt(3).withValues(alpha: 0.10), size: 620),
          ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: phoenix.isDark ? 0.10 : 0.0),
                    Colors.black.withValues(
                      alpha: phoenix.isDark ? 0.34 : 0.04,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({required this.color, required this.size});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)]),
      ),
    );
  }
}

class _PlayerTopBar extends StatelessWidget {
  const _PlayerTopBar({
    required this.controller,
    required this.onClose,
    required this.onEqualizer,
    required this.onSleepTimer,
  });

  final PhoenixController controller;
  final VoidCallback onClose;
  final VoidCallback onEqualizer;
  final VoidCallback onSleepTimer;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    final current = controller.current;
    final liked = current != null && controller.isLiked(current);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 24, 8),
      child: Row(
        children: [
          Tooltip(
            message: 'Collapse player (Esc)',
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(100),
                onTap: onClose,
                child: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: phoenix.contentMain.withValues(alpha: 0.06),
                    border: Border.all(
                      color: phoenix.contentMain.withValues(alpha: 0.08),
                    ),
                  ),
                  child: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    color: phoenix.contentMain,
                    size: 24,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            // The full player covers the custom title bar, so this
            // middle stretch of the top bar is the window-drag handle
            // (buttons stay tappable; double-tap toggles maximize,
            // mirroring the title bar's drag area).
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onPanStart: (_) => unawaited(startWindowDrag()),
              onDoubleTap: () async {
                if (await isWindowMaximized()) {
                  await unmaximizeWindow();
                } else {
                  await maximizeWindow();
                }
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'PLAYING FROM',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 8.5,
                      letterSpacing: 1.7,
                      fontWeight: FontWeight.w700,
                      color: phoenix.contentWeak,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Icon(
                        Icons.graphic_eq_rounded,
                        size: 12,
                        color: phoenix.brandContent,
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          current?.album ?? 'Nothing playing',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: phoenix.contentMain,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (controller.sleepActive)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: InkWell(
                borderRadius: BorderRadius.circular(100),
                onTap: onSleepTimer,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: phoenix.brandContent.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(100),
                    border: Border.all(
                      color: phoenix.brandContent.withValues(alpha: 0.18),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.bedtime_rounded,
                        size: 13,
                        color: phoenix.brandContent,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        controller.sleepLabel ?? 'Sleep',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: phoenix.brandContent,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          PhoenixIconButton(
            icon: Icons.graphic_eq_rounded,
            tooltip: 'Equalizer',
            onTap: onEqualizer,
          ),
          PhoenixIconButton(
            icon: Icons.bedtime_rounded,
            tooltip: 'Sleep timer',
            onTap: onSleepTimer,
          ),
          const SizedBox(width: 4),
          PopupMenuButton<String>(
            tooltip: 'More options',
            color: phoenix.isDark ? phoenix.bgOverlayTop : phoenix.bgOverlay,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            icon: Icon(Icons.more_horiz_rounded, color: phoenix.contentSoft),
            onSelected: (value) {
              final currentSong = controller.current;
              if (currentSong == null) return;
              switch (value) {
                case 'favorite':
                  controller.toggleLike(currentSong);
                case 'queue':
                  controller.enqueue(currentSong, next: true);
                  showPhoenixSnack(
                    context,
                    'Playing next',
                    icon: Icons.queue_play_next_rounded,
                  );
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                value: 'favorite',
                height: 42,
                child: Row(
                  children: [
                    Icon(
                      liked
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      size: 18,
                      color: phoenix.contentSoft,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      liked ? 'Remove from favorites' : 'Add to favorites',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: phoenix.contentMain,
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'queue',
                height: 42,
                child: Row(
                  children: [
                    Icon(
                      Icons.queue_play_next_rounded,
                      size: 18,
                      color: phoenix.contentSoft,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Play next',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: phoenix.contentMain,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PlayerStage extends StatelessWidget {
  const _PlayerStage({
    required this.controller,
    required this.tab,
    required this.onLove,
    required this.onQueue,
    required this.onLyrics,
  });

  final PhoenixController controller;
  final int tab;
  final VoidCallback onLove;
  final VoidCallback onQueue;
  final VoidCallback onLyrics;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    final song = controller.current;
    if (song == null) return const SizedBox.shrink();
    final liked = controller.isLiked(song);

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxHeight = constraints.maxHeight;
        // Height tiers: on short windows the cover and the controls below
        // it compress instead of overflowing (the old 150px cover floor
        // alone exceeded the space left at 640x480 / 800x600).
        final ultraCompact = maxHeight < 280;
        final compact = maxHeight < 430;
        // Approximate height of the title/progress/transport/button block
        // at each tier; the cover gets whatever height remains.
        final controlsHeight = ultraCompact
            ? 166.0
            : compact
            ? 196.0
            : 228.0;
        final coverBudget = math.max(48.0, maxHeight - controlsHeight);
        final coverSize = math
            .min(constraints.maxWidth * 0.56, coverBudget / 1.08 * 0.92)
            .clamp(56.0, 420.0);
        final gapAfterTitle = ultraCompact
            ? 6.0
            : compact
            ? 10.0
            : 18.0;
        final gapAfterProgress = ultraCompact
            ? 4.0
            : compact
            ? 8.0
            : 10.0;
        final gapAfterTransport = ultraCompact
            ? 6.0
            : compact
            ? 10.0
            : 12.0;

        return Column(
          children: [
            const Spacer(flex: 3),
            _CoverCarousel(controller: controller, coverSize: coverSize),
            const Spacer(flex: 3),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            MarqueeText(
                              text: song.title,
                              animate: !controller.performanceMode,
                              style: context.texts.displayMedium?.copyWith(
                                fontSize: ultraCompact
                                    ? 20
                                    : compact
                                    ? 24
                                    : coverSize > 260
                                    ? 38
                                    : 30,
                                color: phoenix.contentMain,
                              ),
                            ),
                            const SizedBox(height: 4),
                            MarqueeText(
                              text:
                                  controller.playbackError ??
                                  '${song.artist}  ·  ${song.album}  ·  ${song.duration.inMinutes} min',
                              animate: !controller.performanceMode,
                              style: TextStyle(
                                fontSize: 12,
                                color: controller.playbackError != null
                                    ? const Color(0xFFFF8A80)
                                    : phoenix.contentSoft,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      PhoenixIconButton(
                        icon: liked
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        tooltip: liked
                            ? 'Remove from favorites'
                            : 'Add to favorites',
                        active: liked,
                        size: ultraCompact ? 36 : 44,
                        iconSize: ultraCompact ? 18 : 21,
                        onTap: onLove,
                      ),
                    ],
                  ),
                  SizedBox(height: gapAfterTitle),
                  _ProgressRow(controller: controller),
                  SizedBox(height: gapAfterProgress),
                  _TransportRow(
                    controller: controller,
                    compact: compact,
                    ultraCompact: ultraCompact,
                  ),
                  SizedBox(height: gapAfterTransport),
                  Row(
                    children: [
                      PhoenixIconButton(
                        icon: Icons.lyrics_rounded,
                        tooltip: 'Lyrics',
                        onTap: onLyrics,
                        active: tab == 0,
                        size: ultraCompact ? 32 : 36,
                        iconSize: ultraCompact ? 16 : 18,
                      ),
                      PhoenixIconButton(
                        icon: Icons.queue_music_rounded,
                        tooltip: 'Queue',
                        onTap: onQueue,
                        active: tab == 1,
                        size: ultraCompact ? 32 : 36,
                        iconSize: ultraCompact ? 16 : 18,
                      ),
                      const Spacer(),
                      _VolumeControl(controller: controller),
                    ],
                  ),
                ],
              ),
            ),
            const Spacer(flex: 2),
          ],
        );
      },
    );
  }
}

class _CoverCarousel extends StatelessWidget {
  const _CoverCarousel({required this.controller, required this.coverSize});

  final PhoenixController controller;
  final double coverSize;

  @override
  Widget build(BuildContext context) {
    final currentSong = controller.current;
    if (currentSong == null) return const SizedBox.shrink();
    final queue = controller.queue;
    final index = controller.index;
    final previousSong = queue.length > 1
        ? queue[(index - 1 + queue.length) % queue.length]
        : null;
    final nextSong = queue.length > 1
        ? queue[(index + 1) % queue.length]
        : null;
    final sideSize = coverSize * 0.66;

    return SizedBox(
      height: coverSize * 1.08,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final centerLeft = (width - coverSize) / 2;
          // Side covers (and the waveform pill) crowd a small stage; hide
          // them below the sizes where they read well.
          final showSides =
              !controller.performanceMode && width >= 700 && coverSize >= 150;
          return Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              if (showSides && previousSong != null)
                Positioned(
                  left: math.max(0, centerLeft - sideSize * 0.58),
                  top: (coverSize - sideSize) / 2 - coverSize * 0.01,
                  child: _SideCover(
                    song: previousSong,
                    size: sideSize,
                    angle: -0.07,
                    onTap: controller.previous,
                  ),
                ),
              if (showSides && nextSong != null)
                Positioned(
                  right: math.max(0, centerLeft - sideSize * 0.58),
                  top: (coverSize - sideSize) / 2 - coverSize * 0.01,
                  child: _SideCover(
                    song: nextSong,
                    size: sideSize,
                    angle: 0.07,
                    onTap: () => controller.next(),
                  ),
                ),
              _CenterCover(song: currentSong, size: coverSize),
              if (controller.isPlaying && coverSize >= 130)
                Positioned(
                  bottom: 2,
                  child: _WaveformFooter(controller: controller),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _CenterCover extends StatelessWidget {
  const _CenterCover({required this.song, required this.size});

  final Song song;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.075),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Artwork(
            spec: song.art,
            borderRadius: BorderRadius.circular(size * 0.075),
          ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(size * 0.075),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.10),
                  width: 1,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SideCover extends StatelessWidget {
  const _SideCover({
    required this.song,
    required this.size,
    required this.angle,
    required this.onTap,
  });

  final Song song;
  final double size;
  final double angle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return HoverBuilder(
      builder: (context, hovered) => GestureDetector(
        onTap: onTap,
        child: Opacity(
          opacity: hovered ? 0.85 : 0.42,
          child: Transform.rotate(
            angle: hovered ? angle * 0.4 : angle,
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(size * 0.09),
              ),
              child: Artwork(
                spec: song.art,
                borderRadius: BorderRadius.circular(size * 0.09),
                showGloss: false,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WaveformFooter extends StatefulWidget {
  const _WaveformFooter({required this.controller});
  final PhoenixController controller;

  @override
  State<_WaveformFooter> createState() => _WaveformFooterState();
}

class _WaveformFooterState extends State<_WaveformFooter> {
  @override
  void initState() {
    super.initState();
    widget.controller.addPositionListener(_onPositionChange);
  }

  @override
  void didUpdateWidget(covariant _WaveformFooter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removePositionListener(_onPositionChange);
      widget.controller.addPositionListener(_onPositionChange);
    }
  }

  @override
  void dispose() {
    widget.controller.removePositionListener(_onPositionChange);
    super.dispose();
  }

  void _onPositionChange() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
      decoration: BoxDecoration(
        color: phoenix.bgMain.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(100),
        border: Border.all(color: phoenix.contentMain.withValues(alpha: 0.07)),
      ),
      child: SizedBox(
        width: 132,
        height: 16,
        child: Waveform(
          height: 16,
          barCount: 30,
          seed: 5,
          // Static: Waveform ignores animate anyway, but say so here so no
          // repeating ticker is ever expected from this footer.
          animate: false,
          progress: widget.controller.progress,
        ),
      ),
    );
  }
}

class _ProgressRow extends StatefulWidget {
  const _ProgressRow({required this.controller});
  final PhoenixController controller;

  @override
  State<_ProgressRow> createState() => _ProgressRowState();
}

class _ProgressRowState extends State<_ProgressRow> {
  @override
  void initState() {
    super.initState();
    widget.controller.addPositionListener(_onPositionChange);
  }

  @override
  void didUpdateWidget(covariant _ProgressRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removePositionListener(_onPositionChange);
      widget.controller.addPositionListener(_onPositionChange);
    }
  }

  @override
  void dispose() {
    widget.controller.removePositionListener(_onPositionChange);
    super.dispose();
  }

  void _onPositionChange() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    final position = widget.controller.position > widget.controller.duration
        ? widget.controller.duration
        : widget.controller.position;
    return Row(
      children: [
        SizedBox(
          width: 38,
          child: Text(
            formatDuration(position),
            style: TextStyle(
              fontSize: 10.5,
              color: phoenix.contentWeak,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        Expanded(
          child: PhoenixSeekBar(
            value: widget.controller.progress,
            height: 22,
            thickness: 3,
            onChanged: widget.controller.seekFraction,
          ),
        ),
        SizedBox(
          width: 38,
          child: Text(
            formatDuration(widget.controller.duration),
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 10.5,
              color: phoenix.contentWeak,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

class _TransportRow extends StatelessWidget {
  const _TransportRow({
    required this.controller,
    required this.compact,
    required this.ultraCompact,
  });
  final PhoenixController controller;
  final bool compact;
  final bool ultraCompact;

  @override
  Widget build(BuildContext context) {
    final gap = SizedBox(
      width: ultraCompact
          ? 10
          : compact
          ? 12
          : 14,
    );
    final playSize = ultraCompact
        ? 48.0
        : compact
        ? 56.0
        : 66.0;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        PhoenixIconButton(
          icon: Icons.shuffle_rounded,
          iconSize: ultraCompact ? 16 : 19,
          size: ultraCompact
              ? 36
              : compact
              ? 40
              : 42,
          active: controller.shuffle,
          tooltip: controller.shuffle ? 'Shuffle on' : 'Shuffle off',
          onTap: controller.toggleShuffle,
        ),
        gap,
        PhoenixIconButton(
          icon: Icons.skip_previous_rounded,
          iconSize: ultraCompact
              ? 24
              : compact
              ? 27
              : 30,
          size: ultraCompact
              ? 40
              : compact
              ? 44
              : 48,
          tooltip: 'Previous',
          onTap: controller.previous,
        ),
        gap,
        _BigPlayButton(controller: controller, size: playSize),
        gap,
        PhoenixIconButton(
          icon: Icons.skip_next_rounded,
          iconSize: ultraCompact
              ? 24
              : compact
              ? 27
              : 30,
          size: ultraCompact
              ? 40
              : compact
              ? 44
              : 48,
          tooltip: 'Next',
          onTap: () => controller.next(),
        ),
        gap,
        PhoenixIconButton(
          icon: switch (controller.repeat) {
            PhoenixRepeatMode.off => Icons.repeat_rounded,
            PhoenixRepeatMode.all => Icons.repeat_rounded,
            PhoenixRepeatMode.one => Icons.repeat_one_rounded,
          },
          iconSize: ultraCompact ? 16 : 19,
          size: ultraCompact
              ? 36
              : compact
              ? 40
              : 42,
          active: controller.repeat != PhoenixRepeatMode.off,
          tooltip: switch (controller.repeat) {
            PhoenixRepeatMode.off => 'Repeat off',
            PhoenixRepeatMode.all => 'Repeat all',
            PhoenixRepeatMode.one => 'Repeat one',
          },
          onTap: controller.cycleRepeat,
        ),
      ],
    );
  }
}

class _BigPlayButton extends StatelessWidget {
  const _BigPlayButton({required this.controller, required this.size});
  final PhoenixController controller;
  final double size;

  @override
  Widget build(BuildContext context) {
    return PlayPauseButton(
      isPlaying: controller.isPlaying,
      onPressed: controller.togglePlay,
      size: size,
    );
  }
}

class _VolumeControl extends StatefulWidget {
  const _VolumeControl({required this.controller});

  final PhoenixController controller;

  @override
  State<_VolumeControl> createState() => _VolumeControlState();
}

class _VolumeControlState extends State<_VolumeControl> {
  @override
  void initState() {
    super.initState();
    widget.controller.addVolumeListener(_onVolumeChange);
  }

  @override
  void didUpdateWidget(covariant _VolumeControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeVolumeListener(_onVolumeChange);
      widget.controller.addVolumeListener(_onVolumeChange);
    }
  }

  @override
  void dispose() {
    widget.controller.removeVolumeListener(_onVolumeChange);
    super.dispose();
  }

  void _onVolumeChange() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    final controller = widget.controller;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        PhoenixIconButton(
          icon: controller.isMuted || controller.volume == 0
              ? Icons.volume_off_rounded
              : controller.volume < 0.45
              ? Icons.volume_down_rounded
              : Icons.volume_up_rounded,
          iconSize: 17,
          size: 32,
          tooltip: controller.isMuted ? 'Unmute' : 'Mute',
          onTap: controller.toggleMute,
        ),
        SizedBox(
          width: 104,
          child: PhoenixSeekBar(
            value: controller.volume,
            height: 18,
            thickness: 3,
            thumbRadius: 5,
            activeColor: phoenix.contentSoft,
            trackColor: phoenix.contentMain.withValues(alpha: 0.14),
            onChanged: controller.setVolume,
            onChangeEnd: (_) => controller.persistVolume(),
          ),
        ),
      ],
    );
  }
}

class _SidePanel extends StatelessWidget {
  const _SidePanel({
    required this.controller,
    required this.tab,
    required this.onTab,
  });

  final PhoenixController controller;
  final int tab;
  final ValueChanged<int> onTab;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return Container(
      decoration: BoxDecoration(
        color: phoenix.isDark
            ? Colors.black.withValues(alpha: 0.24)
            : Colors.white.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: phoenix.contentMain.withValues(alpha: 0.07)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(26),
        child: LayoutBuilder(
          builder: (context, constraints) {
            // Tighten the header when the stacked panel is short so the
            // list below keeps a usable height.
            final compactHeader = constraints.maxHeight < 180;
            return Column(
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    18,
                    compactHeader ? 10 : 16,
                    18,
                    compactHeader ? 8 : 12,
                  ),
                  child: Row(
                    children: [
                      _PanelTab(
                        label: 'Lyrics',
                        icon: Icons.lyrics_rounded,
                        selected: tab == 0,
                        onTap: () => onTab(0),
                      ),
                      const SizedBox(width: 6),
                      _PanelTab(
                        label: 'Queue',
                        icon: Icons.queue_music_rounded,
                        selected: tab == 1,
                        onTap: () => onTab(1),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          tab == 0
                              ? 'LIVE'
                              : '${controller.queue.length} songs',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 9.5,
                            letterSpacing: 1.2,
                            fontWeight: FontWeight.w600,
                            color: tab == 0
                                ? phoenix.brandContent
                                : phoenix.contentWeak,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  height: 1,
                  color: phoenix.contentMain.withValues(alpha: 0.06),
                ),
                Expanded(
                  // No switcher: swapping tabs re-mounts the other panel
                  // directly instead of fading (keeps rebuilds cheap).
                  child: tab == 0
                      ? _LyricsPanel(
                          key: const ValueKey('lyrics'),
                          controller: controller,
                        )
                      : _QueuePanel(
                          key: const ValueKey('queue'),
                          controller: controller,
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _PanelTab extends StatelessWidget {
  const _PanelTab({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return InkWell(
      borderRadius: BorderRadius.circular(100),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(100),
          color: selected
              ? phoenix.brandContent.withValues(alpha: 0.13)
              : Colors.transparent,
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 14,
              color: selected ? phoenix.brandContent : phoenix.contentWeak,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: selected ? phoenix.brandContent : phoenix.contentSoft,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LyricsPanel extends StatefulWidget {
  const _LyricsPanel({super.key, required this.controller});
  final PhoenixController controller;

  @override
  State<_LyricsPanel> createState() => _LyricsPanelState();
}

class _LyricsPanelState extends State<_LyricsPanel> {
  final _scrollController = ScrollController();

  LyricsData? _data;

  /// Cached row widgets keyed by line index. An entry is reused while
  /// its (state, dark, synced, brand) key is unchanged, so an
  /// active-line change rebuilds only the newly-active and
  /// newly-passed rows instead of the whole visible list.
  final Map<int, ((int, bool, bool, Color), Widget)> _rowCache = {};

  /// Monotonic token invalidating stale scroll-settle corrections.
  int _scrollToken = 0;

  bool _loading = true;
  int _active = -1;
  bool _following = true;
  String? _requestedSongId;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChange);
    widget.controller.addPositionListener(_onPositionChange);
    _loadForCurrent();
  }

  @override
  void didUpdateWidget(covariant _LyricsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChange);
      oldWidget.controller.removePositionListener(_onPositionChange);
      widget.controller.addListener(_onControllerChange);
      widget.controller.addPositionListener(_onPositionChange);
      _loadForCurrent();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChange);
    widget.controller.removePositionListener(_onPositionChange);
    _scrollController.dispose();
    super.dispose();
  }

  void _onControllerChange() {
    if (!mounted) return;
    if (widget.controller.current?.id != _requestedSongId) {
      _loadForCurrent();
    } else {
      // Seeks and other state changes land here; position ticks do not
      // (they only fire position listeners), so handle both paths.
      _syncActive();
    }
  }

  void _onPositionChange() {
    if (mounted) _syncActive();
  }

  Future<void> _loadForCurrent() async {
    final song = widget.controller.current;
    if (song == null) {
      _requestedSongId = null;
      _rowCache.clear();
      setState(() {
        _loading = false;
        _data = null;
        _active = -1;
      });
      return;
    }
    final generation = ++_loadGeneration;
    _requestedSongId = song.id;
    _rowCache.clear();
    setState(() {
      _loading = true;
      _data = null;
      _active = -1;
      _following = true;
    });

    final data = await LyricsService.loadForSong(song);
    if (!mounted || generation != _loadGeneration) return;

    setState(() {
      _data = data;
      _loading = false;
    });
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
    _syncActive(scroll: true);
  }

  void _syncActive({bool scroll = false}) {
    final data = _data;
    if (data == null || !data.synced) return;
    final active = lyricIndexFor(data.lines, widget.controller.position);
    if (active == _active && !scroll) return;
    if (active != _active) {
      setState(() => _active = active);
    }
    if (_following || scroll) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToActive());
    }
  }

  void _scrollToActive() {
    if (!mounted || !_scrollController.hasClients) return;
    final data = _data;
    final index = _active;
    if (data == null || index < 0 || index >= data.lines.length) return;
    final position = _scrollController.position;
    final total = data.lines.length;
    // Index-based targeting (no per-line GlobalKeys): estimate the
    // row offset from the measured average row extent, animate
    // there, then correct precisely once the row is built. The
    // token guards against overlapping animations (rapid line
    // changes, seeks) resolving out of order.
    final contentExtent = position.maxScrollExtent + position.viewportDimension;
    final avgExtent = total == 0
        ? 40.0
        : ((contentExtent - 100) / total).clamp(24.0, 80.0).toDouble();
    final target = (4 + index * avgExtent - position.viewportDimension * 0.42)
        .clamp(0.0, position.maxScrollExtent)
        .toDouble();
    final token = ++_scrollToken;
    final duration = widget.controller.performanceMode
        ? Duration.zero
        : const Duration(milliseconds: 420);
    position
        .animateTo(target, duration: duration, curve: Curves.easeOutCubic)
        .whenComplete(() => _correctScrollToActive(index, token));
  }

  /// Precise alignment pass after the estimated-offset animation:
  /// once the target row is built, snap it to the exact 0.42
  /// alignment (the estimate can be off by a few pixels when lyric
  /// lines wrap). Token-guarded like the animation itself.
  Future<void> _correctScrollToActive(int index, int token) async {
    if (!mounted || token != _scrollToken) return;
    final lineContext = _findLineContext(index);
    if (!mounted || lineContext == null) return;
    Scrollable.ensureVisible(
      lineContext,
      alignment: 0.42,
      duration: Duration.zero,
    );
  }

  /// Finds the built element for lyric [index] by its local
  /// [ValueKey] (rows carry `ValueKey<int>(index)`), or null when
  /// the row is outside the built viewport range yet.
  BuildContext? _findLineContext(int index) {
    BuildContext? found;
    void visit(Element element) {
      if (found != null) return;
      if (element.widget.key == ValueKey<int>(index)) {
        found = element;
        return;
      }
      element.visitChildElements(visit);
    }

    context.visitChildElements(visit);
    return found;
  }

  /// Builds (or reuses) the row widget for [index]. [state] is
  /// 2 = active, 1 = passed, 0 = upcoming; the cache key additionally
  /// carries the theme inputs the row paints with, so theme/accent
  /// changes rebuild rows exactly once.
  Widget _lineRow(int index, LyricLine line, int state, PhoenixColors phoenix) {
    final synced = _data!.synced;
    final key = (state, phoenix.isDark, synced, phoenix.brandContent);
    final cached = _rowCache[index];
    if (cached != null && cached.$1 == key) return cached.$2;
    final active = state == 2;
    final passed = state == 1;
    final row = InkWell(
      key: ValueKey<int>(index),
      borderRadius: BorderRadius.circular(10),
      onTap: synced
          ? () {
              setState(() => _following = true);
              widget.controller.seek(line.time);
            }
          : null,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: AnimatedDefaultTextStyle(
          duration: widget.controller.performanceMode
              ? Duration.zero
              : const Duration(milliseconds: 240),
          curve: Curves.easeOut,
          style: TextStyle(
            fontSize: active ? 17 : 14.5,
            height: 1.4,
            fontWeight: active ? FontWeight.w600 : FontWeight.w400,
            color: active
                ? phoenix.contentMain
                : passed
                ? phoenix.contentSoft.withValues(alpha: 0.85)
                : synced
                ? phoenix.contentWeak
                : phoenix.contentSoft,
          ),
          child: Text(line.text.isEmpty ? '···' : line.text),
        ),
      ),
    );
    _rowCache[index] = (key, row);
    return row;
  }

  /// Lyrics can be added/edited only for a track with a local audio file
  /// on a platform that can write the `.lrc` sidecar (not on web).
  bool get _canEditLyrics {
    final song = widget.controller.current;
    return song != null &&
        LyricsService.canWriteLyricsFiles &&
        LyricsService.lyricsFilePathForSong(song) != null;
  }

  String get _editDisabledReason {
    if (!LyricsService.canWriteLyricsFiles) {
      return 'Saving lyrics next to the audio file is not supported on web.';
    }
    return 'Lyrics can be added only for tracks with a local audio file.';
  }

  Future<void> _openLyricsEditor() async {
    final song = widget.controller.current;
    if (song == null) return;
    if (!_canEditLyrics) {
      showPhoenixSnack(
        context,
        _editDisabledReason,
        icon: Icons.lyrics_outlined,
      );
      return;
    }
    final wasEmpty = _data == null || _data!.isEmpty;
    final edited = await showDialog<String>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (context) => _LyricsEditorDialog(
        song: song,
        initialText: LyricsService.editableTextFor(_data),
        isEditing: !wasEmpty,
        currentPosition: () => widget.controller.position,
      ),
    );
    if (edited == null || !mounted) return;
    if (edited.isEmpty) {
      // Delete sentinel from the editor's Delete action.
      try {
        await LyricsService.deleteLyricsForSong(song);
      } catch (_) {
        if (!mounted) return;
        showPhoenixSnack(
          context,
          'Could not delete lyrics. Check that the audio folder is writable.',
          icon: Icons.error_outline_rounded,
        );
        return;
      }
      if (!mounted) return;
      showPhoenixSnack(
        context,
        'Lyrics deleted',
        icon: Icons.delete_outline_rounded,
      );
      await _loadForCurrent();
      return;
    }
    try {
      await LyricsService.saveLyricsForSong(song, edited);
    } catch (_) {
      if (!mounted) return;
      showPhoenixSnack(
        context,
        'Could not save lyrics. Check that the audio folder is writable.',
        icon: Icons.error_outline_rounded,
      );
      return;
    }
    if (!mounted) return;
    showPhoenixSnack(
      context,
      wasEmpty ? 'Lyrics saved' : 'Lyrics updated',
      icon: Icons.check_circle_rounded,
    );
    await _loadForCurrent();
  }

  Future<void> _openOnlineLyrics() async {
    final song = widget.controller.current;
    if (song == null) return;
    if (!_canEditLyrics) {
      showPhoenixSnack(
        context,
        _editDisabledReason,
        icon: Icons.lyrics_outlined,
      );
      return;
    }
    final installed = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (context) => _OnlineLyricsDialog(song: song),
    );
    if (installed != true || !mounted) return;
    showPhoenixSnack(
      context,
      'Lyrics installed',
      icon: Icons.check_circle_rounded,
    );
    await _loadForCurrent();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return _buildLoading(context);
    final data = _data;
    if (data == null || data.isEmpty) return _buildEmpty(context);

    final phoenix = context.phoenix;
    return Stack(
      children: [
        Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 18, 22, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'LYRICS',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 9.5,
                        letterSpacing: 2,
                        fontWeight: FontWeight.w700,
                        color: phoenix.contentWeak,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _LyricsEditButton(
                    key: const ValueKey('edit-lyrics-button'),
                    label: 'Edit lyrics',
                    icon: Icons.edit_rounded,
                    tooltip: _canEditLyrics
                        ? 'Edit lyrics'
                        : _editDisabledReason,
                    onTap: _canEditLyrics ? _openLyricsEditor : null,
                  ),
                  const SizedBox(width: 8),
                  _LyricsEditButton(
                    key: const ValueKey('search-online-lyrics-button'),
                    label: 'Search online',
                    icon: Icons.cloud_download_outlined,
                    tooltip: _canEditLyrics
                        ? 'Search online lyrics'
                        : _editDisabledReason,
                    onTap: _canEditLyrics ? _openOnlineLyrics : null,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      data.synced ? 'SYNCED' : 'PLAIN TEXT',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        fontSize: 8.5,
                        letterSpacing: 1.4,
                        fontWeight: FontWeight.w700,
                        color: data.synced
                            ? phoenix.brandContent
                            : phoenix.contentWeak,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: NotificationListener<ScrollNotification>(
                onNotification: (notification) {
                  // Manual scrolling pauses auto-follow; programmatic scrolls
                  // (ScrollStartNotification without dragDetails) do not.
                  if (notification is ScrollStartNotification &&
                      notification.dragDetails != null &&
                      _following) {
                    setState(() => _following = false);
                  }
                  return false;
                },
                child: SilkyListView.builder(
                  silkyConfig: silkyScrollConfig,
                  controller: _scrollController,
                  padding: const EdgeInsets.fromLTRB(22, 4, 22, 60),
                  itemCount: data.lines.length + 1,
                  itemBuilder: (context, index) {
                    if (index == data.lines.length) {
                      return Padding(
                        padding: const EdgeInsets.only(top: 22),
                        child: Text(
                          data.synced
                              ? 'Synced lyrics · tap a line to jump to it'
                              : 'Plain-text lyrics (no timing in this file)',
                          style: TextStyle(
                            fontSize: 9.5,
                            color: phoenix.contentWeak,
                          ),
                        ),
                      );
                    }
                    final line = data.lines[index];
                    final state = !data.synced
                        ? 0
                        : index == _active
                        ? 2
                        : index < _active
                        ? 1
                        : 0;
                    return _lineRow(index, line, state, phoenix);
                  },
                ),
              ),
            ),
          ],
        ),
        if (data.synced && !_following && _active >= 0)
          Positioned(
            left: 0,
            right: 0,
            bottom: 14,
            child: Center(
              child: InkWell(
                borderRadius: BorderRadius.circular(100),
                onTap: () {
                  setState(() => _following = true);
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => _scrollToActive(),
                  );
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: phoenix.brandContent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(100),
                    border: Border.all(
                      color: phoenix.brandContent.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.center_focus_strong_rounded,
                        size: 13,
                        color: phoenix.brandContent,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Current line',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: phoenix.brandContent,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildLoading(BuildContext context) {
    final phoenix = context.phoenix;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2.2,
              color: phoenix.brandContent,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Loading lyrics…',
            style: TextStyle(fontSize: 12, color: phoenix.contentWeak),
          ),
        ],
      ),
    );
  }

  Widget _buildEmpty(BuildContext context) {
    final phoenix = context.phoenix;
    final song = widget.controller.current;
    final hasFile =
        song != null && LyricsService.audioPathForSong(song) != null;
    final canEdit = _canEditLyrics;
    return LayoutBuilder(
      builder: (context, constraints) {
        // Shrink the empty-state block when the panel is short, and
        // scroll it when even the compact tiers don't fit: at
        // intermediate heights they still overflowed the panel by a
        // few pixels (the debug "BOTTOM OVERFLOWED" strip, clipping
        // the Search online button in release builds).
        final compact = constraints.maxHeight < 150;
        final veryCompact = constraints.maxHeight < 110;
        final verticalPadding = (compact ? 8 : 16) + (compact ? 12 : 24);
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            28,
            compact ? 8 : 16,
            28,
            compact ? 12 : 24,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: math.max(0, constraints.maxHeight - verticalPadding),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.max,
              children: [
                if (!veryCompact) ...[
                  Icon(
                    Icons.lyrics_outlined,
                    size: compact ? 24 : 36,
                    color: phoenix.contentWeak,
                  ),
                  SizedBox(height: compact ? 8 : 14),
                ],
                Text(
                  'No lyrics found',
                  style: TextStyle(
                    fontSize: compact ? 13 : 15,
                    fontWeight: FontWeight.w600,
                    color: phoenix.contentMain,
                  ),
                ),
                if (!veryCompact) ...[
                  SizedBox(height: compact ? 5 : 8),
                  Text(
                    hasFile
                        ? 'Place a .lrc file with the same name next to the audio '
                              'file (for example song.lrc beside song.mp3) and it '
                              'will appear here, synced to the music.'
                        : 'This track has no lyrics yet.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: compact ? 11 : 12,
                      height: compact ? 1.35 : 1.5,
                      color: phoenix.contentWeak,
                    ),
                  ),
                ],
                SizedBox(height: compact ? 8 : 14),
                Tooltip(
                  message: canEdit ? 'Add lyrics' : _editDisabledReason,
                  child: Opacity(
                    opacity: canEdit ? 1 : 0.5,
                    child: PhoenixButton(
                      key: const ValueKey('add-lyrics-button'),
                      label: 'Add lyrics',
                      icon: Icons.add_rounded,
                      height: compact ? 32 : 38,
                      fontSize: 12.5,
                      onPressed: canEdit ? _openLyricsEditor : null,
                    ),
                  ),
                ),
                SizedBox(height: compact ? 6 : 10),
                Tooltip(
                  message: canEdit
                      ? 'Search online lyrics'
                      : _editDisabledReason,
                  child: Opacity(
                    opacity: canEdit ? 1 : 0.5,
                    child: PhoenixButton(
                      key: const ValueKey('search-online-lyrics-empty-button'),
                      label: 'Search online',
                      icon: Icons.cloud_download_outlined,
                      height: compact ? 32 : 38,
                      fontSize: 12.5,
                      style: PhoenixButtonStyle.outline,
                      onPressed: canEdit ? _openOnlineLyrics : null,
                    ),
                  ),
                ),
                if (!canEdit) ...[
                  const SizedBox(height: 6),
                  Text(
                    _editDisabledReason,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 10,
                      height: 1.35,
                      color: phoenix.contentWeak,
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Compact pill button in the lyrics panel header ("Edit lyrics").
/// Disabled (dimmed, with an explanatory tooltip) when lyrics cannot be
/// saved for the current track.
class _LyricsEditButton extends StatelessWidget {
  const _LyricsEditButton({
    super.key,
    required this.label,
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    final enabled = onTap != null;
    final foreground = enabled ? phoenix.brandContent : phoenix.contentWeak;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(100),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(100),
            color: enabled
                ? phoenix.brandContent.withValues(alpha: 0.13)
                : Colors.transparent,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13, color: foreground),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: foreground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Online lyrics search over LRCLIB (lrclib.net).
/// Pops `true` after a match was validated and installed as the
/// song's `.lrc` sidecar; the panel state then reloads lyrics.
class _OnlineLyricsDialog extends StatefulWidget {
  const _OnlineLyricsDialog({required this.song});

  final Song song;

  @override
  State<_OnlineLyricsDialog> createState() => _OnlineLyricsDialogState();
}

class _OnlineLyricsDialogState extends State<_OnlineLyricsDialog> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _artistCtrl;
  late final TextEditingController _albumCtrl;
  bool _searching = false;
  String? _error;
  List<LrcLibMatch>? _results;
  int? _installingId;

  /// How many results are shown; starts at 10 and grows by 10 per
  /// "Show more" tap (LRCLIB returns up to 20 per search).
  int _visibleCount = 10;

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: widget.song.title);
    _artistCtrl = TextEditingController(text: widget.song.artist);
    _albumCtrl = TextEditingController(text: widget.song.album);
    _search();
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _artistCtrl.dispose();
    _albumCtrl.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final title = _titleCtrl.text.trim();
    final artist = _artistCtrl.text.trim();
    final album = _albumCtrl.text.trim();
    if (title.isEmpty && artist.isEmpty && album.isEmpty) {
      setState(() {
        _error = 'Enter a song title, artist or album to search.';
        _results = null;
      });
      return;
    }
    setState(() {
      _searching = true;
      _error = null;
      _visibleCount = 10;
    });
    try {
      final results = await OnlineLyricsService.search(
        title: title,
        artist: artist,
        album: album,
      );
      if (!mounted) return;
      setState(() {
        _searching = false;
        _results = results;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        // LRCLIB rate-limit errors carry their own friendly message
        // (with the Retry-After delay); everything else gets the
        // generic connection hint.
        _error = e is HttpException && e.message.contains('rate limit')
            ? e.message
            : 'Could not search LRCLIB. '
                  'Check your connection and try again.';
        _results = null;
      });
    }
  }

  Future<void> _install(LrcLibMatch match) async {
    final content = match.installText;
    if (content == null) {
      setState(() => _error = 'That result has no readable lyrics.');
      return;
    }
    setState(() {
      _installingId = match.id;
      _error = null;
    });
    try {
      final parsed = LyricsService.parseLyrics(content);
      if (parsed.isEmpty) {
        if (!mounted) return;
        setState(() {
          _installingId = null;
          _error = 'That result has no readable lyrics.';
        });
        return;
      }
      await LyricsService.saveLyricsForSong(widget.song, content);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _installingId = null;
        _error =
            'Could not install those lyrics. '
            'Check that the audio folder is writable.';
      });
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  Widget _field(TextEditingController ctrl, String label) {
    final phoenix = context.phoenix;
    return TextField(
      controller: ctrl,
      onSubmitted: (_) => _search(),
      style: TextStyle(fontSize: 13, color: phoenix.contentMain),
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        filled: true,
        fillColor: phoenix.bgMain.withValues(alpha: 0.5),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(
            color: phoenix.contentMain.withValues(alpha: 0.1),
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: phoenix.brandContent, width: 1.4),
        ),
      ),
    );
  }

  Widget _buildResults(PhoenixColors phoenix) {
    if (_searching) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(28),
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.2),
          ),
        ),
      );
    }
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Text(
          _error!,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 12.5, color: Color(0xFFFF8A80)),
        ),
      );
    }
    final results = _results;
    if (results == null) return const SizedBox(height: 90);
    if (results.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Text(
          'No matching lyrics found on LRCLIB yet.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12.5, color: phoenix.contentWeak),
        ),
      );
    }
    final visibleCount = math.min(_visibleCount, results.length);
    final hasMore = _visibleCount < results.length;
    return Column(
      children: [
        Expanded(
          child: ListView.separated(
            itemCount: visibleCount,
            separatorBuilder: (_, _) =>
                Divider(height: 1, color: phoenix.hairline),
            itemBuilder: (context, index) {
              final match = results[index];
              final installing = _installingId == match.id;
              final subtitle = [
                if (match.artistName.isNotEmpty) match.artistName,
                if (match.albumName.isNotEmpty) match.albumName,
                if (match.durationSeconds > 0)
                  formatDuration(Duration(seconds: match.durationSeconds)),
                match.hasSyncedLyrics ? 'Synced' : 'Plain',
              ].join(' · ');
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Icon(
                      Icons.lyrics_outlined,
                      size: 18,
                      color: phoenix.contentSoft,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            match.trackName.isNotEmpty
                                ? match.trackName
                                : widget.song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: phoenix.contentMain,
                            ),
                          ),
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: phoenix.contentWeak,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    PhoenixButton(
                      label: installing ? 'Installing…' : 'Download & Install',
                      icon: Icons.download_rounded,
                      height: 34,
                      fontSize: 12,
                      style: PhoenixButtonStyle.tonal,
                      onPressed: _installingId == null
                          ? () => _install(match)
                          : null,
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        if (hasMore)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: PhoenixButton(
              label: 'Show more',
              icon: Icons.expand_more_rounded,
              height: 38,
              fontSize: 12.5,
              style: PhoenixButtonStyle.outline,
              onPressed: () => setState(() => _visibleCount += 10),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return Dialog(
      child: Container(
        width: 520,
        constraints: const BoxConstraints(maxHeight: 620),
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.cloud_download_outlined,
                  color: phoenix.brandContent,
                  size: 22,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Search online lyrics',
                    style: context.texts.titleLarge,
                  ),
                ),
                PhoenixIconButton(
                  icon: Icons.close_rounded,
                  tooltip: 'Close',
                  onTap: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'From LRCLIB (lrclib.net). Downloaded '
              'lyrics are saved next to the audio file.',
              style: TextStyle(fontSize: 12, color: phoenix.contentSoft),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(child: _field(_titleCtrl, 'Song title')),
                const SizedBox(width: 10),
                Expanded(child: _field(_artistCtrl, 'Artist')),
                const SizedBox(width: 10),
                PhoenixButton(
                  label: 'Search',
                  icon: Icons.search_rounded,
                  height: 40,
                  fontSize: 12.5,
                  onPressed: _searching ? null : _search,
                ),
              ],
            ),
            const SizedBox(height: 10),
            _field(_albumCtrl, 'Album'),
            const SizedBox(height: 14),
            Flexible(child: _buildResults(phoenix)),
          ],
        ),
      ),
    );
  }
}

/// Local add/edit lyrics dialog (kept in this file, not dialogs.dart).
/// Pre-filled with the current lyrics text; pops the edited text on save
/// and null on cancel — the panel state performs the actual write.
class _LyricsEditorDialog extends StatefulWidget {
  const _LyricsEditorDialog({
    required this.song,
    required this.initialText,
    required this.isEditing,
    required this.currentPosition,
  });

  final Song song;
  final String initialText;
  final bool isEditing;

  /// Live playback position, used by "Insert timestamp".
  final Duration Function() currentPosition;

  @override
  State<_LyricsEditorDialog> createState() => _LyricsEditorDialogState();
}

class _LyricsEditorDialogState extends State<_LyricsEditorDialog> {
  late final TextEditingController _textController = TextEditingController(
    text: widget.initialText,
  );
  bool _canSave = false;

  @override
  void initState() {
    super.initState();
    _textController.addListener(_onTextChanged);
    _canSave = _textController.text.trim().isNotEmpty;
  }

  void _onTextChanged() {
    final canSave = _textController.text.trim().isNotEmpty;
    if (canSave != _canSave) setState(() => _canSave = canSave);
  }

  @override
  void dispose() {
    _textController.removeListener(_onTextChanged);
    _textController.dispose();
    super.dispose();
  }

  void _save() {
    final text = _textController.text;
    if (text.trim().isEmpty) return;
    final parsed = LyricsService.parseLyrics(text);
    if (parsed.lines.isEmpty) {
      showPhoenixSnack(
        context,
        'No lyric lines found — check the text and try again.',
        icon: Icons.error_outline_rounded,
      );
      return;
    }
    Navigator.of(context).pop(text);
  }

  /// Inserts `[mm:ss.xx]` for the current playback position at the start
  /// of the line the cursor is on.
  void _insertTimestamp() {
    final stamp = LyricsService.formatTimestamp(widget.currentPosition());
    final text = _textController.text;
    final selection = _textController.selection;
    var cursor = selection.start;
    if (cursor < 0 || cursor > text.length) cursor = text.length;
    final lineStart = cursor == 0 ? 0 : text.lastIndexOf('\n', cursor - 1) + 1;
    final stampWithSpace = '$stamp ';
    final newText =
        text.substring(0, lineStart) +
        stampWithSpace +
        text.substring(lineStart);
    _textController.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(
        offset: cursor + stampWithSpace.length,
      ),
    );
  }

  Future<void> _importLyrics() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['lrc', 'txt'],
        allowMultiple: false,
      );
      final path = result?.files.single.path;
      if (path == null || !mounted) return;
      // Same cap as sidecar loading: never pull an arbitrarily large
      // picked file into the editor/UI isolate.
      if (await File(path).length() > maxLyricsFileBytes) {
        if (!mounted) return;
        showPhoenixSnack(
          context,
          'That lyrics file is too large to import.',
          icon: Icons.error_outline_rounded,
        );
        return;
      }
      final contents = await File(path).readAsString();
      _textController.value = TextEditingValue(
        text: contents,
        selection: TextSelection.collapsed(offset: contents.length),
      );
    } catch (_) {
      if (!mounted) return;
      showPhoenixSnack(
        context,
        'Could not import that file.',
        icon: Icons.error_outline_rounded,
      );
    }
  }

  Future<void> _deleteLyrics() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete lyrics?'),
        content: const Text('The .lrc file next to this song will be removed.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      // Empty-string sentinel: the panel deletes the sidecar instead of
      // saving (saveLyricsForSong rejects empty text).
      Navigator.of(context).pop('');
    }
  }

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    final targetPath = LyricsService.lyricsFilePathForSong(widget.song);
    final fileName = targetPath == null ? 'song.lrc' : p.basename(targetPath);
    final title = widget.isEditing ? 'Edit lyrics' : 'Add lyrics';
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: Container(
        width: 560,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          // Theme token in both modes (the old hardcoded dark-green
          // 0xFF1A3326 ignored the active palette entirely).
          color: phoenix.bgOverlay,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(
            color: phoenix.contentMain.withValues(alpha: 0.08),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(13),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          phoenix.brandContent.withValues(alpha: 0.2),
                          phoenix.brandContent.withValues(alpha: 0.06),
                        ],
                      ),
                    ),
                    child: Icon(
                      Icons.edit_rounded,
                      size: 21,
                      color: phoenix.brandContent,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: context.texts.titleLarge),
                        const SizedBox(height: 4),
                        Text(
                          'Saved as $fileName beside the audio file. One '
                          'lyric per line — add [mm:ss.xx] timestamps for '
                          'synced lyrics, or leave plain text.',
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.4,
                            color: phoenix.contentWeak,
                          ),
                        ),
                      ],
                    ),
                  ),
                  PhoenixIconButton(
                    icon: Icons.close_rounded,
                    tooltip: 'Close',
                    size: 34,
                    iconSize: 18,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              TextField(
                key: const ValueKey('lyrics-editor-field'),
                controller: _textController,
                autofocus: true,
                keyboardType: TextInputType.multiline,
                textInputAction: TextInputAction.newline,
                minLines: 6,
                maxLines: 10,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  color: phoenix.contentMain,
                ),
                decoration: InputDecoration(
                  hintText:
                      '[00:12.00]First line\n[00:18.00]Second line\n'
                      'Or plain lyrics — one line at a time.',
                  hintStyle: TextStyle(
                    color: phoenix.contentWeak,
                    fontSize: 13,
                  ),
                  filled: true,
                  fillColor: phoenix.bgMain.withValues(alpha: 0.5),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 13,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(
                      color: phoenix.contentMain.withValues(alpha: 0.08),
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(
                      color: phoenix.brandContent.withValues(alpha: 0.6),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  TextButton.icon(
                    style: ButtonStyle(splashFactory: NoSplash.splashFactory),
                    onPressed: _insertTimestamp,
                    icon: const Icon(Icons.schedule_rounded, size: 16),
                    label: const Text('Insert timestamp'),
                  ),
                  const SizedBox(width: 4),
                  TextButton.icon(
                    style: ButtonStyle(splashFactory: NoSplash.splashFactory),
                    onPressed: _importLyrics,
                    icon: const Icon(Icons.folder_open_rounded, size: 16),
                    label: const Text('Import .lrc'),
                  ),
                  const Spacer(),
                  if (widget.isEditing)
                    TextButton.icon(
                      style: ButtonStyle(splashFactory: NoSplash.splashFactory),
                      onPressed: _deleteLyrics,
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        size: 16,
                        color: Color(0xFFFF8A80),
                      ),
                      label: const Text(
                        'Delete',
                        style: TextStyle(color: Color(0xFFFF8A80)),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(
                      'Cancel',
                      style: TextStyle(
                        color: phoenix.contentSoft,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  PhoenixButton(
                    key: const ValueKey('lyrics-editor-save'),
                    label: 'Save lyrics',
                    icon: Icons.check_rounded,
                    height: 40,
                    onPressed: _canSave ? _save : null,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QueuePanel extends StatelessWidget {
  const _QueuePanel({super.key, required this.controller});
  final PhoenixController controller;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    final queue = controller.queue;

    return SilkyListView.builder(
      silkyConfig: silkyScrollConfig,
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 22),
      itemCount: queue.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'PLAYING NOW',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 9.5,
                      letterSpacing: 2,
                      fontWeight: FontWeight.w700,
                      color: phoenix.contentWeak,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  formatLongDuration(controller.queueDuration),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10, color: phoenix.contentWeak),
                ),
              ],
            ),
          );
        }
        final song = queue[index - 1];
        return _QueueRow(song: song, index: index - 1, controller: controller);
      },
    );
  }
}

class _QueueRow extends StatelessWidget {
  const _QueueRow({
    required this.song,
    required this.index,
    required this.controller,
  });

  final Song song;
  final int index;
  final PhoenixController controller;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    final current = controller.index == index;
    return HoverBuilder(
      builder: (context, hovered) => Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => controller.playSong(song),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            margin: const EdgeInsets.only(bottom: 2),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: current
                  ? phoenix.brandContent.withValues(alpha: 0.08)
                  : hovered
                  ? phoenix.contentMain.withValues(alpha: 0.05)
                  : Colors.transparent,
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 20,
                  child: Center(
                    child: current
                        ? EqBars(
                            size: 11,
                            strokeWidth: 1.8,
                            playing: controller.isPlaying,
                          )
                        : Text(
                            '${index + 1}',
                            style: TextStyle(
                              fontSize: 10,
                              color: phoenix.contentWeak,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 38,
                  height: 38,
                  child: Artwork(
                    spec: song.art,
                    borderRadius: BorderRadius.circular(9),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: current
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: current
                              ? phoenix.brandContent
                              : phoenix.contentMain,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        song.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          color: phoenix.contentSoft,
                        ),
                      ),
                    ],
                  ),
                ),
                if (hovered)
                  InkWell(
                    borderRadius: BorderRadius.circular(100),
                    onTap: () => controller.removeFromQueue(index),
                    child: Padding(
                      padding: const EdgeInsets.all(5),
                      child: Icon(
                        Icons.close_rounded,
                        size: 14,
                        color: phoenix.contentWeak,
                      ),
                    ),
                  )
                else
                  Text(
                    song.formattedDuration,
                    style: TextStyle(fontSize: 9.5, color: phoenix.contentWeak),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
