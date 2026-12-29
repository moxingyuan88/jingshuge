import 'package:material_ui/material_ui.dart';

/// A theme-aware status attached to the category, never an overlay hiding text.
class ReviewCategoryBadge extends StatelessWidget {
  const ReviewCategoryBadge({
    super.key,
    required this.label,
    required this.resolved,
    this.onSelected = false,
  });
  final String label;
  final bool resolved;
  final bool onSelected;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final foreground = onSelected
        ? colors.onPrimary
        : colors.onPrimaryContainer;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
      decoration: BoxDecoration(
        color: onSelected
            ? colors.onPrimary.withValues(alpha: .16)
            : colors.primaryContainer,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (resolved) ...[
            Icon(Icons.check_rounded, size: 12, color: foreground),
            const SizedBox(width: 2),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                height: 1.15,
                fontWeight: FontWeight.w700,
                color: foreground,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
