import 'package:material_ui/material_ui.dart';

/// 书名与作者编辑页：输入会直接写入会话并用于导出与模板封面。
class TitleAuthorPage extends StatelessWidget {
  const TitleAuthorPage({
    super.key,
    required this.titleController,
    required this.authorController,
    this.fileName,
  });

  final TextEditingController titleController;
  final TextEditingController authorController;
  final String? fileName;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      key: const ValueKey('title-author-page'),
      appBar: AppBar(title: const Text('书名与作者')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          Text(
            fileName == null
                ? '书名与作者会写入 EPUB，并用于生成模板封面。'
                : '当前书稿：$fileName\n书名与作者会写入 EPUB，并用于生成模板封面。',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('title-field'),
            controller: titleController,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: '书名',
              helperText: '导出前需要填写',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('author-field'),
            controller: authorController,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(labelText: '作者（可选）'),
          ),
        ],
      ),
    );
  }
}
