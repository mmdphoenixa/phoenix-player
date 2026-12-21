import 'package:flutter/material.dart';

import '../data/library.dart';
import '../state/phoenix_controller.dart';
import '../theme/phoenix_theme.dart';
import 'artwork.dart';
import 'common.dart';
import 'synced_lyric_line.dart';

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({
    super.key,
    required this.controller,
    required this.onOpenPlayer,
    required this.onSleepTimer,
    required this.onEqualizer,
    this.onToggleMini,
  });

  final PhoenixController controller;
  final void Function(int tab) onOpenPlayer;
  final VoidCallback onSleepTimer;
  final VoidCallback onEqualizer;
  final VoidCallback? onToggleMini;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    final song = controller.current;
    if (song == null) return _EmptyMiniPlayer(controller: controller);

    return Container(
      height: 88,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: phoenix.isDark
              ? [
                  phoenix.bgOverlay,
                  Color.lerp(phoenix.bgOverlay, phoenix.bgMain, 0.35)!,
                ]
              : [
                  phoenix.bgOverlay,
                  phoenix.bgOverlayTop.withValues(alpha: 0.7),
                ],
        ),
        border: Border(
          top: BorderSide(color: phoenix.contentMain.withValues(alpha: 0.08)),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 1160;
          final medium = constraints.maxWidth >= 940;
          final horizontalPadding = wide ? 20.0 : 14.0;
          // Width actually available to the right-hand cluster: the outer
          // Row splits (width - padding - 2 gaps) as flex 4:5:4. The wide
          // cluster's fixed content is 373px (4 icon buttons 160 + volume
          // track 108 + divider/expand 65 + gaps), which overflowed its
          // ~370px slot at the default 1280px window by ~2.5px. Gate the
          // clusters on the slot itself (and shrink the volume track to
          // fit) instead of trusting the raw window width.
          final rightSlot =
              (constraints.maxWidth - horizontalPadding * 2 - 32) * 4 / 13;
          final chipReserve = controller.sleepActive ? 116.0 : 0.0;
          final showWide = wide && rightSlot >= 313 + chipReserve;
          final showMedium =
              !showWide && medium && rightSlot >= 219 + chipReserve;
          final volumeWidth = (rightSlot - 265 - chipReserve).clamp(
            48.0,
            108.0,
          );
          return Padding(
            padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
            child: Row(
              children: [
                _NowPlayingInfo(
                  song: song,
                  controller: controller,
                  showHeart: medium,
                  onTap: () => onOpenPlayer(0),
                ),
                const SizedBox(width: 16),
                Expanded(
                  flex: 5,
                  child: _Transport(
                    controller: controller,
                    showShuffleRepeat: medium,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  flex: 4,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (controller.sleepActive)
                        _SleepChip(controller: controller, onTap: onSleepTimer),
                      if (showWide) ...[
                        PhoenixIconButton(
                          icon: Icons.graphic_eq_rounded,
                          tooltip: 'Equalizer',
                          onTap: onEqualizer,
                        ),
                        PhoenixIconButton(
                          icon: Icons.lyrics_rounded,
                          tooltip: 'Lyrics',
                          onTap: () => onOpenPlayer(0),
                        ),
                        PhoenixIconButton(
                          icon: Icons.queue_music_rounded,
                          tooltip: 'Queue',
                          onTap: () => onOpenPlayer(1),
                        ),
                        if (onToggleMini != null)
                          PhoenixIconButton(
                            icon: Icons.picture_in_picture_alt_rounded,
                            tooltip: 'Mini mode',
                            onTap: onToggleMini,
                          ),
                        const SizedBox(width: 6),
                        _Volume(controller: controller, width: volumeWidth),
                      ] else if (showMedium) ...[
                        PhoenixIconButton(
                          icon: Icons.graphic_eq_rounded,
                          tooltip: 'Equalizer',
                          onTap: onEqualizer,
                        ),
                        PhoenixIconButton(
                          icon: Icons.lyrics_rounded,
                          tooltip: 'Lyrics',
                          onTap: () => onOpenPlayer(0),
                        ),
                        PhoenixIconButton(
                          icon: Icons.queue_music_rounded,
                          tooltip: 'Queue',
                          onTap: () => onOpenPlayer(1),
                        ),
                        if (onToggleMini != null)
                          PhoenixIconButton(
                            icon: Icons.picture_in_picture_alt_rounded,
                            tooltip: 'Mini mode',
                            onTap: onToggleMini,
                          ),
                      ],
                      const SizedBox(width: 4),
                      Container(
                        width: 1,
                        height: 26,
                        color: phoenix.contentMain.withValues(alpha: 0.09),
                        margin: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      PhoenixIconButton(
                        icon: Icons.keyboard_arrow_up_rounded,
                        tooltip: 'Open player',
                        size: 38,
                        onTap: () => onOpenPlayer(0),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Bottom bar shown while the library has no tracks yet.
class _EmptyMiniPlayer extends StatelessWidget {
  const _EmptyMiniPlayer({required this.controller});

  final PhoenixController controller;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    final scanning = controller.isScanningLibrary;
    return Container(
      height: 88,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: phoenix.isDark
              ? [
                  phoenix.bgOverlay,
                  Color.lerp(phoenix.bgOverlay, phoenix.bgMain, 0.35)!,
                ]
              : [
                  phoenix.bgOverlay,
                  phoenix.bgOverlayTop.withValues(alpha: 0.7),
                ],
        ),
        border: Border(
          top: BorderSide(color: phoenix.contentMain.withValues(alpha: 0.08)),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Row(
          children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                color: phoenix.contentMain.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                scanning ? Icons.folder_zip_rounded : Icons.music_off_rounded,
                size: 24,
                color: phoenix.contentWeak,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    scanning ? 'Scanning your music…' : 'No music yet',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: phoenix.contentMain,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    scanning
                        ? 'Indexing the songs in your folders.'
                        : 'Add a music folder in Settings to start listening.',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: phoenix.contentSoft,
                    ),
                  ),
                ],
              ),
            ),
            if (!scanning)
              PhoenixButton(
                label: 'Add music folder',
                icon: Icons.folder_open_rounded,
                height: 38,
                fontSize: 12,
                onPressed: () => controller.goTo(3),
              ),
          ],
        ),
      ),
    );
  }
}

