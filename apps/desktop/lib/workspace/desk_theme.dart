import 'package:material_ui/material_ui.dart';

/// 宣纸、淡墨、朱砂与青玉。浅色取古画设色，深色取夜砚水光。
@immutable
class DeskPalette extends ThemeExtension<DeskPalette> {
  const DeskPalette({
    required this.brightness,
    required this.paper,
    required this.paperDeep,
    required this.card,
    required this.cardRaised,
    required this.cardSoft,
    required this.ink,
    required this.inkSoft,
    required this.inkFaint,
    required this.line,
    required this.lineSoft,
    required this.cinnabar,
    required this.cinnabarBright,
    required this.cinnabarWash,
    required this.cinnabarFaint,
    required this.jade,
    required this.jadeWash,
    required this.gold,
    required this.goldWash,
    required this.warning,
    required this.warningWash,
    required this.onAccent,
    required this.hover,
    required this.headerTop,
    required this.headerBottom,
    required this.glowTop,
    required this.glowBottom,
    required this.fiber,
    required this.shadowSoft,
    required this.shadowStrong,
  });

  final Brightness brightness;
  final Color paper;
  final Color paperDeep;
  final Color card;
  final Color cardRaised;
  final Color cardSoft;
  final Color ink;
  final Color inkSoft;
  final Color inkFaint;
  final Color line;
  final Color lineSoft;
  final Color cinnabar;
  final Color cinnabarBright;
  final Color cinnabarWash;
  final Color cinnabarFaint;
  final Color jade;
  final Color jadeWash;
  final Color gold;
  final Color goldWash;
  final Color warning;
  final Color warningWash;
  final Color onAccent;
  final Color hover;
  final Color headerTop;
  final Color headerBottom;
  final Color glowTop;
  final Color glowBottom;
  final Color fiber;
  final Color shadowSoft;
  final Color shadowStrong;

  bool get isDark => brightness == Brightness.dark;

  static const light = DeskPalette(
    brightness: Brightness.light,
    paper: Color(0xFFF2EEE3),
    paperDeep: Color(0xFFE7E0CF),
    card: Color(0xFFF9F6ED),
    cardRaised: Color(0xFFFFFCF4),
    cardSoft: Color(0xFFF4EFE3),
    ink: Color(0xFF282923),
    inkSoft: Color(0xFF4E5048),
    inkFaint: Color(0xFF706D62),
    line: Color(0xFFD4CCB9),
    lineSoft: Color(0x80D7CFBD),
    cinnabar: Color(0xFF9D392E),
    cinnabarBright: Color(0xFFB34838),
    cinnabarWash: Color(0x1FB34838),
    cinnabarFaint: Color(0x0FB34838),
    jade: Color(0xFF356756),
    jadeWash: Color(0x18356756),
    gold: Color(0xFFB08D4F),
    goldWash: Color(0x1FB08D4F),
    warning: Color(0xFF956015),
    warningWash: Color(0x1A956015),
    onAccent: Color(0xFFFFF8EE),
    hover: Color(0xFFFFFFFF),
    headerTop: Color(0xF2F9F6ED),
    headerBottom: Color(0x99F2EEE3),
    glowTop: Color(0xFFFAF6EA),
    glowBottom: Color(0xFFEDE6D7),
    fiber: Color(0x062B2620),
    shadowSoft: Color(0x1F2B2620),
    shadowStrong: Color(0x522B2620),
  );

