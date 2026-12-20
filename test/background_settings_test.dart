import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:phoenix_player/screens/full_player.dart';
import 'package:phoenix_player/screens/settings_screen.dart';
import 'package:phoenix_player/services/library_scanner.dart';
import 'package:phoenix_player/services/settings_service.dart';
import 'package:phoenix_player/state/phoenix_controller.dart';
import 'package:phoenix_player/theme/phoenix_theme.dart';

/// Regression tests for the player-background settings (gradient +
/// corner spotlight image) and the Switch-player engine section.
///
/// The spotlight image must never break the full player — including a
/// custom image path that does not exist (falls back to cover art) —
/// and the settings sections must lay out with the crossfade slider
/// expanded.
Future<({PhoenixController controller, Directory dir})> _setup(
  WidgetTester tester,
) async {
  return (await tester.runAsync(() async {
    final dir = await Directory.systemTemp.createTemp('phoenix_bg_test_');
    final audio = File(p.join(dir.path, 'song.mp3'));
    await audio.writeAsBytes(const [0]);
    final scanned = ScannedSong(
      id: audio.path,
      title: 'Song One',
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

Widget _app(Widget child) {
  final palette = PhoenixPalette.resolve(PhoenixAccent.green, Brightness.dark);
  return MaterialApp(
    theme: buildPhoenixTheme(palette, PhoenixAccent.green),
    home: child,
  );
}

void main() {
  testWidgets('full player background modes lay out without errors', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    final setup = await _setup(tester);
    final controller = setup.controller;
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;

    Future<void> pumpPlayer() async {
      await tester.pumpWidget(
        _app(
          FullPlayer(
            controller: controller,
            onClose: () {},
            onEqualizer: () {},
            onSleepTimer: () {},
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }

    // Gradient-only with a fixed preset.
    controller.setPlayerBackgroundMode(PlayerBackgroundMode.gradient);
    controller.setBackgroundGradientPreset(2);
    await pumpPlayer();
    expect(tester.takeException(), isNull, reason: 'gradient mode');

    // Solid colour mode (replaces the removed corner-image mode) with
    // ambient and fixed presets.
    controller.setPlayerBackgroundMode(PlayerBackgroundMode.solid);
    for (final preset in [0, 2, 5]) {
      controller.setBackgroundGradientPreset(preset);
      await pumpPlayer();
      expect(tester.takeException(), isNull, reason: 'solid preset $preset');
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

  testWidgets('settings switch-player and background sections render', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    final setup = await _setup(tester);
    final controller = setup.controller;
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;

    controller.setPlaybackEngine(PlaybackEngine.crossfade);
    controller.setPlayerBackgroundMode(PlayerBackgroundMode.solid);

    await tester.pumpWidget(
      _app(
        Scaffold(
          body: SettingsScreen(
            controller: controller,
            onEqualizer: () {},
            onSleepTimer: () {},
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Switch player'), findsOneWidget);
    expect(find.text('Gapless playback'), findsOneWidget);
    expect(find.text('Crossfade'), findsOneWidget);
    // The duration slider row expands only in crossfade mode.
    expect(find.text('Crossfade duration'), findsOneWidget);
    expect(find.text('Player background'), findsOneWidget);
    expect(find.text('Solid'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Back to legacy so no preload timers remain pending.
    controller.setPlaybackEngine(PlaybackEngine.legacy);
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
