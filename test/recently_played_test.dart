import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:phoenix_player/data/library.dart';
import 'package:phoenix_player/services/library_scanner.dart';
import 'package:phoenix_player/services/settings_service.dart';
import 'package:phoenix_player/state/phoenix_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

ScannedSong scanned(String filePath) {
  final title = filePath.split(RegExp(r'[\\/]')).last.replaceAll('.mp3', '');
  return ScannedSong(
    id: filePath,
    title: title,
    artist: 'Local Artist',
    album: 'Local Album',
    duration: const Duration(minutes: 3),
    filePath: filePath,
    fileSize: 1024,
    modifiedTime: DateTime(2026, 1, 1),
  );
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await SettingsService.instance.init();
  });

  // Mirrors media_keys_test's proven pattern: real-async setup inside
  // runAsync, playSong calls in the widget-test body (audio plugin
  // failures fail soft into the simulated fallback there).
  testWidgets('recently played keeps last 20 newest-first and persists', (
    tester,
  ) async {
    final setup = await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('phoenix_recent_test_');
      final songs = [
        for (var i = 1; i <= 25; i++)
          scanned(p.join(dir.path, 'song${i.toString().padLeft(2, '0')}.mp3')),
      ];
      for (final s in songs) {
        await File(s.filePath).writeAsBytes(const [0]);
      }
      Future<List<ScannedSong>> scan(_) async => songs;
      final controller = PhoenixController(scanFn: scan);
      await controller.addMusicFolder(dir.path);
      return (controller: controller, dir: dir, scan: scan);
    });
    final controller = setup!.controller;
    final dir = setup.dir;
    addTearDown(() async {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    });
    expect(controller.allSongs.length, 25);

    Song byIndex(int i) => controller.allSongs.firstWhere(
      (s) => s.filePath!.contains('song${i.toString().padLeft(2, '0')}.mp3'),
    );

    // Play 1..25 in order; only the last 20 survive, newest first.
    for (var i = 1; i <= 25; i++) {
      controller.playSong(byIndex(i));
    }
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(controller.recentlyPlayed.length, PhoenixController.maxRecentPlayed);
    expect(controller.recentlyPlayed.first.id, byIndex(25).id);
    expect(controller.recentlyPlayed.last.id, byIndex(6).id);
    expect(
      controller.smartPlaylists
          .firstWhere((pl) => pl.id == 'smart_recent')
          .songs
          .length,
      PhoenixController.maxRecentPlayed,
    );

    // Re-playing an older song moves it to the front (no duplicates).
    controller.playSong(byIndex(10));
    await tester.pump();
    expect(controller.recentlyPlayed.first.id, byIndex(10).id);
    expect(controller.recentlyPlayed.length, PhoenixController.maxRecentPlayed);
    expect(
      controller.recentlyPlayed.where((s) => s.id == byIndex(10).id),
      hasLength(1),
    );

    // Persisted to the store.
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getStringList('recently_played_ids');
    expect(stored, isNotNull);
    expect(stored!.length, PhoenixController.maxRecentPlayed);
    expect(stored.first, byIndex(10).id);

    // A fresh controller (app restart) restores the same history.
    final restarted = await tester.runAsync(() async {
      final c = PhoenixController(scanFn: setup.scan);
      await c.addMusicFolder(dir.path);
      return c;
    });
    expect(
      restarted!.recentlyPlayed.map((s) => s.id),
      controller.recentlyPlayed.map((s) => s.id),
    );

    // Dispose explicitly before the test body returns: the binding
    // verifies no fake timers are pending before tearDowns run, and
    // playSong starts the controller's periodic tick timer.
    restarted.dispose();
    controller.dispose();
  });
}
