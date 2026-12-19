import 'package:material_ui/material_ui.dart';

class EpubExportCard extends StatelessWidget {
  const EpubExportCard({
    super.key,
    required this.titleController,
    required this.authorController,
    required this.busy,
    required this.status,
    required this.onExport,
  });

  final TextEditingController titleController;
  final TextEditingController authorController;
  final bool busy;
  final String? status;
  final VoidCallback onExport;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('导出 EPUB', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            TextField(
              controller: titleController,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(labelText: '书名'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: authorController,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(labelText: '作者（可选）'),
            ),
            const SizedBox(height: 8),
            const Text('导出后选择保存位置，再从系统列表中选择 EPUB 阅读器。'),
            if (status != null) ...[const SizedBox(height: 8), Text(status!)],
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: busy ? null : onExport,
              icon: busy
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.ios_share_outlined),
              label: Text(busy ? '正在生成 EPUB…' : '导出并打开应用'),
            ),
          ],
        ),
      ),
    );
  }
}
