import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:silky_scroll/silky_scroll.dart';

import '../data/library.dart';
import '../state/lark_controller.dart';
import '../theme/lark_theme.dart';
import '../widgets/artwork.dart';
import '../widgets/common.dart';
import '../widgets/song_tile.dart';

class MusicScreen extends StatefulWidget {
  const MusicScreen({super.key, required this.controller, this.active = true});

  final LarkController controller;

  /// False when mounted offscreen in the shell's IndexedStack: skip
  /// building content entirely (tab/sort state and scroll position are
  /// preserved by the framework/PageStorage).
  final bool active;

  @override
  State<MusicScreen> createState() => _MusicScreenState();
}

class _MusicScreenState extends State<MusicScreen> {
  int _tab = 0;
  int _sort = 0;

  static const _tabs = ['Songs', 'Albums', 'Artists', 'Folders'];
  static const _sorts = ['Title', 'Artist', 'Album', 'Duration', 'Date Added'];

  LarkController get controller => widget.controller;

  // Sorted-list cache: re-sorting the whole library on every rebuild (the
  // shell rebuilds on controller changes) caused visible lag. Keyed by sort
  // mode + identity of controller.allSongs (stable until the library changes).
  List<Song>? _sortedCache;
  int _sortedCacheSort = -1;
  List<Song>? _sortedCacheSource;

  List<Song> get _sortedSongs {
    final source = controller.allSongs;
    final cached = _sortedCache;
    if (cached != null &&
        _sortedCacheSort == _sort &&
        identical(_sortedCacheSource, source)) {
      return cached;
    }
    final songs = List.of(source);
    switch (_sort) {
      case 1:
        songs.sort((a, b) => a.artist.compareTo(b.artist));
      case 2:
        songs.sort((a, b) => a.album.compareTo(b.album));
      case 3:
        songs.sort((a, b) => a.duration.compareTo(b.duration));
      case 4:
        // "Date Added": newest scanned file (modified time) first.
        songs.sort((a, b) {
          final byDate = (b.addedAt ?? DateTime(0)).compareTo(
            a.addedAt ?? DateTime(0),
          );
          return byDate != 0 ? byDate : a.title.compareTo(b.title);
        });
      default:
        songs.sort((a, b) => a.title.compareTo(b.title));
    }
    _sortedCacheSort = _sort;
    _sortedCacheSource = source;
    return _sortedCache = List.unmodifiable(songs);
  }

  ({String name, String path, int count, IconData icon, List<Song> songs})
  _folderEntry(String name, String path, IconData icon, List<Song> songs) =>
      (name: name, path: path, count: songs.length, icon: icon, songs: songs);

  List<
    ({String name, String path, int count, IconData icon, List<Song> songs})
  >?
  _folderEntriesCache;
  String? _folderEntriesCacheKey;

  /// The whole local library plus one entry per configured folder (with
  /// that folder's scanned tracks). Empty when no folder is configured
  /// yet. Cached per library/folders generation: folder display-name
  /// splitting and per-folder filtering used to rerun on every build.
  List<({String name, String path, int count, IconData icon, List<Song> songs})>
  _folderEntries() {
    final folders = controller.musicFolders;
    final key =
        '${folders.join('\u0001')}|${identityHashCode(controller.allSongs)}|${controller.allSongs.length}';
    final cached = _folderEntriesCache;
    if (cached != null && _folderEntriesCacheKey == key) return cached;
    final built = _buildFolderEntries();
    _folderEntriesCache = built;
    _folderEntriesCacheKey = key;
    return built;
  }

  List<({String name, String path, int count, IconData icon, List<Song> songs})>
  _buildFolderEntries() {
    if (controller.musicFolders.isEmpty) return const [];
    return [
      _folderEntry(
        'Music Library',
        'All of your folders',
        Icons.folder_rounded,
        controller.allSongs,
      ),
      for (final folder in controller.musicFolders)
        _folderEntry(
          folder
                  .split(RegExp(r'[\\/]+'))
                  .where((p) => p.isNotEmpty)
                  .lastOrNull ??
              folder,
          folder,
          Icons.folder_rounded,
          controller.localSongsInFolder(folder),
        ),
    ];
  }

