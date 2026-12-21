import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:phoenix_player/main.dart';
import 'package:phoenix_player/screens/search_overlay.dart';

void main() {
  // Regression: while typing in a text field, single-letter shortcuts
  // (T theme, E equalizer, M mute, ...) must not fire — the letters
  // belong to the editor. The guard used to check
  // `primaryFocus.context.widget is EditableText`, which is always
  // false (the focused context is the field's Focus widget, with
  // EditableText as an ancestor), so shortcuts ran while typing.
  // Kept in its own file: pumping PhoenixPlayerApp disposes the
  // AudioService singleton on teardown, which would break a second
  // app-pumping test in the same file.
  testWidgets('typing in the search field does not fire shortcuts', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({
      'music_folders': [r'C:\Music'],
      'auto_scan': false,
    });

    await tester.pumpWidget(const PhoenixPlayerApp());
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 600));

    // Open search (Ctrl+F) and focus its text field.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump(const Duration(milliseconds: 300));

    // Scope to the search overlay: IndexedStack screens behind it also
    // contain (hidden) text fields that a bare byType finder would hit.
    final field = find.descendant(
      of: find.byType(SearchOverlay),
      matching: find.byType(TextField),
    );
    expect(field, findsOneWidget);
    await tester.tap(field);
    await tester.pump(const Duration(milliseconds: 100));

    ThemeMode? themeModeOfApp() =>
        tester.widget<MaterialApp>(find.byType(MaterialApp).first).themeMode;
    final themeBefore = themeModeOfApp();

    // T/E/M are shortcut letters: while the search field is focused
    // they must reach the editor, not fire their actions.
    // (tester.sendKeyEvent does not synthesize text input into
    // EditableText in this harness, so insertion itself is verified
    // below via enterText on the same field; the regression being
    // pinned is the shortcut suppression.)
    await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
    await tester.pump(const Duration(milliseconds: 100));

    expect(themeModeOfApp(), themeBefore);
    expect(find.byType(Dialog), findsNothing);
    expect(tester.takeException(), isNull);

    // The descendant-scoped field really is the editable one.
    await tester.enterText(field, 'tem');
    await tester.pump(const Duration(milliseconds: 100));
    final editable = tester.widget<EditableText>(
      find.descendant(
        of: find.byType(SearchOverlay),
        matching: find.byType(EditableText),
      ),
    );
    expect(editable.controller.text, 'tem');

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
