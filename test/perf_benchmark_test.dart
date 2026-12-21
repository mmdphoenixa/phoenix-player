// Performance benchmark (not a correctness test): measures how the app
// behaves with a large synthetic library so lag fixes can be prioritized
// by evidence.
//
// Run: flutter test test/perf_benchmark_test.dart
// Look for lines starting with "[PERF]".
//
// Methodology / caveats:
// * 4000 fake ScannedSongs (200 artists x 10 albums x 2 tracks) are fed
//   through a fake LibraryScanFn into a real PhoenixController via
//   addMusicFolder, under a real temp folder (no audio files needed,
//   same pattern as library_scan_test.dart / lyrics_panel_test.dart).
// * Timings are Stopwatch wall-clock around pumpWidget/pump/drag calls in
//   testWidgets. That covers Dart build + layout + paint *recording*
//   (incl. the Artwork picture-recording microtasks, which pumps flush),
//   but not real GPU rasterization, and it runs on the JIT test VM, so
//   absolute numbers will differ from a release build. Relative ranking
//   (cold vs warm, screen vs screen, getter vs getter) is the signal.
// * Each widget test uses a fresh controller + library so "cold" caches
//   (sorted songs, albums/artists grouping, folder filter) are cold.
//   Untimed warmups (tiny throwaway libraries) pre-compile the JIT code
//   paths so first-execution compilation is not charged to cold timings.
// * Screens are hosted in a bare Scaffold (the Material ancestor the real
//   shell provides), not the full app shell/sidebar/mini-player.

import 'dart:io';

// ignore_for_file: avoid_print

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:phoenix_player/data/library.dart';
import 'package:phoenix_player/main.dart';
import 'package:phoenix_player/screens/full_player.dart';
import 'package:phoenix_player/screens/home_screen.dart';
import 'package:phoenix_player/screens/music_screen.dart';
import 'package:phoenix_player/services/library_scanner.dart';
import 'package:phoenix_player/state/phoenix_controller.dart';
import 'package:phoenix_player/theme/phoenix_theme.dart';
import 'package:phoenix_player/widgets/artwork.dart';

const int kSongCount = 4000;
const int kArtistCount = 200;
const int kAlbumsPerArtist = 10; // -> 2000 albums, 2 tracks each.

String _ms(Duration d) => '${(d.inMicroseconds / 1000).toStringAsFixed(2)} ms';

Duration _avg(List<Duration> ds) => ds.isEmpty
    ? Duration.zero
    : Duration(
        microseconds:
            ds.fold<int>(0, (s, d) => s + d.inMicroseconds) ~/ ds.length,
      );

Duration _max(List<Duration> ds) => ds.isEmpty
    ? Duration.zero
    : ds.reduce((a, b) => a.inMicroseconds >= b.inMicroseconds ? a : b);

Duration _min(List<Duration> ds) => ds.isEmpty
    ? Duration.zero
    : ds.reduce((a, b) => a.inMicroseconds <= b.inMicroseconds ? a : b);

Duration _timedSync(void Function() body) {
  final sw = Stopwatch()..start();
  body();
  sw.stop();
  return sw.elapsed;
}

