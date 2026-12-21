import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:phoenix_player/screens/full_player.dart';
import 'package:phoenix_player/services/library_scanner.dart';
import 'package:phoenix_player/state/phoenix_controller.dart';
import 'package:phoenix_player/theme/phoenix_theme.dart';

/// Layout regression test for the full player at several window sizes.
///
/// Uses the same pattern as lyrics_panel_test.dart: a real temp folder with
/// dummy audio files plus a sidecar .lrc, indexed through a fake scanner
/// (no audio decoding). The first track deliberately has long title/artist/
/// album strings so truncation paths are exercised at narrow widths, and
/// three tracks mean the prev/next side covers are in the tree.
Future<({PhoenixController controller, Directory dir})> _setUpController(
  WidgetTester tester,
) async {
  return (await tester.runAsync(() async {
    final dir = await Directory.systemTemp.createTemp(
      'phoenix_full_player_test_',
    );
    final audioPaths = <String>[];
    for (var i = 1; i <= 3; i++) {
      final audio = File(p.join(dir.path, 'song$i.mp3'));
      await audio.writeAsBytes(const [0]);
      audioPaths.add(audio.path);
    }
    final lrc = File(p.join(dir.path, 'song1.lrc'));
    await lrc.writeAsString(
      '[00:07.00]First line\n[00:14.00]Second line\n[00:21.00]Third line\n',
    );
    ScannedSong scanned(int i) => ScannedSong(
      id: audioPaths[i],
      title: i == 0
          ? 'A Very Long Song Title That Keeps Going And Going'
          : 'Song ${i + 1}',
      artist: i == 0
          ? 'An Equally Long Artist Name Featuring Somebody Else'
          : 'Artist',
      album: i == 0
          ? 'The Deluxe Remastered Edition Of The Album With A Long Name'
          : 'Album',
      duration: const Duration(minutes: 3),
      filePath: audioPaths[i],
      fileSize: 1,
      modifiedTime: DateTime(2026, 1, 1),
    );
    final songs = [scanned(0), scanned(1), scanned(2)];
    final controller = PhoenixController(scanFn: (_) async => songs);
    await controller.addMusicFolder(dir.path);
    return (controller: controller, dir: dir);
  }))!;
}

Widget _playerApp(PhoenixController controller) {
  final palette = PhoenixPalette.resolve(PhoenixAccent.green, Brightness.dark);
  return MaterialApp(
    theme: buildPhoenixTheme(palette, PhoenixAccent.green),
    home: FullPlayer(
      controller: controller,
      onClose: () {},
      onEqualizer: () {},
      onSleepTimer: () {},
    ),
  );
}