  /// Resolves the controller-level opened collection (album/artist/
  /// folder) to its detail view, or null when nothing is open (or the
  /// entity vanished in a rescan — the overview then shows again).
  Widget? _resolveOpenedCollection(
    List<Album> albums,
    List<Artist> artists,
    List<
      ({String name, String path, int count, IconData icon, List<Song> songs})
    >
    folderEntries,
  ) {
    final opened = controller.openedCollection;
    if (opened == null) return null;
    switch (opened.kind) {
      case 'album':
        for (final album in albums) {
          if ('${album.artist}\t${album.title}' == opened.key) {
            final playlist = Playlist(
              id: album.title,
              title: album.title,
              description: '',
              songs: album.songs,
            );
            return _CollectionDetail(
              controller: controller,
              eyebrow: 'ALBUM',
              title: album.title,
              description: '${album.artist} · ${album.year}',
              cover: Artwork(
                spec: album.art,
                borderRadius: BorderRadius.circular(24),
              ),
              songs: album.songs,
              backLabel: 'Albums',
              onBack: controller.closeCollection,
              onPlay: () => controller.playPlaylist(playlist),
              onShuffle: () =>
                  controller.playPlaylist(playlist, shuffled: true),
            );
          }
        }
        return null;
      case 'artist':
        for (final artist in artists) {
          if (artist.name == opened.key) {
            final playlist = Playlist(
              id: artist.name,
              title: artist.name,
              description: '',
              songs: artist.songs,
            );
            return _CollectionDetail(
              controller: controller,
              eyebrow: 'ARTIST',
              title: artist.name,
              description: '${artist.songs.length} songs',
              cover: Artwork(
                spec: artist.art,
                borderRadius: BorderRadius.circular(999),
              ),
              songs: artist.songs,
              backLabel: 'Artists',
              onBack: controller.closeCollection,
              onPlay: () => controller.playPlaylist(playlist),
              onShuffle: () =>
                  controller.playPlaylist(playlist, shuffled: true),
            );
          }
        }
        return null;
      case 'folder':
        for (final entry in folderEntries) {
          if (entry.path == opened.key) {
            final playlist = Playlist(
              id: entry.name,
              title: entry.name,
              description: '',
              songs: entry.songs,
            );
            return _CollectionDetail(
              controller: controller,
              eyebrow: 'FOLDER',
              title: entry.name,
              description: entry.path,
              cover: _FolderCover(icon: entry.icon),
              songs: entry.songs,
              backLabel: 'Folders',
              onBack: controller.closeCollection,
              onPlay: () => controller.playPlaylist(playlist),
              onShuffle: () =>
                  controller.playPlaylist(playlist, shuffled: true),
            );
          }
        }
        return null;
      default:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active) return const SizedBox.shrink();
    final lark = context.lark;
    final artists = controller.allArtists;
    final albums = controller.allAlbums;
    final folderEntries = _folderEntries();
    final sortedSongs = _sortedSongs;

    final openedDetail = _resolveOpenedCollection(
      albums,
      artists,
      folderEntries,
    );
    if (openedDetail != null) return openedDetail;

    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PageHeader(
          eyebrow: 'YOUR LIBRARY',
          title: 'Music',
          subtitle:
              '${controller.allSongs.length} songs · ${albums.length} albums · ${artists.length} artists',
          actions: [
            LarkIconButton(
              icon: Icons.search_rounded,
              tooltip: 'Search (Ctrl F)',
              onTap: controller.openSearch,
            ),
            LarkIconButton(
              icon: Icons.refresh_rounded,
              tooltip: 'Rescan library',
              onTap: () async {
                await controller.scanLibraryFolders();
                if (!context.mounted) return;
                showLarkSnack(
                  context,
                  'Library is up to date · ${controller.allSongs.length} songs',
                  icon: Icons.check_circle_rounded,
                );
              },
            ),
            LarkButton(
              label: 'Play all',
              icon: Icons.play_arrow_rounded,
              height: 40,
              onPressed: () => controller.playPlaylist(
                Playlist(
                  id: 'all',
                  title: 'All songs',
                  description: '',
                  songs: sortedSongs,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        LayoutBuilder(
          builder: (context, constraints) {
            final tabButtons = [
              for (var i = 0; i < _tabs.length; i++)
                _TabButton(
                  label: _tabs[i],
                  count: switch (i) {
                    0 => controller.allSongs.length,
                    1 => albums.length,
                    2 => artists.length,
                    _ => folderEntries.length,
                  },
                  selected: _tab == i,
                  onTap: () => setState(() => _tab = i),
                ),
            ];
            final sortButton = _SortButton(
              value: _sorts[_sort],
              onSelected: (index) => setState(() => _sort = index),
              options: _sorts,
            );
            // Below ~620px the fixed tab cluster + sort button no longer
            // fit on one line (large counts widen the buttons); stack the
            // sort control under a wrapping tab row instead of overflowing.
            if (constraints.maxWidth < 620) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(spacing: 6, runSpacing: 8, children: tabButtons),
                  const SizedBox(height: 10),
                  Align(alignment: Alignment.centerRight, child: sortButton),
                ],
              );
            }
            return Row(
              children: [
                for (var i = 0; i < tabButtons.length; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  tabButtons[i],
                ],
                const Spacer(),
                sortButton,
              ],
            );
          },
        ),
        const SizedBox(height: 18),
        Container(height: 1, color: lark.hairline),
        const SizedBox(height: 18),
      ],
    );

    // Lazy slivers: only visible rows/cards are built, instead of building
    // the entire library up-front (shrinkWrap inside a scroll view).
    return Scrollbar(
      child: SilkyCustomScrollView(
        silkyConfig: silkyScrollConfig,
        key: const PageStorageKey('music-scroll'),
        // Pre-build rows/cards ahead of the viewport so fast scrolling
        // doesn't build artwork on the frame it becomes visible.
        scrollCacheExtent: const ScrollCacheExtent.pixels(600),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(34, 28, 34, 0),
            sliver: SliverToBoxAdapter(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1180),
                  child: header,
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
                sliver: switch (_tab) {
                  0 => _SongsTab(
                    key: const ValueKey('songs'),
                    controller: controller,
                    songs: sortedSongs,
                    sortLabel: _sorts[_sort],
                    onSort: () => _showSortMenu(context),
                  ),
                  1 => _AlbumsTab(
                    key: const ValueKey('albums'),
                    controller: controller,
                    albums: albums,
                    onOpen: (album) => controller.openCollection(
                      'album',
                      '${album.artist}\t${album.title}',
                    ),
                  ),
                  2 => _ArtistsTab(
                    key: const ValueKey('artists'),
                    controller: controller,
                    artists: artists,
                    onOpen: (artist) =>
                        controller.openCollection('artist', artist.name),
                  ),
                  _ => SliverToBoxAdapter(
                    child: _FoldersTab(
                      key: const ValueKey('folders'),
                      controller: controller,
                      folders: folderEntries,
                      onOpenFolder: (path) =>
                          controller.openCollection('folder', path),
                    ),
                  ),
                },
              );
            },
          ),
        ],
      ),
    );
  }

  Future<void> _showSortMenu(BuildContext context) async {
    final lark = context.lark;
    final selected = await showMenu<int>(
      context: context,
      position: RelativeRect.fromLTRB(1000, 220, 36, 0),
      color: lark.isDark ? const Color(0xFF1D3B2C) : lark.bgOverlay,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      items: [
        for (var i = 0; i < _sorts.length; i++)
          PopupMenuItem<int>(
            value: i,
            height: 42,
            child: Row(
              children: [
                Icon(
                  i == _sort ? Icons.check_rounded : Icons.sort_rounded,
                  size: 17,
                  color: i == _sort ? lark.brandContent : lark.contentSoft,
                ),
                const SizedBox(width: 10),
                Text(
                  'Sort by ${_sorts[i].toLowerCase()}',
                  style: TextStyle(fontSize: 12.5, color: lark.contentMain),
                ),
              ],
            ),
          ),
      ],
    );
    if (selected != null) setState(() => _sort = selected);
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final lark = context.lark;
    return HoverBuilder(
      builder: (context, hovered) => Material(
        color: Colors.transparent,
        child: InkWell(
          splashFactory: NoSplash.splashFactory,
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
            decoration: BoxDecoration(
              color: selected
                  ? lark.contentMain.withValues(alpha: 0.08)
                  : hovered
                  ? lark.contentMain.withValues(alpha: 0.04)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected ? lark.contentMain : lark.contentSoft,
                  ),
                ),
                const SizedBox(width: 7),
                Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w500,
                    color: selected ? lark.brandContent : lark.contentWeak,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SortButton extends StatelessWidget {
  const _SortButton({
    required this.value,
    required this.options,
    required this.onSelected,
  });

  final String value;
  final List<String> options;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final lark = context.lark;
    return PopupMenuButton<int>(
      tooltip: 'Sort by',
      position: PopupMenuPosition.under,
      onSelected: onSelected,
      color: lark.isDark ? const Color(0xFF1D3B2C) : lark.bgOverlay,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      itemBuilder: (context) => [
        for (var i = 0; i < options.length; i++)
          PopupMenuItem<int>(
            value: i,
            height: 42,
            child: Row(
              children: [
                Icon(
                  i == options.indexOf(value)
                      ? Icons.check_rounded
                      : Icons.sort_rounded,
                  size: 17,
                  color: i == options.indexOf(value)
                      ? lark.brandContent
                      : lark.contentSoft,
                ),
                const SizedBox(width: 10),
                Text(
                  'Sort by ${options[i].toLowerCase()}',
                  style: TextStyle(fontSize: 12.5, color: lark.contentMain),
                ),
              ],
            ),
          ),
      ],
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: lark.contentMain.withValues(alpha: 0.09)),
        ),
        child: Row(
          children: [
            Icon(Icons.sort_rounded, size: 16, color: lark.contentSoft),
            const SizedBox(width: 7),
            Text(
              value,
              style: TextStyle(fontSize: 11.5, color: lark.contentSoft),
            ),
            const SizedBox(width: 6),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 15,
              color: lark.contentWeak,
            ),
          ],
        ),
      ),
    );
  }
}

