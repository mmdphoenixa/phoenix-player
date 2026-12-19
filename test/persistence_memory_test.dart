import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phoenix_player/data/library.dart';
import 'package:phoenix_player/services/library_scanner.dart';
import 'package:phoenix_player/services/settings_service.dart';
import 'package:phoenix_player/state/lark_controller.dart';
import 'package:phoenix_player/theme/lark_theme.dart';
import 'package:phoenix_player/screens/music_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _folder = r'C:\MusicTest';
const _song1 = r'C:\MusicTest\Artist - One.mp3';
const _song2 = r'C:\MusicTest\Artist - Two.mp3';

ScannedSong scanned(String filePath, {int trackNo = 1}) => ScannedSong(
  id: filePath,
  title: filePath.split(r'\').last.replaceAll('.mp3', ''),
  artist: 'Local Artist',
  album: 'Local Album',
  duration: const Duration(minutes: 3),
  trackNo: trackNo,
  filePath: filePath,
  fileSize: 1024,
  modifiedTime: DateTime(2026, 1, 1),
);

Future<List<ScannedSong>> fakeScan(List<String> folders) async => [
  scanned(_song1, trackNo: 1),
  scanned(_song2, trackNo: 2),
  scanned(r'C:\MusicTest\Artist - Three.mp3', trackNo: 3),
  scanned(r'C:\MusicTest\Artist - Four.mp3', trackNo: 4),
  for (var i = 5; i <= 60; i++)
    scanned(r'C:\MusicTest\Extra ' + i.toString() + '.mp3', trackNo: i),
];

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({
      'music_folders': [_folder],
      'auto_scan': false,
      // Black accent (index 5) + light mode.
      'accent': LarkAccent.black.index,
      'theme_mode': ThemeMode.light.index,
      // Songs sorted by Duration (3), Albums by Newest (2).
      'section_sorts_json': '{"songs":3,"albums":2}',
      // Previous session: queue [Two, One], current One at 42s.
      'last_queue_ids': [_song2, _song1],
      'last_song_id': _song1,
      'last_position_ms': 42000,
    });
    await SettingsService.instance.init();
  });

  testWidgets('controller restores last accent/mode and resumes paused', (
    tester,
  ) async {
    final controller = LarkController(scanFn: fakeScan);

    // Appearance is restored synchronously at construction.
    expect(controller.accent, LarkAccent.black);
    expect(controller.themeMode, ThemeMode.light);

    await tester.runAsync(() async {
      await controller.addMusicFolder(_folder);
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Session restored paused at the exact position; the saved queue
    // order leads (newly scanned tracks append after it via queue sync).
    expect(controller.current?.id, _song1);
    expect(controller.position, const Duration(seconds: 42));
    expect(controller.isPlaying, isFalse);
    expect(controller.queue.take(2).map((s) => s.id), [_song2, _song1]);

    // Let the audio engine's real async work settle inside the test
    // (its plugin-missing failures are caught in restoreAt).
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await tester.pump();

    controller.dispose();
  });

  testWidgets('music sections restore their remembered sort orders', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final controller = await tester.runAsync(() async {
      final c = LarkController(scanFn: fakeScan);
      await c.addMusicFolder(_folder);
      return c;
    });
    addTearDown(controller!.dispose);

    final theme = buildLarkTheme(
      LarkPalette.resolve(LarkAccent.black, Brightness.light),
      LarkAccent.black,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(body: MusicScreen(controller: controller)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Songs tab: remembered sort is Duration (seeded index 3).
    expect(find.text('Duration'), findsWidgets);
    expect(find.text('Sorted by Duration'), findsOneWidget);

    // Albums tab: remembered sort is Newest (seeded index 2), and it
    // does not disturb the Songs preference.
    await tester.tap(find.text('Albums').first);
    await tester.pump();
    expect(find.text('Newest'), findsWidgets);
    expect(SettingsService.instance.sortFor('songs'), 3);
    expect(SettingsService.instance.sortFor('albums'), 2);

    // Back to Songs: the scrollbar is wired to the very controller the
    // scroll view scrolls with (thumb paintable + draggable), and the
    // theme keeps thumbs always visible.
    await tester.tap(find.text('Songs').first);
    await tester.pump();
    final scrollbar = tester.widget<Scrollbar>(find.byType(Scrollbar).first);
    // The scrollbar's controller has a live ScrollPosition attached
    // (Silky wraps our controller in its own, so identity differs by
    // design — attachability is what makes the thumb paint/drag).
    expect(scrollbar.controller, isNotNull);
    expect(scrollbar.controller!.hasClients, isTrue);
    final contextTheme = Theme.of(tester.element(find.byType(Scrollbar).first));
    expect(
      contextTheme.scrollbarTheme.thumbVisibility?.resolve({
        WidgetState.disabled,
      }),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });
}
