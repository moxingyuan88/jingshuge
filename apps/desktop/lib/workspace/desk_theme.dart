import 'package:material_ui/material_ui.dart';

abstract final class DeskColors {
  static const ink = Color(0xFF27352D);
  static const inkSoft = Color(0xFF637168);
  static const paper = Color(0xFFF4F0E5);
  static const paperLight = Color(0xFFFBF9F2);
  static const surface = Color(0xFFFFFDF8);
  static const line = Color(0xFFE5DECF);
  static const red = Color(0xFF9C4939);
  static const redSoft = Color(0xFFF4E8E1);
  static const gold = Color(0xFFA17D43);
  static const green = Color(0xFF657C69);
}

abstract final class DeskTheme {
  static ThemeData get light {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: DeskColors.ink,
      brightness: Brightness.light,
      surface: DeskColors.surface,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme.copyWith(
        primary: DeskColors.ink,
        secondary: DeskColors.red,
        surface: DeskColors.paperLight,
        outline: DeskColors.line,
      ),
      scaffoldBackgroundColor: DeskColors.paper,
      fontFamily: 'Microsoft YaHei UI',
      textTheme: const TextTheme(
        bodyLarge: TextStyle(color: DeskColors.ink, fontSize: 14, height: 1.65),
        bodyMedium: TextStyle(
          color: DeskColors.inkSoft,
          fontSize: 13,
          height: 1.6,
        ),
        labelLarge: TextStyle(fontWeight: FontWeight.w600, letterSpacing: 0.3),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: DeskColors.ink,
          foregroundColor: DeskColors.paperLight,
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: DeskColors.ink,
          side: const BorderSide(color: DeskColors.line),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: DeskColors.ink,
        contentTextStyle: const TextStyle(color: DeskColors.paperLight),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}
