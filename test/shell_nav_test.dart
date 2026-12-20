import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:phoenix_player/main.dart';

void main() {
  testWidgets('sidebar navigation switches pages on the first tap', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    // Seed a (nonexistent) music folder so the first-run folder prompt does
    // not interrupt the test; scanning it simply finds no files.
    SharedPreferences.setMockInitialValues({
      'music_folders': [r'C:\Music'],
      'auto_scan': false,
    });

    await tester.pumpWidget(const PhoenixPlayerApp());
    // Let services initialize and the splash screen (1700ms) fade away.
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 1800));
    await tester.pump(const Duration(milliseconds: 600));

    // Home with an empty library: no demo catalogue anymore.
    expect(find.text('Your library is empty'), findsNothing); // folders seeded
    expect(find.text('No songs found yet'), findsWidgets);
    expect(find.text('No music yet'), findsOneWidget); // empty mini player
    expect(find.text('YOUR LIBRARY'), findsNothing);

    // Regression: navigation used to lag one tap behind because the root
    // widget only rebuilt on theme/accent changes.
    await tester.tap(find.text('Music').first);
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('YOUR LIBRARY'), findsOneWidget);
    expect(find.text('No songs yet'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Settings').first);
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('MAKE IT YOURS'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
