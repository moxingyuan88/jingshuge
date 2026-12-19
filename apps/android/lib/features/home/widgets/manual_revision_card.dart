import 'package:material_ui/material_ui.dart';

import '../../../core/engine/manual_revision.dart';
import '../manual_revision_controller.dart';

/// Manual 改行 / 接句 workflow on top of the engine's `previewBodyLine`.
class ManualRevisionCard extends StatefulWidget {
  const ManualRevisionCard({super.key, required this.controller});

  final ManualRevisionController controller;

  @override
  State<ManualRevisionCard> createState() => _ManualRevisionCardState();
}

class _ManualRevisionCardState extends State<ManualRevisionCard> {
  final _lineController = TextEditingController();
  final _replacementController = TextEditingController();
  String? _inputError;

  @override
  void dispose() {
    _lineController.dispose();
    _replacementController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final line = int.tryParse(_lineController.text.trim());
    if (line == null || line < 1) {
      setState(() => _inputError = '请输入从 1 开始的行号。');
      return;
    }
    setState(() => _inputError = null);
    await widget.controller.loadLine(line);
    final original = widget.controller.original;
    _replacementController.text = original ?? '';
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final loaded = controller.loadedLine;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ExpansionTile(
        leading: const Icon(Icons.edit_note),
        title: const Text('手工修订'),
        subtitle: Text(
          controller.count == 0
              ? '按行号改行或与下一行接句'
              : '已添加 ${controller.count} 条手工修订',
        ),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _lineController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: '行号'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: FilledButton.tonal(
                        onPressed: controller.loading ? null : _load,
                        child: Text(controller.loading ? '读取中…' : '读取该行'),
                      ),
                    ),
                  ],
                ),
                if (_inputError != null) _ErrorText(_inputError!),
                if (controller.lineError != null)
                  _ErrorText(controller.lineError!),
                if (loaded != null) ...[
                  const SizedBox(height: 12),
                  Text('第 $loaded 行原文'),
                  const SizedBox(height: 4),
                  Text(
                    controller.original ?? '',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _replacementController,
                    minLines: 2,
                    maxLines: 5,
                    decoration: const InputDecoration(
                      labelText: '替换后的整行内容',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: () => controller.addReplacement(
                          _replacementController.text,
                        ),
                        icon: const Icon(Icons.check),
                        label: const Text('保存改行'),
                      ),
                      OutlinedButton.icon(
                        onPressed: controller.canJoin
                            ? controller.addJoin
                            : null,
                        icon: const Icon(Icons.merge_type),
                        label: const Text('与下一行接句'),
                      ),
                    ],
                  ),
                ],
                if (controller.actionError != null)
                  _ErrorText(controller.actionError!),
                if (controller.count > 0) ...[
                  const Divider(height: 24),
                  for (final revision in controller.revisions)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text('第 ${revision.line} 行 · ${revision.label}'),
                      subtitle: revision.kind == ManualRevisionKind.replace
                          ? Text(
                              revision.replacement,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            )
                          : null,
                      trailing: IconButton(
                        icon: const Icon(Icons.close),
                        tooltip: '移除',
                        onPressed: () => controller.remove(revision.line),
                      ),
                    ),
                  TextButton(
                    onPressed: controller.clearAll,
                    child: const Text('清空手工修订'),
                  ),
                ],
              ],
            ),
          ),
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
    padding: const EdgeInsets.only(top: 8),
    child: Text(
      message,
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );
}
