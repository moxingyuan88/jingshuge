import 'package:material_ui/material_ui.dart';

import '../../../core/engine/manual_revision.dart';
import '../manual_revision_controller.dart';
import '../widgets/module_tile.dart';

/// 手工修订页：按行号读取原文后改行或接句，修订清单直接列出。
class ManualRevisionPage extends StatefulWidget {
  const ManualRevisionPage({super.key, required this.controller});

  final ManualRevisionController controller;

  @override
  State<ManualRevisionPage> createState() => _ManualRevisionPageState();
}

class _ManualRevisionPageState extends State<ManualRevisionPage> {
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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final controller = widget.controller;
    return Scaffold(
      key: const ValueKey('manual-revision-page'),
      appBar: AppBar(title: const Text('手工修订')),
      body: AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          final loaded = controller.loadedLine;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: [
              Material(
                color: colors.surfaceContainerLow,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                  side: BorderSide(
                    color: colors.outlineVariant.withValues(alpha: .8),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '按行号读取原文后，可以改行或与下一行接句。修订会随书稿保存。',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _lineController,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: '行号',
                              ),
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
                          style: theme.textTheme.bodySmall,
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
                    ],
                  ),
                ),
              ),
              if (controller.count > 0) ...[
                const SizedBox(height: 14),
                ModuleSectionLabel('已添加 ${controller.count} 条修订'),
                ModuleGroup(
                  children: [
                    for (final revision in controller.revisions)
                      ListTile(
                        dense: true,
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
                  ],
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: controller.clearAll,
                    child: const Text('清空手工修订'),
                  ),
                ),
              ],
            ],
          );
        },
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
