part of 'desk_drawer.dart';

class _ThemeCover extends StatelessWidget {
  const _ThemeCover({
    required this.style,
    required this.selected,
    required this.onTap,
  });

  final DeskThemeStyle style;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dark = context.palette.isDark;
    final shared = style.shared;
    final paper = dark ? shared.paperDark : shared.paperLight;
    final ink = dark ? shared.primaryDark : shared.primaryLight;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: paper,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? ink : ink.withValues(alpha: .22),
            width: selected ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('theme-style-${style.name}'),
          onTap: onTap,
          hoverColor: ink.withValues(alpha: .07),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 7),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        style.label,
                        style: TextStyle(
                          fontSize: DeskType.body,
                          fontFamily: DeskType.serif,
                          fontWeight: FontWeight.w600,
                          color: ink,
                        ),
                      ),
                    ),
                    if (selected)
                      Icon(Icons.check_circle_rounded, size: 17, color: ink),
                  ],
                ),
                Text(
                  style.description,
                  style: TextStyle(fontSize: DeskType.caption, color: ink),
                ),
                const SizedBox(height: 3),
                Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: ThemePrint(shared, width: 120),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DrawerTab extends StatelessWidget {
  const _DrawerTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Material(
      color: selected ? palette.card : Colors.transparent,
      borderRadius: BorderRadius.circular(5),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 8),
          child: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: DeskType.label,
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
