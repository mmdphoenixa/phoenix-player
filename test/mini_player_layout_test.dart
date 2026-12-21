import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:phoenix_player/services/library_scanner.dart';
import 'package:phoenix_player/state/phoenix_controller.dart';
import 'package:phoenix_player/theme/phoenix_theme.dart';
import 'package:phoenix_player/widgets/compact_player.dart';
import 'package:phoenix_player/widgets/mini_player.dart';

/// Layout regression tests for the bottom mini player bar and the compact
/// (mini-mode) player.
///
/// The bottom bar's right-hand cluster (EQ/lyrics/queue/mini buttons,
/// volume slider, divider, expand button, plus the sleep chip when a
/// sleep timer is active) is fixed-width content inside a flex slot.
/// At the default 1280px window it overflowed that slot by ~2.5px
/// (the yellow/black Flutter overflow strip in the corner), and by
/// ~71px at 1400px with the sleep chip shown. The cluster must now be
/// gated/shrunk by the slot width actually available.
Future<({PhoenixController controller, Directory dir})> _setup(
  WidgetTester tester,
) async {
  return (await tester.runAsync(() async {
    final dir = await Directory.systemTemp.createTemp('phoenix_mini_test_');
    final audio = File(p.join(dir.path, 'song.mp3'));
    await audio.writeAsBytes(const [0]);
    final scanned = ScannedSong(
      id: audio.path,
      title: 'A Very Long Song Title That Keeps Going And Going',
      artist: 'An Equally Long Artist Name Featuring Somebody Else',
      album: 'The Deluxe Remastered Edition Of The Album',
      duration: const Duration(minutes: 3, seconds: 19),
      filePath: audio.path,
      fileSize: 1,
      modifiedTime: DateTime(2026, 1, 1),
    );
    final controller = PhoenixController(scanFn: (_) async => [scanned]);
    await controller.addMusicFolder(dir.path);
    return (controller: controller, dir: dir);
  }))!;
}

Widget _app(Widget child) {
  final palette = PhoenixPalette.resolve(PhoenixAccent.green, Brightness.dark);
  return MaterialApp(
    theme: buildPhoenixTheme(palette, PhoenixAccent.green),
    home: Scaffold(
      body: Align(alignment: Alignment.topLeft, child: child),
    ),
  );
}

Widget _miniBar(PhoenixController controller, double width) {
  return SizedBox(
    width: width,
    child: MiniPlayer(
      controller: controller,
      onOpenPlayer: (_) {},
      onSleepTimer: () {},
      onEqualizer: () {},
      onToggleMini: () {},
    ),
  );
}

void main() {
  testWidgets('MiniPlayer lays out without overflow at common widths', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    final setup = await _setup(tester);
    final controller = setup.controller;

    for (final sleepOn in [false, true]) {
      if (sleepOn) {
        controller.startSleepTimer(const Duration(minutes: 14));
      }
      for (final w in [1400.0, 1280.0, 1160.0, 1100.0, 1000.0, 940.0, 900.0]) {
        tester.view.physicalSize = Size(w, 800);
        tester.view.devicePixelRatio = 1;
        await tester.pumpWidget(_app(_miniBar(controller, w)));
        await tester.pump(const Duration(milliseconds: 50));
        final exception = tester.takeException();
        expect(
          exception,
          isNull,
          reason:
              'Overflow at width $w (sleep=${sleepOn ? 'on' : 'off'}): '
              '$exception',
        );
      }
      if (sleepOn) controller.cancelSleepTimer();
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

  testWidgets('CompactPlayer (mini mode) fits its 380x132 window', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    final setup = await _setup(tester);
    final controller = setup.controller;

    for (final size in [
      const Size(380, 132),
      const Size(340, 132),
      const Size(300, 132),
      const Size(380, 110),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        _app(
          SizedBox(
            width: size.width,
            height: size.height,
            child: CompactPlayer(controller: controller, onExpand: () {}),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      final exception = tester.takeException();
      expect(exception, isNull, reason: 'Overflow at $size: $exception');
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

  // The mini surfaces show the current SYNCED lyric line instead of
  // the artist; plain-only lyrics keep the artist fallback.
  Future<({PhoenixController controller, Directory dir})> setupWithSidecar(
    WidgetTester tester,
    String name,
    String contents,
  ) async {
    return (await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('phoenix_mini_lyr_');
      final audio = File(p.join(dir.path, 'song.mp3'));
      await audio.writeAsBytes(const [0]);
      await File(p.join(dir.path, name)).writeAsString(contents);
      final scanned = ScannedSong(
        id: audio.path,
        title: 'Song',
        artist: 'Artist',
        album: 'Album',
        duration: const Duration(minutes: 3),
        filePath: audio.path,
        fileSize: 1,
        modifiedTime: DateTime(2026, 1, 1),
      );
      final controller = PhoenixController(scanFn: (_) async => [scanned]);
      await controller.addMusicFolder(dir.path);
      return (controller: controller, dir: dir);
    }))!;
  }

  Future<void> pumpMiniWithRealLyricsLoad(
    WidgetTester tester,
    PhoenixController controller,
    Directory dir,
    Widget child,
  ) async {
    tester.view.physicalSize = const Size(1400, 800);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(_app(child));
    await tester.pump(const Duration(milliseconds: 100));
    // Lyrics load uses real dart:io; retrigger it from the real zone
    // (same pattern as lyrics_panel_test.dart).
    await tester.runAsync(() async {
      await controller.removeMusicFolder(dir.path);
      await controller.addMusicFolder(dir.path);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump(const Duration(milliseconds: 100));
    // AnimatedSwitcher fade-in for the first lyric line.
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('CompactPlayer shows the synced lyric below the progress', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    final setup = await setupWithSidecar(
      tester,
      'song.lrc',
      '[00:07.00]First line\n[00:14.00]Second line\n[00:21.00]Third line\n',
    );
    final controller = setup.controller;

    await pumpMiniWithRealLyricsLoad(
      tester,
      controller,
      setup.dir,
      SizedBox(
        width: 380,
        height: 132,
        child: CompactPlayer(controller: controller, onExpand: () {}),
      ),
    );

    // Position 0 previews the first line in the box below the
    // progress bar; the artist still shows under the title.
    expect(find.text('First line'), findsOneWidget);
    expect(find.text('Artist'), findsOneWidget);

    controller.seek(const Duration(seconds: 15));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Second line'), findsOneWidget);
    expect(tester.takeException(), isNull);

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

  testWidgets('CompactPlayer keeps the artist for plain-only lyrics', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    final setup = await setupWithSidecar(
      tester,
      'song.txt',
      'just some plain words\n',
    );
    final controller = setup.controller;

    await pumpMiniWithRealLyricsLoad(
      tester,
      controller,
      setup.dir,
      SizedBox(
        width: 380,
        height: 132,
        child: CompactPlayer(controller: controller, onExpand: () {}),
      ),
    );

    expect(find.text('Artist'), findsOneWidget);
    expect(find.text('just some plain words'), findsNothing);
    expect(tester.takeException(), isNull);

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
