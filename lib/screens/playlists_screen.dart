import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:silky_scroll/silky_scroll.dart';

import '../data/library.dart';
import '../services/settings_service.dart';
import '../state/phoenix_controller.dart';
import '../theme/phoenix_theme.dart';
import '../widgets/artwork.dart';
import '../widgets/common.dart';
import '../widgets/song_tile.dart';

const _playlistPageSortOptions = ['Recently added', 'Name', 'Most songs'];

class PlaylistsScreen extends StatefulWidget {
  const PlaylistsScreen({
    super.key,
    required this.controller,
    this.active = true,
  });

  final PhoenixController controller;

  /// False when mounted offscreen in the shell's IndexedStack: skip
  /// building content entirely (see MusicScreen.active).
  final bool active;

  @override
  State<PlaylistsScreen> createState() => _PlaylistsScreenState();
}

class _PlaylistsScreenState extends State<PlaylistsScreen> {
  PhoenixController get controller => widget.controller;

  // Remembered sort orders (see SettingsService.sortFor): the "My
  // playlists" grid and the playlist detail song list sort independently.
  late int _playlistsPageSort;
  late int _playlistDetailSort;

  @override
  void initState() {
    super.initState();
    final settings = SettingsService.instance;
    int restored(String section, int count) {
      final v = settings.sortFor(section);
      return v >= 0 && v < count ? v : 0;
    }

    _playlistsPageSort = restored(
      'playlists_page',
      _playlistPageSortOptions.length,
    );
    _playlistDetailSort = restored('playlist_detail', kSongSortOptions.length);
  }

  void _saveSort(String section, int index) {
    SettingsService.instance.setSortFor(section, index);
  }

  List<Playlist> _sortUserPlaylists(List<Playlist> list) {
    final sorted = List.of(list);
    switch (_playlistsPageSort) {
      case 1:
        sorted.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
      case 2:
        sorted.sort((a, b) => b.songs.length.compareTo(a.songs.length));
    }
    return sorted;
  }

  List<Playlist> get _allPlaylists => [
    ...controller.smartPlaylists,
    ...controller.userPlaylists,
  ];

  Playlist? get _opened {
    final id = controller.openedPlaylistId;
    if (id == null) return null;
    for (final playlist in _allPlaylists) {
      if (playlist.id == id) return playlist;
    }
    return null;
  }

  void _openPlaylist(Playlist playlist) => controller.openPlaylist(playlist.id);

