import 'package:material_ui/material_ui.dart';

/// Shared high-contrast rule-hit presentation; highlight is not a deletion decision.
class ReviewHitText extends StatefulWidget {
  const ReviewHitText({
    super.key,
    required this.prefix,
    required this.hit,
    required this.suffix,
    this.label = '规则命中',
    this.compact = false,
  });
  final String prefix;
  final String hit;
  final String suffix;
  final String label;
  final bool compact;
  @override
  State<ReviewHitText> createState() => _ReviewHitTextState();
}

class _ReviewHitTextState extends State<ReviewHitText> {
  bool _expanded = false;
  String get prefix => widget.prefix;
  String get hit => widget.hit;
  String get suffix => widget.suffix;
  String get label => widget.label;
  bool get compact => widget.compact;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final long =
        prefix.runes.length + hit.runes.length + suffix.runes.length > 420;
    String head(String text, int limit) => text.runes.length <= limit
        ? text
        : '${String.fromCharCodes(text.runes.take(limit))}…';
    String tail(String text, int limit) => text.runes.length <= limit
        ? text
        : '…${String.fromCharCodes(text.runes.skip(text.runes.length - limit))}';

    return Container(
      padding: EdgeInsets.all(compact ? 6 : 10),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          colors.primary.withValues(alpha: .06),
          colors.surfaceContainerLow,
        ),
        border: Border(left: BorderSide(color: colors.primary, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: compact ? 11 : 12,
              fontWeight: FontWeight.bold,
              color: colors.primary,
            ),
          ),
          const SizedBox(height: 4),
          SelectableText.rich(
            TextSpan(
              style: TextStyle(
                height: 1.6,
                fontSize: compact ? 13 : 14,
                color: colors.onSurface,
              ),
              children: [
                TextSpan(text: long && !_expanded ? tail(prefix, 80) : prefix),
                TextSpan(
                  text: long && !_expanded ? head(hit, 240) : hit,
                  style: TextStyle(
                    backgroundColor: colors.primaryContainer,
                    color: colors.onPrimaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                TextSpan(text: long && !_expanded ? head(suffix, 80) : suffix),
              ],
            ),
          ),
          if (long)
            TextButton(
              onPressed: () => setState(() => _expanded = !_expanded),
              child: Text(_expanded ? '收起命中原文' : '展开完整命中原文'),
            ),
        ],
      ),
    );
  }
}
