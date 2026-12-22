import 'package:material_ui/material_ui.dart';

/// 界面主题风格。键名会写入本机设置，改名会让旧设置回落到默认风格。
///
/// 色彩取值与桌面端 `DeskThemeStyle` 的浅色与深色调成对维护。
enum AppThemeStyle {
  ochre(
    '赭石',
    '宣纸暖白，朱砂与青玉',
    hueLight: 44,
    saturationLight: .36,
    hueDark: 190,
    saturationDark: .08,
    primaryLight: Color(0xFF9D392E),
    primaryBrightLight: Color(0xFFB34838),
    secondaryLight: Color(0xFF356756),
    primaryDark: Color(0xFFE99A83),
    primaryBrightDark: Color(0xFFFFB39A),
    secondaryDark: Color(0xFF91C7B3),
  ),
  jade(
    '松绿',
    '灰绿纸面，松针与暖陶',
    hueLight: 150,
    saturationLight: .14,
    hueDark: 150,
    saturationDark: .14,
    primaryLight: Color(0xFF356A52),
    primaryBrightLight: Color(0xFF4B8067),
    secondaryLight: Color(0xFFA45F45),
    primaryDark: Color(0xFF9BCBB0),
    primaryBrightDark: Color(0xFFB6DEC4),
    secondaryDark: Color(0xFFE3A58B),
  ),
  indigo(
    '墨蓝',
    '冷灰蓝纸面，砚墨与青玉',
    hueLight: 210,
    saturationLight: .12,
    hueDark: 210,
    saturationDark: .12,
    primaryLight: Color(0xFF3E5E7B),
    primaryBrightLight: Color(0xFF557493),
    secondaryLight: Color(0xFF4B766A),
    primaryDark: Color(0xFFA9C8E0),
    primaryBrightDark: Color(0xFFC1D8E8),
    secondaryDark: Color(0xFF9BCBB8),
  ),
  plum(
    '灰紫',
    '雾紫纸面，暮山与松叶',
    hueLight: 285,
    saturationLight: .10,
    hueDark: 285,
    saturationDark: .10,
    primaryLight: Color(0xFF705478),
    primaryBrightLight: Color(0xFF866A8E),
    secondaryLight: Color(0xFF607B66),
    primaryDark: Color(0xFFC8ABD0),
    primaryBrightDark: Color(0xFFDBC1E1),
    secondaryDark: Color(0xFFA5C8AD),
  );

  const AppThemeStyle(
    this.label,
    this.description, {
    required this.hueLight,
    required this.saturationLight,
    required this.hueDark,
    required this.saturationDark,
    required this.primaryLight,
    required this.primaryBrightLight,
    required this.secondaryLight,
    required this.primaryDark,
    required this.primaryBrightDark,
    required this.secondaryDark,
  });

  final String label;
  final String description;
  final double hueLight;
  final double saturationLight;
  final double hueDark;
  final double saturationDark;
  final Color primaryLight;
  final Color primaryBrightLight;
  final Color secondaryLight;
  final Color primaryDark;
  final Color primaryBrightDark;
  final Color secondaryDark;

  static AppThemeStyle fromKey(
    Object? value, {
    AppThemeStyle fallback = AppThemeStyle.ochre,
  }) {
    if (value is String) {
      for (final style in values) {
        if (style.name == value) return style;
      }
    }
    return fallback;
  }

  _AppThemePalette _palette(Brightness brightness) {
    if (this == AppThemeStyle.ochre) {
      return brightness == Brightness.light ? _ochreLight : _ochreDark;
    }
    final light = brightness == Brightness.light;
    final hue = light ? hueLight : hueDark;
    final saturation = light ? saturationLight : saturationDark;
    Color neutral(double lightness, [double? valueSaturation]) =>
        HSLColor.fromAHSL(
          1,
          hue,
          valueSaturation ?? saturation,
          lightness,
        ).toColor();
    final paper = neutral(light ? .92 : .105);
    final paperDeep = neutral(light ? .86 : .155);
    final card = neutral(light ? .955 : .175);
    final cardRaised = neutral(light ? .98 : .205);
    final cardSoft = neutral(light ? .93 : .19);
    return _AppThemePalette(
      paper: paper,
      paperDeep: paperDeep,
      card: card,
      cardRaised: cardRaised,
      cardSoft: cardSoft,
      ink: neutral(light ? .14 : .90, .10),
      inkSoft: neutral(light ? .28 : .76, .08),
      line: neutral(light ? .78 : .31, .12),
      primary: light ? primaryLight : primaryDark,
      primaryBright: light ? primaryBrightLight : primaryBrightDark,
      secondary: light ? secondaryLight : secondaryDark,
      onAccent: light ? const Color(0xFFFFF9F0) : neutral(.12, .2),
    );
  }
}