  static const dark = DeskPalette(
    brightness: Brightness.dark,
    paper: Color(0xFF171A1B),
    paperDeep: Color(0xFF222829),
    card: Color(0xFF252B2C),
    cardRaised: Color(0xFF2C3334),
    cardSoft: Color(0xFF282F30),
    ink: Color(0xFFE9E6DC),
    inkSoft: Color(0xFFC2C4BC),
    inkFaint: Color(0xFF9DA6A1),
    line: Color(0xFF424C4C),
    lineSoft: Color(0x664C5857),
    cinnabar: Color(0xFFE99A83),
    cinnabarBright: Color(0xFFFFB39A),
    cinnabarWash: Color(0x29E99A83),
    cinnabarFaint: Color(0x1AE99A83),
    jade: Color(0xFF91C7B3),
    jadeWash: Color(0x2891C7B3),
    gold: Color(0xFFC9AE7B),
    goldWash: Color(0x24C9AE7B),
    warning: Color(0xFFD9A66E),
    warningWash: Color(0x24D9A66E),
    onAccent: Color(0xFF251B17),
    hover: Color(0xFF343D3E),
    headerTop: Color(0xF0252B2C),
    headerBottom: Color(0x99171A1B),
    glowTop: Color(0xFF303A39),
    glowBottom: Color(0xFF1E2527),
    fiber: Color(0x04FFF8E6),
    shadowSoft: Color(0x80000000),
    shadowStrong: Color(0xCC000000),
  );

  /// 其余风格的明暗配对由 [_buildThemePalette] 统一生成。
  /// 后续逐套精修配色时，可直接把这里替换为手写常量。
  static final jadeLight = _buildThemePalette(
    brightness: Brightness.light,
    paperHue: 150,
    paperSaturation: .10,
    accent: const Color(0xFF2F6B57),
    accentBright: const Color(0xFF3F8069),
    secondary: const Color(0xFF9D392E),
    gold: const Color(0xFFB08D4F),
    warning: const Color(0xFF956015),
  );

  static final jadeDark = _buildThemePalette(
    brightness: Brightness.dark,
    paperHue: 150,
    paperSaturation: .10,
    accent: const Color(0xFF8FCDB4),
    accentBright: const Color(0xFFAEE0CB),
    secondary: const Color(0xFFE99A83),
    gold: const Color(0xFFC9AE7B),
    warning: const Color(0xFFD9A66E),
  );

  static final indigoLight = _buildThemePalette(
    brightness: Brightness.light,
    paperHue: 210,
    paperSaturation: .07,
    accent: const Color(0xFF35506B),
    accentBright: const Color(0xFF446486),
    secondary: const Color(0xFF356756),
    gold: const Color(0xFFA98B55),
    warning: const Color(0xFF956015),
  );

  static final indigoDark = _buildThemePalette(
    brightness: Brightness.dark,
    paperHue: 210,
    paperSaturation: .07,
    accent: const Color(0xFF9DBBD6),
    accentBright: const Color(0xFFBBD3E8),
    secondary: const Color(0xFF91C7B3),
    gold: const Color(0xFFC2B08A),
    warning: const Color(0xFFD9A66E),
  );

  static final plumLight = _buildThemePalette(
    brightness: Brightness.light,
    paperHue: 285,
    paperSaturation: .06,
    accent: const Color(0xFF6B4A70),
    accentBright: const Color(0xFF825D88),
    secondary: const Color(0xFF356756),
    gold: const Color(0xFFA98B55),
    warning: const Color(0xFF956015),
  );

  static final plumDark = _buildThemePalette(
    brightness: Brightness.dark,
    paperHue: 285,
    paperSaturation: .06,
    accent: const Color(0xFFC7A9CE),
    accentBright: const Color(0xFFDCC4E1),
    secondary: const Color(0xFF91C7B3),
    gold: const Color(0xFFC2B08A),
    warning: const Color(0xFFD9A66E),
  );

