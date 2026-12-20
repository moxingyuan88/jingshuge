import 'package:material_ui/material_ui.dart';

/// 界面主题风格。键名会写入本机设置，改名会让旧设置回落到默认风格。
///
/// 与桌面端 `DeskThemeStyle` 使用同一组键名与显示名，方便两端保持观感一致。
/// 目前色值只做框架占位，后续可替换 [seed] 或改为完整配色表。
enum AppThemeStyle {
  ochre('赭石', '宣纸朱砂，默认风格', Color(0xFF9D392E)),
  jade('松绿', '青绿山水，清润松石绿', Color(0xFF356756)),
  indigo('墨蓝', '夜砚墨蓝，冷静克制', Color(0xFF35506B)),
  plum('灰紫', '暮山灰紫，柔和低饱和', Color(0xFF6B4A70));

  const AppThemeStyle(this.label, this.description, this.seed);

  final String label;
  final String description;
  final Color seed;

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
}

/// Compact Material 3 theme shared by Android framework screens.
ThemeData buildAppTheme(
  Brightness brightness, {
  AppThemeStyle style = AppThemeStyle.ochre,
}) {
  final scheme = ColorScheme.fromSeed(
    seedColor: style.seed,
    brightness: brightness,
  );
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    scaffoldBackgroundColor: scheme.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 1,
    ),
  );
}
