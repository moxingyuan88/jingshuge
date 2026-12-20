import 'package:material_ui/material_ui.dart';

import '../../../core/engine/book_probe.dart';

/// 导入书稿并展示解析摘要，直接放在「书稿」模块里。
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '选择 TXT、EPUB 或 DOCX。原稿只读取分析，不会被修改。',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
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
          label: Text(
            busy
                ? '正在读取书稿…'
                : result == null
                ? '选择书稿'
                : '更换书稿',
          ),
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
                        color: theme.colorScheme.onSurfaceVariant,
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