  @override
  DeskPalette copyWith({
    Brightness? brightness,
    Color? paper,
    Color? paperDeep,
    Color? card,
    Color? cardRaised,
    Color? cardSoft,
    Color? ink,
    Color? inkSoft,
    Color? inkFaint,
    Color? line,
    Color? lineSoft,
    Color? cinnabar,
    Color? cinnabarBright,
    Color? cinnabarWash,
    Color? cinnabarFaint,
    Color? jade,
    Color? jadeWash,
    Color? gold,
    Color? goldWash,
    Color? warning,
    Color? warningWash,
    Color? onAccent,
    Color? hover,
    Color? headerTop,
    Color? headerBottom,
    Color? glowTop,
    Color? glowBottom,
    Color? fiber,
    Color? shadowSoft,
    Color? shadowStrong,
  }) => DeskPalette(
    brightness: brightness ?? this.brightness,
    paper: paper ?? this.paper,
    paperDeep: paperDeep ?? this.paperDeep,
    card: card ?? this.card,
    cardRaised: cardRaised ?? this.cardRaised,
    cardSoft: cardSoft ?? this.cardSoft,
    ink: ink ?? this.ink,
    inkSoft: inkSoft ?? this.inkSoft,
    inkFaint: inkFaint ?? this.inkFaint,
    line: line ?? this.line,
    lineSoft: lineSoft ?? this.lineSoft,
    cinnabar: cinnabar ?? this.cinnabar,
    cinnabarBright: cinnabarBright ?? this.cinnabarBright,
    cinnabarWash: cinnabarWash ?? this.cinnabarWash,
    cinnabarFaint: cinnabarFaint ?? this.cinnabarFaint,
    jade: jade ?? this.jade,
    jadeWash: jadeWash ?? this.jadeWash,
    gold: gold ?? this.gold,
    goldWash: goldWash ?? this.goldWash,
    warning: warning ?? this.warning,
    warningWash: warningWash ?? this.warningWash,
    onAccent: onAccent ?? this.onAccent,
    hover: hover ?? this.hover,
    headerTop: headerTop ?? this.headerTop,
    headerBottom: headerBottom ?? this.headerBottom,
    glowTop: glowTop ?? this.glowTop,
    glowBottom: glowBottom ?? this.glowBottom,
    fiber: fiber ?? this.fiber,
    shadowSoft: shadowSoft ?? this.shadowSoft,
    shadowStrong: shadowStrong ?? this.shadowStrong,
  );

