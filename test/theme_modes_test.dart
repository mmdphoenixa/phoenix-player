import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phoenix_player/theme/phoenix_theme.dart';

/// Light/dark mode verification across all accent palettes: every
/// resolved palette must be complete, flag its brightness correctly,
/// and keep brand colours distinct per accent.
void main() {
  test('all accents resolve in both brightnesses', () {
    for (final accent in PhoenixAccent.values) {
      final dark = PhoenixPalette.resolve(accent, Brightness.dark);
      final light = PhoenixPalette.resolve(accent, Brightness.light);
      expect(dark.isDark, isTrue, reason: '$accent dark');
      expect(light.isDark, isFalse, reason: '$accent light');
      for (final palette in [dark, light]) {
        // No transparent/zero colors anywhere in the token set.
        for (final color in [
          palette.bgMain,
          palette.bgOverlay,
          palette.bgOverlayTop,
          palette.brandBg,
          palette.brandContent,
          palette.brandMain,
          palette.contentMain,
          palette.contentSoft,
          palette.contentWeak,
        ]) {
          expect(color.a, greaterThan(0), reason: '$accent $palette');
        }
        // Derived tokens must not throw and must stay opaque-ish.
        expect(palette.surfaceRaised.a, greaterThan(0));
        expect(palette.surfaceSunken.a, greaterThan(0));
        expect(palette.hairline.a, greaterThan(0));
      }
      // The dark/light surface tokens always differ even where an
      // accent keeps the same brand colour in both modes (e.g. blue).
      expect(dark.bgMain, isNot(light.bgMain), reason: '$accent');
    }
  });

  test('each accent has a distinct brand colour', () {
    final brands = <Color>{
      for (final accent in PhoenixAccent.values)
        PhoenixPalette.resolve(accent, Brightness.dark).brandMain,
    };
    expect(brands.length, PhoenixAccent.values.length);
  });

  test('full themes build for both modes and every accent', () {
    for (final accent in PhoenixAccent.values) {
      for (final brightness in Brightness.values) {
        final palette = PhoenixPalette.resolve(accent, brightness);
        final theme = buildPhoenixTheme(palette, accent);
        expect(theme.brightness, brightness, reason: '$accent $brightness');
        expect(theme.textTheme.displayMedium?.fontFamily, 'TiltWarp');
      }
    }
  });
}
