import 'dart:async';

import 'package:flutter/material.dart';
import 'package:silky_scroll/silky_scroll.dart';

import '../data/library.dart';
import '../state/phoenix_controller.dart';
import '../theme/phoenix_theme.dart';
import '../widgets/artwork.dart';
import '../widgets/common.dart';

class SearchOverlay extends StatefulWidget {
  const SearchOverlay({super.key, required this.controller});

  final PhoenixController controller;

  @override
  State<SearchOverlay> createState() => _SearchOverlayState();
}

class _SearchOverlayState extends State<SearchOverlay> {
  late final TextEditingController _input = TextEditingController();
  late final FocusNode _focus = FocusNode();
  Timer? _debounce;
  String _debouncedQuery = '';

  PhoenixController get controller => widget.controller;

  /// User playlists first (so they surface in quick picks), then smart.
  List<Playlist> get _playlists => [
    ...controller.userPlaylists,
    ...controller.smartPlaylists,
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  String get _query => _debouncedQuery;

  void _onQueryChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 180), () {
      if (!mounted) return;
      setState(() => _debouncedQuery = _input.text.trim());
    });
  }

  List<Song> get _songResults => controller.searchSongs(_query);

  List<Album> get _albumResults => controller.searchAlbums(_query);

  List<Artist> get _artistResults => controller.searchArtists(_query);

  List<Playlist> get _playlistResults {
    final q = _query.toLowerCase();
    if (q.isEmpty) return [];
    return [
      for (final playlist in _playlists)
        if (playlist.title.toLowerCase().contains(q) ||
            playlist.description.toLowerCase().contains(q))
          playlist,
    ];
  }

  void _close() => controller.closeSearch();

  void _submit({Song? song, List<Song>? queue}) {
    if (_query.isNotEmpty) controller.rememberSearch(_query);
    if (song != null) {
      controller.playSong(
        song,
        queue: (queue == null || queue.isEmpty) ? controller.allSongs : queue,
      );
    }
    _close();
  }

  void _openPlaylist(Playlist playlist) {
    controller.openPlaylist(playlist.id);
    controller.goTo(2);
    _close();
  }

  void _browseToMusic() {
    controller.goTo(1);
    _close();
  }

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    // Filter the library once per build (each getter scans every song);
    // previously _hasResults + the _Results params scanned it ~8 times.
    final songResults = _songResults;
    final albumResults = _albumResults;
    final artistResults = _artistResults;
    final playlistResults = _playlistResults;
    final hasResults =
        songResults.isNotEmpty ||
        albumResults.isNotEmpty ||
        artistResults.isNotEmpty ||
        playlistResults.isNotEmpty;

    return Material(
      color: Colors.transparent,
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: _close,
              // Plain scrim (no BackdropFilter): a fullscreen sigma-16 blur
              // re-rasterizes the backdrop every frame anything behind it
              // animates — a major source of lag/jank while search is open.
              child: Container(color: Colors.black.withValues(alpha: 0.55)),
            ),
          ),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760, maxHeight: 640),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Container(
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: phoenix.isDark
                        ? phoenix.bgOverlayTop
                        : phoenix.bgOverlay,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: phoenix.contentMain.withValues(alpha: 0.09),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _SearchField(
                        control: _input,
                        focus: _focus,
                        onChanged: _onQueryChanged,
                        onClose: _close,
                        onSubmitted: () {
                          if (songResults.isNotEmpty) {
                            _submit(
                              song: songResults.first,
                              queue: songResults,
                            );
                          }
                        },
                      ),
                      Container(
                        height: 1,
                        color: phoenix.contentMain.withValues(alpha: 0.06),
                      ),
                      Flexible(
                        child: _query.isEmpty
                            ? _EmptyState(
                                controller: controller,
                                playlists: _playlists,
                                onHistory: (value) {
                                  _input.text = value;
                                  _input.selection = TextSelection.collapsed(
                                    offset: value.length,
                                  );
                                  setState(() => _debouncedQuery = value);
                                },
                                onPlaylist: _openPlaylist,
                                onBrowse: _browseToMusic,
                              )
                            : !hasResults
                            ? _NoResults(query: _query)
                            : _Results(
                                query: _query,
                                songs: songResults,
                                albums: albumResults,
                                artists: artistResults,
                                playlists: playlistResults,
                                controller: controller,
                                onSong: (song) =>
                                    _submit(song: song, queue: songResults),
                                onPlaylist: _openPlaylist,
                                onAlbum: (album) {
                                  controller.openCollection(
                                    'album',
                                    '${album.artist}\t${album.title}',
                                  );
                                  controller.goTo(1);
                                  _submit();
                                },
                                onArtist: (artist) {
                                  controller.openCollection(
                                    'artist',
                                    artist.name,
                                  );
                                  controller.goTo(1);
                                  _submit();
                                },
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.control,
    required this.focus,
    required this.onChanged,
    required this.onClose,
    required this.onSubmitted,
  });

  final TextEditingController control;
  final FocusNode focus;
  final VoidCallback onChanged;
  final VoidCallback onClose;
  final VoidCallback onSubmitted;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
      child: Row(
        children: [
          Icon(Icons.search_rounded, size: 22, color: phoenix.brandContent),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: control,
              focusNode: focus,
              onChanged: (_) => onChanged(),
              onSubmitted: (_) => onSubmitted(),
              textInputAction: TextInputAction.search,
              style: TextStyle(fontSize: 16, color: phoenix.contentMain),
              cursorColor: phoenix.brandContent,
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: 'Search songs, albums, artists, playlists…',
                hintStyle: TextStyle(fontSize: 16, color: phoenix.contentWeak),
              ),
            ),
          ),
          if (control.text.isNotEmpty)
            PhoenixIconButton(
              icon: Icons.cancel_rounded,
              tooltip: 'Clear',
              size: 32,
              iconSize: 16,
              onTap: () {
                control.clear();
                onChanged();
                focus.requestFocus();
              },
            ),
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 6),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: phoenix.contentMain.withValues(alpha: 0.1),
              ),
            ),
            child: Text(
              'ESC',
              style: TextStyle(
                fontSize: 9,
                letterSpacing: 0.6,
                fontWeight: FontWeight.w600,
                color: phoenix.contentWeak,
              ),
            ),
          ),
          PhoenixIconButton(
            icon: Icons.close_rounded,
            tooltip: 'Close search',
            size: 34,
            onTap: onClose,
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.controller,
    required this.playlists,
    required this.onHistory,
    required this.onPlaylist,
    required this.onBrowse,
  });

  final PhoenixController controller;
  final List<Playlist> playlists;
  final ValueChanged<String> onHistory;
  final ValueChanged<Playlist> onPlaylist;
  final VoidCallback onBrowse;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return SilkyListView(
      silkyConfig: silkyScrollConfig,
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 26),
      children: [
        if (controller.searchHistory.isNotEmpty) ...[
          Row(
            children: [
              Text(
                'RECENT SEARCHES',
                style: TextStyle(
                  fontSize: 9,
                  letterSpacing: 1.8,
                  fontWeight: FontWeight.w700,
                  color: phoenix.contentWeak,
                ),
              ),
              const Spacer(),
              InkWell(
                splashFactory: NoSplash.splashFactory,
                onTap: controller.clearSearchHistory,
                child: Text(
                  'Clear',
                  style: TextStyle(fontSize: 10.5, color: phoenix.contentWeak),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final entry in controller.searchHistory)
                PhoenixChip(
                  label: entry,
                  icon: Icons.history_rounded,
                  small: true,
                  onTap: () => onHistory(entry),
                ),
            ],
          ),
          const SizedBox(height: 24),
        ],
        Text(
          'BROWSE',
          style: TextStyle(
            fontSize: 9,
            letterSpacing: 1.8,
            fontWeight: FontWeight.w700,
            color: phoenix.contentWeak,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            _BrowseTile(
              icon: Icons.music_note_rounded,
              label: 'Songs',
              detail: '${controller.allSongs.length} tracks',
              onTap: onBrowse,
            ),
            const SizedBox(width: 10),
            _BrowseTile(
              icon: Icons.album_rounded,
              label: 'Albums',
              detail: '${controller.allAlbums.length} records',
              onTap: onBrowse,
            ),
            const SizedBox(width: 10),
            _BrowseTile(
              icon: Icons.mic_rounded,
              label: 'Artists',
              detail: '${controller.allArtists.length} voices',
              onTap: onBrowse,
            ),
          ],
        ),
        const SizedBox(height: 24),
        Text(
          'QUICK PICKS',
          style: TextStyle(
            fontSize: 9,
            letterSpacing: 1.8,
            fontWeight: FontWeight.w700,
            color: phoenix.contentWeak,
          ),
        ),
        const SizedBox(height: 10),
        for (final playlist in playlists.take(3))
          InkWell(
            splashFactory: NoSplash.splashFactory,
            borderRadius: BorderRadius.circular(12),
            onTap: () => onPlaylist(playlist),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                children: [
                  SizedBox(
                    width: 34,
                    height: 34,
                    child: MosaicArtwork(
                      specs: controller.coversFor(playlist),
                      borderRadius: BorderRadius.circular(9),
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          playlist.title,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: phoenix.contentMain,
                          ),
                        ),
                        Text(
                          playlist.meta,
                          style: TextStyle(
                            fontSize: 10,
                            color: phoenix.contentWeak,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: phoenix.contentWeak,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _BrowseTile extends StatelessWidget {
  const _BrowseTile({
    required this.icon,
    required this.label,
    required this.detail,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return Expanded(
      child: InkWell(
        splashFactory: NoSplash.splashFactory,
        borderRadius: BorderRadius.circular(13),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: phoenix.bgMain.withValues(alpha: 0.25),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: phoenix.contentMain.withValues(alpha: 0.05),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 17, color: phoenix.brandContent),
              const SizedBox(height: 9),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: phoenix.contentMain,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                detail,
                style: TextStyle(fontSize: 9.5, color: phoenix.contentWeak),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NoResults extends StatelessWidget {
  const _NoResults({required this.query});
  final String query;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 62,
              height: 62,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: phoenix.contentMain.withValues(alpha: 0.05),
              ),
              child: Icon(
                Icons.search_off_rounded,
                size: 27,
                color: phoenix.contentWeak,
              ),
            ),
            const SizedBox(height: 14),
            Text('Nothing for “$query”', style: context.texts.titleMedium),
            const SizedBox(height: 5),
            Text(
              'Try a different spelling, an artist name, or an album.',
              style: TextStyle(fontSize: 11.5, color: phoenix.contentWeak),
            ),
          ],
        ),
      ),
    );
  }
}

class _Results extends StatelessWidget {
  const _Results({
    required this.query,
    required this.songs,
    required this.albums,
    required this.artists,
    required this.playlists,
    required this.controller,
    required this.onSong,
    required this.onAlbum,
    required this.onArtist,
    required this.onPlaylist,
  });

  final String query;
  final List<Song> songs;
  final List<Album> albums;
  final List<Artist> artists;
  final List<Playlist> playlists;
  final PhoenixController controller;
  final ValueChanged<Song> onSong;
  final ValueChanged<Album> onAlbum;
  final ValueChanged<Artist> onArtist;
  final ValueChanged<Playlist> onPlaylist;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return SilkyListView(
      silkyConfig: silkyScrollConfig,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
      children: [
        if (songs.isNotEmpty) ...[
          _ResultHeader(
            label: 'Songs',
            count: songs.length,
            action: 'Play all',
            onAction: () => onSong(songs.first),
          ),
          for (var i = 0; i < songs.length && i < 6; i++)
            _ResultSong(
              song: songs[i],
              controller: controller,
              onTap: () => onSong(songs[i]),
            ),
          const SizedBox(height: 12),
        ],
        if (albums.isNotEmpty) ...[
          _ResultHeader(label: 'Albums', count: albums.length),
          for (final album in albums.take(4))
            _ResultTile(
              art: album.art,
              title: album.title,
              subtitle: '${album.artist} · ${album.songs.length} songs',
              trailing: album.year.toString(),
              onTap: () => onAlbum(album),
            ),
          const SizedBox(height: 12),
        ],
        if (artists.isNotEmpty) ...[
          _ResultHeader(label: 'Artists', count: artists.length),
          for (final artist in artists.take(4))
            _ResultTile(
              art: artist.art,
              round: true,
              title: artist.name,
              subtitle: '${artist.songs.length} songs',
              onTap: () => onArtist(artist),
            ),
          const SizedBox(height: 12),
        ],
        if (playlists.isNotEmpty) ...[
          _ResultHeader(label: 'Playlists', count: playlists.length),
          for (final playlist in playlists.take(4))
            _ResultTile(
              art: playlist.songs.isEmpty
                  ? artNightBloom
                  : playlist.songs.first.art,
              title: playlist.title,
              subtitle: playlist.meta,
              trailing: playlist.isSmart ? 'Smart' : 'Yours',
              onTap: () => onPlaylist(playlist),
            ),
        ],
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Text(
              'Enter plays the first match · Esc closes',
              style: TextStyle(fontSize: 9.5, color: phoenix.contentWeak),
            ),
            const SizedBox(width: 2),
            Icon(Icons.keyboard_rounded, size: 12, color: phoenix.contentWeak),
          ],
        ),
      ],
    );
  }
}