  @override
  DeskPalette lerp(DeskPalette? other, double t) {
    if (other == null) return this;
    return DeskPalette(
      brightness: t < .5 ? brightness : other.brightness,
      paper: Color.lerp(paper, other.paper, t)!,
      paperDeep: Color.lerp(paperDeep, other.paperDeep, t)!,
      card: Color.lerp(card, other.card, t)!,
      cardRaised: Color.lerp(cardRaised, other.cardRaised, t)!,
      cardSoft: Color.lerp(cardSoft, other.cardSoft, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      inkSoft: Color.lerp(inkSoft, other.inkSoft, t)!,
      inkFaint: Color.lerp(inkFaint, other.inkFaint, t)!,
      line: Color.lerp(line, other.line, t)!,
      lineSoft: Color.lerp(lineSoft, other.lineSoft, t)!,
      cinnabar: Color.lerp(cinnabar, other.cinnabar, t)!,
      cinnabarBright: Color.lerp(cinnabarBright, other.cinnabarBright, t)!,
      cinnabarWash: Color.lerp(cinnabarWash, other.cinnabarWash, t)!,
      cinnabarFaint: Color.lerp(cinnabarFaint, other.cinnabarFaint, t)!,
      jade: Color.lerp(jade, other.jade, t)!,
      jadeWash: Color.lerp(jadeWash, other.jadeWash, t)!,
      gold: Color.lerp(gold, other.gold, t)!,
      goldWash: Color.lerp(goldWash, other.goldWash, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningWash: Color.lerp(warningWash, other.warningWash, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      hover: Color.lerp(hover, other.hover, t)!,
      headerTop: Color.lerp(headerTop, other.headerTop, t)!,
      headerBottom: Color.lerp(headerBottom, other.headerBottom, t)!,
      glowTop: Color.lerp(glowTop, other.glowTop, t)!,
      glowBottom: Color.lerp(glowBottom, other.glowBottom, t)!,
      fiber: Color.lerp(fiber, other.fiber, t)!,
      shadowSoft: Color.lerp(shadowSoft, other.shadowSoft, t)!,
      shadowStrong: Color.lerp(shadowStrong, other.shadowStrong, t)!,
    );
  }
}

/// 多主题框架：用纸张色相 + 主/次强调色生成一整套明暗配色。
///
/// 目前只保证结构与对比度，具体色值属于占位；后续逐套精修时可直接在
/// [DeskPalette] 中改写对应的 `xxxLight` / `xxxDark` 常量，而不用改动调用点。
DeskPalette _buildThemePalette({
  required Brightness brightness,
  required double paperHue,
  required double paperSaturation,
  required Color accent,
  required Color accentBright,
  required Color secondary,
  required Color gold,
  required Color warning,
}) {
  final light = brightness == Brightness.light;
  Color neutral(double lightness, [double? saturation]) => HSLColor.fromAHSL(
    1,
    paperHue,
    saturation ?? paperSaturation,
    lightness,
  ).toColor();
  final paper = neutral(light ? .92 : .105);
  final paperDeep = neutral(light ? .86 : .155);
  final card = neutral(light ? .955 : .175);
  final cardRaised = neutral(light ? .98 : .205);
  final cardSoft = neutral(light ? .93 : .19);
  final line = neutral(light ? .78 : .31, .12);
  return DeskPalette(
    brightness: brightness,
    paper: paper,
    paperDeep: paperDeep,
    card: card,
    cardRaised: cardRaised,
    cardSoft: cardSoft,
    ink: neutral(light ? .14 : .90, .10),
    inkSoft: neutral(light ? .28 : .76, .08),
    inkFaint: neutral(light ? .42 : .63, .07),
    line: line,
    lineSoft: line.withValues(alpha: light ? .5 : .4),
    cinnabar: accent,
    cinnabarBright: accentBright,
    cinnabarWash: accent.withValues(alpha: light ? .12 : .16),
    cinnabarFaint: accent.withValues(alpha: light ? .06 : .10),
    jade: secondary,
    jadeWash: secondary.withValues(alpha: light ? .095 : .16),
    gold: gold,
    goldWash: gold.withValues(alpha: light ? .12 : .14),
    warning: warning,
    warningWash: warning.withValues(alpha: light ? .10 : .14),
    onAccent: light ? const Color(0xFFFFF8EE) : neutral(.12, .2),
    hover: light ? const Color(0xFFFFFFFF) : neutral(.235),
    headerTop: card.withValues(alpha: light ? .95 : .94),
    headerBottom: paper.withValues(alpha: .6),
    glowTop: neutral(light ? .965 : .21),
    glowBottom: neutral(light ? .89 : .13),
    fiber: (light ? Colors.black : Colors.white).withValues(
      alpha: light ? .03 : .015,
    ),
    shadowSoft: Colors.black.withValues(alpha: light ? .12 : .5),
    shadowStrong: Colors.black.withValues(alpha: light ? .32 : .8),
  );
}

/// 可选的界面主题风格。键名会被写入本机偏好，改名会让旧设置回落到默认风格。
enum DeskThemeStyle {
  ochre('赭石', '宣纸、淡墨与朱砂，默认风格'),
  jade('松绿', '青绿山水，清润松石绿'),
  indigo('墨蓝', '夜砚墨蓝，冷静克制'),
  plum('灰紫', '暮山灰紫，柔和低饱和');

  const DeskThemeStyle(this.label, this.description);

  final String label;
  final String description;

  static DeskThemeStyle fromKey(
    Object? value, {
    DeskThemeStyle fallback = DeskThemeStyle.ochre,
  }) {
    if (value is String) {
      for (final style in values) {
        if (style.name == value) return style;
      }
    }
    return fallback;
  }

  DeskPalette palette(Brightness brightness) {
    final light = brightness == Brightness.light;
    return switch (this) {
      DeskThemeStyle.ochre => light ? DeskPalette.light : DeskPalette.dark,
      DeskThemeStyle.jade =>
        light ? DeskPalette.jadeLight : DeskPalette.jadeDark,
      DeskThemeStyle.indigo =>
        light ? DeskPalette.indigoLight : DeskPalette.indigoDark,
      DeskThemeStyle.plum =>
        light ? DeskPalette.plumLight : DeskPalette.plumDark,
    };
  }
}

/// Kept for older widgets and tests that reference the light palette by name.
abstract final class DeskColors {
  static const ink = Color(0xFF282C26);
  static const inkSoft = Color(0xFF55594C);
  static const paper = Color(0xFFF3EFE4);
  static const paperLight = Color(0xFFFCFAF3);
  static const surface = Color(0xFFFCFAF3);
  static const line = Color(0xFFDCD5C3);
  static const red = Color(0xFF9D392E);
  static const redSoft = Color(0x1FB34838);
  static const gold = Color(0xFFB08D4F);
  static const green = Color(0xFF356756);
}

abstract final class DeskType {
  static const serif = '净书阁宋体';
  static const sans = '净书阁黑体';
  static const kai = '净书阁楷体';
  static const fangsong = '净书阁仿宋';
  static const round = '净书阁圆体';
  static const fallback = <String>[
    'Microsoft YaHei UI',
    'Microsoft YaHei',
    'SimSun',
  ];
}

abstract final class DeskTheme {
  static const _minWindow = Size(940, 640);

  static ThemeData get light => lightFor();

  static ThemeData lightFor({
    String fontFamily = DeskType.sans,
    DeskThemeStyle style = DeskThemeStyle.ochre,
  }) => _theme(
    palette: style.palette(Brightness.light),
    brightness: Brightness.light,
    fontFamily: fontFamily,
  );

  static ThemeData get dark => darkFor();

  static ThemeData darkFor({
    String fontFamily = DeskType.sans,
    DeskThemeStyle style = DeskThemeStyle.ochre,
  }) => _theme(
    palette: style.palette(Brightness.dark),
    brightness: Brightness.dark,
    fontFamily: fontFamily,
  );

  static ThemeData _theme({
    required DeskPalette palette,
    required Brightness brightness,
    required String fontFamily,
  }) {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: palette.cinnabar,
          brightness: brightness,
        ).copyWith(
          primary: palette.cinnabar,
          onPrimary: palette.onAccent,
          secondary: palette.jade,
          onSecondary: palette.onAccent,
          surface: palette.card,
          onSurface: palette.ink,
          outline: palette.line,
          outlineVariant: palette.lineSoft,
        );
    final serifFallback = <String>[
      DeskType.fangsong,
      DeskType.kai,
      'SimSun',
      'Microsoft YaHei UI',
    ];
    TextStyle body(double size, {Color? color, double height = 1.6}) =>
        TextStyle(
          fontFamily: fontFamily,
          fontFamilyFallback: DeskType.fallback,
          fontSize: size,
          height: height,
          color: color ?? palette.ink,
          decoration: TextDecoration.none,
        );
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: palette.paper,
      canvasColor: palette.paper,
      fontFamily: fontFamily,
      fontFamilyFallback: DeskType.fallback,
      splashFactory: InkSparkle.splashFactory,
      visualDensity: VisualDensity.standard,
      extensions: <ThemeExtension<dynamic>>[palette],
      textTheme: TextTheme(
        displayLarge: TextStyle(
          fontFamily: DeskType.serif,
          fontFamilyFallback: serifFallback,
          fontSize: 48,
          height: 1.25,
          fontWeight: FontWeight.w700,
          color: palette.ink,
        ),
        displayMedium: TextStyle(
          fontFamily: DeskType.serif,
          fontFamilyFallback: serifFallback,
          fontSize: 34,
          height: 1.3,
          fontWeight: FontWeight.w700,
          color: palette.ink,
        ),
        headlineMedium: TextStyle(
          fontFamily: DeskType.serif,
          fontFamilyFallback: serifFallback,
          fontSize: 24,
          height: 1.35,
          fontWeight: FontWeight.w600,
          color: palette.ink,
        ),
        titleLarge: TextStyle(
          fontFamily: DeskType.serif,
          fontFamilyFallback: serifFallback,
          fontSize: 18,
          height: 1.4,
          fontWeight: FontWeight.w600,
          letterSpacing: .2,
          color: palette.ink,
        ),
        titleMedium: TextStyle(
          fontFamily: DeskType.serif,
          fontFamilyFallback: serifFallback,
          fontSize: 16,
          height: 1.4,
          fontWeight: FontWeight.w600,
          color: palette.ink,
        ),
        titleSmall: body(
          14,
          color: palette.ink,
          height: 1.4,
        ).copyWith(fontWeight: FontWeight.w600),
        bodyLarge: body(16, color: palette.ink, height: 1.72),
        bodyMedium: body(15, color: palette.inkSoft, height: 1.65),
        bodySmall: body(13.5, color: palette.inkFaint, height: 1.55),
        labelLarge: body(
          14.5,
          color: palette.ink,
          height: 1.2,
        ).copyWith(fontWeight: FontWeight.w600, letterSpacing: .2),
        labelMedium: body(
          13.5,
          color: palette.inkSoft,
          height: 1.2,
        ).copyWith(fontWeight: FontWeight.w500),
        labelSmall: body(11, color: palette.inkFaint, height: 1.2),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: palette.cardRaised,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 11,
        ),
        hintStyle: body(
          13,
          color: palette.inkFaint,
        ).copyWith(fontWeight: FontWeight.w400),
        labelStyle: body(13, color: palette.inkSoft),
        floatingLabelStyle: body(12.5, color: palette.cinnabar),
        helperStyle: body(11.5, color: palette.inkFaint),
        errorStyle: body(11.5, color: palette.cinnabar),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: BorderSide(color: palette.line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: BorderSide(color: palette.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: BorderSide(color: palette.cinnabar, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: BorderSide(color: palette.cinnabar),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: BorderSide(color: palette.cinnabar, width: 1.5),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: BorderSide(color: palette.lineSoft),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: palette.cinnabar,
          foregroundColor: palette.onAccent,
          disabledBackgroundColor: palette.line,
          disabledForegroundColor: palette.inkFaint,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
          minimumSize: const Size(0, 40),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
          textStyle: body(
            13.5,
            color: palette.onAccent,
            height: 1.2,
          ).copyWith(fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: palette.ink,
          backgroundColor: palette.cardRaised,
          disabledForegroundColor: palette.inkFaint,
          side: BorderSide(color: palette.line),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          minimumSize: const Size(0, 40),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
          textStyle: body(
            13,
            color: palette.ink,
            height: 1.2,
          ).copyWith(fontWeight: FontWeight.w500),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: palette.ink,
          disabledForegroundColor: palette.inkFaint,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
          textStyle: body(
            13,
            color: palette.ink,
            height: 1.2,
          ).copyWith(fontWeight: FontWeight.w500),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: palette.inkSoft,
          hoverColor: palette.hover,
          highlightColor: palette.cinnabarWash,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
            side: BorderSide(color: palette.line),
          ),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: palette.line,
        thickness: 1,
        space: 1,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: palette.card,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: palette.line),
        ),
        titleTextStyle: TextStyle(
          fontFamily: DeskType.serif,
          fontFamilyFallback: serifFallback,
          fontSize: 19,
          fontWeight: FontWeight.w600,
          color: palette.ink,
        ),
        contentTextStyle: body(13.5, color: palette.inkSoft),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: palette.ink,
        contentTextStyle: body(13, color: palette.paper),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: palette.ink,
          borderRadius: BorderRadius.circular(4),
        ),
        textStyle: body(12, color: palette.paper, height: 1.3),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: palette.card,
        surfaceTintColor: Colors.transparent,
        textStyle: body(13, color: palette.ink),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: palette.line),
        ),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: WidgetStateProperty.all(8),
        radius: const Radius.circular(8),
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.hovered)
              ? palette.inkFaint
              : palette.line,
        ),
      ),
    );
  }
}

extension DeskBuildContext on BuildContext {
  DeskPalette get palette =>
      Theme.of(this).extension<DeskPalette>() ?? DeskPalette.light;

  TextTheme get text => Theme.of(this).textTheme;

  bool get isDark => palette.isDark;
}

/// The smallest desktop window this workspace can stay legible in.
Size get kDeskMinWindow => DeskTheme._minWindow;
