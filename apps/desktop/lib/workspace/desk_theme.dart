import 'package:jingshuge_cover_art/interface_art.dart';
import 'package:material_ui/material_ui.dart';

export 'package:jingshuge_cover_art/interface_art.dart'
    show AppThemeStyle, ThemePrint;

/// 桌面控件在共享纸色和墨色上叠加悬停、选中和阴影。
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

  static final light = _buildThemePalette(
    AppThemeStyle.ochre,
    Brightness.light,
  );
  static final dark = _buildThemePalette(AppThemeStyle.ochre, Brightness.dark);
  static final jadeLight = _buildThemePalette(
    AppThemeStyle.jade,
    Brightness.light,
  );
  static final jadeDark = _buildThemePalette(
    AppThemeStyle.jade,
    Brightness.dark,
  );
  static final indigoLight = _buildThemePalette(
    AppThemeStyle.indigo,
    Brightness.light,
  );
  static final indigoDark = _buildThemePalette(
    AppThemeStyle.indigo,
    Brightness.dark,
  );
  static final plumLight = _buildThemePalette(
    AppThemeStyle.plum,
    Brightness.light,
  );
  static final plumDark = _buildThemePalette(
    AppThemeStyle.plum,
    Brightness.dark,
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

DeskPalette _buildThemePalette(AppThemeStyle style, Brightness brightness) {
  final base = style.colorsFor(brightness);
  final paper = base.paper, card = base.card, ink = base.ink, line = base.line;
  final accent = base.primary, secondary = base.secondary;
  final light = brightness == Brightness.light;
  final gold = light ? const Color(0xFF89632D) : const Color(0xFFE0BC83);
  final warning = light ? const Color(0xFF914D19) : const Color(0xFFFFB681);
  final raised = base.cardRaised;
  return DeskPalette(
    brightness: brightness,
    paper: paper,
    paperDeep: base.paperDeep,
    card: card,
    cardRaised: raised,
    cardSoft: base.cardSoft,
    ink: ink,
    inkSoft: base.inkSoft,
    inkFaint: Color.lerp(ink, card, light ? .32 : .30)!,
    line: line,
    lineSoft: line.withValues(alpha: .58),
    cinnabar: accent,
    cinnabarBright: Color.lerp(accent, Colors.white, light ? .08 : .22)!,
    cinnabarWash: accent.withValues(alpha: light ? .09 : .14),
    cinnabarFaint: accent.withValues(alpha: light ? .06 : .10),
    jade: secondary,
    jadeWash: secondary.withValues(alpha: light ? .095 : .16),
    gold: gold,
    goldWash: gold.withValues(alpha: light ? .12 : .14),
    warning: warning,
    warningWash: warning.withValues(alpha: light ? .10 : .14),
    onAccent: base.onAccent,
    hover: Color.lerp(card, accent, light ? .07 : .12)!,
    headerTop: raised,
    headerBottom: card,
    glowTop: Color.lerp(paper, card, .8)!,
    glowBottom: Color.lerp(paper, line, .12)!,
    fiber: (light ? Colors.black : Colors.white).withValues(
      alpha: light ? .03 : .015,
    ),
    shadowSoft: (light ? ink : Colors.black).withValues(
      alpha: light ? .10 : .28,
    ),
    shadowStrong: Colors.black.withValues(alpha: light ? .24 : .48),
  );
}

/// 可选的界面主题风格。键名会被写入本机偏好，改名会让旧设置回落到默认风格。
enum DeskThemeStyle {
  ochre(AppThemeStyle.ochre),
  jade(AppThemeStyle.jade),
  indigo(AppThemeStyle.indigo),
  plum(AppThemeStyle.plum);

  const DeskThemeStyle(this.shared);
  final AppThemeStyle shared;
  String get label => shared.label;
  String get description => shared.description;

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
  static const caption = 12.0;
  static const label = 13.0;
  static const body = 14.0;
  static const section = 16.0;
  static const title = 18.0;

  // 圆体试用：界面里的宋/黑/楷/仿宋角色统一落到圆体，便于整体观感评估。
  // 书稿预览与导出字体仍由字体预设决定，不受这里影响。
  static const serif = round;
  static const sans = round;
  static const kai = round;
  static const fangsong = round;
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
    radius: style.shared.radius / 2,
  );

  static ThemeData get dark => darkFor();

  static ThemeData darkFor({
    String fontFamily = DeskType.sans,
    DeskThemeStyle style = DeskThemeStyle.ochre,
  }) => _theme(
    palette: style.palette(Brightness.dark),
    brightness: Brightness.dark,
    fontFamily: fontFamily,
    radius: style.shared.radius / 2,
  );

  static ThemeData _theme({
    required DeskPalette palette,
    required Brightness brightness,
    required String fontFamily,
    required double radius,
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
          surfaceContainerLowest: palette.paper,
          surfaceContainerLow: palette.cardSoft,
          surfaceContainer: palette.card,
          surfaceContainerHigh: palette.cardRaised,
          surfaceContainerHighest: palette.hover,
          onSurface: palette.ink,
          onSurfaceVariant: palette.inkSoft,
          primaryContainer: Color.alphaBlend(
            palette.cinnabarWash,
            palette.card,
          ),
          onPrimaryContainer: palette.cinnabar,
          secondaryContainer: Color.alphaBlend(palette.jadeWash, palette.card),
          onSecondaryContainer: palette.jade,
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
          fontSize: DeskType.title,
          height: 1.4,
          fontWeight: FontWeight.w600,
          letterSpacing: .2,
          color: palette.ink,
        ),
        titleMedium: TextStyle(
          fontFamily: DeskType.serif,
          fontFamilyFallback: serifFallback,
          fontSize: DeskType.section,
          height: 1.4,
          fontWeight: FontWeight.w600,
          color: palette.ink,
        ),
        titleSmall: body(
          DeskType.body,
          color: palette.ink,
          height: 1.4,
        ).copyWith(fontWeight: FontWeight.w600),
        bodyLarge: body(DeskType.body, color: palette.ink, height: 1.5),
        bodyMedium: body(DeskType.body, color: palette.inkSoft, height: 1.5),
        bodySmall: body(DeskType.caption, color: palette.inkFaint, height: 1.5),
        labelLarge: body(
          DeskType.body,
          color: palette.ink,
          height: 1.2,
        ).copyWith(fontWeight: FontWeight.w600, letterSpacing: .2),
        labelMedium: body(
          DeskType.label,
          color: palette.inkSoft,
          height: 1.2,
        ).copyWith(fontWeight: FontWeight.w500),
        labelSmall: body(
          DeskType.caption,
          color: palette.inkFaint,
          height: 1.2,
        ),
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
          DeskType.body,
          color: palette.inkFaint,
        ).copyWith(fontWeight: FontWeight.w400),
        labelStyle: body(DeskType.label, color: palette.inkSoft),
        floatingLabelStyle: body(DeskType.label, color: palette.cinnabar),
        helperStyle: body(DeskType.caption, color: palette.inkFaint),
        errorStyle: body(DeskType.caption, color: palette.cinnabar),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: palette.line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: palette.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: palette.cinnabar, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: palette.cinnabar),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: palette.cinnabar, width: 1.5),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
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
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius),
          ),
          textStyle: body(
            DeskType.body,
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
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius),
          ),
          textStyle: body(
            DeskType.body,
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
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius),
          ),
          textStyle: body(
            DeskType.body,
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
          fontSize: DeskType.title,
          fontWeight: FontWeight.w600,
          color: palette.ink,
        ),
        contentTextStyle: body(DeskType.body, color: palette.inkSoft),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: palette.ink,
        contentTextStyle: body(DeskType.label, color: palette.paper),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: palette.ink,
          borderRadius: BorderRadius.circular(4),
        ),
        textStyle: body(DeskType.caption, color: palette.paper, height: 1.3),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: palette.card,
        surfaceTintColor: Colors.transparent,
        textStyle: body(DeskType.label, color: palette.ink),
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
