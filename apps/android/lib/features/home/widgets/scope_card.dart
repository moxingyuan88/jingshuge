import 'package:material_ui/material_ui.dart';

/// Current scope of the Android base framework, kept visible for maintainers.
class ScopeCard extends StatelessWidget {
  const ScopeCard({super.key});

  static const _items = <String>[
    '已接入：共享 Rust 引擎加载、应用私有目录、file_selector 选书与 analyze_txt_book 解析。',
    '待接入：书稿私有副本导入、章节分卷与清理界面、EPUB/TXT 保存与 SAF 分享流程。',
    '暂不包含：AZW3 / KFX 转换（boko 暂无 Android 产物）。',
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
                  child: Text('基础框架范围', style: theme.textTheme.titleMedium),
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
