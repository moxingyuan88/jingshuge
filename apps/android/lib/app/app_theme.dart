import 'package:jingshuge_cover_art/interface_art.dart';
import 'package:material_ui/material_ui.dart';

export 'package:jingshuge_cover_art/interface_art.dart' show AppThemeStyle;

/// 软件界面字体选项（键名持久化在 settings.json）。
const appFontOptions = <(String, String)>[
  ('round', '圆体'),
  ('kai', '楷体'),
  ('sans', '黑体'),
  ('serif', '宋体'),
];

String normalizeAppFontKey(Object? value) {
  for (final (key, _) in appFontOptions) {
    if (value == key) return key;
  }
  return 'round';
}

String? appFontFamily(String fontKey) => switch (normalizeAppFontKey(fontKey)) {
  'kai' => '净书阁楷体',
  'sans' => 'sans-serif',
  'serif' => 'serif',
  _ => 'JingShuGeRound',
};

/// 从同一套纸色和墨色构造控件与页面。
ThemeData buildAppTheme(
  Brightness brightness, {
  AppThemeStyle style = AppThemeStyle.ochre,
  String fontKey = 'round',
}) {
  final palette = style.colorsFor(brightness);
  final generated = ColorScheme.fromSeed(
    seedColor: palette.primary,
    brightness: brightness,
  );
  final scheme = generated.copyWith(
    primary: palette.primary,
    primaryContainer: Color.lerp(palette.card, palette.primary, .15),
    onPrimaryContainer: palette.ink,
    secondaryContainer: Color.lerp(palette.card, palette.secondary, .16),
    onSecondaryContainer: palette.ink,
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
    inversePrimary: brightness == Brightness.light
        ? style.primaryDark
        : style.primaryLight,
    surfaceTint: Colors.transparent,
  );
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    fontFamily: appFontFamily(fontKey),
    scaffoldBackgroundColor: palette.paper,
    cardTheme: CardThemeData(
      color: scheme.surfaceContainerLow,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(style.radius),
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(style.radius),
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHighest.withValues(alpha: .55),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(style.radius * .7),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(style.radius * .7),
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: palette.paper,
      foregroundColor: palette.ink,
      elevation: 0,
      scrolledUnderElevation: 1,
    ),
  );
}
