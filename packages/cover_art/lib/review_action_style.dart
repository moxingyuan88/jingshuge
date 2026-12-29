import 'package:material_ui/material_ui.dart';

/// Shared theme, pressed/focus/disabled feedback for review actions.
ButtonStyle reviewActionStyle(
  BuildContext context, {
  required bool primary,
  bool compact = false,
  double? minHeight,
}) {
  final colors = Theme.of(context).colorScheme;
  return ButtonStyle(
    minimumSize: WidgetStatePropertyAll(
      Size(0, minHeight ?? (compact ? 40 : 48)),
    ),
    padding: WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: compact ? 6 : 10, vertical: 8),
    ),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    visualDensity: VisualDensity.standard,
    enableFeedback: true,
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ),
    textStyle: WidgetStatePropertyAll(
      (Theme.of(context).textTheme.labelLarge ?? const TextStyle()).copyWith(
        fontSize: compact ? 11.5 : 13,
        height: 1.2,
        fontWeight: FontWeight.w600,
      ),
    ),
    backgroundColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled))
        return colors.onSurface.withValues(alpha: .06);
      return primary ? colors.primary : colors.surfaceContainerLowest;
    }),
    foregroundColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled))
        return colors.onSurface.withValues(alpha: .38);
      return primary ? colors.onPrimary : colors.primary;
    }),
    overlayColor: WidgetStateProperty.resolveWith((states) {
      final color = primary ? colors.onPrimary : colors.primary;
      if (states.contains(WidgetState.pressed))
        return color.withValues(alpha: .20);
      if (states.contains(WidgetState.focused))
        return color.withValues(alpha: .16);
      if (states.contains(WidgetState.hovered))
        return color.withValues(alpha: .10);
      return null;
    }),
    side: WidgetStateProperty.resolveWith(
      (states) => BorderSide(
        color: states.contains(WidgetState.disabled)
            ? colors.outlineVariant
            : colors.primary,
        width: states.contains(WidgetState.focused) ? 2 : 1,
      ),
    ),
  );
}
