import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:phoenix_player/screens/home_screen.dart';
import 'package:phoenix_player/screens/music_screen.dart';
import 'package:phoenix_player/screens/playlists_screen.dart';
import 'package:phoenix_player/screens/settings_screen.dart';
import 'package:phoenix_player/services/library_scanner.dart';
import 'package:phoenix_player/state/phoenix_controller.dart';
import 'package:phoenix_player/theme/phoenix_theme.dart';

/// Layout regression at small window sizes for the four main screens.
///
/// Widths simulate in-shell content widths: the enforced minimum window
/// is 900px (rail sidebar 78px once collapsed), so bare-screen widths
/// here are window-minus-rail (822 for the 900px minimum, 562 for a
/// 640px below-minimum robustness check). Heights use 560/480.
Future<({PhoenixController controller, Directory dir})> _setup(
  WidgetTester tester,
) async {
  return (await tester.runAsync(() async {
    final dir = await Directory.systemTemp.createTemp('phoenix_layout_test_');
    final paths = <String>[];
    for (var i = 1; i <= 3; i++) {
      final audio = File(p.join(dir.path, 'song$i.mp3'));
      await audio.writeAsBytes(const [0]);
      paths.add(audio.path);
    }
    ScannedSong scanned(int i) => ScannedSong(
      id: paths[i],
      title: i == 0
          ? 'A Very Long Song Title That Keeps Going And Going Forever'
          : 'Song ${i + 1}',
      artist: i == 0
          ? 'An Equally Long Artist Name Featuring Somebody Else Entirely'
          : 'Artist',
      album: i == 0
          ? 'The Deluxe Remastered Edition Of The Album With A Long Name'
          : 'Album',
      duration: const Duration(minutes: 3),
      filePath: paths[i],
      fileSize: 1,
      modifiedTime: DateTime(2026, 1, 1),
    );
    final songs = [scanned(0), scanned(1), scanned(2)];
    final controller = PhoenixController(scanFn: (_) async => songs);
    await controller.addMusicFolder(dir.path);
    // A user playlist so the overview grid/detail have content.
    final playlist = controller.createUserPlaylist('My Favourites Mix');
    controller.addSongToPlaylist(playlist.id, controller.allSongs.first);
    return (controller: controller, dir: dir);
  }))!;
}

Widget _app(Widget child) {
  final palette = PhoenixPalette.resolve(PhoenixAccent.green, Brightness.dark);
  return MaterialApp(
    theme: buildPhoenixTheme(palette, PhoenixAccent.green),
    home: Scaffold(body: child),
  );
}

void main() {
  testWidgets('main screens lay out without overflow at small sizes', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    final setup = await _setup(tester);
    final controller = setup.controller;

    final screens = <String, Widget Function()>{
      'Music': () => MusicScreen(controller: controller),
      'Home': () => HomeScreen(
        controller: controller,
        onEqualizer: () {},
        onSleepTimer: () {},
      ),
      'Playlists': () => PlaylistsScreen(controller: controller),
      'Settings': () => SettingsScreen(
        controller: controller,
        onEqualizer: () {},
        onSleepTimer: () {},
      ),
    };

    for (final entry in screens.entries) {
      for (final size in [const Size(822, 560), const Size(562, 480)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        await tester.pumpWidget(_app(entry.value()));
        await tester.pump(const Duration(milliseconds: 100));
        final exception = tester.takeException();
        expect(
          exception,
          isNull,
          reason: '${entry.key} at ${size.width}x${size.height}: $exception',
        );
      }
    }

    // Music tabs at the narrow width (wrap fallback path).
    tester.view.physicalSize = const Size(562, 480);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(_app(MusicScreen(controller: controller)));
    await tester.pump(const Duration(milliseconds: 100));
    for (final tab in ['Albums', 'Artists', 'Folders', 'Songs']) {
      final finder = find.text(tab);
      if (finder.evaluate().isEmpty) continue;
      await tester.tap(finder.first);
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull, reason: 'Music tab $tab at 562px');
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
}
