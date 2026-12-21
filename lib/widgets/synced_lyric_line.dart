import 'package:flutter/material.dart';

import '../data/library.dart';
import '../services/lyrics_service.dart';
import '../state/phoenix_controller.dart';
import '../theme/phoenix_theme.dart';

/// Shows the current SYNCED lyric line for the playing song in a
/// small pill, advancing with playback and fading/sliding between
/// lines. Used by the compact (mini-mode) player, below its progress
/// bar. Plain (unsynced) lyrics are never shown here: whenever there
/// is nothing synced to display — no sidecar, plain-only lyrics, an
/// empty file, or a playback error — [fallback] is rendered instead
/// (the compact player passes an empty box there, so nothing shows).
class SyncedLyricLine extends StatefulWidget {
  const SyncedLyricLine({
    super.key,
    required this.controller,
    required this.fallback,
    required this.style,
    this.fullWidth = false,
  });

  final PhoenixController controller;

  /// Shown when no synced lyrics are available for the current song.
  final Widget fallback;

  /// Style for the lyric line text.
  final TextStyle style;

  /// Stretch the pill to the full available width (centered text, up
  /// to two lines) instead of shrink-wrapping the current line.
  final bool fullWidth;

  @override
  State<SyncedLyricLine> createState() => _SyncedLyricLineState();
}

class _SyncedLyricLineState extends State<SyncedLyricLine> {
  LyricsData? _data;
  String? _loadedSongId;
  int _loadGeneration = 0;
  int _index = -2;
  String? _lastPlaybackError;

  PhoenixController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    controller.addListener(_onControllerChange);
    controller.addPositionListener(_syncIndex);
    _lastPlaybackError = controller.playbackError;
    _loadForCurrent();
  }

  @override
  void didUpdateWidget(covariant SyncedLyricLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChange);
      oldWidget.controller.removePositionListener(_syncIndex);
      widget.controller.addListener(_onControllerChange);
      widget.controller.addPositionListener(_syncIndex);
      _lastPlaybackError = widget.controller.playbackError;
      _loadForCurrent();
    }
  }

  @override
  void dispose() {
    controller.removeListener(_onControllerChange);
    controller.removePositionListener(_syncIndex);
    super.dispose();
  }

  void _onControllerChange() {
    if (!mounted) return;
    if (controller.current?.id != _loadedSongId) {
      _loadForCurrent();
      return;
    }
    if (controller.playbackError != _lastPlaybackError) {
      _lastPlaybackError = controller.playbackError;
      setState(() {});
    }
  }

  void _loadForCurrent() {
    final song = controller.current;
    final generation = ++_loadGeneration;
    _loadedSongId = song?.id;
    _index = -2;
    if (song == null) {
      setState(() => _data = null);
      return;
    }
    // Fire-and-forget with a generation guard (same pattern as the
    // full player's lyrics panel): stale loads never overwrite.
    () async {
      final data = await LyricsService.loadForSong(song);
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _data = data;
        _index = -2;
      });
      _syncIndex();
    }();
  }

  void _syncIndex() {
    if (!mounted) return;
    final data = _data;
    if (data == null || !data.synced || data.isEmpty) return;
    final index = lyricIndexFor(data.lines, controller.position);
    if (index != _index) setState(() => _index = index);
  }

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    final data = _data;
    if (controller.playbackError != null ||
        data == null ||
        !data.synced ||
        data.isEmpty) {
      return widget.fallback;
    }
    // Before the first timestamp, preview the first line.
    final index = _index < 0 ? 0 : _index;
    final line = data.lines[index];
    final box = Container(
      width: widget.fullWidth ? double.infinity : null,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: phoenix.bgOverlayTop.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: phoenix.contentMain.withValues(alpha: 0.08)),
      ),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 240),
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.18),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        ),
        child: Text(
          line.text,
          key: ValueKey<int>(index),
          maxLines: widget.fullWidth ? 2 : 1,
          overflow: TextOverflow.ellipsis,
          softWrap: widget.fullWidth,
          textAlign: widget.fullWidth ? TextAlign.center : TextAlign.start,
          style: widget.style,
        ),
      ),
    );
    return widget.fullWidth
        ? box
        : Align(alignment: Alignment.centerLeft, child: box);
  }
}
