import 'package:flutter/material.dart';

/// Accent themes shipped with Phoenix Player.
enum PhoenixAccent { green, blue, orange, pink, purple, black }

extension PhoenixAccentX on PhoenixAccent {
  String get label => switch (this) {
    PhoenixAccent.green => 'Green',
    PhoenixAccent.blue => 'Blue',
    PhoenixAccent.orange => 'Orange',
    PhoenixAccent.pink => 'Pink',
    PhoenixAccent.purple => 'Purple',
    PhoenixAccent.black => 'Black',
  };
}

/// One selectable full-player background gradient.
@immutable
class BackgroundGradientPreset {
  const BackgroundGradientPreset(this.name, this.colors);

  final String name;

  /// Gradient stops, top → bottom (before theme blending).
  final List<Color> colors;
}

/// Gradient presets for the player background. Index 0 ("Ambient") uses
/// the current track's cover palette; the rest are fixed aesthetics that
/// are alpha-blended toward the theme surfaces at paint time (see
/// full_player's `_AmbientStage`).
const backgroundGradientPresets = <BackgroundGradientPreset>[
  BackgroundGradientPreset('Ambient', []),
  BackgroundGradientPreset('Midnight', [
    Color(0xFF2B3A8F),
    Color(0xFF141E4E),
    Color(0xFF0B1128),
  ]),
  BackgroundGradientPreset('Emerald', [
    Color(0xFF147A4D),
    Color(0xFF0B3D2C),
    Color(0xFF061F18),
  ]),
  BackgroundGradientPreset('Sunset', [
    Color(0xFFB8541F),
    Color(0xFF6E2A4A),
    Color(0xFF2A1226),
  ]),
  BackgroundGradientPreset('Rose', [
    Color(0xFF8F2B56),
    Color(0xFF471A38),
    Color(0xFF1E0E20),
  ]),
  BackgroundGradientPreset('Mono', [
    Color(0xFF4A4A52),
    Color(0xFF26262C),
    Color(0xFF131317),
  ]),
];

/// The exact palette values extracted from the Phoenix Player resources
/// (`green_night_bg_main`, `green_light_brand_main`, ...).
@immutable
class PhoenixPalette {
  const PhoenixPalette({
    required this.bgMain,
    required this.bgOverlay,
    required this.bgOverlayTop,
    required this.brandBg,
    required this.brandContent,
    required this.brandMain,
    required this.contentMain,
    required this.contentSoft,
    required this.contentWeak,
    required this.isDark,
  });

  final Color bgMain;
  final Color bgOverlay;
  final Color bgOverlayTop;
  final Color brandBg;
  final Color brandContent;
  final Color brandMain;
  final Color contentMain;
  final Color contentSoft;
  final Color contentWeak;
  final bool isDark;

  /// Sidebar + custom title bar ("chrome") background. In dark mode this
  /// is the deep accent shade (e.g. deep blue for the blue accent), so the
  /// menu and top bar follow the chosen theme color; in light mode it
  /// stays the plain main background.
  Color get chromeBg => isDark ? bgOverlayTop : bgMain;

  /// Slightly lifted surface used for hovered rows and raised cards.
  Color get surfaceRaised => Color.alphaBlend(
    contentMain.withValues(alpha: isDark ? 0.045 : 0.55),
    bgOverlay,
  );

  Color get surfaceSunken => Color.alphaBlend(
    isDark
        ? Colors.black.withValues(alpha: 0.16)
        : Colors.black.withValues(alpha: 0.035),
    bgMain,
  );

  Color get hairline => contentMain.withValues(alpha: isDark ? 0.07 : 0.08);

  Color get shadow => isDark
      ? Colors.black.withValues(alpha: 0.45)
      : brandMain.withValues(alpha: 0.18);

