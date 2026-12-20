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

const _albumSortOptions = ['Title', 'Artist', 'Newest', 'Most songs'];
const _artistSortOptions = ['Name', 'Most songs', 'Most albums'];
const _folderSortOptions = ['Name', 'Most songs', 'Path'];

class MusicScreen extends StatefulWidget {
  const MusicScreen({super.key, required this.controller, this.active = true});

  final PhoenixController controller;

  /// False when mounted offscreen in the shell's IndexedStack: skip
  /// building content entirely (tab/sort state and scroll position are
  /// preserved by the framework/PageStorage).
  final bool active;

  @override
  State<MusicScreen> createState() => _MusicScreenState();
}

class _MusicScreenState extends State<MusicScreen> {
  int _tab = 0;

  // Per-section sort selections, restored from settings so each section
  // (tab and each detail kind) remembers its own last-used order.
  late int _sortSongs;
  late int _sortAlbums;
  late int _sortArtists;
  late int _sortFolders;
  late int _sortAlbumDetail;
  late int _sortArtistDetail;
  late int _sortFolderDetail;

  static const _tabs = ['Songs', 'Albums', 'Artists', 'Folders'];

  @override
  void initState() {
    super.initState();
    final settings = SettingsService.instance;
    int restored(String section, int count) {
      final v = settings.sortFor(section);
      return v >= 0 && v < count ? v : 0;
    }

    _sortSongs = restored('songs', kSongSortOptions.length);
    _sortAlbums = restored('albums', _albumSortOptions.length);
    _sortArtists = restored('artists', _artistSortOptions.length);
    _sortFolders = restored('folders', _folderSortOptions.length);
    _sortAlbumDetail = restored('album_detail', kSongSortOptions.length);
    _sortArtistDetail = restored('artist_detail', kSongSortOptions.length);
    _sortFolderDetail = restored('folder_detail', kSongSortOptions.length);
  }

  void _saveSort(String section, int index) {
    SettingsService.instance.setSortFor(section, index);
  }

