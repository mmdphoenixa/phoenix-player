import 'dart:async';

import 'package:flutter/material.dart';

import '../data/library.dart';
import '../platform/platform.dart';
import '../state/phoenix_controller.dart';
import '../theme/phoenix_theme.dart';
import 'artwork.dart';
import 'common.dart';
import 'synced_lyric_line.dart';

/// Compact "mini" player for a distraction-free listening experience.
///
/// Sized for a 380x132 window: artwork + track info + progress on the left
/// (also the window drag area), playback controls and expand/close buttons
/// on the right. No ripples or implicit animations, so taps feel instant.
class CompactPlayer extends StatelessWidget {
  const CompactPlayer({
    super.key,
    required this.controller,
    required this.onExpand,
  });

  final PhoenixController controller;
  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    final song = controller.current;

    return Material(
      color: phoenix.bgMain,
      child: Container(
        height: 132,
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: phoenix.contentMain.withValues(alpha: 0.08)),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
          child: song == null
              ? _EmptyBar(controller: controller, onExpand: onExpand)
              : Row(
                  children: [
                    Expanded(
                      child: _DragArea(
                        onExpand: onExpand,
                        child: Row(
                          children: [
                            SizedBox(
                              width: 64,
                              height: 64,
                              child: Artwork(
                                spec: song.art,
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    controller.playbackError ?? song.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: controller.playbackError != null
                                          ? const Color(0xFFFF8A80)
                                          : phoenix.contentMain,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    song.artist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: phoenix.contentSoft,
                                    ),
                                  ),
                                  const SizedBox(height: 7),
                                  _CompactProgress(controller: controller),
                                  const SizedBox(height: 6),
                                  // Synced lyric line lives BELOW the
                                  // progress bar in a full-width box (so
                                  // the text reads completely), not under
                                  // the title. Plain lyrics never show;
                                  // without synced lyrics the box hides.
                                  SyncedLyricLine(
                                    controller: controller,
                                    fullWidth: true,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: phoenix.brandContent,
                                    ),
                                    fallback: const SizedBox.shrink(),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _CompactControls(
                      controller: controller,
                      onExpand: onExpand,
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// Dragging the info area moves the frameless window; double-click expands.
class _DragArea extends StatelessWidget {
  const _DragArea({required this.child, required this.onExpand});

  final Widget child;
  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onPanStart: (_) => unawaited(startWindowDrag()),
      onDoubleTap: onExpand,
      child: child,
    );
  }
}

class _CompactControls extends StatelessWidget {
  const _CompactControls({required this.controller, required this.onExpand});

  final PhoenixController controller;
  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            PhoenixIconButton(
              icon: Icons.skip_previous_rounded,
              tooltip: 'Previous',
              size: 28,
              iconSize: 17,
              onTap: controller.previous,
            ),
            const SizedBox(width: 2),
            _MiniPlayButton(controller: controller),
            const SizedBox(width: 2),
            PhoenixIconButton(
              icon: Icons.skip_next_rounded,
              tooltip: 'Next',
              size: 28,
              iconSize: 17,
              onTap: () => controller.next(),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            PhoenixIconButton(
              icon: Icons.fullscreen_rounded,
              tooltip: 'Expand (double-click the bar)',
              size: 26,
              iconSize: 15,
              onTap: onExpand,
            ),
            const SizedBox(width: 4),
            PhoenixIconButton(
              icon: Icons.close_rounded,
              tooltip: 'Close',
              size: 26,
              iconSize: 15,
              color: phoenix.contentSoft,
              onTap: () => unawaited(closeWindow()),
            ),
          ],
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
      size: 36,
      iconSize: 20,
    );
  }
}

class _CompactProgress extends StatefulWidget {
  const _CompactProgress({required this.controller});

  final PhoenixController controller;

  @override
  State<_CompactProgress> createState() => _CompactProgressState();
}

class _CompactProgressState extends State<_CompactProgress> {
  @override
  void initState() {
    super.initState();
    widget.controller.addPositionListener(_onPositionChange);
  }

  @override
  void didUpdateWidget(covariant _CompactProgress oldWidget) {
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
    final controller = widget.controller;
    final progress = controller.progress.clamp(0.0, 1.0);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: Container(
            height: 3,
            color: phoenix.contentMain.withValues(alpha: 0.14),
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: progress,
              child: Container(color: phoenix.brandContent),
            ),
          ),
        ),
        const SizedBox(height: 3),
        Row(
          children: [
            Text(
              formatDuration(controller.position),
              style: TextStyle(fontSize: 8.5, color: phoenix.contentWeak),
            ),
            const Spacer(),
            Text(
              formatDuration(controller.duration),
              style: TextStyle(fontSize: 8.5, color: phoenix.contentWeak),
            ),
          ],
        ),
      ],
    );
  }
}

class _EmptyBar extends StatelessWidget {
  const _EmptyBar({required this.controller, required this.onExpand});

  final PhoenixController controller;
  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return Row(
      children: [
        Expanded(
          child: _DragArea(
            onExpand: onExpand,
            child: Row(
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: phoenix.contentMain.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.music_off_rounded,
                    size: 24,
                    color: phoenix.contentWeak,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'No music yet',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: phoenix.contentMain,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Add a music folder to start listening.',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: phoenix.contentSoft,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        PhoenixButton(
          label: 'Add folder',
          icon: Icons.folder_open_rounded,
          height: 30,
          fontSize: 11,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          onPressed: () {
            onExpand();
            controller.goTo(3);
          },
        ),
        const SizedBox(width: 4),
        PhoenixIconButton(
          icon: Icons.close_rounded,
          tooltip: 'Close',
          size: 26,
          iconSize: 15,
          onTap: () => unawaited(closeWindow()),
        ),
      ],
    );
  }
}