  LinearGradient get overlayGradient => LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [bgOverlayTop, bgMain],
  );

  static const Map<PhoenixAccent, PhoenixPalette> dark = {
    PhoenixAccent.green: PhoenixPalette(
      bgMain: Color(0xFF16271F),
      bgOverlay: Color(0xFF153C2A),
      bgOverlayTop: Color(0xFF144D32),
      brandBg: Color(0xFF1D3A2D),
      brandContent: Color(0xFF15E082),
      brandMain: Color(0xFF12C371),
      contentMain: Color(0xFFF0FBF6),
      contentSoft: Color(0x99F0FBF6),
      contentWeak: Color(0x5CF0FBF6),
      isDark: true,
    ),
    PhoenixAccent.blue: PhoenixPalette(
      bgMain: Color(0xFF12202E),
      bgOverlay: Color(0xFF102C47),
      bgOverlayTop: Color(0xFF08335E),
      brandBg: Color(0xFF1D303A),
      brandContent: Color(0xFF54B7FF),
      brandMain: Color(0xFF2596FF),
      contentMain: Color(0xFFF3F6F8),
      contentSoft: Color(0x99F3F6F8),
      contentWeak: Color(0x5CF3F6F8),
      isDark: true,
    ),
    PhoenixAccent.orange: PhoenixPalette(
      bgMain: Color(0xFF231814),
      bgOverlay: Color(0xFF381E14),
      bgOverlayTop: Color(0xFF482214),
      brandBg: Color(0xFF3A251D),
      brandContent: Color(0xFFFD8C63),
      brandMain: Color(0xFFFD7846),
      contentMain: Color(0xFFFBF3F0),
      contentSoft: Color(0x99FBF3F0),
      contentWeak: Color(0x5CFBF3F0),
      isDark: true,
    ),
    PhoenixAccent.pink: PhoenixPalette(
      bgMain: Color(0xFF2A181A),
      bgOverlay: Color(0xFF40171C),
      bgOverlayTop: Color(0xFF50161C),
      brandBg: Color(0xFF3A1D20),
      brandContent: Color(0xFFF56A77),
      brandMain: Color(0xFFF44F5E),
      contentMain: Color(0xFFFBF0F1),
      contentSoft: Color(0x99FBF0F1),
      contentWeak: Color(0x5CFBF0F1),
      isDark: true,
    ),
    PhoenixAccent.purple: PhoenixPalette(
      bgMain: Color(0xFF2A1827),
      bgOverlay: Color(0xFF401738),
      bgOverlayTop: Color(0xFF501644),
      brandBg: Color(0xFF3A1D36),
      brandContent: Color(0xFFE06CCE),
      brandMain: Color(0xFFDA52C5),
      contentMain: Color(0xFFFBF0F9),
      contentSoft: Color(0x99FBF0F9),
      contentWeak: Color(0x5CFBF0F9),
      isDark: true,
    ),
    PhoenixAccent.black: PhoenixPalette(
      bgMain: Color(0xFF0B0B0E),
      bgOverlay: Color(0xFF16161B),
      bgOverlayTop: Color(0xFF1F1F27),
      brandBg: Color(0xFF1A1A21),
      brandContent: Color(0xFFE8E8EE),
      brandMain: Color(0xFFA7A7B3),
      contentMain: Color(0xFFF4F4F6),
      contentSoft: Color(0x99F4F4F6),
      contentWeak: Color(0x5CF4F4F6),
      isDark: true,
    ),
  };

  static const Map<PhoenixAccent, PhoenixPalette> light = {
    PhoenixAccent.green: PhoenixPalette(
      bgMain: Color(0xFFE2F8EE),
      bgOverlay: Color(0xFFF2FDF8),
      bgOverlayTop: Color(0xFFCCFAE5),
      brandBg: Color(0xFFCAF4E0),
      brandContent: Color(0xFF11C571),
      brandMain: Color(0xFF14EA86),
      contentMain: Color(0xFF042516),
      contentSoft: Color(0x99042516),
      contentWeak: Color(0x5C042516),
      isDark: false,
    ),
    PhoenixAccent.blue: PhoenixPalette(
      bgMain: Color(0xFFE2EEFA),
      bgOverlay: Color(0xFFF1F8FD),
      bgOverlayTop: Color(0xFFCAE3FC),
      brandBg: Color(0xFFCAE5F4),
      brandContent: Color(0xFF0782F3),
      brandMain: Color(0xFF2596FF),
      contentMain: Color(0xFF041525),
      contentSoft: Color(0x99041525),
      contentWeak: Color(0x5C041525),
      isDark: false,
    ),
    PhoenixAccent.orange: PhoenixPalette(
      bgMain: Color(0xFFFAE8E2),
      bgOverlay: Color(0xFFFEF4F1),
      bgOverlayTop: Color(0xFFFCD6C9),
      brandBg: Color(0xFFF4D5CA),
      brandContent: Color(0xFFEF5F2A),
      brandMain: Color(0xFFFB7746),
      contentMain: Color(0xFF250D04),
      contentSoft: Color(0x99250D04),
      contentWeak: Color(0x5C250D04),
      isDark: false,
    ),
    PhoenixAccent.pink: PhoenixPalette(
      bgMain: Color(0xFFFAE2E4),
      bgOverlay: Color(0xFFFEF1F2),
      bgOverlayTop: Color(0xFFFCC9CE),
      brandBg: Color(0xFFF4CACD),
      brandContent: Color(0xFFE94452),
      brandMain: Color(0xFFF6606D),
      contentMain: Color(0xFF250407),
      contentSoft: Color(0x99250407),
      contentWeak: Color(0x5C250407),
      isDark: false,
    ),
    PhoenixAccent.purple: PhoenixPalette(
      bgMain: Color(0xFFFAE2F6),
      bgOverlay: Color(0xFFFEF1FB),
      bgOverlayTop: Color(0xFFFCC9F4),
      brandBg: Color(0xFFF4CAEE),
      brandContent: Color(0xFFE91BCA),
      brandMain: Color(0xFFED41D3),
      contentMain: Color(0xFF250420),
      contentSoft: Color(0x99250420),
      contentWeak: Color(0x5C250420),
      isDark: false,
    ),
    PhoenixAccent.black: PhoenixPalette(
      bgMain: Color(0xFFEDEDEF),
      bgOverlay: Color(0xFFF8F8FA),
      bgOverlayTop: Color(0xFFDBDBE1),
      brandBg: Color(0xFFD9D9DF),
      brandContent: Color(0xFF2B2B33),
      brandMain: Color(0xFF141419),
      contentMain: Color(0xFF111116),
      contentSoft: Color(0x99111116),
      contentWeak: Color(0x5C111116),
      isDark: false,
    ),
  };

  static PhoenixPalette resolve(PhoenixAccent accent, Brightness brightness) =>
      (brightness == Brightness.dark ? dark : light)[accent]!;
}