Future<void> _pumpAtSize(
  WidgetTester tester,
  PhoenixController controller,
  Size size,
) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  await tester.pumpWidget(_playerApp(controller));
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets('full player lays out without overflow at common window sizes', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    final setup = await _setUpController(tester);
    final controller = setup.controller;
    expect(controller.current, isNotNull);
    expect(controller.queue.length, 3);

    const sizes = [
      Size(1400, 900),
      Size(1100, 700),
      Size(800, 600),
      Size(640, 480),
    ];
    for (final size in sizes) {
      await _pumpAtSize(tester, controller, size);
      final exception = tester.takeException();
      expect(
        exception,
        isNull,
        reason:
            'Overflow/exception at ${size.width}x${size.height}: $exception',
      );
      // Core chrome is present at every size (top bar, transport, panel).
      expect(find.text('PLAYING FROM'), findsOneWidget);
      expect(find.byIcon(Icons.skip_next_rounded), findsOneWidget);
      expect(find.text('Lyrics'), findsOneWidget);
      expect(find.text('Queue'), findsOneWidget);
    }

    // Unmount first so the lyrics panel unsubscribes, then dispose.
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
    await tester.runAsync(() async {
      try {
        await setup.dir.delete(recursive: true);
      } catch (_) {
        // Best-effort cleanup (see lyrics_panel_test.dart).
      }
    });
  });

  testWidgets('full player empty state fits at 640x480', (tester) async {
    addTearDown(tester.view.reset);
    final controller = PhoenixController();
    await _pumpAtSize(tester, controller, const Size(640, 480));

    expect(find.text('Nothing to play yet'), findsOneWidget);
    expect(find.text('Add music folder'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('lyrics empty state fits at short window heights', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    // A track with NO .lrc sidecar → the lyrics panel shows its empty
    // state ("No lyrics found" + Add/Search buttons), which used to
    // overflow the panel by a few pixels at intermediate heights
    // (debug "BOTTOM OVERFLOWED", clipped buttons in release).
    final setup = await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp(
        'phoenix_full_player_nolyr_',
      );
      final audio = File(p.join(dir.path, 'song.mp3'));
      await audio.writeAsBytes(const [0]);
      final controller = PhoenixController(
        scanFn: (_) async => [
          ScannedSong(
            id: audio.path,
            title: 'No Lyrics Song',
            artist: 'Someone',
            album: 'Some Album',
            duration: const Duration(minutes: 3),
            filePath: audio.path,
            fileSize: 1,
            modifiedTime: DateTime(2026, 1, 1),
          ),
        ],
      );
      await controller.addMusicFolder(dir.path);
      return (controller: controller, dir: dir);
    });
    final controller = setup!.controller;
    expect(controller.current, isNotNull);

    for (final size in [const Size(1100, 620), const Size(900, 500)]) {
      await _pumpAtSize(tester, controller, size);
      // Lyrics load uses real dart:io; retrigger it from the real zone
      // (same pattern as lyrics_panel_test.dart), then let the empty
      // state build.
      await tester.runAsync(() async {
        await controller.removeMusicFolder(setup.dir.path);
        await controller.addMusicFolder(setup.dir.path);
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('No lyrics found'), findsOneWidget);
      expect(find.text('Add lyrics'), findsOneWidget);
      expect(find.text('Search online'), findsOneWidget);
      final exception = tester.takeException();
      expect(
        exception,
        isNull,
        reason:
            'Overflow/exception at ${size.width}x${size.height}: $exception',
      );
    }

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
    await tester.runAsync(() async {
      try {
        await setup.dir.delete(recursive: true);
      } catch (_) {
        // Best-effort cleanup (see lyrics_panel_test.dart).
      }
    });
  });

  // The full player covers the custom title bar, so its top-bar
  // middle stretch acts as the window-drag handle. A drag there must
  // route to the platform drag call (guarded in tests) with no
  // exception and no layout breakage.
  testWidgets('full player top bar drags the window without errors', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    final setup = await _setUpController(tester);
    final controller = setup.controller;

    await _pumpAtSize(tester, controller, const Size(1100, 700));
    expect(find.text('PLAYING FROM'), findsOneWidget);

    // Drag from the middle of the top bar (the PLAYING FROM stretch).
    await tester.dragFrom(const Offset(500, 30), const Offset(90, 0));
    await tester.pump(const Duration(milliseconds: 100));

    expect(tester.takeException(), isNull);
    expect(find.text('PLAYING FROM'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
    await tester.runAsync(() async {
      try {
        await setup.dir.delete(recursive: true);
      } catch (_) {
        // Best-effort cleanup (see lyrics_panel_test.dart).
      }
    });
  });

  // Performance mode: side covers (prev/next artwork) disappear and
  // the stage lays out cleanly at small sizes.
  testWidgets('performance mode hides side covers and lays out cleanly', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    final setup = await _setUpController(tester);
    final controller = setup.controller;

    controller.setPerformanceMode(true);
    expect(controller.performanceMode, isTrue);

    for (final size in [const Size(1100, 700), const Size(800, 600)]) {
      await _pumpAtSize(tester, controller, size);
      final exception = tester.takeException();
      expect(
        exception,
        isNull,
        reason: 'Overflow/exception at $size: $exception',
      );
      expect(find.text('PLAYING FROM'), findsOneWidget);
      // Only the center cover is built (prev/next sides are skipped).
      expect(
        find.byWidgetPredicate((w) => w.runtimeType.toString() == 'Artwork'),
        findsOneWidget,
      );
    }

    controller.setPerformanceMode(false);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
    await tester.runAsync(() async {
      try {
        await setup.dir.delete(recursive: true);
      } catch (_) {
        // Best-effort cleanup (see lyrics_panel_test.dart).
      }
    });
  });
}
