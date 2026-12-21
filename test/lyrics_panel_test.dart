import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:phoenix_player/data/library.dart';
import 'package:phoenix_player/screens/full_player.dart';
import 'package:phoenix_player/services/library_scanner.dart';
import 'package:phoenix_player/services/lyrics_service.dart';
import 'package:phoenix_player/state/phoenix_controller.dart';
import 'package:phoenix_player/theme/phoenix_theme.dart';

/// Creates a real temp music folder: a dummy audio file plus a synced
/// sidecar .lrc, indexed through a fake scanner (no audio decoding needed).
Future<({PhoenixController controller, Directory dir, List<LyricLine> lines})>
_setUpController(WidgetTester tester) async {
  return (await tester.runAsync(() async {
    final dir = await Directory.systemTemp.createTemp('phoenix_lyrics_test_');
    final audio = File(p.join(dir.path, 'song.mp3'));
    await audio.writeAsBytes(const [0]);
    final lrc = File(p.join(dir.path, 'song.lrc'));
    await lrc.writeAsString(
      '[00:07.00]First line\n[00:14.00]Second line\n[00:21.00]Third line\n',
    );
    final lines = LyricsService.parseLyrics(await lrc.readAsString()).lines;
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
    return (controller: controller, dir: dir, lines: lines);
  }))!;
}

Future<void> _pumpPlayer(
  WidgetTester tester,
  PhoenixController controller, {
  Directory? musicDir,
}) async {
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final palette = PhoenixPalette.resolve(PhoenixAccent.green, Brightness.dark);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildPhoenixTheme(palette, PhoenixAccent.green),
      home: FullPlayer(
        controller: controller,
        onClose: () {},
        onEqualizer: () {},
        onSleepTimer: () {},
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
  if (musicDir != null) {
    // The lyrics panel reads the sidecar file with real dart:io, which
    // cannot complete inside the fake-async zone. Re-trigger the load from
    // the real zone by removing and re-adding the folder, then rebuild.
    await tester.runAsync(() async {
      await controller.removeMusicFolder(musicDir.path);
      await controller.addMusicFolder(musicDir.path);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('lyrics panel highlights the active line after a seek', (
    tester,
  ) async {
    final setup = await _setUpController(tester);
    final controller = setup.controller;
    final lines = setup.lines;
    expect(lines.length, 3);
    expect(controller.current, isNotNull);

    await _pumpPlayer(tester, controller, musicDir: setup.dir);

    // Sidecar lyrics are loaded and the first lines are visible.
    expect(find.text(lines[0].text), findsOneWidget);
    expect(find.text('SYNCED'), findsOneWidget);

    double fontSizeOf(String text) {
      final element = tester.element(find.text(text));
      final animated = element
          .findAncestorWidgetOfExactType<AnimatedDefaultTextStyle>();
      return animated!.style.fontSize!;
    }

    // Seek just past the second line: it becomes the active (large) line.
    controller.seek(lines[1].time + const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 500));

    expect(fontSizeOf(lines[1].text), 17);
    expect(fontSizeOf(lines[0].text), 14.5);
    expect(tester.takeException(), isNull);

    // Unmount first so the panel unsubscribes, then cancel the controller
    // timer before the test framework checks for pending timers.
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
    await tester.runAsync(() async {
      try {
        await setup.dir.delete(recursive: true);
      } catch (_) {
        // Best-effort cleanup: a pending IO handle may still hold the temp
        // folder in the fake-async zone; leftover temp files are harmless.
      }
    });
  });

  testWidgets('active line advances on playback ticks (position listener)', (
    tester,
  ) async {
    final setup = await _setUpController(tester);
    final controller = setup.controller;
    final lines = setup.lines;

    await _pumpPlayer(tester, controller, musicDir: setup.dir);

    double fontSizeOf(String text) {
      final element = tester.element(find.text(text));
      final animated = element
          .findAncestorWidgetOfExactType<AnimatedDefaultTextStyle>();
      return animated!.style.fontSize!;
    }

    // Park just before the second line, then let playback tick across it.
    // Position ticks only fire position listeners (not notifyListeners),
    // which is exactly the path that used to leave the panel stale.
    controller.seek(lines[1].time - const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 100));
    expect(fontSizeOf(lines[1].text), 14.5);

    controller.togglePlay();
    // The controller's periodic timer was created inside runAsync during
    // setup, so it runs on the real clock: let a real tick fire, then
    // rebuild in the fake zone to observe the highlight. Pump well past
    // the next line boundary (but short of the one after) so the
    // assertion does not depend on the exact tick cadence.
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 800));
    });
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(fontSizeOf(lines[1].text), 17);
    expect(tester.takeException(), isNull);

    controller.togglePlay(); // pause: stops the audio service demo timer
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
    await tester.runAsync(() async {
      try {
        await setup.dir.delete(recursive: true);
      } catch (_) {
        // Best-effort cleanup: a pending IO handle may still hold the temp
        // folder in the fake-async zone; leftover temp files are harmless.
      }
    });
  });

  testWidgets('seek and volume do not notify main listeners', (tester) async {
    final setup = await _setUpController(tester);
    final controller = setup.controller;

    var mainCalls = 0;
    var positionCalls = 0;
    var volumeCalls = 0;
    controller.addListener(() => mainCalls++);
    controller.addPositionListener(() => positionCalls++);
    controller.addVolumeListener(() => volumeCalls++);

    // Scrubbing / volume drags fire continuously: they must only notify
    // their narrow listeners, never rebuild the whole shell.
    controller.seek(const Duration(seconds: 10));
    controller.setVolume(0.5);
    controller.toggleMute();

    expect(mainCalls, 0);
    expect(positionCalls, greaterThanOrEqualTo(1));
    expect(volumeCalls, greaterThanOrEqualTo(2));

    controller.dispose();
    await tester.runAsync(() async {
      try {
        await setup.dir.delete(recursive: true);
      } catch (_) {
        // Best-effort cleanup (see other tests in this file).
      }
    });
  });

  testWidgets('full player shows an empty state with no library', (
    tester,
  ) async {
    final controller = PhoenixController();
    await _pumpPlayer(tester, controller);

    expect(find.text('Nothing to play yet'), findsOneWidget);
    expect(find.text('Add music folder'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });
}
