import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phoenix_player/theme/lark_theme.dart';

void main() {
  test('every accent resolves a dark and light palette', () {
    for (final accent in LarkAccent.values) {
      final dark = LarkPalette.resolve(accent, Brightness.dark);
      final light = LarkPalette.resolve(accent, Brightness.light);
      expect(dark.isDark, isTrue);
      expect(light.isDark, isFalse);
      expect(dark.brandContent, isNot(light.brandContent));
      expect(dark.bgMain, isNot(light.bgMain));
    }
  });

  test('theme exposes the Lark tokens extension', () {
    final theme = buildLarkTheme(
      LarkPalette.resolve(LarkAccent.green, Brightness.dark),
      LarkAccent.green,
    );
    final tokens = theme.extension<LarkColors>();
    expect(tokens, isNotNull);
    expect(tokens!.brandContent, const Color(0xFF15E082));
    expect(tokens.accent, LarkAccent.green);
  });
}
