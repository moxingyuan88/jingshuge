import 'package:jingshuge_reader_profile/reader_profile.dart';
import 'package:material_ui/material_ui.dart';

import 'choice_controls.dart';

/// Shared target-reader selector used by desktop/Android, simple/detail modes.
///
/// Presents all [ReaderProfile] values in a four-column matrix that drops to two
/// columns on narrow widths or large text scale. Tapping a preset applies its
/// full snapshot immediately; [customized] tells the user that manual tweaks
/// differ from the snapshot while the preset stylesheet still applies.
class ReaderProfilePicker extends StatelessWidget {
  const ReaderProfilePicker({
    super.key,
    required this.value,
    required this.onChanged,
    required this.keyPrefix,
    this.compact = false,
    this.showHeader = true,
    this.showSummary = true,
    this.customized = false,
    this.readerLayout,
    this.mergeLines,
    this.tocPage,
    this.minHeight,
    this.fontSize,
    this.horizontalPadding,
    this.spacing,
    this.runSpacing,
    this.maxColumns,
    this.fixedColumns,
    this.labelStyle,
    this.hintStyle,
    this.summaryStyle,
    this.statusColor,
    this.unselectedColor,
  });

  final ReaderProfile value;
  final ValueChanged<ReaderProfile>? onChanged;
  final String keyPrefix;
  final bool compact;
  final bool showHeader;
  final bool showSummary;
  final bool customized;
  final String? readerLayout;
  final bool? mergeLines;
  final bool? tocPage;
  final double? minHeight;
  final double? fontSize;
  final double? horizontalPadding;
  final double? spacing;
  final double? runSpacing;
  final int? maxColumns;
  final int? fixedColumns;
  final TextStyle? labelStyle;
  final TextStyle? hintStyle;
  final TextStyle? summaryStyle;
  final Color? statusColor;
  final Color? unselectedColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final effectiveHint =
        hintStyle ??
        theme.textTheme.bodySmall?.copyWith(
          color: colors.onSurfaceVariant,
          height: 1.4,
        );
    final effectiveSummary =
        summaryStyle ??
        theme.textTheme.labelMedium?.copyWith(
          color: colors.onSurfaceVariant,
          height: 1.35,
        );
    final accent = statusColor ?? colors.primary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showHeader) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  '目标阅读器',
                  style:
                      labelStyle ??
                      theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),
              if (customized)
                Tooltip(
                  message:
                      '当前设置与推荐值不同；「${value.label}」兼容样式仍会叠加。再次点击该阅读器按钮可恢复推荐值。',
                  child: Text(
                    '已微调 · 再点恢复',
                    key: const ValueKey('reader-profile-modified'),
                    style: TextStyle(
                      fontSize: compact ? 11.5 : 12,
                      fontWeight: FontWeight.w600,
                      color: accent,
                      height: 1.3,
                    ),
                  ),
                )
              else if (value != ReaderProfile.generic)
                Text(
                  '再点恢复推荐',
                  style: TextStyle(
                    fontSize: compact ? 11 : 12,
                    color: colors.onSurfaceVariant,
                    height: 1.3,
                  ),
                ),
            ],
          ),
          SizedBox(height: compact ? 4 : 8),
        ],
        ChoiceButtonGroup<ReaderProfile>(
          value: value,
          keyPrefix: keyPrefix,
          compact: compact,
          maxColumns: maxColumns,
          fixedColumns: fixedColumns,
          minHeight: minHeight ?? (compact ? 30 : 44),
          fontSize: fontSize ?? (compact ? 12.5 : 13),
          horizontalPadding: horizontalPadding ?? 6,
          spacing: spacing ?? (compact ? 6 : 8),
          runSpacing: runSpacing ?? (compact ? 4 : 8),
          unselectedColor: unselectedColor,
          options: [
            for (final profile in ReaderProfile.values)
              ChoiceOption<ReaderProfile>(value: profile, label: profile.label),
          ],
          onChanged: onChanged,
        ),
        Padding(
          padding: EdgeInsets.only(top: compact ? 4 : 8),
          child: Text(value.hint, style: effectiveHint),
        ),
        if (showSummary && customized)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              value.effectSummary(
                readerLayout: readerLayout,
                mergeLines: mergeLines,
                tocPage: tocPage,
              ),
              key: const ValueKey('reader-profile-summary'),
              style: effectiveSummary,
            ),
          ),
      ],
    );
  }
}
