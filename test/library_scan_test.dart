import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:phoenix_player/services/library_scanner.dart';
import 'package:phoenix_player/state/lark_controller.dart';

ScannedSong scanned(
  String filePath, {
  String artist = 'Local Artist',
  String album = 'Local Album',
  DateTime? modified,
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
    final controller = LarkController(scanFn: fake.call);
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
    const folder = r'C:\LarkTestAlpha';
    final fake = FakeScanner([
      scanned(
        r'C:\LarkTestAlpha\Local Artist - Older.mp3',
        modified: DateTime(2025, 5, 1),
      ),
      scanned(
        r'C:\LarkTestAlpha\Local Artist - Newer.mp3',
        modified: DateTime(2026, 6, 1),
      ),
      // Duplicate path must be de-duplicated.
      scanned(r'C:\LarkTestAlpha\Local Artist - Newer.mp3'),
    ]);
    final controller = LarkController(scanFn: fake.call);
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
    const folder = r'C:\LarkTestBeta';
    final fake = FakeScanner([
      scanned(r'C:\LarkTestBeta\one.mp3'),
      scanned(r'C:\LarkTestBeta\two.mp3'),
    ]);
    final controller = LarkController(scanFn: fake.call);
    addTearDown(controller.dispose);

    await controller.addMusicFolder(folder);
    expect(controller.localSongCount, 2);

    // The second file disappears from disk; a rescan must drop it.
    fake.result = [scanned(r'C:\LarkTestBeta\one.mp3')];
    await controller.scanLibraryFolders();

    expect(controller.localSongCount, 1);
    expect(
      controller.queue.any((s) => s.filePath?.endsWith('two.mp3') ?? false),
      isFalse,
    );
    expect(controller.queue.length, 1);
  });

  test('removeMusicFolder drops its tracks from library and queue', () async {
    const folder = r'C:\LarkTestGamma';
    final fake = FakeScanner([
      scanned(r'C:\LarkTestGamma\sub\deep.mp3'),
      scanned(r'C:\LarkTestGamma\song.mp3'),
    ]);
    final controller = LarkController(scanFn: fake.call);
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
    const folder = r'C:\LarkTestDelta';
    final fake = FakeScanner([scanned(r'C:\LarkTestDelta\song.mp3')]);
    final controller = LarkController(scanFn: fake.call);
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
    const folder = r'C:\LarkWatchTest';
    final events = StreamController<String>();
    addTearDown(events.close);
    final fake = FakeScanner([scanned(r'C:\LarkWatchTest\one.mp3')]);
    final controller = LarkController(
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
      scanned(r'C:\LarkWatchTest\one.mp3'),
      scanned(r'C:\LarkWatchTest\two.mp3'),
    ];
    final callsBefore = fake.calls;
    events.add(r'C:\LarkWatchTest\two.mp3');
    await Future<void>.delayed(const Duration(milliseconds: 250));

    expect(fake.calls, greaterThan(callsBefore));
    expect(controller.localSongCount, 2);

    // Turning auto-scan off stops watching and ignores further events.
    controller.setAutoScan(false);
    expect(controller.isWatchingLibrary, isFalse);
    fake.result = [scanned(r'C:\LarkWatchTest\one.mp3')];
    final callsAfterStop = fake.calls;
    events.add(r'C:\LarkWatchTest\one.mp3');
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(fake.calls, callsAfterStop);
  });
}
