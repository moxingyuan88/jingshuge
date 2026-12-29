import 'package:material_ui/material_ui.dart';
import 'review_action_style.dart';

/// Shared issue navigation. These are actions, not persistent selection chips.
/// Null callbacks disable boundaries/loading; position remains visible on mobile.
class ReviewIssueNavigation extends StatelessWidget {
  const ReviewIssueNavigation({
    super.key,
    required this.onPrevious,
    required this.onNext,
    this.positionLabel,
    this.compact = false,
  });

  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final String? positionLabel;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    Widget label(bool next) => Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (!next) const Icon(Icons.chevron_left_rounded, size: 16),
        Flexible(
          child: Text(
            next ? '下一个问题' : '上一个问题',
            textAlign: TextAlign.center,
            maxLines: 2,
          ),
        ),
        if (next) const Icon(Icons.chevron_right_rounded, size: 16),
      ],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (positionLabel != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                positionLabel!,
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ),
          ),
        Row(
          children: [
            Expanded(
              child: Tooltip(
                message: '上一个问题',
                child: OutlinedButton(
                  key: const ValueKey('review-issue-previous'),
                  onPressed: onPrevious,
                  style: reviewActionStyle(
                    context,
                    primary: false,
                    compact: compact,
                  ),
                  child: label(false),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Tooltip(
                message: '下一个问题',
                child: FilledButton(
                  key: const ValueKey('review-issue-next'),
                  onPressed: onNext,
                  style: reviewActionStyle(
                    context,
                    primary: true,
                    compact: compact,
                  ),
                  child: label(true),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