/// Exposed through the theme so any widget can read Phoenix's tokens.
@immutable
class PhoenixColors extends ThemeExtension<PhoenixColors> {
  const PhoenixColors({required this.palette, required this.accent});

  final PhoenixPalette palette;
  final PhoenixAccent accent;

  Color get bgMain => palette.bgMain;
  Color get bgOverlay => palette.bgOverlay;
  Color get bgOverlayTop => palette.bgOverlayTop;
  Color get brandBg => palette.brandBg;
  Color get brandContent => palette.brandContent;
  Color get brandMain => palette.brandMain;
  Color get contentMain => palette.contentMain;
  Color get contentSoft => palette.contentSoft;
  Color get contentWeak => palette.contentWeak;
  Color get hairline => palette.hairline;
  Color get chromeBg => palette.chromeBg;
  Color get surfaceRaised => palette.surfaceRaised;
  bool get isDark => palette.isDark;

  static PhoenixColors of(BuildContext context) =>
      Theme.of(context).extension<PhoenixColors>()!;

  @override
  PhoenixColors copyWith({PhoenixPalette? palette, PhoenixAccent? accent}) =>
      PhoenixColors(
        palette: palette ?? this.palette,
        accent: accent ?? this.accent,
      );

  @override
  PhoenixColors lerp(ThemeExtension<PhoenixColors>? other, double t) {
    if (other is! PhoenixColors) return this;
    return PhoenixColors(
      accent: t < 0.5 ? accent : other.accent,
      palette: PhoenixPalette(
        bgMain: Color.lerp(bgMain, other.bgMain, t)!,
        bgOverlay: Color.lerp(bgOverlay, other.bgOverlay, t)!,
        bgOverlayTop: Color.lerp(bgOverlayTop, other.bgOverlayTop, t)!,
        brandBg: Color.lerp(brandBg, other.brandBg, t)!,
        brandContent: Color.lerp(brandContent, other.brandContent, t)!,
        brandMain: Color.lerp(brandMain, other.brandMain, t)!,
        contentMain: Color.lerp(contentMain, other.contentMain, t)!,
        contentSoft: Color.lerp(contentSoft, other.contentSoft, t)!,
        contentWeak: Color.lerp(contentWeak, other.contentWeak, t)!,
        isDark: t < 0.5 ? isDark : other.isDark,
      ),
    );
  }
}

