import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phoenix_player/theme/phoenix_theme.dart';

void main() {
  test('every accent resolves a dark and light palette', () {
    for (final accent in PhoenixAccent.values) {
      final dark = PhoenixPalette.resolve(accent, Brightness.dark);
      final light = PhoenixPalette.resolve(accent, Brightness.light);
      expect(dark.isDark, isTrue);
      expect(light.isDark, isFalse);
      expect(dark.brandContent, isNot(light.brandContent));
      expect(dark.bgMain, isNot(light.bgMain));
    }
  });

  test('chrome follows the accent in dark mode, plain in light mode', () {
    for (final accent in PhoenixAccent.values) {
      final dark = PhoenixPalette.resolve(accent, Brightness.dark);
      final light = PhoenixPalette.resolve(accent, Brightness.light);
      // Dark chrome is the deep accent shade (sidebar + title bar).
      expect(dark.chromeBg, dark.bgOverlayTop);
      // Light chrome is unchanged (plain main background).
      expect(light.chromeBg, light.bgMain);
    }
    // Distinct deep shades per accent (blue accent => deep blue chrome).
    final blues = PhoenixPalette.resolve(PhoenixAccent.blue, Brightness.dark);
    expect(blues.chromeBg, const Color(0xFF08335E));
  });

  test('theme exposes the Phoenix tokens extension', () {
    final theme = buildPhoenixTheme(
      PhoenixPalette.resolve(PhoenixAccent.green, Brightness.dark),
      PhoenixAccent.green,
    );
    final tokens = theme.extension<PhoenixColors>();
    expect(tokens, isNotNull);
    expect(tokens!.brandContent, const Color(0xFF15E082));
    expect(tokens.accent, PhoenixAccent.green);
  });
}
