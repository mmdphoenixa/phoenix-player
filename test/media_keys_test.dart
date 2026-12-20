import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:phoenix_player/main.dart';
import 'package:phoenix_player/services/library_scanner.dart';
import 'package:phoenix_player/state/phoenix_controller.dart';
import 'package:phoenix_player/theme/phoenix_theme.dart';

/// System media keys (Fn+F7 play/pause, Fn+F8 next, Fn+F9 previous on
/// most laptops) must drive playback through the shell's focus handler.
Future<({PhoenixController controller, Directory dir})> _setup(
  WidgetTester tester,
) async {
  return (await tester.runAsync(() async {
    final dir = await Directory.systemTemp.createTemp('phoenix_media_test_');
    final songs = <ScannedSong>[];
    for (var i = 1; i <= 3; i++) {
      final audio = File(p.join(dir.path, 'song$i.mp3'));
      await audio.writeAsBytes(const [0]);
      songs.add(
        ScannedSong(
          id: audio.path,
          title: 'Song $i',
          artist: 'Artist',
          album: 'Album',
          duration: const Duration(minutes: 3),
          filePath: audio.path,
          fileSize: 1,
          modifiedTime: DateTime(2026, 1, 1),
        ),
      );
    }
    final controller = PhoenixController(scanFn: (_) async => songs);
    await controller.addMusicFolder(dir.path);
    return (controller: controller, dir: dir);
  }))!;
}

void main() {
  testWidgets('Fn+F7/F8/F9 media keys control playback', (tester) async {
    addTearDown(tester.view.reset);
    final setup = await _setup(tester);
    final controller = setup.controller;
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;

    final palette = PhoenixPalette.resolve(
      PhoenixAccent.green,
      Brightness.dark,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildPhoenixTheme(palette, PhoenixAccent.green),
        home: PhoenixShell(controller: controller),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    final firstTitle = controller.current!.title;
    expect(controller.isPlaying, isFalse);

    // Fn+F7 (and the dedicated media key) toggles playback.
    await tester.sendKeyEvent(LogicalKeyboardKey.mediaPlayPause);
    await tester.pump(const Duration(milliseconds: 50));
    expect(controller.isPlaying, isTrue, reason: 'media play/pause plays');

    // Fn+F8 advances to the next track and keeps playing.
    await tester.sendKeyEvent(LogicalKeyboardKey.mediaTrackNext);
    await tester.pump(const Duration(milliseconds: 50));
    expect(controller.current!.title, isNot(firstTitle));
    expect(controller.isPlaying, isTrue);
    final secondTitle = controller.current!.title;

    // Fn+F9 goes back to the previous track.
    await tester.sendKeyEvent(LogicalKeyboardKey.mediaTrackPrevious);
    await tester.pump(const Duration(milliseconds: 50));
    expect(controller.current!.title, firstTitle);
    expect(controller.current!.title, isNot(secondTitle));

    // Plain F7/F8/F9 function keys work too (laptops without Fn lock).
    // Previous from the first track wraps to the last in the queue.
    await tester.sendKeyEvent(LogicalKeyboardKey.f9);
    await tester.pump(const Duration(milliseconds: 50));
    expect(controller.current!.title, isNot(firstTitle));
    expect(controller.current!.title, isNot(secondTitle));
    await tester.sendKeyEvent(LogicalKeyboardKey.f8);
    await tester.pump(const Duration(milliseconds: 50));
    expect(controller.current!.title, firstTitle);
    await tester.sendKeyEvent(LogicalKeyboardKey.f7);
    await tester.pump(const Duration(milliseconds: 50));
    expect(controller.isPlaying, isFalse, reason: 'F7 pauses');

    // Flush any pending engine retry timers (the 150ms load retry in
    // AudioService) and settle into a paused state so no fake timers
    // remain pending at test end — otherwise the harness flakes
    // depending on microtask timing. Two 1s flushes cover a fallback
    // timer created late by an in-flight playSong future.
    await tester.pump(const Duration(seconds: 1));
    if (controller.isPlaying) {
      await tester.sendKeyEvent(LogicalKeyboardKey.f7);
      await tester.pump(const Duration(seconds: 1));
    }

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
    // Let any in-flight engine futures settle after disposal so no
    // timer remains pending when the harness checks its invariants.
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() async {
      try {
        await setup.dir.delete(recursive: true);
      } catch (_) {
        // Best-effort cleanup (see lyrics_panel_test.dart).
      }
    });
  });
}
