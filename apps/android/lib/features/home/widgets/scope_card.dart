import 'package:material_ui/material_ui.dart';

/// Current scope of the Android base framework, kept visible for maintainers.
class ScopeCard extends StatelessWidget {
  const ScopeCard({super.key});

  static const _items = <String>[
    '支持导入、章节预览、清理建议复核与 EPUB、AZW3、KFX 导出。',
    '保存后可从系统应用列表选择阅读器打开。',
    'AZW3 与 KFX 由引擎内置的 boko 0.6.0 转换，均为未加密文件。',
  ];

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
                  Icons.route_outlined,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('手机版功能', style: theme.textTheme.titleMedium),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final item in _items)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '· $item',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.74),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