/// Fake scanner: returns [result] filtered to the requested folders.
class FakeScanner {
  FakeScanner(this.result);
  final List<ScannedSong> result;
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

/// Deterministic varied library: unique titles, 200 artists, 2000 albums,
/// varied durations and modified dates, all under [folder].
List<ScannedSong> buildScannedSongs(String folder, int count) {
  const words = [
    'Midnight',
    'Golden',
    'Velvet',
    'Slow',
    'Neon',
    'Paper',
    'Tidal',
    'Echo',
    'Sunday',
    'Afterhours',
    'Crimson',
    'Quiet',
    'Electric',
    'Scarlet',
    'Hollow',
    'Amber',
  ];
  String pathFor(int i) =>
      p.join(folder, 'song_${i.toString().padLeft(5, '0')}.mp3');
  return [
    for (var i = 0; i < count; i++)
      ScannedSong(
        id: pathFor(i),
        title:
            '${words[i % words.length]} ${words[(i * 7) % words.length]} '
            '${(i * 37) % 997} #$i',
        artist: 'Artist ${(i % kArtistCount).toString().padLeft(3, '0')}',
        album:
            'Album ${((i ~/ kArtistCount) % kAlbumsPerArtist).toString().padLeft(2, '0')}',
        duration: Duration(seconds: 95 + (i * 13) % 260),
        filePath: pathFor(i),
        fileSize: 3000000 + i * 1024,
        modifiedTime: DateTime(
          2024,
          1,
          1,
        ).add(Duration(days: (i * 3) % 700, hours: i % 23, minutes: i % 59)),
      ),
  ];
}

typedef _Setup = ({
  PhoenixController controller,
  Directory dir,
  Duration scanTime,
});

/// Real-async setup (temp dir + addMusicFolder) inside runAsync, following
/// lyrics_panel_test.dart. Also times the scan/sort/queue-sync itself.
Future<_Setup> _setUp(WidgetTester tester) async {
  final result = await tester.runAsync(() async {
    final dir = await Directory.systemTemp.createTemp('phoenix_perf_bench_');
    final fake = FakeScanner(buildScannedSongs(dir.path, kSongCount));
    final controller = PhoenixController(scanFn: fake.call);
    final sw = Stopwatch()..start();
    await controller.addMusicFolder(dir.path);
    sw.stop();
    return (controller: controller, dir: dir, scanTime: sw.elapsed);
  });
  final setup = result!;
  print(
    '[PERF] setup addMusicFolder (fake scan + sort + queue sync, '
    '$kSongCount songs): ${_ms(setup.scanTime)} '
    '(allSongs=${setup.controller.allSongs.length})',
  );
  return setup;
}

Future<void> _cleanup(
  WidgetTester tester,
  PhoenixController controller,
  Directory dir,
) async {
  try {
    await tester.pumpWidget(const SizedBox.shrink());
  } catch (_) {
    // Best-effort: still dispose below.
  }
  await tester.runAsync(() async {
    try {
      await controller.removeMusicFolder(dir.path);
    } catch (_) {
      // Best-effort cleanup (see lyrics_panel_test.dart).
    }
    try {
      controller.dispose();
    } catch (_) {}
    try {
      await dir.delete(recursive: true);
    } catch (_) {
      // A pending handle may hold the temp folder; leftovers are harmless.
    }
  });
}

ThemeData _theme() => buildPhoenixTheme(
  PhoenixPalette.resolve(PhoenixAccent.green, Brightness.dark),
  PhoenixAccent.green,
);

/// Untimed: pumps MusicScreen and HomeScreen once with a tiny library so
/// first-execution JIT compilation of widget/paint code is not charged to
/// the timed "cold" first-frame measurements (their data caches, keyed to
/// the big controller used later, are still cold).
Future<void> _warmUpWidgets(WidgetTester tester, ThemeData theme) async {
  final setup = await tester.runAsync(() async {
    final dir = await Directory.systemTemp.createTemp(
      'phoenix_perf_warmwidget_',
    );
    final fake = FakeScanner(buildScannedSongs(dir.path, 36));
    final controller = PhoenixController(scanFn: fake.call);
    await controller.addMusicFolder(dir.path);
    return (controller: controller, dir: dir);
  });
  if (setup == null) return;
  try {
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(body: MusicScreen(controller: setup.controller)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump();
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          body: HomeScreen(
            controller: setup.controller,
            onEqualizer: () {},
            onSleepTimer: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump();
  } finally {
    await _cleanup(tester, setup.controller, setup.dir);
  }
}

/// Untimed-setup micro-bench: time mounting+pumping ONE fresh Artwork at
/// song-row size (46px). Artwork always records its picture at 512x512
/// (see artwork.dart), so this isolates that per-row recording cost.
Future<void> _benchSingleArtwork(WidgetTester tester, ThemeData theme) async {
  const specs = [artNightBloom, artGoldenHour, artDailyMix];
  final times = <Duration>[];
  for (final spec in specs) {
    // Fresh State per sample, like a newly entering row.
    await tester.pumpWidget(const SizedBox.shrink());
    final sw = Stopwatch()..start();
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          body: Center(
            child: SizedBox(width: 46, height: 46, child: Artwork(spec: spec)),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump();
    sw.stop();
    times.add(sw.elapsed);
  }
  print(
    '[PERF] single fresh Artwork at 46px (512px recording) '
    'avg=${_ms(_avg(times))} max=${_ms(_max(times))} '
    'samples=[${times.map(_ms).join(', ')}]',
  );
}

void _setDesktopSize(WidgetTester tester) {
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Exercises the sort/grouping code paths on a throwaway tiny controller
/// so first-execution JIT compilation is not charged to the "cold" getter
/// timings below (data caches of the real controller stay cold).
Future<void> _warmUpJit() async {
  Directory? dir;
  PhoenixController? controller;
  try {
    dir = await Directory.systemTemp.createTemp('phoenix_perf_warmup_');
    final songs = buildScannedSongs(dir.path, 24);
    controller = PhoenixController(scanFn: (_) async => songs);
    await controller.addMusicFolder(dir.path);
    controller.allAlbums;
    controller.allArtists;
    controller.recentlyAdded;
    controller.localSongsInFolder(dir.path);
    controller.mostPlayedPlaylist;
    controller.smartPlaylists;
    // ignore: avoid_single_cascade_in_expression_statements
    List.of(controller.allSongs)..sort((a, b) => a.title.compareTo(b.title));
    controller.allSongs.fold(Duration.zero, (sum, s) => sum + s.duration);
  } catch (_) {
    // Warmup is best-effort; timings are still reported either way.
  } finally {
    try {
      if (controller != null && dir != null) {
        await controller.removeMusicFolder(dir.path);
      }
    } catch (_) {}
    try {
      controller?.dispose();
    } catch (_) {}
    try {
      await dir?.delete(recursive: true);
    } catch (_) {}
  }
}

void main() {
  // -------------------------------------------------------------------------
  // Raw CPU costs, no widgets: cold derived collections / sorts / folds.
  // -------------------------------------------------------------------------
  test('PERF raw derived collections and sorts (no widgets)', () async {
    Directory? dir;
    PhoenixController? controller;
    try {
      await _warmUpJit();
      dir = await Directory.systemTemp.createTemp('phoenix_perf_raw_');
      final fake = FakeScanner(buildScannedSongs(dir.path, kSongCount));
      controller = PhoenixController(scanFn: fake.call);

      final swScan = Stopwatch()..start();
      await controller.addMusicFolder(dir.path);
      swScan.stop();
      print(
        '[PERF] raw addMusicFolder+scanLibraryFolders: ${_ms(swScan.elapsed)} '
        'allSongs=${controller.allSongs.length}',
      );
      expect(controller.allSongs.length, kSongCount);

      // Each getter below is COLD on first access (scan invalidated caches),
      // except allSongs which the queue sync already warmed.
      late int n;
      print(
        '[PERF] raw cold allAlbums (grouping): '
        '${_ms(_timedSync(() => n = controller!.allAlbums.length))} (count=$n)',
      );
      print(
        '[PERF] raw cold allArtists (grouping): '
        '${_ms(_timedSync(() => n = controller!.allArtists.length))} (count=$n)',
      );
      print(
        '[PERF] raw cold recentlyAdded (sort copy by date, take 6): '
        '${_ms(_timedSync(() => n = controller!.recentlyAdded.length))} (count=$n)',
      );
      print(
        '[PERF] raw cold localSongsInFolder (filter): '
        '${_ms(_timedSync(() => n = controller!.localSongsInFolder(dir!.path).length))} (count=$n)',
      );
      print(
        '[PERF] raw cold mostPlayedPlaylist (sort copy by plays): '
        '${_ms(_timedSync(() => n = controller!.mostPlayedPlaylist.songs.length))} (count=$n)',
      );
      print(
        '[PERF] raw cold smartPlaylists (recent+most+favorites): '
        '${_ms(_timedSync(() => n = controller!.smartPlaylists.length))} (count=$n)',
      );

      // The sorts MusicScreen performs on a cold _sortedSongs.
      print(
        '[PERF] raw sort copy by title (MusicScreen default): '
        '${_ms(_timedSync(() => n = (List.of(controller!.allSongs)..sort((a, b) => a.title.compareTo(b.title))).length))} (count=$n)',
      );
      print(
        '[PERF] raw sort copy by artist: '
        '${_ms(_timedSync(() => n = (List.of(controller!.allSongs)..sort((a, b) => a.artist.compareTo(b.artist))).length))} (count=$n)',
      );
      print(
        '[PERF] raw sort copy by album: '
        '${_ms(_timedSync(() => n = (List.of(controller!.allSongs)..sort((a, b) => a.album.compareTo(b.album))).length))} (count=$n)',
      );
      print(
        '[PERF] raw sort copy by duration: '
        '${_ms(_timedSync(() => n = (List.of(controller!.allSongs)..sort((a, b) => a.duration.compareTo(b.duration))).length))} (count=$n)',
      );
      print(
        '[PERF] raw sort copy by date added: '
        '${_ms(_timedSync(() => n = (List.of(controller!.allSongs)..sort((a, b) => (b.addedAt ?? DateTime(0)).compareTo(a.addedAt ?? DateTime(0)))).length))} (count=$n)',
      );

      // Warm re-access should be ~free if caching works.
      print(
        '[PERF] raw WARM allAlbums re-access: '
        '${_ms(_timedSync(() => n = controller!.allAlbums.length))} (count=$n)',
      );
      print(
        '[PERF] raw WARM allArtists re-access: '
        '${_ms(_timedSync(() => n = controller!.allArtists.length))} (count=$n)',
      );

      // The header row in _SongsTab folds all durations on every build of
      // that row; time 200 iterations and divide.
      var foldSink = Duration.zero;
      final swFold = Stopwatch()..start();
      for (var i = 0; i < 200; i++) {
        foldSink += controller.allSongs.fold(
          Duration.zero,
          (sum, s) => sum + s.duration,
        );
      }
      swFold.stop();
      print(
        '[PERF] raw fold(all durations) per iteration: '
        '${_ms(Duration(microseconds: swFold.elapsed.inMicroseconds ~/ 200))} '
        '(sink=$foldSink)',
      );

      // Whole "one MusicScreen build's data prep" cold estimate: grouping
      // already measured above; here just the title sort + fold.
      expect(controller.allAlbums.length, kArtistCount * kAlbumsPerArtist);
      expect(controller.allArtists.length, kArtistCount);
    } finally {
      try {
        if (controller != null && dir != null) {
          await controller.removeMusicFolder(dir.path);
        }
      } catch (_) {}
      try {
        controller?.dispose();
      } catch (_) {}
      try {
        await dir?.delete(recursive: true);
      } catch (_) {}
    }
  });

  // -------------------------------------------------------------------------
  // MusicScreen: cold first frame, warm re-pump, Albums/Artists tabs, scroll.
  // -------------------------------------------------------------------------
  testWidgets('PERF MusicScreen first frame, tabs and scroll', (tester) async {
    _setDesktopSize(tester);
    final setup = await _setUp(tester);
    final controller = setup.controller;
    expect(controller.allSongs.length, kSongCount);
    final theme = _theme();

    // Warmup (untimed): first MaterialApp pump in this process pays
    // one-time engine/theme/JIT costs that are not library-size related,
    // and small-library pumps JIT-warm the widget/paint code paths.
    await tester.pumpWidget(
      MaterialApp(theme: theme, home: const SizedBox.shrink()),
    );
    await tester.pump();
    await _warmUpWidgets(tester, theme);
    await _benchSingleArtwork(tester, theme);

    try {
      // Cold first frame: sorted-songs, albums/artists grouping and the
      // folder filter all run inside MusicScreen.build on first pump;
      // artwork picture recordings run as microtasks flushed by pumps.
      final swFirst = Stopwatch()..start();
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          // Scaffold provides the Material ancestor the real shell has;
          // without it InkWells/PopupMenuButtons throw in a bare harness.
          home: Scaffold(body: MusicScreen(controller: controller)),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump();
      swFirst.stop();
      print(
        '[PERF] MusicScreen COLD first frame '
        '(pumpWidget + 3 pumps): ${_ms(swFirst.elapsed)}',
      );
      expect(find.byType(CustomScrollView), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Warm re-pump: same widget tree, all data caches warm, artwork
      // specs unchanged (no re-recording). Isolates rebuild/layout/paint.
      final swWarm = Stopwatch()..start();
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(body: MusicScreen(controller: controller)),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump();
      swWarm.stop();
      print(
        '[PERF] MusicScreen WARM re-pump (caches warm): '
        '${_ms(swWarm.elapsed)}',
      );
      expect(tester.takeException(), isNull);

      // Albums tab: first build of the lazy album grid (visible cards +
      // their Artwork recordings), with the full album list already cached.
      final swAlbums = Stopwatch()..start();
      await tester.tap(find.text('Albums').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump();
      swAlbums.stop();
      print(
        '[PERF] MusicScreen Albums tab switch + pumps '
        '(cold grid/artwork): ${_ms(swAlbums.elapsed)}',
      );
      expect(tester.takeException(), isNull);

      // Artists tab: same idea (header is still at the top; no scroll yet
      // in this test before the tab taps).
      final swArtists = Stopwatch()..start();
      await tester.tap(find.text('Artists').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump();
      swArtists.stop();
      print(
        '[PERF] MusicScreen Artists tab switch + pumps '
        '(cold grid/artwork): ${_ms(swArtists.elapsed)}',
      );
      expect(tester.takeException(), isNull);

      // Back to Songs (still untimed setup for the scroll bench).
      await tester.tap(find.text('Songs').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump();
      expect(find.byType(CustomScrollView), findsOneWidget);

      // Scroll bench: each drag moves -600px (~9 rows of 66px), forcing
      // new SongRows (and their Artwork recordings) to build. The per-drag
      // wall time = drag gesture handling + 3 pumps.
      const dragCount = 12;
      final dragTimes = <Duration>[];
      for (var i = 0; i < dragCount; i++) {
        final sw = Stopwatch()..start();
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        await tester.pump();
        sw.stop();
        dragTimes.add(sw.elapsed);
        print(
          '[PERF] MusicScreen songs drag ${i + 1}/$dragCount '
          '(tester.drag -600px, incl. its internal frames, + 3 pumps): '
          '${_ms(sw.elapsed)}',
        );
      }
      print(
        '[PERF] MusicScreen songs drag avg=${_ms(_avg(dragTimes))} '
        'min=${_ms(_min(dragTimes))} max=${_ms(_max(dragTimes))} '
        'total=${_ms(Duration(microseconds: dragTimes.fold<int>(0, (s, d) => s + d.inMicroseconds)))} '
        'over $dragCount drags',
      );
      expect(tester.takeException(), isNull);
    } finally {
      await _cleanup(tester, controller, setup.dir);
    }
  });

  // -------------------------------------------------------------------------
  // HomeScreen: cold first frame + a few drags (content is finite height).
  // -------------------------------------------------------------------------
  testWidgets('PERF HomeScreen first frame and scroll', (tester) async {
    _setDesktopSize(tester);
    final setup = await _setUp(tester);
    final controller = setup.controller;
    expect(controller.allSongs.length, kSongCount);
    final theme = _theme();

    // Warmup (untimed), same rationale as the Music test.
    await tester.pumpWidget(
      MaterialApp(theme: theme, home: const SizedBox.shrink()),
    );
    await tester.pump();
    await _warmUpWidgets(tester, theme);

    Widget home() => MaterialApp(
      theme: theme,
      // Scaffold: see Music test (Material ancestor for InkWells).
      home: Scaffold(
        body: HomeScreen(
          controller: controller,
          onEqualizer: () {},
          onSleepTimer: () {},
        ),
      ),
    );

    try {
      final swFirst = Stopwatch()..start();
      await tester.pumpWidget(home());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump();
      swFirst.stop();
      print(
        '[PERF] HomeScreen COLD first frame '
        '(pumpWidget + 3 pumps): ${_ms(swFirst.elapsed)}',
      );
      expect(find.byType(SingleChildScrollView), findsOneWidget);
      expect(tester.takeException(), isNull);

      final swWarm = Stopwatch()..start();
      await tester.pumpWidget(home());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump();
      swWarm.stop();
      print(
        '[PERF] HomeScreen WARM re-pump (caches warm): '
        '${_ms(swWarm.elapsed)}',
      );
      expect(tester.takeException(), isNull);

      // Home content is a finite column (~2 viewports tall); drag until
      // the bottom and report each drag. Late drags past the end are
      // near-free and say so.
      const dragCount = 4;
      final dragTimes = <Duration>[];
      for (var i = 0; i < dragCount; i++) {
        final sw = Stopwatch()..start();
        await tester.drag(
          find.byType(SingleChildScrollView),
          const Offset(0, -400),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        await tester.pump();
        sw.stop();
        dragTimes.add(sw.elapsed);
        print(
          '[PERF] HomeScreen drag ${i + 1}/$dragCount '
          '(-400px + 3 pumps): ${_ms(sw.elapsed)}',
        );
      }
      print(
        '[PERF] HomeScreen drag avg=${_ms(_avg(dragTimes))} '
        'min=${_ms(_min(dragTimes))} max=${_ms(_max(dragTimes))} '
        'over $dragCount drags',
      );
      expect(tester.takeException(), isNull);
    } finally {
      await _cleanup(tester, controller, setup.dir);
    }
  });

  // -------------------------------------------------------------------------
  // Window resize: repeated view-size changes against the full PhoenixShell
  // (sidebar + title bar + IndexedStack screens + mini player). Each step
  // = size change + pump + pump(16ms); wall time ≈ the Dart-side frame
  // cost the resizing user feels (GPU surface resize is not modeled).
  // -------------------------------------------------------------------------
  testWidgets('PERF PhoenixShell resize frames', (tester) async {
    _setDesktopSize(tester);
    final setup = await _setUp(tester);
    final controller = setup.controller;
    expect(controller.allSongs.length, kSongCount);
    final theme = _theme();

    // Untimed warmups: JIT-warm shell widget paths on a throwaway tiny
    // controller, then mount the real shell once and settle.
    await tester.pumpWidget(
      MaterialApp(theme: theme, home: const SizedBox.shrink()),
    );
    await tester.pump();
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp(
        'phoenix_perf_shellwarm_',
      );
      final tiny = PhoenixController(
        scanFn: (_) async => buildScannedSongs(dir.path, 24),
      );
      await tiny.addMusicFolder(dir.path);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: PhoenixShell(controller: tiny),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      try {
        await tiny.removeMusicFolder(dir.path);
      } catch (_) {}
      tiny.dispose();
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    });

    try {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: PhoenixShell(controller: controller),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump();
      expect(tester.takeException(), isNull);

      const sizes = [
        Size(1200, 800),
        Size(1500, 950),
        Size(1100, 720),
        Size(1600, 1000),
        Size(1280, 720),
        Size(1450, 900),
        Size(1150, 760),
        Size(1550, 980),
      ];
      // Home page (navIndex 0) resize frames.
      final homeTimes = <Duration>[];
      for (final size in sizes) {
        final sw = Stopwatch()..start();
        tester.view.physicalSize = size;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        sw.stop();
        homeTimes.add(sw.elapsed);
      }
      print(
        '[PERF] PhoenixShell resize (Home) avg=${_ms(_avg(homeTimes))} '
        'max=${_ms(_max(homeTimes))} samples=[${homeTimes.map(_ms).join(', ')}]',
      );

      // Music page resize frames (4000-row lazy list).
      controller.goTo(1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final musicTimes = <Duration>[];
      for (final size in sizes) {
        final sw = Stopwatch()..start();
        tester.view.physicalSize = size;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        sw.stop();
        musicTimes.add(sw.elapsed);
      }
      print(
        '[PERF] PhoenixShell resize (Music) avg=${_ms(_avg(musicTimes))} '
        'max=${_ms(_max(musicTimes))} samples=[${musicTimes.map(_ms).join(', ')}]',
      );
      expect(tester.takeException(), isNull);
    } finally {
      await _cleanup(tester, controller, setup.dir);
    }
  });

  // -------------------------------------------------------------------------
  // FullPlayer: first frame + repeated position ticks (seek increments)
  // against the full-screen stage (ambient gradients, cover carousel,
  // progress + waveform). Timed like the other widget benches: Dart
  // build/layout/paint-recording cost in the JIT test VM, not GPU raster.
  // -------------------------------------------------------------------------
  testWidgets('PERF FullPlayer first frame and position ticks', (
    tester,
  ) async {
    _setDesktopSize(tester);
    final setup = await _setUp(tester);
    final controller = setup.controller;
    expect(controller.allSongs.length, kSongCount);
    final theme = _theme();

    Widget player() => MaterialApp(
      theme: theme,
      home: FullPlayer(
        controller: controller,
        onClose: () {},
        onEqualizer: () {},
        onSleepTimer: () {},
      ),
    );

    try {
      // Untimed warmup pump: JIT-warm FullPlayer code paths (the timed
      // first frame below is still the first frame for this tree).
      await tester.pumpWidget(player());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));

      final swFirst = Stopwatch()..start();
      await tester.pumpWidget(player());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump();
      swFirst.stop();
      print(
        '[PERF] FullPlayer first frame (warm JIT): ${_ms(swFirst.elapsed)}',
      );
      expect(tester.takeException(), isNull);

      // Position ticks: seek forward in 5s steps (position listeners
      // only, like the real 200ms poll), pumping frames in between.
      final tickTimes = <Duration>[];
      for (var i = 1; i <= 20; i++) {
        final sw = Stopwatch()..start();
        controller.seek(Duration(seconds: i * 5));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        sw.stop();
        tickTimes.add(sw.elapsed);
      }
      print(
        '[PERF] FullPlayer position-tick pump avg=${_ms(_avg(tickTimes))} '
        'max=${_ms(_max(tickTimes))} samples=[${tickTimes.map(_ms).join(', ')}]',
      );
      expect(tester.takeException(), isNull);
    } finally {
      await _cleanup(tester, controller, setup.dir);
    }
  });
}
