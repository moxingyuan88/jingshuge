import 'package:material_ui/material_ui.dart';

import '../home_controller.dart';

/// Shows a small set of review decisions inline and keeps the full list one tap away.
class CleanupReviewModule extends StatelessWidget {
  const CleanupReviewModule({
    super.key,
    required this.controller,
    required this.onOpenFullReview,
  });

  final HomeController controller;
  final VoidCallback onOpenFullReview;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (!controller.reviewLoaded) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '载入后可预览前 3 条建议。',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          FilledButton.tonalIcon(
            onPressed: controller.reviewing ? null : controller.loadReview,
            icon: controller.reviewing
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.search_rounded),
            label: Text(controller.reviewing ? '正在分析…' : '载入清理建议'),
          ),
          if (controller.reviewError != null) ...[
            const SizedBox(height: 8),
            Text(
              controller.reviewError!,
              style: TextStyle(color: colors.error),
            ),
          ],
        ],
      );
    }

    final rows = controller.reviewRows.take(3).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (rows.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('未发现清理建议。'),
          )
        else ...[
          const SizedBox(height: 6),
          for (final row in rows)
            CheckboxListTile(
              key: ValueKey('cleanup-quick-${row.line}'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: controller.acceptedLines.contains(row.line),
              onChanged: controller.reviewing
                  ? null
                  : (value) => controller.setSuggestionAccepted(
                      row.line,
                      value ?? false,
                    ),
              title: Text(
                row.original,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                '第 ${row.line} 行 · ${row.reason}'
                '${row.deleteLine ? ' · 删除' : ' · 替换为：${row.replacement}'}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              controlAffinity: ListTileControlAffinity.leading,
            ),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: onOpenFullReview,
            icon: const Icon(Icons.open_in_full_rounded, size: 18),
            label: const Text('查看完整复核'),
          ),
        ),
        if (controller.reviewError != null) ...[
          const SizedBox(height: 6),
          Text(controller.reviewError!, style: TextStyle(color: colors.error)),
        ],
      ],
    );
  }
}
