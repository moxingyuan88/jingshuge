import 'package:material_ui/material_ui.dart';

import '../home_controller.dart';

/// 清理建议页：打开即列出建议，逐条勾选采纳。
class ReviewPage extends StatelessWidget {
  const ReviewPage({super.key, required this.controller});

  final HomeController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final cardShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(20),
      side: BorderSide(color: colors.outlineVariant.withValues(alpha: .8)),
    );
    return Scaffold(
      key: const ValueKey('review-page'),
      appBar: AppBar(title: const Text('清理建议')),
      body: AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          final loaded = controller.reviewLoaded;
          final loading = controller.reviewing;
          final rows = controller.reviewRows;
          final accepted = controller.acceptedLines;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Material(
                  color: colors.surfaceContainerLow,
                  shape: cardShape,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Icon(
                          Icons.fact_check_outlined,
                          size: 20,
                          color: colors.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            loaded
                                ? '共 ${controller.reviewTotal} 条建议 · 已采纳 ${accepted.length} 条'
                                : '建议默认不采纳。你选择的修改会在导出前再次校验。',
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (!loaded && loading)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 10),
                      Text('正在分析…', style: theme.textTheme.bodyMedium),
                    ],
                  ),
                ),
              if (!loaded && !loading) ...[
                if (controller.reviewError != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      controller.reviewError!,
                      style: TextStyle(color: colors.error),
                    ),
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.tonalIcon(
                    onPressed: controller.loadReview,
                    icon: const Icon(Icons.search),
                    label: const Text('载入清理建议'),
                  ),
                ),
              ],
              if (loaded && rows.isEmpty)
                Material(
                  color: colors.surfaceContainerLow,
                  shape: cardShape,
                  child: const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('没有发现可复核的清理建议。'),
                  ),
                ),
              if (loaded && rows.isNotEmpty)
                Material(
                  color: colors.surfaceContainerLow,
                  shape: cardShape,
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      for (final row in rows)
                        CheckboxListTile(
                          value: accepted.contains(row.line),
                          onChanged: loading
                              ? null
                              : (value) => controller.setSuggestionAccepted(
                                  row.line,
                                  value ?? false,
                                ),
                          title: Text(
                            row.original,
                            maxLines: 4,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            '第 ${row.line} 行 · ${row.reason}'
                            '${row.deleteLine ? ' · 建议删除' : ' · 建议替换为：${row.replacement}'}',
                          ),
                          controlAffinity: ListTileControlAffinity.leading,
                        ),
                    ],
                  ),
                ),
              if (loaded && rows.length < controller.reviewTotal)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: OutlinedButton(
                    onPressed: loading ? null : controller.loadMoreReview,
                    child: Text(
                      loading
                          ? '正在载入…'
                          : '载入更多（${rows.length}/${controller.reviewTotal}）',
                    ),
                  ),
                ),
              if (loaded && controller.reviewError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    controller.reviewError!,
                    style: TextStyle(color: colors.error),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
