import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phoenix_player/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('created playlist appears and its detail opens', (tester) async {
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({
      'music_folders': [r'C:\Music'],
      'auto_scan': false,
    });

    await tester.pumpWidget(const PhoenixPlayerApp());
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 1800));
    await tester.pump(const Duration(milliseconds: 600));

    await tester.tap(find.text('Playlists').first);
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('New playlist').first);
    await tester.pump(const Duration(milliseconds: 400));

    await tester.enterText(find.byType(TextField), 'Trip Mix');
    await tester.tap(find.text('Create'));
    await tester.pump(const Duration(milliseconds: 500));

    // The new playlist card must be visible immediately (regression: the
    // shell's identical-instance screen cache swallowed the rebuild).
    expect(find.text('Trip Mix'), findsOneWidget);

    await tester.tap(find.text('Trip Mix'));
    await tester.pump(const Duration(milliseconds: 500));

    // Detail view: Add songs affordance for user playlists.
    expect(find.text('Add songs'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
