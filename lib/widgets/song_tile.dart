import 'package:flutter/material.dart';
import 'package:silky_scroll/silky_scroll.dart';

import '../data/library.dart';
import '../state/lark_controller.dart';
import '../theme/lark_theme.dart';
import 'artwork.dart';
import 'common.dart';

class SongRow extends StatefulWidget {
  const SongRow({
    super.key,
    required this.song,
    required this.controller,
    this.queue,
    this.showAlbum = true,
    this.showIndex = false,
    this.index,
    this.compact = false,
    this.trailing,
    this.onTap,
    this.highlight = true,
  });

  final Song song;
  final LarkController controller;
  final List<Song>? queue;
  final bool showAlbum;
  final bool showIndex;
  final int? index;
  final bool compact;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool highlight;

  @override
  State<SongRow> createState() => _SongRowState();
}

class _SongRowState extends State<SongRow> {
  bool _hovered = false;
  bool _isCurrent = false;
  bool _isPlaying = false;

  // Cached child widgets: returning the identical widget instance lets
  // the framework short-circuit subtree rebuilds. Hover enter/exit fires
  // constantly while scrolling with a stationary cursor, so without
  // this every crossing rebuilt the artwork and the popup menu button.
  Widget? _cachedArtwork;
  Widget? _cachedMenu;
  String? _cachedKey;

  void _ensureCachedChildren() {
    final key = '${widget.song.id}|${widget.compact}';
    if (_cachedKey == key) return;
    _cachedKey = key;
    _cachedArtwork = Artwork(
      spec: widget.song.art,
      borderRadius: BorderRadius.circular(widget.compact ? 9 : 11),
    );
    _cachedMenu = _SongMenu(song: widget.song, controller: widget.controller);
  }

  // No position subscription: _isPlaying only changes on play/pause
  // transitions, which go through main notifyListeners and rebuild this
  // row via its parent (didUpdateWidget syncs both flags below).

  @override
  void initState() {
    super.initState();
    _isCurrent = widget.highlight && widget.controller.isCurrent(widget.song);
    _isPlaying = widget.controller.isPlaying;
  }

