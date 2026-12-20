import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:phoenix_player/services/library_scanner.dart';
import 'package:phoenix_player/state/phoenix_controller.dart';

ScannedSong scanned(
  String filePath, {
  String artist = 'Local Artist',
  String album = 'Local Album',
  DateTime? modified,
  Uint8List? pictureBytes,
}) {
  final title = filePath.split(r'\').last.replaceAll('.mp3', '');
  return ScannedSong(
    id: filePath,
    title: title,
    artist: artist,
    album: album,
    duration: const Duration(minutes: 3),
    filePath: filePath,
    fileSize: 1024,
    modifiedTime: modified ?? DateTime(2026, 1, 1),
    pictureBytes: pictureBytes,
  );
}

/// Fake scanner: returns [result] filtered to the requested folders.
class FakeScanner {
  FakeScanner(this.result);
  List<ScannedSong> result;
  int calls = 0;

  Future<List<ScannedSong>> call(List<String> folders) async {
    calls++;
    final normalized = folders.map((f) => f.toLowerCase()).toList();
    return [
      for (final song in result)
        if (normalized.any((f) => song.filePath.toLowerCase().startsWith(f)))
          song,
    ];
  }
}

void main() {
  test('scanLibraryFolders is a no-op without configured folders', () async {
    final fake = FakeScanner([]);
    final controller = PhoenixController(scanFn: fake.call);
    addTearDown(controller.dispose);

    final songs = await controller.scanLibraryFolders();
    expect(songs, isEmpty);
    expect(fake.calls, 0);
    // No built-in catalogue: an unconfigured library is completely empty.
    expect(controller.allSongs, isEmpty);
    expect(controller.current, isNull);
    expect(controller.queue, isEmpty);
  });

  test('addMusicFolder scans, merges into library/queue and albums', () async {
    const folder = r'C:\PhoenixTestAlpha';
    final fake = FakeScanner([
      scanned(
        r'C:\PhoenixTestAlpha\Local Artist - Older.mp3',
        modified: DateTime(2025, 5, 1),
      ),
      scanned(
        r'C:\PhoenixTestAlpha\Local Artist - Newer.mp3',
        modified: DateTime(2026, 6, 1),
      ),
      // Duplicate path must be de-duplicated.
      scanned(r'C:\PhoenixTestAlpha\Local Artist - Newer.mp3'),
    ]);
    final controller = PhoenixController(scanFn: fake.call);
    addTearDown(controller.dispose);
    expect(controller.current, isNull);

    final added = await controller.addMusicFolder(folder);

    expect(added, 2);
    expect(controller.localSongCount, 2);
    expect(controller.allSongs.length, 2);
    // Scanned tracks carry their file path and date for lyrics/sorting.
    final newer = controller.localSongs.firstWhere(
      (s) => s.filePath!.endsWith('Newer.mp3'),
    );
    expect(newer.addedAt, DateTime(2026, 6, 1));
    // The queue is populated from the scan (sorted by artist/album/title).
    expect(controller.queue.length, 2);
    expect(controller.queue.any((s) => s.id == newer.id), isTrue);
    expect(controller.current?.id, newer.id);
    // Derived collections include the local album/artist.
    expect(controller.allAlbums.any((a) => a.title == 'Local Album'), isTrue);
    expect(controller.allArtists.any((a) => a.name == 'Local Artist'), isTrue);
    // Newest local file surfaces first in Recently added.
    expect(controller.recentlyAdded.first.id, newer.id);
    expect(controller.localSongsInFolder(folder.toLowerCase()), hasLength(2));
  });

  test('rescan replaces the local library and drops vanished tracks', () async {
    const folder = r'C:\PhoenixTestBeta';
    final fake = FakeScanner([
      scanned(r'C:\PhoenixTestBeta\one.mp3'),
      scanned(r'C:\PhoenixTestBeta\two.mp3'),
    ]);
    final controller = PhoenixController(scanFn: fake.call);
    addTearDown(controller.dispose);

    await controller.addMusicFolder(folder);
    expect(controller.localSongCount, 2);

    // The second file disappears from disk; a rescan must drop it.
    fake.result = [scanned(r'C:\PhoenixTestBeta\one.mp3')];
    await controller.scanLibraryFolders();

    expect(controller.localSongCount, 1);
    expect(
      controller.queue.any((s) => s.filePath?.endsWith('two.mp3') ?? false),
      isFalse,
    );
    expect(controller.queue.length, 1);
  });

  test('removeMusicFolder drops its tracks from library and queue', () async {
    const folder = r'C:\PhoenixTestGamma';
    final fake = FakeScanner([
      scanned(r'C:\PhoenixTestGamma\sub\deep.mp3'),
      scanned(r'C:\PhoenixTestGamma\song.mp3'),
    ]);
    final controller = PhoenixController(scanFn: fake.call);
    addTearDown(controller.dispose);

    await controller.addMusicFolder(folder);
    expect(controller.localSongCount, 2);

    await controller.removeMusicFolder(folder);

    expect(controller.localSongCount, 0);
    expect(controller.allSongs, isEmpty);
    expect(controller.queue, isEmpty);
    expect(controller.current, isNull);
    expect(controller.isScanningLibrary, isFalse);
  });

  test('derived collections are cached until the library changes', () async {
    const folder = r'C:\PhoenixTestDelta';
    final fake = FakeScanner([scanned(r'C:\PhoenixTestDelta\song.mp3')]);
    final controller = PhoenixController(scanFn: fake.call);
    addTearDown(controller.dispose);

    await controller.addMusicFolder(folder);

    // Repeated accesses return the very same cached instances (no re-scan,
    // re-group or re-sort of the whole library per build).
    expect(identical(controller.allSongs, controller.allSongs), isTrue);
    expect(identical(controller.allAlbums, controller.allAlbums), isTrue);
    expect(identical(controller.allArtists, controller.allArtists), isTrue);
    expect(
      identical(controller.recentlyAdded, controller.recentlyAdded),
      isTrue,
    );

    // Liking a song only invalidates favorites, not the library caches.
    final song = controller.allSongs.first;
    final songsBefore = controller.allSongs;
    controller.toggleLike(song);
    expect(identical(controller.allSongs, songsBefore), isTrue);
    expect(
      controller.favoritesPlaylist.songs.map((s) => s.id),
      contains(song.id),
    );
  });

  test('folder watcher rescans after filesystem events', () async {
    const folder = r'C:\PhoenixWatchTest';
    final events = StreamController<String>();
    addTearDown(events.close);
    final fake = FakeScanner([scanned(r'C:\PhoenixWatchTest\one.mp3')]);
    final controller = PhoenixController(
      scanFn: fake.call,
      watchFn: (_) => events.stream,
      libraryWatchDebounce: const Duration(milliseconds: 20),
    );
    addTearDown(controller.dispose);

    await controller.addMusicFolder(folder);
    expect(controller.isWatchingLibrary, isTrue);
    expect(controller.localSongCount, 1);

    // A new file appears on disk; the watcher must pick it up by itself.
    fake.result = [
      scanned(r'C:\PhoenixWatchTest\one.mp3'),
      scanned(r'C:\PhoenixWatchTest\two.mp3'),
    ];
    final callsBefore = fake.calls;
    events.add(r'C:\PhoenixWatchTest\two.mp3');
    await Future<void>.delayed(const Duration(milliseconds: 250));

    expect(fake.calls, greaterThan(callsBefore));
    expect(controller.localSongCount, 2);

    // Turning auto-scan off stops watching and ignores further events.
    controller.setAutoScan(false);
    expect(controller.isWatchingLibrary, isFalse);
    fake.result = [scanned(r'C:\PhoenixWatchTest\one.mp3')];
    final callsAfterStop = fake.calls;
    events.add(r'C:\PhoenixWatchTest\one.mp3');
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(fake.calls, callsAfterStop);
  });

  group('dedupeAlbumPictures (scanner memory bound)', () {
    test('shares one byte list across an album, others untouched', () {
      final coverA = Uint8List.fromList([1, 2, 3]);
      final coverADup = Uint8List.fromList([1, 2, 3]); // same bytes, own list
      final coverB = Uint8List.fromList([9, 9]);
      final songs = [
        scanned(r'C:\Music\a1.mp3', pictureBytes: coverA),
        scanned(r'C:\Music\a2.mp3', pictureBytes: coverADup),
        scanned(r'C:\Music\a3.mp3', pictureBytes: coverA),
        scanned(
          r'C:\Music\b1.mp3',
          artist: 'Other Artist',
          album: 'Other Album',
          pictureBytes: coverB,
        ),
        scanned(r'C:\Music\a4.mp3'), // no picture
      ];

      final result = LibraryScanner.dedupeAlbumPictures(songs);

      // Whole album now references the first track's list: one retained
      // copy instead of three.
      expect(identical(result[0].pictureBytes, coverA), isTrue);
      expect(identical(result[1].pictureBytes, coverA), isTrue);
      expect(identical(result[2].pictureBytes, coverA), isTrue);
      expect(identical(result[0], songs[0]), isTrue);
      expect(identical(result[2], songs[2]), isTrue);
      // Other album / picture-free tracks pass through identical.
      expect(identical(result[3], songs[3]), isTrue);
      expect(identical(result[3].pictureBytes, coverB), isTrue);
      expect(identical(result[4], songs[4]), isTrue);
      expect(result[4].pictureBytes, isNull);
      // Fields survive the copy.
      expect(result[1].id, songs[1].id);
      expect(result[1].title, songs[1].title);
      expect(result[1].filePath, songs[1].filePath);
    });

    test('returns the identical list when nothing is duplicated', () {
      final cover = Uint8List.fromList([7]);
      final songs = [
        scanned(r'C:\Music\a1.mp3', pictureBytes: cover),
        scanned(r'C:\Music\a2.mp3', pictureBytes: cover),
        scanned(r'C:\Music\a3.mp3'),
      ];
      final result = LibraryScanner.dedupeAlbumPictures(songs);
      expect(identical(result, songs), isTrue);
    });
  });
}
