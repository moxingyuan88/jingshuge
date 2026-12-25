import 'package:material_ui/material_ui.dart';

/// A consistent dashboard module shell shared by Android and desktop.
///
/// Header icon, bold title and optional status badge sit inside one rounded
/// card; [summary] is optional so modules whose fields already carry a label
/// do not repeat that value above the inputs.
class WorkflowModule extends StatelessWidget {
  const WorkflowModule({
    super.key,
    required this.icon,
    required this.title,
    required this.children,
    this.summary = '',
    this.status,
    this.statusColor,
    this.margin = const EdgeInsets.only(bottom: 12),
    this.padding = const EdgeInsets.fromLTRB(14, 10, 14, 12),
    this.radius = 20,
  });

  final IconData icon;
  final String title;
  final String summary;
  final List<Widget> children;
  final String? status;
  final Color? statusColor;
  final EdgeInsetsGeometry margin;
  final EdgeInsetsGeometry padding;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tone = statusColor ?? colors.primary;
    final hasSummary = summary.trim().isNotEmpty;
    return Padding(
      padding: margin,
      child: Material(
        color: colors.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: colors.outlineVariant.withValues(alpha: .8)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(icon, size: 19, color: colors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (status != null) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: tone.withValues(alpha: .11),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        status!,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: tone,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              if (hasSummary) ...[
                const SizedBox(height: 4),
                Text(
                  summary,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}
