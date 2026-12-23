part of 'review_flow.dart';

class _CleanSectionButton extends StatelessWidget {
  const _CleanSectionButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.warning = false,
    this.badge,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final bool warning;
  final int? badge;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = warning ? palette.warning : palette.cinnabar;
    return Material(
      color: warning
          ? palette.warningWash
          : selected
          ? palette.cinnabarWash
          : palette.cardRaised,
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: warning
                  ? color
                  : selected
                  ? color
                  : palette.line,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (warning) ...[
                Icon(Icons.priority_high_rounded, color: color, size: 16),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: DeskType.body,
                  fontWeight: selected || warning
                      ? FontWeight.w600
                      : FontWeight.w500,
                  color: warning
                      ? color
                      : selected
                      ? palette.cinnabar
                      : palette.inkSoft,
                ),
              ),
              if (badge != null) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: .14),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    '$badge',
                    style: TextStyle(
                      fontSize: DeskType.caption,
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ReviewChoice extends StatelessWidget {
  const _ReviewChoice({
    super.key,
    required this.label,
    required this.selected,
    required this.color,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final shape = BorderRadius.circular(4);
    return Material(
      color: selected ? color.withValues(alpha: .14) : palette.cardRaised,
      borderRadius: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          height: 26,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: shape,
            border: Border.all(color: selected ? color : palette.line),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: DeskType.caption,
              height: 1.2,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? color : palette.inkSoft,
            ),
          ),
        ),
      ),
    );
  }
}

class _ReviewNavItem extends StatelessWidget {
  const _ReviewNavItem({
    super.key,
    required this.label,
    required this.count,
    required this.selected,
    required this.expanded,
    required this.expandKey,
    required this.expandTooltip,
    required this.dotColor,
    required this.onTap,
    required this.onToggleExpand,
  });

  final String label;
  final int count;
  final bool selected;
  final bool expanded;
  final Key expandKey;
  final String expandTooltip;
  final Color dotColor;
  final VoidCallback onTap;
  final VoidCallback onToggleExpand;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final shape = BorderRadius.circular(5);
    return Material(
      color: selected ? palette.cinnabarWash : Colors.transparent,
      borderRadius: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(5, 4, 2, 4),
          decoration: BoxDecoration(
            borderRadius: shape,
            border: Border.all(
              color: selected
                  ? palette.cinnabar.withValues(alpha: .35)
                  : Colors.transparent,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: DeskType.label,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected ? palette.cinnabar : palette.inkSoft,
                  ),
                ),
              ),
              const SizedBox(width: 2),
              Text(
                '$count',
                style: TextStyle(
                  fontSize: DeskType.caption,
                  fontFamily: 'Consolas',
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: selected ? palette.cinnabar : palette.inkFaint,
                ),
              ),
              Tooltip(
                message: expandTooltip,
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    key: expandKey,
                    borderRadius: BorderRadius.circular(4),
                    onTap: onToggleExpand,
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: Icon(
                        expanded
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: 15,
                        color: selected ? palette.cinnabar : palette.inkFaint,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReviewCategoryItem extends StatelessWidget {
  const _ReviewCategoryItem({
    super.key,
    required this.line,
    required this.reason,
    required this.selected,
    required this.onTap,
  });

  final int line;
  final String reason;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final shape = BorderRadius.circular(4);
    final label = reason.trim().isEmpty ? '清理建议' : reason.trim();
    return Tooltip(
      message: '第 $line 行 · $label',
      child: Material(
        color: selected ? palette.cinnabarWash : Colors.transparent,
        borderRadius: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            height: 23,
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 5),
            child: Text(
              '行 $line · $label',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: DeskType.caption,
                height: 1.15,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? palette.cinnabar : palette.inkSoft,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ReviewPagerButton extends StatelessWidget {
  const _ReviewPagerButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.enabled,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(4),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onTap : null,
          child: SizedBox(
            width: 18,
            height: 18,
            child: Icon(
              icon,
              size: 14,
              color: enabled
                  ? palette.inkSoft
                  : palette.inkFaint.withValues(alpha: .35),
            ),
          ),
        ),
      ),
    );
  }
}

class _ReviewFootButton extends StatelessWidget {
  const _ReviewFootButton({
    super.key,
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final shape = BorderRadius.circular(5);
    return Opacity(
      opacity: enabled ? 1 : .45,
      child: Material(
        color: palette.cardRaised,
        borderRadius: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onTap : null,
          child: Container(
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: shape,
              border: Border.all(color: palette.line),
            ),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: DeskType.caption,
                color: palette.inkSoft,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ReviewLineToggle extends StatelessWidget {
  const _ReviewLineToggle({
    super.key,
    required this.label,
    required this.clean,
    required this.onTap,
  });

  final String label;
  final bool clean;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = clean ? palette.cinnabar : palette.jade;
    final shape = BorderRadius.circular(4);
    return Material(
      color: clean ? palette.cinnabarWash : palette.jadeWash,
      borderRadius: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            borderRadius: shape,
            border: Border.all(color: color.withValues(alpha: .6)),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: DeskType.caption,
              height: 1.2,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniChoice extends StatelessWidget {
  const _MiniChoice({
    required this.label,
    required this.selected,
    required this.onTap,
    this.dense = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final shape = BorderRadius.circular(4);
    return Material(
      color: selected ? palette.cinnabarWash : palette.cardRaised,
      borderRadius: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: dense ? 6 : 10,
            vertical: dense ? 6 : 8,
          ),
          decoration: BoxDecoration(
            borderRadius: shape,
            border: Border.all(
              color: selected ? palette.cinnabar : palette.line,
            ),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: dense ? DeskType.label : DeskType.body,
              height: 1.2,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? palette.cinnabar : palette.inkSoft,
              fontFamily: DeskType.sans,
              fontFamilyFallback: DeskType.fallback,
              decoration: TextDecoration.none,
            ),
          ),
        ),
      ),
    );
  }
}

String _safeFileBase(String input) => safeExportFileBase(input);
