import 'package:material_ui/material_ui.dart';

import '../../../core/engine/book_probe.dart';

/// Lets the user pick one draft and parse it through the shared Rust engine.
class ProbeCard extends StatelessWidget {
  const ProbeCard({
    super.key,
    required this.busy,
    required this.onPick,
    this.result,
    this.error,
  });

  final bool busy;
  final VoidCallback onPick;
  final BookProbeResult? result;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.folder_open_outlined,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('书稿解析试用', style: theme.textTheme.titleMedium),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              '选择 TXT、EPUB 或 DOCX，调用共享引擎执行 analyze_txt_book 并显示解析摘要。',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.74),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: busy ? null : onPick,
              icon: busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.upload_file_outlined, size: 18),
              label: Text(busy ? '正在解析…' : '选择书稿并解析'),
            ),
            if (result != null) _ProbeSummary(result: result!),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  error!,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ProbeSummary extends StatelessWidget {
  const _ProbeSummary({required this.result});

  final BookProbeResult result;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rows = <(String, String)>[
      ('文件名', result.name),
      ('文件格式', result.sourceFormat.toUpperCase()),
      ('编码 / 提取', result.encoding),
      ('大小', formatBytes(result.inputBytes)),
      ('行数', '${result.lineCount}'),
      ('卷 / 章', '${result.volumeCount} 卷，${result.chapterCount} 章'),
      ('标题候选', '${result.candidateCount} 条'),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Divider(height: 1),
          const SizedBox(height: 10),
          for (final (label, value) in rows)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 92,
                    child: Text(
                      label,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.62,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(value, style: theme.textTheme.bodyMedium),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
