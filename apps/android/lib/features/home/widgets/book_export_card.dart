import 'package:material_ui/material_ui.dart';

import '../../../core/engine/export_options.dart';

/// 导出前核对信息、选择格式并保存为 EPUB、AZW3 或 KFX。
class BookExportCard extends StatelessWidget {
  const BookExportCard({
    super.key,
    required this.title,
    required this.author,
    required this.reviewLoaded,
    required this.acceptedCount,
    required this.layoutSummary,
    required this.format,
    required this.busy,
    required this.status,
    required this.onFormatChanged,
    required this.onEditTitleAuthor,
    required this.onOpenReview,
    required this.onExport,
  });

  final String title;
  final String author;
  final bool reviewLoaded;
  final int acceptedCount;
  final String layoutSummary;
  final String format;
  final bool busy;
  final String? status;
  final ValueChanged<String> onFormatChanged;
  final VoidCallback onEditTitleAuthor;
  final VoidCallback onOpenReview;
  final VoidCallback onExport;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final label = format.toUpperCase();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
          decoration: BoxDecoration(
            color: colors.surfaceContainer,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            children: [
              _SummaryRow(label: '书名', value: title.isEmpty ? '未填写' : title),
              _SummaryRow(label: '作者', value: author.isEmpty ? '未填写' : author),
              _SummaryRow(
                label: '清理建议',
                value: reviewLoaded ? '已采纳 $acceptedCount 条' : '尚未载入',
              ),
              _SummaryRow(label: '排版', value: layoutSummary),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SegmentedButton<String>(
          key: const ValueKey('export-format'),
          segments: [
            for (final option in androidExportFormats)
              ButtonSegment<String>(
                value: option,
                label: Text(option.toUpperCase()),
              ),
          ],
          selected: {format},
          showSelectedIcon: false,
          onSelectionChanged: busy
              ? null
              : (selection) => onFormatChanged(selection.first),
        ),
        const SizedBox(height: 8),
        Text(
          'AZW3 与 KFX 由引擎内置的 boko 0.6.0 生成，均为未加密文件。',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            OutlinedButton.icon(
              onPressed: onEditTitleAuthor,
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: const Text('修改书籍资料'),
            ),
            OutlinedButton.icon(
              onPressed: onOpenReview,
              icon: const Icon(Icons.cleaning_services_outlined, size: 18),
              label: Text(reviewLoaded ? '复核清理建议' : '去载入清理建议'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          '导出后选择保存位置，再从系统列表中选择可打开 $label 的应用。',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        if (status != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: colors.primary.withValues(alpha: .09),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 18,
                  color: colors.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(status!, style: theme.textTheme.bodyMedium),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        FilledButton.icon(
          onPressed: busy ? null : onExport,
          icon: busy
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.ios_share_outlined),
          label: Text(busy ? '正在生成 $label…' : '导出 $label 并打开应用'),
        ),
      ],
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }
}