class _ResultHeader extends StatelessWidget {
  const _ResultHeader({
    required this.label,
    required this.count,
    this.action,
    this.onAction,
  });

  final String label;
  final int count;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 6, 4, 8),
      child: Row(
        children: [
          Text(
            label.toUpperCase(),
            style: TextStyle(
              fontSize: 9,
              letterSpacing: 1.7,
              fontWeight: FontWeight.w700,
              color: phoenix.contentWeak,
            ),
          ),
          const SizedBox(width: 7),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              color: phoenix.contentMain.withValues(alpha: 0.05),
            ),
            child: Text(
              '$count',
              style: TextStyle(fontSize: 8.5, color: phoenix.contentWeak),
            ),
          ),
          const Spacer(),
          if (action != null)
            InkWell(
              splashFactory: NoSplash.splashFactory,
              onTap: onAction,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                child: Text(
                  action!,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: phoenix.brandContent,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ResultSong extends StatelessWidget {
  const _ResultSong({
    required this.song,
    required this.controller,
    required this.onTap,
  });

  final Song song;
  final PhoenixController controller;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return HoverBuilder(
      builder: (context, hovered) => InkWell(
        splashFactory: NoSplash.splashFactory,
        borderRadius: BorderRadius.circular(11),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            color: hovered
                ? phoenix.contentMain.withValues(alpha: 0.05)
                : Colors.transparent,
          ),
          child: Row(
            children: [
              SizedBox(
                width: 38,
                height: 38,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Artwork(
                      spec: song.art,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    if (hovered)
                      DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(9),
                          color: Colors.black.withValues(alpha: 0.35),
                        ),
                        child: const Icon(
                          Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: controller.isCurrent(song)
                            ? phoenix.brandContent
                            : phoenix.contentMain,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      '${song.artist} · ${song.album}',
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
              Icon(
                controller.isLiked(song)
                    ? Icons.favorite_rounded
                    : Icons.play_arrow_rounded,
                size: 14,
                color: controller.isLiked(song)
                    ? phoenix.brandContent
                    : phoenix.contentWeak,
              ),
              const SizedBox(width: 10),
              Text(
                song.formattedDuration,
                style: TextStyle(
                  fontSize: 10,
                  color: phoenix.contentWeak,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
  }
}

class _ResultTile extends StatelessWidget {
  const _ResultTile({
    required this.art,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailing,
    this.round = false,
  });

  final ArtSpec art;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final String? trailing;
  final bool round;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return HoverBuilder(
      builder: (context, hovered) => InkWell(
        splashFactory: NoSplash.splashFactory,
        borderRadius: BorderRadius.circular(11),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            color: hovered
                ? phoenix.contentMain.withValues(alpha: 0.05)
                : Colors.transparent,
          ),
          child: Row(
            children: [
              SizedBox(
                width: 38,
                height: 38,
                child: Artwork(
                  spec: art,
                  borderRadius: BorderRadius.circular(round ? 99 : 9),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: phoenix.contentMain,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      subtitle,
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
              if (trailing != null)
                Text(
                  trailing!,
                  style: TextStyle(fontSize: 9.5, color: phoenix.contentWeak),
                ),
              const SizedBox(width: 6),
            ],
          ),
        ),
      ),
    );
  }
}