  @override
  Widget build(BuildContext context) {
    if (!widget.active) return const SizedBox.shrink();
    final opened = _opened;
    if (opened != null) {
      final detailSongs = sortSongsBy(opened.songs, _playlistDetailSort);
      final playable = opened.copyWith(songs: detailSongs);
      return _PlaylistDetail(
        playlist: opened,
        controller: controller,
        displaySongs: detailSongs,
        sortLabel: kSongSortOptions[_playlistDetailSort],
        onSortSelected: (i) {
          setState(() => _playlistDetailSort = i);
          _saveSort('playlist_detail', i);
        },
        onBack: controller.closeOpenedPlaylist,
        onDelete: opened.isSmart
            ? null
            : () {
                controller.deleteUserPlaylist(opened.id);
                showPhoenixSnack(
                  context,
                  'Playlist deleted',
                  icon: Icons.delete_outline_rounded,
                );
              },
        onPlay: () => controller.playPlaylist(playable),
        onShuffle: () => controller.playPlaylist(playable, shuffled: true),
        onAddSongs: opened.isSmart ? null : () => _showAddSongsPicker(opened),
        onRemoveSong: opened.isSmart
            ? null
            : (song) => controller.removeSongFromPlaylist(opened.id, song.id),
      );
    }

    final userPlaylists = controller.userPlaylists;
    final sortedUserPlaylists = _sortUserPlaylists(userPlaylists);
    return ControlledScrollbar(
      child: (scrollController) => SilkyCustomScrollView(
        controller: scrollController,
        silkyConfig: silkyScrollConfig,
        key: const PageStorageKey('playlists-scroll'),
        // Pre-build cards ahead of the viewport (see music_screen.dart).
        scrollCacheExtent: const ScrollCacheExtent.pixels(600),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(34, 28, 34, 0),
            sliver: SliverToBoxAdapter(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1180),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      PageHeader(
                        eyebrow: 'YOUR COLLECTION',
                        title: 'Playlists',
                        subtitle: 'Smart mixes that follow your mood, and the lists you curate yourself.',
                        actions: [
                          PhoenixIconButton(
                            icon: Icons.search_rounded,
                            tooltip: 'Search (Ctrl F)',
                            onTap: controller.openSearch,
                          ),
                          PhoenixButton(
                            label: 'New playlist',
                            icon: Icons.add_rounded,
                            height: 40,
                            onPressed: _createPlaylist,
                          ),
                        ],
                      ),
                      const SizedBox(height: 26),
                      const SectionHeader(
                        title: 'Made for you',
                        subtitle: 'Auto-updating mixes, built from what you actually listen to.',
                      ),
                      const SizedBox(height: 14),
                      if (controller.allSongs.isEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(0, 6, 0, 10),
                          child: Row(
                            children: [
                              Icon(
                                Icons.music_off_rounded,
                                size: 18,
                                color: context.phoenix.contentWeak,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Smart mixes fill themselves once your library has songs. '
                                  'Add a music folder in Settings to get started.',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: context.phoenix.contentSoft,
                                  ),
                                ),
                              ),
                              PhoenixButton(
                                label: 'Add folder',
                                icon: Icons.folder_open_rounded,
                                height: 36,
                                fontSize: 12,
                                onPressed: () => controller.goTo(3),
                              ),
                            ],
                          ),
                        )
                      else
                        _SmartGrid(
                          playlists: controller.smartPlaylists,
                          controller: controller,
                          onOpen: _openPlaylist,
                        ),
                      const SizedBox(height: 30),
                      SectionHeader(
                        title: 'My playlists',
                        subtitle:
                            '${userPlaylists.length} playlists · all stored on this device',
                        actionLabel: 'New playlist',
                        onAction: _createPlaylist,
                        trailing: SortButton(
                          value: _playlistPageSortOptions[_playlistsPageSort],
                          options: _playlistPageSortOptions,
                          onSelected: (i) {
                            setState(() => _playlistsPageSort = i);
                            _saveSort('playlists_page', i);
                          },
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SliverLayoutBuilder(
            builder: (context, constraints) {
              final side = ((constraints.crossAxisExtent - 1180) / 2).clamp(
                34.0,
                double.infinity,
              );
              return SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 0, side, 0),
                sliver: SliverGrid.builder(
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 230,
                    mainAxisExtent: 292,
                    crossAxisSpacing: 16,
                    mainAxisSpacing: 22,
                  ),
                  itemCount: sortedUserPlaylists.length + 1,
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return _CreatePlaylistCard(onTap: _createPlaylist);
                    }
                    final playlist = sortedUserPlaylists[index - 1];
                    return _PlaylistCard(
                      playlist: playlist,
                      controller: controller,
                      onOpen: () => _openPlaylist(playlist),
                    );
                  },
                ),
              );
            },
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(34, 28, 34, 36),
            sliver: SliverToBoxAdapter(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1180),
                  child: Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: context.phoenix.bgOverlay.withValues(alpha: 0.42),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: context.phoenix.contentMain.withValues(
                          alpha: 0.05,
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            color: context.phoenix.brandContent.withValues(
                              alpha: 0.1,
                            ),
                          ),
                          child: Icon(
                            Icons.auto_awesome_rounded,
                            color: context.phoenix.brandContent,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Smart playlists build themselves',
                                style: context.texts.titleSmall,
                              ),
                              const SizedBox(height: 3),
                              Text(
                                'Recently played, most played and favourites are refreshed as you listen. No need to add songs by hand.',
                                style: context.texts.bodySmall?.copyWith(
                                  color: context.phoenix.contentSoft,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _createPlaylist() async {
    final name = await showDialog<String>(
      context: context,
      builder: (context) => const _NewPlaylistDialog(),
    );
    if (name == null || name.trim().isEmpty) return;
    final playlist = controller.createUserPlaylist(name);
    if (mounted) {
      showPhoenixSnack(
        context,
        '“${playlist.title}” created',
        icon: Icons.playlist_add_check_rounded,
      );
    }
  }

  Future<void> _showAddSongsPicker(Playlist playlist) async {
    await showDialog<void>(
      context: context,
      builder: (context) =>
          _AddSongsDialog(controller: controller, playlist: playlist),
    );
  }
}

class _SmartGrid extends StatelessWidget {
  const _SmartGrid({
    required this.playlists,
    required this.controller,
    required this.onOpen,
  });

  final List<Playlist> playlists;
  final PhoenixController controller;
  final ValueChanged<Playlist> onOpen;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 860) {
          return Column(
            children: [
              for (var i = 0; i < playlists.length; i++) ...[
                if (i > 0) const SizedBox(height: 10),
                _SmartCard(
                  playlist: playlists[i],
                  controller: controller,
                  onOpen: () => onOpen(playlists[i]),
                ),
              ],
            ],
          );
        }
        return Row(
          children: [
            for (var i = 0; i < playlists.length; i++) ...[
              if (i > 0) const SizedBox(width: 14),
              Expanded(
                child: _SmartCard(
                  playlist: playlists[i],
                  controller: controller,
                  onOpen: () => onOpen(playlists[i]),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _SmartCard extends StatelessWidget {
  const _SmartCard({
    required this.playlist,
    required this.controller,
    required this.onOpen,
  });

  final Playlist playlist;
  final PhoenixController controller;
  final VoidCallback onOpen;

  IconData get _icon => switch (playlist.id) {
    'smart_recent' => Icons.history_rounded,
    'smart_most' => Icons.local_fire_department_rounded,
    _ => Icons.favorite_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return HoverBuilder(
      builder: (context, hovered) => Material(
        color: Colors.transparent,
        child: InkWell(
          splashFactory: NoSplash.splashFactory,
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          onTap: onOpen,
          child: Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  phoenix.bgOverlay.withValues(alpha: hovered ? 0.95 : 0.7),
                  phoenix.brandBg.withValues(alpha: hovered ? 0.75 : 0.45),
                ],
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: phoenix.brandContent.withValues(
                  alpha: hovered ? 0.18 : 0.08,
                ),
              ),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 92,
                  height: 92,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      MosaicArtwork(
                        specs: controller.coversFor(playlist),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      if (hovered)
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.4),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Center(
                            child: Material(
                              color: Colors.transparent,
                              shape: const CircleBorder(),
                              child: InkWell(
                                splashFactory: NoSplash.splashFactory,
                                splashColor: Colors.transparent,
                                highlightColor: Colors.transparent,
                                hoverColor: phoenix.brandContent.withValues(
                                  alpha: 0.14,
                                ),
                                customBorder: const CircleBorder(),
                                onTap: () => controller.playPlaylist(playlist),
                                child: Container(
                                  width: 38,
                                  height: 38,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: phoenix.brandMain,
                                  ),
                                  child: Icon(
                                    Icons.play_arrow_rounded,
                                    size: 22,
                                    color: phoenix.isDark
                                        ? phoenix.bgMain
                                        : Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        children: [
                          Icon(_icon, size: 12, color: phoenix.brandContent),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              playlist.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: phoenix.contentMain,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        playlist.meta,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: phoenix.contentWeak,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        playlist.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.35,
                          color: phoenix.contentSoft,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  color: phoenix.contentWeak,
                  size: 18,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PlaylistCard extends StatelessWidget {
  const _PlaylistCard({
    required this.playlist,
    required this.controller,
    required this.onOpen,
  });

  final Playlist playlist;
  final PhoenixController controller;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return HoverBuilder(
      builder: (context, hovered) => GestureDetector(
        onTap: onOpen,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  MosaicArtwork(
                    specs: controller.coversFor(playlist),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  if (hovered)
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.32),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Align(
                        alignment: Alignment.bottomRight,
                        child: Padding(
                          padding: const EdgeInsets.all(11),
                          child: Material(
                            color: Colors.transparent,
                            shape: const CircleBorder(),
                            child: InkWell(
                              splashFactory: NoSplash.splashFactory,
                              splashColor: Colors.transparent,
                              highlightColor: Colors.transparent,
                              hoverColor: Colors.transparent,
                              customBorder: const CircleBorder(),
                              onTap: () {
                                if (playlist.songs.isEmpty) {
                                  onOpen();
                                } else {
                                  controller.playPlaylist(playlist);
                                }
                              },
                              child: Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: phoenix.brandMain,
                                ),
                                child: Icon(
                                  Icons.play_arrow_rounded,
                                  size: 24,
                                  color: phoenix.isDark
                                      ? phoenix.bgMain
                                      : Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 11),
            Text(
              playlist.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: hovered ? phoenix.brandContent : phoenix.contentMain,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              playlist.songs.isEmpty
                  ? 'Empty playlist · add songs'
                  : playlist.meta,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10.5, color: phoenix.contentWeak),
            ),
          ],
        ),
      ),
    );
  }
}

class _CreatePlaylistCard extends StatelessWidget {
  const _CreatePlaylistCard({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return HoverBuilder(
      builder: (context, hovered) => GestureDetector(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  color: hovered
                      ? phoenix.brandContent.withValues(alpha: 0.08)
                      : phoenix.bgOverlay.withValues(alpha: 0.35),
                  border: Border.all(
                    color: phoenix.brandContent.withValues(
                      alpha: hovered ? 0.35 : 0.14,
                    ),
                    width: 1.2,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: phoenix.brandContent.withValues(alpha: 0.12),
                      ),
                      child: Icon(
                        Icons.add_rounded,
                        color: phoenix.brandContent,
                        size: 26,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'New playlist',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: phoenix.contentSoft,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Collect your own songs',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: phoenix.contentWeak,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 11),
            Text(
              'Create something new',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: phoenix.contentSoft,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              'Your next favourite mix',
              style: TextStyle(fontSize: 10.5, color: phoenix.contentWeak),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlaylistDetail extends StatelessWidget {
  const _PlaylistDetail({
    required this.playlist,
    required this.controller,
    required this.onBack,
    required this.onDelete,
    required this.onPlay,
    required this.onShuffle,
    this.onAddSongs,
    this.onRemoveSong,
    this.displaySongs,
    this.sortLabel,
    this.onSortSelected,
  });

  final Playlist playlist;
  final PhoenixController controller;
  final VoidCallback onBack;
  final VoidCallback? onDelete;
  final VoidCallback onPlay;
  final VoidCallback onShuffle;
  final VoidCallback? onAddSongs;
  final ValueChanged<Song>? onRemoveSong;

  /// Songs in the detail's remembered display order (defaults to the
  /// playlist's stored order).
  final List<Song>? displaySongs;
  final String? sortLabel;
  final ValueChanged<int>? onSortSelected;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    final covers = controller.coversFor(playlist);
    final songs = displaySongs ?? playlist.songs;
    final hasSongs = songs.isNotEmpty;

    final cover = SizedBox(
      width: 208,
      height: 208,
      child: hasSongs
          ? MosaicArtwork(
              specs: covers,
              borderRadius: BorderRadius.circular(24),
            )
          : Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [phoenix.brandBg, phoenix.bgOverlayTop],
                ),
                border: Border.all(
                  color: phoenix.brandContent.withValues(alpha: 0.14),
                ),
              ),
              child: Icon(
                Icons.music_note_rounded,
                color: phoenix.brandContent,
                size: 56,
              ),
            ),
    );
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Row(
          children: [
            if (playlist.isSmart)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: phoenix.brandContent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.auto_awesome_rounded,
                      size: 10,
                      color: phoenix.brandContent,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'SMART PLAYLIST',
                      style: TextStyle(
                        fontSize: 8.5,
                        letterSpacing: 1.1,
                        fontWeight: FontWeight.w700,
                        color: phoenix.brandContent,
                      ),
                    ),
                  ],
                ),
              )
            else
              Text(
                'PLAYLIST',
                style: TextStyle(
                  fontSize: 9.5,
                  letterSpacing: 1.6,
                  fontWeight: FontWeight.w600,
                  color: phoenix.contentWeak,
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          playlist.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: context.texts.displayMedium?.copyWith(
            fontSize: 52,
            color: phoenix.contentMain,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          playlist.description,
          style: TextStyle(fontSize: 12.5, color: phoenix.contentSoft),
        ),
        const SizedBox(height: 8),
        Text(
          '${playlist.meta} · ${playlist.isSmart ? 'updated automatically' : 'created by you'}',
          style: TextStyle(fontSize: 10.5, color: phoenix.contentWeak),
        ),
      ],
    );

    // Lazy slivers: only visible playlist rows are built, instead of the
    // whole (potentially huge) list inside a shrinkWrap scroll view.
    return ControlledScrollbar(
      child: (scrollController) => SilkyCustomScrollView(
        controller: scrollController,
        silkyConfig: silkyScrollConfig,
        key: PageStorageKey('playlist-${playlist.id}'),
        // Pre-build rows ahead of the viewport (see music_screen.dart).
        scrollCacheExtent: const ScrollCacheExtent.pixels(600),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(34, 20, 34, 0),
            sliver: SliverToBoxAdapter(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1180),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          PhoenixIconButton(
                            icon: Icons.arrow_back_rounded,
                            tooltip: 'Back to playlists',
                            onTap: onBack,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Playlists',
                            style: TextStyle(
                              fontSize: 12,
                              color: phoenix.contentSoft,
                            ),
                          ),
                          const Spacer(),
                          if (onDelete != null)
                            PopupMenuButton<String>(
                              tooltip: 'Playlist options',
                              color: phoenix.isDark
                                  ? phoenix.bgOverlayTop
                                  : phoenix.bgOverlay,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                              icon: Icon(
                                Icons.more_horiz_rounded,
                                color: phoenix.contentSoft,
                              ),
                              onSelected: (value) {
                                if (value == 'delete') onDelete!();
                              },
                              itemBuilder: (context) => [
                                PopupMenuItem(
                                  value: 'delete',
                                  height: 42,
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.delete_outline_rounded,
                                        size: 18,
                                        color: phoenix.contentSoft,
                                      ),
                                      const SizedBox(width: 10),
                                      const Text(
                                        'Delete playlist',
                                        style: TextStyle(fontSize: 12.5),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                      const SizedBox(height: 22),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final narrow = constraints.maxWidth < 760;
                          if (narrow) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(
                                  width: 170,
                                  height: 170,
                                  child: hasSongs
                                      ? MosaicArtwork(
                                          specs: covers,
                                          borderRadius: BorderRadius.circular(
                                            24,
                                          ),
                                        )
                                      : cover,
                                ),
                                const SizedBox(height: 20),
                                info,
                              ],
                            );
                          }
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              cover,
                              const SizedBox(width: 26),
                              Expanded(child: info),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 24),
                      Row(
                        children: [
                          PhoenixButton(
                            label: 'Play all',
                            icon: Icons.play_arrow_rounded,
                            height: 44,
                            fontSize: 14,
                            onPressed: hasSongs ? onPlay : null,
                          ),
                          const SizedBox(width: 10),
                          PhoenixButton(
                            label: 'Shuffle',
                            icon: Icons.shuffle_rounded,
                            height: 44,
                            style: PhoenixButtonStyle.outline,
                            onPressed: hasSongs ? onShuffle : null,
                          ),
                          const SizedBox(width: 10),
                          if (!playlist.isSmart)
                            PhoenixButton(
                              label: 'Add songs',
                              icon: Icons.add_rounded,
                              height: 44,
                              style: PhoenixButtonStyle.ghost,
                              onPressed:
                                  onAddSongs ??
                                  () => showPhoenixSnack(
                                    context,
                                    'Pick any song from Music and use “Add to playlist”.',
                                    icon: Icons.info_outline_rounded,
                                  ),
                            ),
                          const Spacer(),
                          if (sortLabel != null && onSortSelected != null) ...[
                            SortButton(
                              value: sortLabel!,
                              options: kSongSortOptions,
                              onSelected: onSortSelected!,
                            ),
                            const SizedBox(width: 12),
                          ],
                          if (hasSongs)
                            Text(
                              formatLongDuration(playlist.totalDuration),
                              style: TextStyle(
                                fontSize: 11,
                                color: phoenix.contentWeak,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 22),
                      Container(height: 1, color: phoenix.hairline),
                      const SizedBox(height: 8),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SliverLayoutBuilder(
            builder: (context, constraints) {
              final side = ((constraints.crossAxisExtent - 1180) / 2).clamp(
                34.0,
                double.infinity,
              );
              return SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 0, side, 36),
                sliver: hasSongs
                    ? SliverList.builder(
                        itemCount: songs.length + 1,
                        itemBuilder: (context, index) {
                          if (index == 0) return const SongListHeader();
                          final i = index - 1;
                          return SongRow(
                            key: ValueKey(songs[i].id),
                            song: songs[i],
                            controller: controller,
                            queue: songs,
                            index: i,
                            showIndex: true,
                            trailing: onRemoveSong == null
                                ? null
                                : PhoenixIconButton(
                                    icon: Icons.remove_circle_outline_rounded,
                                    tooltip: 'Remove from playlist',
                                    size: 32,
                                    iconSize: 17,
                                    onTap: () => onRemoveSong!(songs[i]),
                                  ),
                          );
                        },
                      )
                    : SliverToBoxAdapter(
                        child: Container(
                          height: 260,
                          alignment: Alignment.center,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: 64,
                                height: 64,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: phoenix.contentMain.withValues(
                                    alpha: 0.05,
                                  ),
                                ),
                                child: Icon(
                                  Icons.queue_music_rounded,
                                  size: 28,
                                  color: phoenix.contentWeak,
                                ),
                              ),
                              const SizedBox(height: 14),
                              Text(
                                'This playlist is waiting for a song',
                                style: context.texts.titleMedium,
                              ),
                              const SizedBox(height: 5),
                              Text(
                                playlist.isSmart
                                    ? 'Songs will appear here as you listen.'
                                    : 'Use “Add songs” above to fill this playlist.',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: phoenix.contentSoft,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Song picker for a user playlist: searchable library list with
/// add/remove toggles. Uses the controller's cached search index.
class _AddSongsDialog extends StatefulWidget {
  const _AddSongsDialog({required this.controller, required this.playlist});

  final PhoenixController controller;
  final Playlist playlist;

  @override
  State<_AddSongsDialog> createState() => _AddSongsDialogState();
}

class _AddSongsDialogState extends State<_AddSongsDialog> {
  final TextEditingController _search = TextEditingController();
  String _query = '';

  PhoenixController get controller => widget.controller;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    final songs = _query.isEmpty
        ? controller.allSongs
        : controller.searchSongs(_query);
    final inPlaylist = {
      for (final s
          in controller.userPlaylists
              .firstWhere(
                (p) => p.id == widget.playlist.id,
                orElse: () => widget.playlist,
              )
              .songs)
        s.id,
    };
    return Dialog(
      child: Container(
        width: 480,
        height: 560,
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    color: phoenix.brandContent.withValues(alpha: 0.12),
                  ),
                  child: Icon(
                    Icons.playlist_add_rounded,
                    color: phoenix.brandContent,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Add songs', style: context.texts.titleLarge),
                      Text(
                        'to “${widget.playlist.title}”',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: phoenix.contentSoft,
                        ),
                      ),
                    ],
                  ),
                ),
                PhoenixIconButton(
                  icon: Icons.close_rounded,
                  tooltip: 'Close',
                  size: 34,
                  onTap: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _search,
              autofocus: true,
              onChanged: (value) => setState(() => _query = value.trim()),
              style: TextStyle(fontSize: 13, color: phoenix.contentMain),
              decoration: InputDecoration(
                hintText: 'Search your library…',
                hintStyle: TextStyle(color: phoenix.contentWeak, fontSize: 13),
                filled: true,
                fillColor: phoenix.bgMain.withValues(alpha: 0.5),
                prefixIcon: Icon(
                  Icons.search_rounded,
                  size: 18,
                  color: phoenix.contentWeak,
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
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
            Expanded(
              child: songs.isEmpty
                  ? Center(
                      child: Text(
                        _query.isEmpty
                            ? 'No songs in your library yet.'
                            : 'Nothing for “$_query”.',
                        style: TextStyle(
                          fontSize: 12,
                          color: phoenix.contentWeak,
                        ),
                      ),
                    )
                  : SilkyListView.builder(
                      silkyConfig: silkyScrollConfig,
                      itemCount: songs.length,
                      itemBuilder: (context, index) {
                        final song = songs[index];
                        final added = inPlaylist.contains(song.id);
                        return InkWell(
                          splashFactory: NoSplash.splashFactory,
                          borderRadius: BorderRadius.circular(12),
                          onTap: () {
                            if (added) {
                              controller.removeSongFromPlaylist(
                                widget.playlist.id,
                                song.id,
                              );
                            } else {
                              controller.addSongToPlaylist(
                                widget.playlist.id,
                                song,
                              );
                            }
                            setState(() {});
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 7,
                            ),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 38,
                                  height: 38,
                                  child: Artwork(
                                    spec: song.art,
                                    borderRadius: BorderRadius.circular(9),
                                  ),
                                ),
                                const SizedBox(width: 11),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        song.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: phoenix.contentMain,
                                        ),
                                      ),
                                      Text(
                                        '${song.artist} · ${song.album}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          color: phoenix.contentSoft,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Icon(
                                  added
                                      ? Icons.check_circle_rounded
                                      : Icons.add_circle_outline_rounded,
                                  size: 20,
                                  color: added
                                      ? phoenix.brandContent
                                      : phoenix.contentWeak,
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: PhoenixButton(
                label: 'Done',
                height: 38,
                fontSize: 12.5,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NewPlaylistDialog extends StatefulWidget {
  const _NewPlaylistDialog();

  @override
  State<_NewPlaylistDialog> createState() => _NewPlaylistDialogState();
}

class _NewPlaylistDialogState extends State<_NewPlaylistDialog> {
  final TextEditingController _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    void submit() => Navigator.of(context).pop(_text.text);

    return Dialog(
      child: Container(
        width: 420,
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    color: phoenix.brandContent.withValues(alpha: 0.12),
                  ),
                  child: Icon(
                    Icons.playlist_add_rounded,
                    color: phoenix.brandContent,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Text('New playlist', style: context.texts.titleLarge),
              ],
            ),
            const SizedBox(height: 18),
            TextField(
              controller: _text,
              autofocus: true,
              maxLength: 40,
              onSubmitted: (_) => submit(),
              style: TextStyle(fontSize: 14, color: phoenix.contentMain),
              decoration: InputDecoration(
                hintText: 'Give it a name…',
                hintStyle: TextStyle(color: phoenix.contentWeak, fontSize: 13),
                counterStyle: TextStyle(
                  color: phoenix.contentWeak,
                  fontSize: 10,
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
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  style: ButtonStyle(splashFactory: NoSplash.splashFactory),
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
                  label: 'Create',
                  height: 38,
                  fontSize: 12.5,
                  onPressed: submit,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