  @override
  void didUpdateWidget(covariant SongRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    _isCurrent = widget.highlight && widget.controller.isCurrent(widget.song);
    _isPlaying = widget.controller.isPlaying;
    if (oldWidget.song.id != widget.song.id ||
        oldWidget.compact != widget.compact) {
      _cachedKey = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    _ensureCachedChildren();
    final lark = context.lark;
    final current = _isCurrent;
    final liked = widget.controller.isLiked(widget.song);
    final rowHeight = widget.compact ? 54.0 : 66.0;
    final artSize = widget.compact ? 38.0 : 46.0;

    return RepaintBoundary(
      child: HoverDetector(
        onHover: (hovered) => setState(() => _hovered = hovered),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            splashFactory: NoSplash.splashFactory,
            splashColor: Colors.transparent,
            highlightColor: Colors.transparent,
            hoverColor: Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            onTap:
                widget.onTap ??
                () => widget.controller.playSong(
                  widget.song,
                  queue: widget.queue,
                ),
            child: Container(
              height: rowHeight,
              padding: EdgeInsets.symmetric(
                horizontal: widget.compact ? 8 : 10,
              ),
              decoration: BoxDecoration(
                color: current
                    ? lark.brandContent.withValues(alpha: 0.07)
                    : _hovered
                    ? lark.contentMain.withValues(alpha: 0.05)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                border: current
                    ? Border.all(
                        color: lark.brandContent.withValues(alpha: 0.12),
                      )
                    : null,
              ),
              child: Row(
                children: [
                  if (widget.showIndex)
                    SizedBox(
                      width: 32,
                      child: Center(
                        child: current
                            ? EqBars(
                                playing: _isPlaying,
                                size: 15,
                                barCount: 4,
                                strokeWidth: 2.2,
                              )
                            : Text(
                                '${(widget.index ?? 0) + 1}'.padLeft(2, '0'),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                  color: _hovered
                                      ? lark.contentSoft
                                      : lark.contentWeak,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                      ),
                    )
                  else if (!widget.compact)
                    SizedBox(
                      width: 32,
                      child: Center(
                        child: current
                            ? EqBars(
                                playing: _isPlaying,
                                size: 15,
                                barCount: 4,
                                strokeWidth: 2.2,
                              )
                            : null,
                      ),
                    ),
                  SizedBox(
                    width: artSize,
                    height: artSize,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _cachedArtwork!,
                        if (_hovered || current)
                          DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(
                                widget.compact ? 9 : 11,
                              ),
                              color: Colors.black.withValues(alpha: 0.35),
                            ),
                            child: Center(
                              child: current
                                  ? EqBars(
                                      playing: _isPlaying,
                                      color: Colors.white,
                                      size: 17,
                                    )
                                  : AnimatedScale(
                                      scale: _hovered ? 1.15 : 1.0,
                                      duration: const Duration(
                                        milliseconds: 140,
                                      ),
                                      curve: Curves.easeOutCubic,
                                      child: Icon(
                                        Icons.play_arrow_rounded,
                                        color: Colors.white,
                                        size: artSize * 0.55,
                                      ),
                                    ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  SizedBox(width: widget.compact ? 10 : 13),
                  Expanded(
                    flex: 5,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.song.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: widget.compact ? 12.5 : 13.5,
                            fontWeight: FontWeight.w600,
                            color: current
                                ? lark.brandContent
                                : lark.contentMain,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.song.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: widget.compact ? 11 : 11.5,
                            color: lark.contentSoft,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.showAlbum && !widget.compact)
                    Expanded(
                      flex: 4,
                      child: Text(
                        widget.song.album,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: lark.contentSoft),
                      ),
                    ),
                  if (widget.trailing != null) widget.trailing!,
                  SizedBox(
                    width: 34,
                    // Mounted only when visible; an always-mounted opacity
                    // layer per row cost a saveLayer for every row.
                    child: (liked || _hovered)
                        ? LarkIconButton(
                            icon: liked
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            iconSize: 17,
                            size: 32,
                            active: liked,
                            tooltip: liked
                                ? 'Remove from favorites'
                                : 'Add to favorites',
                            onTap: () =>
                                widget.controller.toggleLike(widget.song),
                          )
                        : const SizedBox.shrink(),
                  ),
                  SizedBox(
                    width: 48,
                    child: Text(
                      widget.song.formattedDuration,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: lark.contentWeak,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  _cachedMenu!,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SongMenu extends StatelessWidget {
  const _SongMenu({required this.song, required this.controller});

  final Song song;
  final LarkController controller;

  @override
  Widget build(BuildContext context) {
    final lark = context.lark;
    // Lightweight button instead of an always-mounted PopupMenuButton:
    // thousands of list rows each carried popup-menu machinery before.
    // The menu itself is built only on tap via showMenu.
    return LarkIconButton(
      icon: Icons.more_horiz_rounded,
      tooltip: 'More options',
      size: 32,
      iconSize: 18,
      color: lark.contentWeak,
      onTap: () => _openMenu(context),
    );
  }

  Future<void> _openMenu(BuildContext context) async {
    final box = context.findRenderObject() as RenderBox;
    final pos = box.localToGlobal(Offset.zero);
    final value = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        pos & box.size,
        Offset.zero & MediaQuery.of(context).size,
      ),
      items: [
        _menuItem(context, 'next', Icons.queue_play_next_rounded, 'Play next'),
        _menuItem(context, 'queue', Icons.playlist_add_rounded, 'Add to queue'),
        _menuItem(
          context,
          'playlist',
          Icons.playlist_add_rounded,
          'Add to playlist…',
        ),
        _menuItem(
          context,
          'favorite',
          controller.isLiked(song)
              ? Icons.favorite_rounded
              : Icons.favorite_border_rounded,
          controller.isLiked(song)
              ? 'Remove from favorites'
              : 'Add to favorites',
        ),
        if (controller.isCurrent(song))
          _menuItem(context, 'lyrics', Icons.lyrics_rounded, 'Edit lyrics'),
      ],
    );
    if (value == null || !context.mounted) return;
    switch (value) {
      case 'next':
        controller.enqueue(song, next: true);
        showLarkSnack(
          context,
          '“${song.title}” will play next',
          icon: Icons.queue_play_next_rounded,
        );
      case 'queue':
        controller.enqueue(song);
        showLarkSnack(
          context,
          'Added “${song.title}” to the queue',
          icon: Icons.playlist_add_rounded,
        );
      case 'favorite':
        controller.toggleLike(song);
      case 'playlist':
        _showAddToPlaylist(context, song, controller);
      case 'lyrics':
        controller.openPlayer(tab: 0);
    }
  }

  PopupMenuItem<String> _menuItem(
    BuildContext context,
    String value,
    IconData icon,
    String label,
  ) {
    final lark = context.lark;
    return PopupMenuItem<String>(
      value: value,
      height: 42,
      child: Row(
        children: [
          Icon(icon, size: 18, color: lark.contentSoft),
          const SizedBox(width: 10),
          Text(
            label,
            style: TextStyle(fontSize: 12.5, color: lark.contentMain),
          ),
        ],
      ),
    );
  }
}

/// Picker shown from a song's menu: choose a user playlist (or create
/// one) to add [song] to. Tapping a playlist that already contains the
/// song removes it again.
Future<void> _showAddToPlaylist(
  BuildContext context,
  Song song,
  LarkController controller,
) async {
  final lark = context.lark;
  final playlists = controller.userPlaylists;
  Future<void> pickNew() async {
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        final text = TextEditingController();
        return Dialog(
          child: Container(
            width: 380,
            padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('New playlist', style: dialogContext.texts.titleLarge),
                const SizedBox(height: 16),
                TextField(
                  controller: text,
                  autofocus: true,
                  maxLength: 40,
                  onSubmitted: (_) =>
                      Navigator.of(dialogContext).pop(text.text),
                  style: TextStyle(fontSize: 14, color: lark.contentMain),
                  decoration: InputDecoration(
                    hintText: 'Give it a name…',
                    hintStyle: TextStyle(color: lark.contentWeak, fontSize: 13),
                    filled: true,
                    fillColor: lark.bgMain.withValues(alpha: 0.5),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 13,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(
                        color: lark.contentMain.withValues(alpha: 0.08),
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(
                        color: lark.brandContent.withValues(alpha: 0.6),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      style: ButtonStyle(splashFactory: NoSplash.splashFactory),
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      child: Text(
                        'Cancel',
                        style: TextStyle(
                          color: lark.contentSoft,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    LarkButton(
                      label: 'Create',
                      height: 38,
                      fontSize: 12.5,
                      onPressed: () =>
                          Navigator.of(dialogContext).pop(text.text),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
    if (name == null || name.trim().isEmpty || !context.mounted) return;
    final created = controller.createUserPlaylist(name);
    controller.addSongToPlaylist(created.id, song);
    if (context.mounted) {
      showLarkSnack(
        context,
        'Added to “${created.title}”',
        icon: Icons.playlist_add_check_rounded,
      );
    }
  }

  await showDialog<void>(
    context: context,
    builder: (dialogContext) => Dialog(
      child: Container(
        width: 380,
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Add to playlist', style: dialogContext.texts.titleLarge),
            const SizedBox(height: 6),
            Text(
              song.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: lark.contentSoft),
            ),
            const SizedBox(height: 14),
            InkWell(
              splashFactory: NoSplash.splashFactory,
              borderRadius: BorderRadius.circular(12),
              onTap: () async {
                Navigator.of(dialogContext).pop();
                await pickNew();
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Row(
                  children: [
                    Icon(Icons.add_rounded, size: 18, color: lark.brandContent),
                    const SizedBox(width: 10),
                    Text(
                      'New playlist',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: lark.contentMain,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const Divider(height: 1),
            if (playlists.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'No playlists yet — create your first one above.',
                  style: TextStyle(fontSize: 11.5, color: lark.contentWeak),
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: SilkyListView.builder(
                  silkyConfig: silkyScrollConfig,
                  shrinkWrap: true,
                  itemCount: playlists.length,
                  itemBuilder: (context, index) {
                    final playlist = playlists[index];
                    final added = controller.isSongInUserPlaylist(
                      playlist.id,
                      song.id,
                    );
                    return InkWell(
                      splashFactory: NoSplash.splashFactory,
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        if (added) {
                          controller.removeSongFromPlaylist(
                            playlist.id,
                            song.id,
                          );
                        } else {
                          controller.addSongToPlaylist(playlist.id, song);
                        }
                        Navigator.of(dialogContext).pop();
                        showLarkSnack(
                          context,
                          added
                              ? 'Removed from “${playlist.title}”'
                              : 'Added to “${playlist.title}”',
                          icon: Icons.playlist_add_check_rounded,
                        );
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        child: Row(
                          children: [
                            Icon(
                              Icons.queue_music_rounded,
                              size: 18,
                              color: lark.contentSoft,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    playlist.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: lark.contentMain,
                                    ),
                                  ),
                                  Text(
                                    playlist.meta,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: lark.contentWeak,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              added
                                  ? Icons.check_circle_rounded
                                  : Icons.add_circle_outline_rounded,
                              size: 18,
                              color: added
                                  ? lark.brandContent
                                  : lark.contentWeak,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class SongListHeader extends StatelessWidget {
  const SongListHeader({
    super.key,
    this.showAlbum = true,
    this.showIndex = true,
  });

  final bool showAlbum;
  final bool showIndex;

  @override
  Widget build(BuildContext context) {
    final lark = context.lark;
    final style = TextStyle(
      fontSize: 10,
      letterSpacing: 1.2,
      fontWeight: FontWeight.w600,
      color: lark.contentWeak,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: SizedBox(
        height: 30,
        child: Row(
          children: [
            if (showIndex) const SizedBox(width: 32),
            if (!showIndex) const SizedBox(width: 32),
            const SizedBox(width: 46),
            const SizedBox(width: 13),
            Expanded(flex: 5, child: Text('TITLE', style: style)),
            if (showAlbum)
              Expanded(flex: 4, child: Text('ALBUM', style: style)),
            const SizedBox(width: 82),
            SizedBox(
              width: 48,
              child: Text('TIME', textAlign: TextAlign.right, style: style),
            ),
            const SizedBox(width: 28),
          ],
        ),
      ),
    );
  }
}

/// Cover card used in horizontal album shelves.
class AlbumTile extends StatefulWidget {
  const AlbumTile({
    super.key,
    required this.album,
    required this.controller,
    this.size = 168,
    this.onTap,
    this.showArtist = true,
  });

  final Album album;
  final LarkController controller;
  final double size;
  final VoidCallback? onTap;
  final bool showArtist;

  @override
  State<AlbumTile> createState() => _AlbumTileState();
}

class _AlbumTileState extends State<AlbumTile> {
  bool _hovered = false;
  bool _isPlaying = false;

  // No position subscription: play/pause transitions arrive via main
  // notifyListeners (togglePlay/next/...) which rebuilds this tile through
  // its parent, and didUpdateWidget syncs _isPlaying. The previous
  // subscription logic leaked and duplicated listeners on every rebuild.
  @override
  void initState() {
    super.initState();
    _isPlaying = widget.controller.isPlaying;
  }

  @override
  void didUpdateWidget(covariant AlbumTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    _isPlaying = widget.controller.isPlaying;
  }

  @override
  Widget build(BuildContext context) {
    final lark = context.lark;
    final isPlaying =
        widget.controller.current?.album == widget.album.title &&
        widget.controller.current?.artist == widget.album.artist;

    return SizedBox(
      width: widget.size,
      child: HoverDetector(
        onHover: (hovered) => setState(() => _hovered = hovered),
        child: GestureDetector(
          onTap:
              widget.onTap ??
              () => widget.controller.playPlaylist(
                Playlist(
                  id: widget.album.title,
                  title: widget.album.title,
                  description: '',
                  songs: widget.album.songs,
                ),
              ),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  height: widget.size,
                  width: widget.size,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Artwork(
                        spec: widget.album.art,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      Positioned(
                        top: 10,
                        left: 10,
                        // Mounted only for the playing album (no opacity layer).
                        child: !isPlaying
                            ? const SizedBox.shrink()
                            : Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.55),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    EqBars(
                                      playing: _isPlaying,
                                      color: Colors.white,
                                      size: 10,
                                      strokeWidth: 1.8,
                                    ),
                                    const SizedBox(width: 4),
                                    const Text(
                                      'PLAYING',
                                      style: TextStyle(
                                        fontSize: 7.5,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.7,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                      ),
                      if (_hovered)
                        Positioned(
                          right: 10,
                          bottom: 10,
                          child: TweenAnimationBuilder<double>(
                            tween: Tween(begin: 0.75, end: 1.0),
                            duration: const Duration(milliseconds: 150),
                            curve: Curves.easeOutCubic,
                            builder: (context, scale, child) =>
                                Transform.scale(scale: scale, child: child),
                            child: Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: lark.brandMain,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                isPlaying && _isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                color: lark.isDark ? lark.bgMain : Colors.white,
                                size: 22,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 11),
                Text(
                  widget.album.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: lark.contentMain,
                  ),
                ),
                if (widget.showArtist) const SizedBox(height: 2),
                if (widget.showArtist)
                  Text(
                    widget.album.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: lark.contentSoft),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ArtistTile extends StatelessWidget {
  const ArtistTile({
    super.key,
    required this.artist,
    required this.controller,
    this.size = 152,
    this.onTap,
  });

  final Artist artist;
  final LarkController controller;
  final double size;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final lark = context.lark;
    return SizedBox(
      width: size,
      child: GestureDetector(
        onTap:
            onTap ??
            () => controller.playPlaylist(
              Playlist(
                id: artist.name,
                title: artist.name,
                description: '',
                songs: artist.songs,
              ),
            ),
        child: Column(
          children: [
            Container(
              width: size,
              height: size,
              decoration: BoxDecoration(shape: BoxShape.circle),
              child: Artwork(
                spec: artist.art,
                borderRadius: BorderRadius.circular(size),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              artist.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: lark.contentMain,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '${artist.songs.length} songs',
              style: TextStyle(fontSize: 11, color: lark.contentSoft),
            ),
          ],
        ),
      ),
    );
  }
}