/// Placeholder shown inside a Music tab while its collection is empty.
class _EmptyTabState extends StatelessWidget {
  const _EmptyTabState({
    required this.controller,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final LarkController controller;
  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final lark = context.lark;
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 36, 0, 48),
      child: Center(
        child: Column(
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: lark.contentMain.withValues(alpha: 0.05),
              ),
              child: Icon(icon, size: 28, color: lark.contentWeak),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: lark.contentMain,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: lark.contentSoft),
            ),
            const SizedBox(height: 18),
            LarkButton(
              label: 'Add music folder',
              icon: Icons.folder_open_rounded,
              height: 40,
              onPressed: () => controller.goTo(3),
            ),
          ],
        ),
      ),
    );
  }
}

class _SongsTab extends StatelessWidget {
  const _SongsTab({
    super.key,
    required this.controller,
    required this.songs,
    required this.sortLabel,
    required this.onSort,
  });

  final LarkController controller;
  final List<Song> songs;
  final String sortLabel;
  final VoidCallback onSort;

  @override
  Widget build(BuildContext context) {
    final lark = context.lark;
    if (songs.isEmpty) {
      return SliverToBoxAdapter(
        child: _EmptyTabState(
          controller: controller,
          icon: Icons.music_off_rounded,
          title: 'No songs yet',
          subtitle:
              'Your library is empty. Add the folder your music lives in\n'
              'and Phoenix Player will index every supported audio file in it.',
        ),
      );
    }
    return SliverList.builder(
      itemCount: songs.length + 2,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Row(
            children: [
              Text(
                '${songs.length} songs',
                style: TextStyle(fontSize: 11.5, color: lark.contentWeak),
              ),
              const SizedBox(width: 10),
              Container(
                width: 3,
                height: 3,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: lark.contentWeak,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                formatLongDuration(controller.libraryTotalDuration),
                style: TextStyle(fontSize: 11.5, color: lark.contentWeak),
              ),
              const Spacer(),
              LarkIconButton(
                icon: Icons.shuffle_rounded,
                tooltip: 'Shuffle all',
                size: 36,
                onTap: () => controller.playPlaylist(
                  Playlist(
                    id: 'shuffle',
                    title: 'Shuffle',
                    description: '',
                    songs: songs,
                  ),
                  shuffled: true,
                ),
              ),
              const SizedBox(width: 2),
              Text(
                'Sorted by $sortLabel',
                style: TextStyle(fontSize: 11, color: lark.contentWeak),
              ),
            ],
          );
        }
        if (index == 1) {
          return const Padding(
            padding: EdgeInsets.only(top: 10),
            child: SongListHeader(),
          );
        }
        final i = index - 2;
        return SongRow(
          // Stable identity so recycled elements don't carry hover/current
          // state to a different song while scrolling/sorting.
          key: ValueKey(songs[i].id),
          song: songs[i],
          controller: controller,
          queue: songs,
          index: i,
          showIndex: true,
        );
      },
    );
  }
}

