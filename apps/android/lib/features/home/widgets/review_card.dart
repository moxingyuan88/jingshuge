import 'package:material_ui/material_ui.dart';

import '../../../core/engine/book_probe.dart';

class ReviewCard extends StatelessWidget {
  const ReviewCard({
    super.key,
    required this.loaded,
    required this.loading,
    required this.total,
    required this.rows,
    required this.acceptedLines,
    required this.error,
    required this.onLoad,
    required this.onLoadMore,
    required this.onToggle,
  });

  final bool loaded;
  final bool loading;
  final int total;
  final List<CleanupSuggestion> rows;
  final Set<int> acceptedLines;
  final String? error;
  final VoidCallback onLoad;
  final VoidCallback onLoadMore;
  final void Function(int line, bool accepted) onToggle;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ExpansionTile(
        leading: const Icon(Icons.cleaning_services_outlined),
        title: const Text('清理建议'),
        subtitle: Text(
          loaded ? '$total 条建议 · 已采纳 ${acceptedLines.length} 条' : '逐条检查并决定是否采纳',
        ),
        children: [
          if (!loaded)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('建议默认不采纳。你选择的修改会在导出前再次校验。'),
                  if (error != null) _ErrorText(error!),
                  const SizedBox(height: 8),
                  FilledButton.tonalIcon(
                    onPressed: loading ? null : onLoad,
                    icon: loading
                        ? const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.search),
                    label: Text(loading ? '正在分析…' : '载入清理建议'),
                  ),
                ],
              ),
            ),
          if (loaded && rows.isEmpty)
            const ListTile(title: Text('没有发现可复核的清理建议。')),
          for (final row in rows)
            CheckboxListTile(
              value: acceptedLines.contains(row.line),
              onChanged: loading
                  ? null
                  : (value) => onToggle(row.line, value ?? false),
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
          if (loaded && rows.length < total)
            Padding(
              padding: const EdgeInsets.all(12),
              child: OutlinedButton(
                onPressed: loading ? null : onLoadMore,
                child: Text(loading ? '正在载入…' : '载入更多（${rows.length}/$total）'),
              ),
            ),
          if (error != null && loaded) _ErrorText(error!),
        ],
      ),
    );
  }
}

class _ErrorText extends StatelessWidget {
  const _ErrorText(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Text(
      message,
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );
}