extension PhoenixContextX on BuildContext {
  PhoenixColors get phoenix => PhoenixColors.of(this);
  TextTheme get texts => Theme.of(this).textTheme;
  ColorScheme get scheme => Theme.of(this).colorScheme;
}

const String kUiFont = 'Segoe UI';
const String kDisplayFont = 'TiltWarp';

/// Running app version (keep in sync with pubspec.yaml on release).
const String kAppVersion = '1.2.1';

ThemeData buildPhoenixTheme(PhoenixPalette palette, PhoenixAccent accent) {
  final colors = PhoenixColors(palette: palette, accent: accent);
  final scheme = ColorScheme(
    brightness: palette.isDark ? Brightness.dark : Brightness.light,
    primary: palette.brandMain,
    onPrimary: palette.isDark ? palette.bgMain : Colors.white,
    primaryContainer: palette.brandBg,
    onPrimaryContainer: palette.brandContent,
    secondary: palette.brandContent,
    onSecondary: palette.isDark ? palette.bgMain : Colors.white,
    secondaryContainer: palette.brandBg,
    onSecondaryContainer: palette.brandContent,
    tertiary: palette.brandContent,
    onTertiary: palette.bgMain,
    error: const Color(0xFFFF6B6B),
    onError: Colors.white,
    surface: palette.bgOverlay,
    onSurface: palette.contentMain,
    surfaceContainerHighest: palette.surfaceRaised,
    onSurfaceVariant: palette.contentSoft,
    outline: palette.contentWeak,
    outlineVariant: palette.hairline,
    shadow: Colors.black,
    scrim: Colors.black,
    inverseSurface: palette.contentMain,
    onInverseSurface: palette.bgMain,
    inversePrimary: palette.brandContent,
  );

  final base = ThemeData(
    useMaterial3: true,
    brightness: palette.isDark ? Brightness.dark : Brightness.light,
    colorScheme: scheme,
    fontFamily: kUiFont,
    scaffoldBackgroundColor: palette.bgMain,
    canvasColor: palette.bgMain,
    dividerColor: palette.hairline,
    // No ripple on tap anywhere: ripples allocate ink features + tickers on
    // every press and add tap jank. Hover/active colors give instant feedback.
    splashFactory: NoSplash.splashFactory,
    splashColor: Colors.transparent,
    visualDensity: VisualDensity.comfortable,
    hoverColor: palette.contentMain.withValues(alpha: 0.04),
    highlightColor: palette.contentMain.withValues(alpha: 0.05),
  );

  return base.copyWith(
    extensions: [colors],
    textTheme: base.textTheme.copyWith(
      displayLarge: const TextStyle(
        fontFamily: kDisplayFont,
        fontSize: 52,
        height: 1.02,
        letterSpacing: 0.5,
        fontWeight: FontWeight.w400,
      ),
      displayMedium: const TextStyle(
        fontFamily: kDisplayFont,
        fontSize: 40,
        height: 1.05,
        letterSpacing: 0.5,
        fontWeight: FontWeight.w400,
      ),
      displaySmall: const TextStyle(
        fontFamily: kDisplayFont,
        fontSize: 32,
        height: 1.08,
        letterSpacing: 0.4,
        fontWeight: FontWeight.w400,
      ),
      headlineLarge: TextStyle(
        fontSize: 28,
        height: 1.18,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.6,
        color: palette.contentMain,
      ),
      headlineMedium: TextStyle(
        fontSize: 22,
        height: 1.2,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        color: palette.contentMain,
      ),
      headlineSmall: TextStyle(
        fontSize: 18,
        height: 1.25,
        fontWeight: FontWeight.w600,
        color: palette.contentMain,
      ),
      titleLarge: TextStyle(
        fontSize: 17,
        height: 1.3,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.1,
        color: palette.contentMain,
      ),
      titleMedium: TextStyle(
        fontSize: 15,
        height: 1.3,
        fontWeight: FontWeight.w600,
        color: palette.contentMain,
      ),
      titleSmall: TextStyle(
        fontSize: 13.5,
        height: 1.3,
        fontWeight: FontWeight.w600,
        color: palette.contentMain,
      ),
      bodyLarge: TextStyle(
        fontSize: 15,
        height: 1.45,
        fontWeight: FontWeight.w400,
        color: palette.contentMain,
      ),
      bodyMedium: TextStyle(
        fontSize: 13.5,
        height: 1.45,
        fontWeight: FontWeight.w400,
        color: palette.contentSoft,
      ),
      bodySmall: TextStyle(
        fontSize: 12,
        height: 1.4,
        fontWeight: FontWeight.w400,
        color: palette.contentSoft,
      ),
      labelLarge: TextStyle(
        fontSize: 13.5,
        height: 1.2,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.1,
        color: palette.contentMain,
      ),
      labelMedium: TextStyle(
        fontSize: 11.5,
        height: 1.2,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.5,
        color: palette.contentSoft,
      ),
      labelSmall: TextStyle(
        fontSize: 10.5,
        height: 1.2,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.7,
        color: palette.contentWeak,
      ),
    ),
    iconTheme: IconThemeData(color: palette.contentMain, size: 22),
    scrollbarTheme: ScrollbarThemeData(
      thickness: const WidgetStatePropertyAll(8),
      radius: const Radius.circular(8),
      thumbColor: WidgetStatePropertyAll(
        palette.contentMain.withValues(alpha: 0.28),
      ),
      // Always visible + draggable (users expect to grab the thumb).
      thumbVisibility: const WidgetStatePropertyAll(true),
      crossAxisMargin: 2,
      mainAxisMargin: 6,
    ),
    sliderTheme: SliderThemeData(
      trackHeight: 3,
      activeTrackColor: palette.brandContent,
      inactiveTrackColor: palette.contentMain.withValues(alpha: 0.14),
      thumbColor: palette.brandContent,
      overlayColor: palette.brandContent.withValues(alpha: 0.14),
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
      trackShape: const RoundedRectSliderTrackShape(),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? (palette.isDark ? palette.bgMain : Colors.white)
            : palette.contentSoft,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? palette.brandContent
            : palette.contentMain.withValues(alpha: 0.12),
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      trackOutlineWidth: const WidgetStatePropertyAll(0),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: palette.bgOverlay,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      titleTextStyle: TextStyle(
        fontFamily: kUiFont,
        fontSize: 20,
        fontWeight: FontWeight.w700,
        color: palette.contentMain,
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: palette.bgOverlayTop,
      contentTextStyle: TextStyle(
        fontFamily: kUiFont,
        fontSize: 13.5,
        fontWeight: FontWeight.w500,
        color: palette.contentMain,
      ),
      behavior: SnackBarBehavior.floating,
      elevation: 8,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      insetPadding: const EdgeInsets.all(24),
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 550),
      decoration: BoxDecoration(
        color: palette.isDark ? palette.bgOverlayTop : const Color(0xFF0C2A1A),
        borderRadius: BorderRadius.circular(8),
      ),
      textStyle: const TextStyle(
        fontFamily: kUiFont,
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: Colors.white,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: palette.brandContent,
      selectionColor: palette.brandContent.withValues(alpha: 0.28),
      selectionHandleColor: palette.brandContent,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: palette.isDark ? palette.bgOverlayTop : palette.bgOverlay,
      surfaceTintColor: Colors.transparent,
      elevation: 12,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: palette.hairline),
      ),
      textStyle: TextStyle(
        fontFamily: kUiFont,
        fontSize: 13.5,
        color: palette.contentMain,
      ),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.macOS: FadeForwardsPageTransitionsBuilder(),
      },
    ),
  );
}