  PhoenixController get controller => widget.controller;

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
        _sortedCacheSort == _sortSongs &&
        identical(_sortedCacheSource, source)) {
      return cached;
    }
    final sorted = sortSongsBy(source, _sortSongs);
    _sortedCacheSort = _sortSongs;
    _sortedCacheSource = source;
    return _sortedCache = sorted;
  }

  List<Album>? _sortedAlbumsCache;
  int _sortedAlbumsCacheSort = -1;
  List<Album>? _sortedAlbumsSource;

  List<Album> get _sortedAlbums {
    final source = controller.allAlbums;
    final cached = _sortedAlbumsCache;
    if (cached != null &&
        _sortedAlbumsCacheSort == _sortAlbums &&
        identical(_sortedAlbumsSource, source)) {
      return cached;
    }
    final albums = List.of(source);
    switch (_sortAlbums) {
      case 1:
        albums.sort((a, b) {
          final byArtist = a.artist.compareTo(b.artist);
          return byArtist != 0 ? byArtist : a.title.compareTo(b.title);
        });
      case 2:
        albums.sort((a, b) {
          final byYear = b.year.compareTo(a.year);
          return byYear != 0 ? byYear : a.title.compareTo(b.title);
        });
      case 3:
        albums.sort((a, b) {
          final byCount = b.songs.length.compareTo(a.songs.length);
          return byCount != 0 ? byCount : a.title.compareTo(b.title);
        });
      default:
        albums.sort((a, b) => a.title.compareTo(b.title));
    }
    _sortedAlbumsCacheSort = _sortAlbums;
    _sortedAlbumsSource = source;
    return _sortedAlbumsCache = List.unmodifiable(albums);
  }

  List<Artist>? _sortedArtistsCache;
  int _sortedArtistsCacheSort = -1;
  List<Artist>? _sortedArtistsSource;

  List<Artist> get _sortedArtists {
    final source = controller.allArtists;
    final cached = _sortedArtistsCache;
    if (cached != null &&
        _sortedArtistsCacheSort == _sortArtists &&
        identical(_sortedArtistsSource, source)) {
      return cached;
    }
    final artists = List.of(source);
    switch (_sortArtists) {
      case 1:
        artists.sort((a, b) {
          final bySongs = b.songs.length.compareTo(a.songs.length);
          return bySongs != 0 ? bySongs : a.name.compareTo(b.name);
        });
      case 2:
        final albumCounts = {
          for (final a in artists)
            a.name: a.songs.map((s) => s.album).toSet().length,
        };
        artists.sort((a, b) {
          final byAlbums = (albumCounts[b.name] ?? 0).compareTo(
            albumCounts[a.name] ?? 0,
          );
          return byAlbums != 0 ? byAlbums : a.name.compareTo(b.name);
        });
      default:
        artists.sort((a, b) => a.name.compareTo(b.name));
    }
    _sortedArtistsCacheSort = _sortArtists;
    _sortedArtistsSource = source;
    return _sortedArtistsCache = List.unmodifiable(artists);
  }

  List<({String name, String path, int count, IconData icon, List<Song> songs})>
  _sortedFolders(
    List<
      ({String name, String path, int count, IconData icon, List<Song> songs})
    >
    entries,
  ) {
    final sorted = List.of(entries);
    switch (_sortFolders) {
      case 1:
        sorted.sort((a, b) => b.count.compareTo(a.count));
      case 2:
        sorted.sort((a, b) => a.path.compareTo(b.path));
      default:
        sorted.sort((a, b) => a.name.compareTo(b.name));
    }
    return sorted;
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
            final sorted = sortSongsBy(album.songs, _sortAlbumDetail);
            final playlist = Playlist(
              id: album.title,
              title: album.title,
              description: '',
              songs: sorted,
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
              songs: sorted,
              backLabel: 'Albums',
              onBack: controller.closeCollection,
              onPlay: () => controller.playPlaylist(playlist),
              onShuffle: () =>
                  controller.playPlaylist(playlist, shuffled: true),
              sortLabel: kSongSortOptions[_sortAlbumDetail],
              onSortSelected: (i) {
                setState(() => _sortAlbumDetail = i);
                _saveSort('album_detail', i);
              },
            );
          }
        }
        return null;
      case 'artist':
        for (final artist in artists) {
          if (artist.name == opened.key) {
            final sorted = sortSongsBy(artist.songs, _sortArtistDetail);
            final playlist = Playlist(
              id: artist.name,
              title: artist.name,
              description: '',
              songs: sorted,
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
              songs: sorted,
              backLabel: 'Artists',
              onBack: controller.closeCollection,
              onPlay: () => controller.playPlaylist(playlist),
              onShuffle: () =>
                  controller.playPlaylist(playlist, shuffled: true),
              sortLabel: kSongSortOptions[_sortArtistDetail],
              onSortSelected: (i) {
                setState(() => _sortArtistDetail = i);
                _saveSort('artist_detail', i);
              },
            );
          }
        }
        return null;
      case 'folder':
        for (final entry in folderEntries) {
          if (entry.path == opened.key) {
            final sorted = sortSongsBy(entry.songs, _sortFolderDetail);
            final playlist = Playlist(
              id: entry.name,
              title: entry.name,
              description: '',
              songs: sorted,
            );
            return _CollectionDetail(
              controller: controller,
              eyebrow: 'FOLDER',
              title: entry.name,
              description: entry.path,
              cover: _FolderCover(icon: entry.icon),
              songs: sorted,
              backLabel: 'Folders',
              onBack: controller.closeCollection,
              onPlay: () => controller.playPlaylist(playlist),
              onShuffle: () =>
                  controller.playPlaylist(playlist, shuffled: true),
              sortLabel: kSongSortOptions[_sortFolderDetail],
              onSortSelected: (i) {
                setState(() => _sortFolderDetail = i);
                _saveSort('folder_detail', i);
              },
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
    final phoenix = context.phoenix;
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
            PhoenixIconButton(
              icon: Icons.search_rounded,
              tooltip: 'Search (Ctrl F)',
              onTap: controller.openSearch,
            ),
            PhoenixIconButton(
              icon: Icons.refresh_rounded,
              tooltip: 'Rescan library',
              onTap: () async {
                await controller.scanLibraryFolders();
                if (!context.mounted) return;
                showPhoenixSnack(
                  context,
                  'Library is up to date · ${controller.allSongs.length} songs',
                  icon: Icons.check_circle_rounded,
                );
              },
            ),
            PhoenixButton(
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
            // The header sort control always edits the ACTIVE tab's own
            // sort preference (each section remembers independently).
            final (sortOptions, sortValue, onSortPick) = switch (_tab) {
              1 => (
                _albumSortOptions,
                _sortAlbums,
                (int i) {
                  setState(() => _sortAlbums = i);
                  _saveSort('albums', i);
                },
              ),
              2 => (
                _artistSortOptions,
                _sortArtists,
                (int i) {
                  setState(() => _sortArtists = i);
                  _saveSort('artists', i);
                },
              ),
              3 => (
                _folderSortOptions,
                _sortFolders,
                (int i) {
                  setState(() => _sortFolders = i);
                  _saveSort('folders', i);
                },
              ),
              _ => (
                kSongSortOptions,
                _sortSongs,
                (int i) {
                  setState(() => _sortSongs = i);
                  _saveSort('songs', i);
                },
              ),
            };
            final sortButton = SortButton(
              value: sortOptions[sortValue.clamp(0, sortOptions.length - 1)],
              options: sortOptions,
              onSelected: onSortPick,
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
        Container(height: 1, color: phoenix.hairline),
        const SizedBox(height: 18),
      ],
    );

    // Lazy slivers: only visible rows/cards are built, instead of building
    // the entire library up-front (shrinkWrap inside a scroll view).
    return ControlledScrollbar(
      child: (scrollController) => SilkyCustomScrollView(
        controller: scrollController,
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
                    sortLabel: kSongSortOptions[_sortSongs],
                  ),
                  1 => _AlbumsTab(
                    key: const ValueKey('albums'),
                    controller: controller,
                    albums: _sortedAlbums,
                    onOpen: (album) => controller.openCollection(
                      'album',
                      '${album.artist}\t${album.title}',
                    ),
                  ),
                  2 => _ArtistsTab(
                    key: const ValueKey('artists'),
                    controller: controller,
                    artists: _sortedArtists,
                    onOpen: (artist) =>
                        controller.openCollection('artist', artist.name),
                  ),
                  _ => SliverToBoxAdapter(
                    child: _FoldersTab(
                      key: const ValueKey('folders'),
                      controller: controller,
                      folders: _sortedFolders(folderEntries),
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
    final phoenix = context.phoenix;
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
                  ? phoenix.contentMain.withValues(alpha: 0.08)
                  : hovered
                  ? phoenix.contentMain.withValues(alpha: 0.04)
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
                    color: selected ? phoenix.contentMain : phoenix.contentSoft,
                  ),
                ),
                const SizedBox(width: 7),
                Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w500,
                    color: selected
                        ? phoenix.brandContent
                        : phoenix.contentWeak,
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

/// Placeholder shown inside a Music tab while its collection is empty.
class _EmptyTabState extends StatelessWidget {
  const _EmptyTabState({
    required this.controller,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final PhoenixController controller;
  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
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
                color: phoenix.contentMain.withValues(alpha: 0.05),
              ),
              child: Icon(icon, size: 28, color: phoenix.contentWeak),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: phoenix.contentMain,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: phoenix.contentSoft),
            ),
            const SizedBox(height: 18),
            PhoenixButton(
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
  });

  final PhoenixController controller;
  final List<Song> songs;
  final String sortLabel;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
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
                style: TextStyle(fontSize: 11.5, color: phoenix.contentWeak),
              ),
              const SizedBox(width: 10),
              Container(
                width: 3,
                height: 3,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: phoenix.contentWeak,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                formatLongDuration(controller.libraryTotalDuration),
                style: TextStyle(fontSize: 11.5, color: phoenix.contentWeak),
              ),
              const Spacer(),
              PhoenixIconButton(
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
                style: TextStyle(fontSize: 11, color: phoenix.contentWeak),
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
  final PhoenixController controller;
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
  final PhoenixController controller;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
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
                          hoverColor: phoenix.brandContent.withValues(
                            alpha: 0.14,
                          ),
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
                              color: phoenix.brandMain,
                            ),
                            child: Icon(
                              playing && controller.isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              size: 20,
                              color: phoenix.isDark
                                  ? phoenix.bgMain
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
                  color: phoenix.contentMain,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${album.artist} · ${album.year}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10.5, color: phoenix.contentSoft),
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
  final PhoenixController controller;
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
  final PhoenixController controller;
  final List<
    ({String name, String path, int count, IconData icon, List<Song> songs})
  >
  folders;
  final ValueChanged<String> onOpenFolder;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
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
                          ? phoenix.surfaceRaised
                          : phoenix.bgOverlay.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: phoenix.contentMain.withValues(alpha: 0.05),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: phoenix.brandContent.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            folders[i].icon,
                            color: phoenix.brandContent,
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
                                  color: phoenix.contentMain,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '${folders[i].path} · ${folders[i].count} songs',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: phoenix.contentWeak,
                                ),
                              ),
                            ],
                          ),
                        ),
                        PhoenixIconButton(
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
    this.sortLabel,
    this.onSortSelected,
  });

  final PhoenixController controller;
  final String eyebrow;
  final String title;
  final String description;
  final Widget cover;
  final List<Song> songs;
  final String backLabel;
  final VoidCallback onBack;
  final VoidCallback onPlay;
  final VoidCallback onShuffle;

  /// When non-null, a sort button for this detail's own remembered
  /// song order is shown in the actions row.
  final String? sortLabel;
  final ValueChanged<int>? onSortSelected;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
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
            color: phoenix.brandContent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(100),
            border: Border.all(
              color: phoenix.brandContent.withValues(alpha: 0.25),
            ),
          ),
          child: Text(
            eyebrow,
            style: TextStyle(
              fontSize: 9.5,
              letterSpacing: 1.6,
              fontWeight: FontWeight.w700,
              color: phoenix.brandContent,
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
            color: phoenix.contentMain,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          description,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 13, color: phoenix.contentSoft),
        ),
        const SizedBox(height: 4),
        Text(
          '${songs.length} songs · ${formatLongDuration(total)}',
          style: TextStyle(fontSize: 11.5, color: phoenix.contentWeak),
        ),
      ],
    );

    return ControlledScrollbar(
      child: (scrollController) => SilkyCustomScrollView(
        controller: scrollController,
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
                          PhoenixIconButton(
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
                              color: phoenix.contentSoft,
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
                          PhoenixButton(
                            label: 'Play all',
                            icon: Icons.play_arrow_rounded,
                            height: 44,
                            onPressed: songs.isEmpty ? null : onPlay,
                          ),
                          const SizedBox(width: 10),
                          PhoenixButton(
                            label: 'Shuffle',
                            icon: Icons.shuffle_rounded,
                            height: 44,
                            style: PhoenixButtonStyle.outline,
                            onPressed: songs.isEmpty ? null : onShuffle,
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
                          Text(
                            formatLongDuration(total),
                            style: TextStyle(
                              fontSize: 11.5,
                              color: phoenix.contentWeak,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      Container(height: 1, color: phoenix.hairline),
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
                      style: TextStyle(
                        fontSize: 12,
                        color: phoenix.contentWeak,
                      ),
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
    final phoenix = context.phoenix;
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              phoenix.brandContent.withValues(alpha: 0.35),
              phoenix.brandBg,
            ],
          ),
        ),
        child: Icon(icon, size: 72, color: phoenix.brandContent),
      ),
    );
  }
}