const _ochreLight = _AppThemePalette(
  paper: Color(0xFFF2EEE3),
  paperDeep: Color(0xFFE7E0CF),
  card: Color(0xFFF9F6ED),
  cardRaised: Color(0xFFFFFCF4),
  cardSoft: Color(0xFFF4EFE3),
  ink: Color(0xFF282923),
  inkSoft: Color(0xFF4E5048),
  line: Color(0xFFD4CCB9),
  primary: Color(0xFF9D392E),
  primaryBright: Color(0xFFB34838),
  secondary: Color(0xFF356756),
  onAccent: Color(0xFFFFF8EE),
);

const _ochreDark = _AppThemePalette(
  paper: Color(0xFF171A1B),
  paperDeep: Color(0xFF222829),
  card: Color(0xFF252B2C),
  cardRaised: Color(0xFF2C3334),
  cardSoft: Color(0xFF282F30),
  ink: Color(0xFFE9E6DC),
  inkSoft: Color(0xFFC2C4BC),
  line: Color(0xFF424C4C),
  primary: Color(0xFFE99A83),
  primaryBright: Color(0xFFFFB39A),
  secondary: Color(0xFF91C7B3),
  onAccent: Color(0xFF251B17),
);

class _AppThemePalette {
  const _AppThemePalette({
    required this.paper,
    required this.paperDeep,
    required this.card,
    required this.cardRaised,
    required this.cardSoft,
    required this.ink,
    required this.inkSoft,
    required this.line,
    required this.primary,
    required this.primaryBright,
    required this.secondary,
    required this.onAccent,
  });
  final Color paper;
  final Color paperDeep;
  final Color card;
  final Color cardRaised;
  final Color cardSoft;
  final Color ink;
  final Color inkSoft;
  final Color line;
  final Color primary;
  final Color primaryBright;
  final Color secondary;
  final Color onAccent;
}

/// Material 3 surfaces follow the same paper, card and ink tones as desktop.
ThemeData buildAppTheme(
  Brightness brightness, {
  AppThemeStyle style = AppThemeStyle.ochre,
}) {
  final palette = style._palette(brightness);
  final generated = ColorScheme.fromSeed(
    seedColor: palette.primary,
    brightness: brightness,
  );
  final scheme = generated.copyWith(
    primary: palette.primary,
    onPrimary: palette.onAccent,
    secondary: palette.secondary,
    onSecondary: palette.onAccent,
    surface: palette.paper,
    surfaceDim: palette.paperDeep,
    surfaceBright: palette.cardRaised,
    surfaceContainerLowest: brightness == Brightness.light
        ? palette.cardRaised
        : palette.paper,
    surfaceContainerLow: brightness == Brightness.light
        ? palette.card
        : palette.paperDeep,
    surfaceContainer: brightness == Brightness.light
        ? palette.cardSoft
        : palette.card,
    surfaceContainerHigh: brightness == Brightness.light
        ? palette.paper
        : palette.cardSoft,
    surfaceContainerHighest: brightness == Brightness.light
        ? palette.paperDeep
        : palette.cardRaised,
    onSurface: palette.ink,
    onSurfaceVariant: palette.inkSoft,
    outline: palette.line,
    outlineVariant: palette.line.withValues(
      alpha: brightness == Brightness.light ? .58 : .62,
    ),
    inverseSurface: palette.ink,
    onInverseSurface: palette.paper,
    inversePrimary: palette.primaryBright,
    surfaceTint: Colors.transparent,
  );
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    fontFamily: 'JingShuGeRound',
    scaffoldBackgroundColor: palette.paper,
    appBarTheme: AppBarTheme(
      backgroundColor: palette.paper,
      foregroundColor: palette.ink,
      elevation: 0,
      scrolledUnderElevation: 1,
    ),
  );
}
