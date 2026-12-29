import 'package:material_ui/material_ui.dart';
import 'review_action_style.dart';

/// Explicit whole-book scope, shared placement-independent batch controls.
class ReviewBatchActions extends StatelessWidget {
  const ReviewBatchActions({
    super.key,
    required this.category,
    required this.onCategory,
    required this.onBook,
    this.onChapter,
    this.onUndo,
    this.compact = false,
    this.busy = false,
  });
  final String category;
  final VoidCallback? onCategory;
  final VoidCallback? onBook;
  final VoidCallback? onChapter;
  final VoidCallback? onUndo;
  final bool compact;
  final bool busy;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (compact) {
      ButtonStyle compactStyle(bool primary) =>
          reviewActionStyle(
            context,
            primary: primary,
            compact: true,
            minHeight: 28,
          ).copyWith(
            padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 6, vertical: 5),
            ),
          );
      return Wrap(
        spacing: 5,
        runSpacing: 3,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Tooltip(
            message: '清理整本书的「$category」建议，跨所有分页；保留和手工修订不覆盖。',
            child: OutlinedButton(
              key: const ValueKey('review-batch-category'),
              onPressed: busy ? null : onCategory,
              style: compactStyle(false),
              child: const Text('本类批量清理'),
            ),
          ),
          Tooltip(
            message: '清理全书所有类别，包括待确认项目；保留和手工修订不覆盖，可撤销。',
            child: FilledButton(
              key: const ValueKey('review-batch-book'),
              onPressed: busy ? null : onBook,
              style: compactStyle(true),
              child: const Text('全书批量清理'),
            ),
          ),
          if (onChapter != null)
            Tooltip(
              message: '只清理当前章节内的建议，不是整本书。保留和手工修订不覆盖。',
              child: TextButton(
                key: const ValueKey('review-chapter-accept'),
                onPressed: busy ? null : onChapter,
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 26),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('仅本章', style: TextStyle(fontSize: 11)),
              ),
            ),
          if (onUndo != null)
            TextButton(
              key: const ValueKey('review-batch-undo'),
              onPressed: busy ? null : onUndo,
              child: const Text('撤销批量'),
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Tooltip(
                message: '清理整本书的「$category」建议，跨所有分页；保留和手工修订不覆盖。',
                child: OutlinedButton(
                  key: const ValueKey('review-batch-category'),
                  onPressed: busy ? null : onCategory,
                  style: reviewActionStyle(
                    context,
                    primary: false,
                    compact: compact,
                    minHeight: compact ? 30 : 44,
                  ),
                  child: const Text('本类批量清理', textAlign: TextAlign.center),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Tooltip(
                message: '清理全书所有类别的建议，包括待确认项目；保留和手工修订不覆盖，可撤销。',
                child: FilledButton(
                  key: const ValueKey('review-batch-book'),
                  onPressed: busy ? null : onBook,
                  style: reviewActionStyle(
                    context,
                    primary: true,
                    compact: compact,
                    minHeight: compact ? 30 : 44,
                  ),
                  child: const Text('全书批量清理', textAlign: TextAlign.center),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 3,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              busy ? '正在读取完整建议…' : '跨全部分页 · 保留/手改不覆盖',
              style: TextStyle(
                fontSize: compact ? 10.5 : 11,
                color: colors.onSurfaceVariant,
              ),
            ),
            if (onChapter != null)
              TextButton(
                key: const ValueKey('review-chapter-accept'),
                onPressed: busy ? null : onChapter,
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 26),
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('仅清理本章', style: TextStyle(fontSize: 11)),
              ),
            if (onUndo != null)
              TextButton.icon(
                key: const ValueKey('review-batch-undo'),
                onPressed: busy ? null : onUndo,
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 26),
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.undo_rounded, size: 14),
                label: const Text('撤销批量', style: TextStyle(fontSize: 11)),
              ),
          ],
        ),
      ],
    );
  }
}