class _NowPlayingInfo extends StatelessWidget {
  const _NowPlayingInfo({
    required this.song,
    required this.controller,
    required this.showHeart,
    required this.onTap,
  });

  final Song song;
  final PhoenixController controller;
  final bool showHeart;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return Expanded(
      flex: 4,
      child: HoverBuilder(
        builder: (context, hovered) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Row(
            children: [
              SizedBox(
                width: 54,
                height: 54,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Artwork(
                      spec: song.art,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    if (hovered)
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.keyboard_arrow_up_rounded,
                          color: Colors.white,
                          size: 22,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MarqueeText(
                      text: song.title,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: phoenix.contentMain,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Flexible(
                          // Synced lyric line replaces the artist while
                          // available (plain lyrics never shown here);
                          // the fallback keeps the exact previous
                          // artist/error rendering.
                          child: SyncedLyricLine(
                            controller: controller,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: phoenix.brandContent,
                            ),
                            fallback: MarqueeText(
                              text: controller.playbackError ?? song.artist,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: controller.playbackError != null
                                    ? const Color(0xFFFF8A80)
                                    : phoenix.contentSoft,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          width: 2.5,
                          height: 2.5,
                          decoration: BoxDecoration(
                            color: phoenix.contentWeak,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            song.album,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: phoenix.contentWeak,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (showHeart)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: PhoenixIconButton(
                    icon: controller.isLiked(song)
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    iconSize: 18,
                    size: 36,
                    active: controller.isLiked(song),
                    tooltip: controller.isLiked(song)
                        ? 'Remove from favorites'
                        : 'Add to favorites',
                    onTap: () => controller.toggleLike(song),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Transport extends StatelessWidget {
  const _Transport({required this.controller, required this.showShuffleRepeat});

  final PhoenixController controller;
  final bool showShuffleRepeat;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        SizedBox(
          height: 30,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (showShuffleRepeat) ...[
                PhoenixIconButton(
                  icon: Icons.shuffle_rounded,
                  iconSize: 17,
                  size: 32,
                  active: controller.shuffle,
                  tooltip: controller.shuffle ? 'Shuffle on' : 'Shuffle',
                  onTap: controller.toggleShuffle,
                ),
                const SizedBox(width: 2),
              ],
              PhoenixIconButton(
                icon: Icons.skip_previous_rounded,
                iconSize: 24,
                size: 36,
                tooltip: 'Previous',
                onTap: controller.previous,
              ),
              const SizedBox(width: 6),
              _MiniPlayButton(controller: controller),
              const SizedBox(width: 6),
              PhoenixIconButton(
                icon: Icons.skip_next_rounded,
                iconSize: 24,
                size: 36,
                tooltip: 'Next',
                onTap: () => controller.next(),
              ),
              if (showShuffleRepeat) ...[
                const SizedBox(width: 2),
                PhoenixIconButton(
                  icon: switch (controller.repeat) {
                    PhoenixRepeatMode.off => Icons.repeat_rounded,
                    PhoenixRepeatMode.all => Icons.repeat_rounded,
                    PhoenixRepeatMode.one => Icons.repeat_one_rounded,
                  },
                  iconSize: 17,
                  size: 32,
                  active: controller.repeat != PhoenixRepeatMode.off,
                  tooltip: switch (controller.repeat) {
                    PhoenixRepeatMode.off => 'Repeat off',
                    PhoenixRepeatMode.all => 'Repeat all',
                    PhoenixRepeatMode.one => 'Repeat one',
                  },
                  onTap: controller.cycleRepeat,
                ),
              ],
            ],
          ),
        ),
        _MiniProgress(controller: controller),
      ],
    );
  }
}

/// Time labels + seek bar: the only part of the mini player that needs
/// position ticks. Subscribing here (instead of the whole bar) keeps
/// per-tick rebuilds to this small row, and it stands down while the
/// full player (which has its own progress row) is open.
class _MiniProgress extends StatefulWidget {
  const _MiniProgress({required this.controller});

  final PhoenixController controller;

  @override
  State<_MiniProgress> createState() => _MiniProgressState();
}

class _MiniProgressState extends State<_MiniProgress> {
  @override
  void initState() {
    super.initState();
    widget.controller.addPositionListener(_onPositionChange);
  }

  @override
  void didUpdateWidget(covariant _MiniProgress oldWidget) {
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
    if (!mounted || widget.controller.fullPlayerOpen) return;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    final controller = widget.controller;
    final position = controller.position > controller.duration
        ? controller.duration
        : controller.position;
    return Row(
      children: [
        SizedBox(
          width: 34,
          child: Text(
            formatDuration(position),
            style: TextStyle(
              fontSize: 10,
              color: phoenix.contentWeak,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        Expanded(
          child: PhoenixSeekBar(
            value: controller.progress,
            height: 16,
            thickness: 2.5,
            thumbRadius: 5,
            onChanged: controller.seekFraction,
          ),
        ),
        SizedBox(
          width: 38,
          child: Text(
            formatDuration(controller.duration),
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 10,
              color: phoenix.contentWeak,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

class _MiniPlayButton extends StatelessWidget {
  const _MiniPlayButton({required this.controller});
  final PhoenixController controller;

  @override
  Widget build(BuildContext context) {
    return PlayPauseButton(
      isPlaying: controller.isPlaying,
      onPressed: controller.togglePlay,
      size: 40,
      iconSize: 23,
    );
  }
}

class _Volume extends StatefulWidget {
  const _Volume({required this.controller, required this.width});

  final PhoenixController controller;
  final double width;

  @override
  State<_Volume> createState() => _VolumeState();
}

class _VolumeState extends State<_Volume> {
  @override
  void initState() {
    super.initState();
    widget.controller.addVolumeListener(_onVolumeChange);
  }

  @override
  void didUpdateWidget(covariant _Volume oldWidget) {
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
          iconSize: 19,
          size: 34,
          tooltip: controller.isMuted ? 'Unmute' : 'Mute',
          onTap: controller.toggleMute,
        ),
        SizedBox(
          width: widget.width,
          child: PhoenixSeekBar(
            value: controller.volume,
            height: 18,
            thickness: 3,
            thumbRadius: 5.5,
            activeColor: phoenix.contentSoft,
            trackColor: phoenix.contentMain.withValues(alpha: 0.12),
            onChanged: controller.setVolume,
            onChangeEnd: (_) => controller.persistVolume(),
          ),
        ),
        const SizedBox(width: 6),
      ],
    );
  }
}

class _SleepChip extends StatelessWidget {
  const _SleepChip({required this.controller, required this.onTap});
  final PhoenixController controller;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return Tooltip(
      message: 'Sleep timer',
      child: InkWell(
        splashFactory: NoSplash.splashFactory,
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.only(right: 6),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: phoenix.brandContent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: phoenix.brandContent.withValues(alpha: 0.18),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.bedtime_rounded,
                size: 12,
                color: phoenix.brandContent,
              ),
              const SizedBox(width: 5),
              Text(
                controller.sleepLabel ?? 'On',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: phoenix.brandContent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