class _AlbumsTab extends StatelessWidget {
  const _AlbumsTab({
    super.key,
    required this.controller,
    required this.albums,
    required this.onOpen,
  });
  final LarkController controller;
  final List<Album> albums;
  final ValueChanged<Album> onOpen;

  @override
  Widget build(BuildContext context) {
    if (albums.isEmpty) {
      return SliverToBoxAdapter(
        child: _EmptyTabState(
          controller: controller,
          icon: Icons.album_rounded,
          title: 'No albums yet',
          subtitle: 'Albums appear here once a music folder is indexed.',
        ),
      );
    }
    return SliverGrid.builder(
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 196,
        mainAxisExtent: 228,
        crossAxisSpacing: 18,
        mainAxisSpacing: 20,
      ),
      itemCount: albums.length,
      itemBuilder: (context, index) => _AlbumGridCard(
        album: albums[index],
        controller: controller,
        onOpen: () => onOpen(albums[index]),
      ),
    );
  }
}

class _AlbumGridCard extends StatelessWidget {
  const _AlbumGridCard({
    required this.album,
    required this.controller,
    required this.onOpen,
  });
  final Album album;
  final LarkController controller;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final lark = context.lark;
    final playing = controller.current?.album == album.title;
    return HoverBuilder(
      builder: (context, hovered) => Material(
        color: Colors.transparent,
        child: InkWell(
          splashFactory: NoSplash.splashFactory,
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
          borderRadius: BorderRadius.circular(18),
          onTap: onOpen,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Artwork(
                      spec: album.art,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    if (hovered || playing)
                      Positioned(
                        right: 10,
                        bottom: 10,
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          splashFactory: NoSplash.splashFactory,
                          splashColor: Colors.transparent,
                          highlightColor: Colors.transparent,
                          hoverColor: Colors.transparent,
                          onTap: () => controller.playPlaylist(
                            Playlist(
                              id: album.title,
                              title: album.title,
                              description: '',
                              songs: album.songs,
                            ),
                          ),
                          child: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: lark.brandMain,
                            ),
                            child: Icon(
                              playing && controller.isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              size: 20,
                              color: lark.isDark
                                  ? const Color(0xFF072417)
                                  : Colors.white,
                            ),
                          ),
                        ),
                      ),
                    if (playing)
                      Positioned(
                        left: 10,
                        top: 10,
                        child: Container(
                          padding: const EdgeInsets.all(5),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.black.withValues(alpha: 0.5),
                          ),
                          child: EqBars(
                            playing: controller.isPlaying,
                            color: Colors.white,
                            size: 11,
                            strokeWidth: 1.8,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text(
                album.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: lark.contentMain,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${album.artist} · ${album.year}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10.5, color: lark.contentSoft),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ArtistsTab extends StatelessWidget {
  const _ArtistsTab({
    super.key,
    required this.controller,
    required this.artists,
    required this.onOpen,
  });
  final LarkController controller;
  final List<Artist> artists;
  final ValueChanged<Artist> onOpen;

  @override
  Widget build(BuildContext context) {
    if (artists.isEmpty) {
      return SliverToBoxAdapter(
        child: _EmptyTabState(
          controller: controller,
          icon: Icons.mic_rounded,
          title: 'No artists yet',
          subtitle: 'Artists appear here once a music folder is indexed.',
        ),
      );
    }
    return SliverGrid.builder(
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 172,
        mainAxisExtent: 206,
        crossAxisSpacing: 18,
        mainAxisSpacing: 18,
      ),
      itemCount: artists.length,
      itemBuilder: (context, index) => ArtistTile(
        artist: artists[index],
        controller: controller,
        onTap: () => onOpen(artists[index]),
      ),
    );
  }
}

class _FoldersTab extends StatelessWidget {
  const _FoldersTab({
    super.key,
    required this.controller,
    required this.folders,
    required this.onOpenFolder,
  });
  final LarkController controller;
  final List<
    ({String name, String path, int count, IconData icon, List<Song> songs})
  >
  folders;
  final ValueChanged<String> onOpenFolder;

  @override
  Widget build(BuildContext context) {
    final lark = context.lark;
    if (folders.isEmpty) {
      return _EmptyTabState(
        controller: controller,
        icon: Icons.folder_off_rounded,
        title: 'No folders added',
        subtitle: 'Pick the folder your music lives in on this PC.',
      );
    }
    return Column(
      children: [
        for (var i = 0; i < folders.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: HoverBuilder(
              builder: (context, hovered) => Material(
                color: Colors.transparent,
                child: InkWell(
                  splashFactory: NoSplash.splashFactory,
                  splashColor: Colors.transparent,
                  highlightColor: Colors.transparent,
                  hoverColor: Colors.transparent,
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => onOpenFolder(folders[i].path),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: hovered
                          ? lark.surfaceRaised
                          : lark.bgOverlay.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: lark.contentMain.withValues(alpha: 0.05),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: lark.brandContent.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            folders[i].icon,
                            color: lark.brandContent,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                folders[i].name,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: lark.contentMain,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '${folders[i].path} · ${folders[i].count} songs',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: lark.contentWeak,
                                ),
                              ),
                            ],
                          ),
                        ),
                        LarkIconButton(
                          icon: Icons.play_arrow_rounded,
                          tooltip: 'Play folder',
                          size: 36,
                          onTap: () => controller.playPlaylist(
                            Playlist(
                              id: folders[i].name,
                              title: folders[i].name,
                              description: '',
                              songs: folders[i].songs,
                            ),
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
    );
  }
}

/// Detail view for an opened album/artist/folder, mirroring the playlist
/// detail layout: back row, cover + info, Play/Shuffle actions, then the
/// lazy song list. Tapping a row plays it within this collection.
class _CollectionDetail extends StatelessWidget {
  const _CollectionDetail({
    required this.controller,
    required this.eyebrow,
    required this.title,
    required this.description,
    required this.cover,
    required this.songs,
    required this.backLabel,
    required this.onBack,
    required this.onPlay,
    required this.onShuffle,
  });

  final LarkController controller;
  final String eyebrow;
  final String title;
  final String description;
  final Widget cover;
  final List<Song> songs;
  final String backLabel;
  final VoidCallback onBack;
  final VoidCallback onPlay;
  final VoidCallback onShuffle;

  @override
  Widget build(BuildContext context) {
    final lark = context.lark;
    final total = songs.fold<Duration>(
      Duration.zero,
      (sum, s) => sum + s.duration,
    );
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: lark.brandContent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(100),
            border: Border.all(
              color: lark.brandContent.withValues(alpha: 0.25),
            ),
          ),
          child: Text(
            eyebrow,
            style: TextStyle(
              fontSize: 9.5,
              letterSpacing: 1.6,
              fontWeight: FontWeight.w700,
              color: lark.brandContent,
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 34,
            height: 1.05,
            fontFamily: kDisplayFont,
            color: lark.contentMain,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          description,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 13, color: lark.contentSoft),
        ),
        const SizedBox(height: 4),
        Text(
          '${songs.length} songs · ${formatLongDuration(total)}',
          style: TextStyle(fontSize: 11.5, color: lark.contentWeak),
        ),
      ],
    );

    return Scrollbar(
      child: SilkyCustomScrollView(
        silkyConfig: silkyScrollConfig,
        key: PageStorageKey('collection-$eyebrow-$title'),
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
                      Row(
                        children: [
                          LarkIconButton(
                            icon: Icons.arrow_back_rounded,
                            tooltip: backLabel,
                            onTap: onBack,
                          ),
                          const SizedBox(width: 10),
                          Text(
                            backLabel,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: lark.contentSoft,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final narrow = constraints.maxWidth < 760;
                          final coverBox = SizedBox(
                            width: narrow ? 170 : 208,
                            height: narrow ? 170 : 208,
                            child: cover,
                          );
                          return narrow
                              ? Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    coverBox,
                                    const SizedBox(height: 18),
                                    info,
                                  ],
                                )
                              : Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    coverBox,
                                    const SizedBox(width: 26),
                                    Expanded(child: info),
                                  ],
                                );
                        },
                      ),
                      const SizedBox(height: 24),
                      Row(
                        children: [
                          LarkButton(
                            label: 'Play all',
                            icon: Icons.play_arrow_rounded,
                            height: 44,
                            onPressed: songs.isEmpty ? null : onPlay,
                          ),
                          const SizedBox(width: 10),
                          LarkButton(
                            label: 'Shuffle',
                            icon: Icons.shuffle_rounded,
                            height: 44,
                            style: LarkButtonStyle.outline,
                            onPressed: songs.isEmpty ? null : onShuffle,
                          ),
                          const Spacer(),
                          Text(
                            formatLongDuration(total),
                            style: TextStyle(
                              fontSize: 11.5,
                              color: lark.contentWeak,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      Container(height: 1, color: lark.hairline),
                      const SizedBox(height: 10),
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
              if (songs.isEmpty) {
                return SliverPadding(
                  padding: EdgeInsets.fromLTRB(side, 24, side, 36),
                  sliver: SliverToBoxAdapter(
                    child: Text(
                      'No songs here yet.',
                      style: TextStyle(fontSize: 12, color: lark.contentWeak),
                    ),
                  ),
                );
              }
              return SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 0, side, 36),
                sliver: SliverList.builder(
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
                    );
                  },
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Gradient folder tile used as the folder detail cover.
class _FolderCover extends StatelessWidget {
  const _FolderCover({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final lark = context.lark;
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [lark.brandContent.withValues(alpha: 0.35), lark.brandBg],
          ),
        ),
        child: Icon(icon, size: 72, color: lark.brandContent),
      ),
    );
  }
}
