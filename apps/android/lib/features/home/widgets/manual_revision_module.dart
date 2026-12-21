import 'package:material_ui/material_ui.dart';

import '../../../core/engine/manual_revision.dart';
import '../manual_revision_controller.dart';

/// Line correction workflow displayed directly in the cleanup step.
class ManualRevisionModule extends StatefulWidget {
  const ManualRevisionModule({super.key, required this.controller});

  final ManualRevisionController controller;

  @override
  State<ManualRevisionModule> createState() => _ManualRevisionModuleState();
}

class _ManualRevisionModuleState extends State<ManualRevisionModule> {
  late final TextEditingController _lineController;
  late final TextEditingController _replacementController;
  String? _inputError;

  @override
  void initState() {
    super.initState();
    _lineController = TextEditingController(text: widget.controller.lineDraft);
    _replacementController = TextEditingController(
      text: widget.controller.replacementDraft,
    );
  }

  @override
  void dispose() {
    _lineController.dispose();
    _replacementController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    widget.controller.lineDraft = _lineController.text;
    final line = int.tryParse(_lineController.text.trim());
    if (line == null || line < 1) {
      setState(() => _inputError = '请输入从 1 开始的行号。');
      return;
    }
    setState(() => _inputError = null);
    await widget.controller.loadLine(line);
    if (!mounted) return;
    _replacementController.text = widget.controller.original ?? '';
    widget.controller.replacementDraft = _replacementController.text;
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.controller,
    builder: (context, _) {
      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      final controller = widget.controller;
      final loaded = controller.loadedLine;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '输入行号后就能改写或接句，修订会随书稿保存。',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('manual-inline-line'),
            controller: _lineController,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(labelText: '原文行号'),
            onChanged: (value) => widget.controller.lineDraft = value,
            onSubmitted: (_) => _load(),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonalIcon(
              onPressed: controller.loading ? null : _load,
              icon: controller.loading
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.find_in_page_outlined),
              label: Text(controller.loading ? '正在读取…' : '读取原文'),
            ),
          ),
          if (_inputError != null) _InlineErrorText(_inputError!),
          if (controller.lineError != null)
            _InlineErrorText(controller.lineError!),
          if (loaded != null) ...[
            const SizedBox(height: 12),
            _SourceLine(label: '第 $loaded 行', text: controller.original ?? ''),
            if (controller.canJoin)
              _SourceLine(label: '下一行', text: controller.next ?? ''),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('manual-inline-replacement'),
              controller: _replacementController,
              onChanged: (value) => widget.controller.replacementDraft = value,
              minLines: 2,
              maxLines: 5,
              decoration: const InputDecoration(labelText: '改写后的整行内容'),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () =>
                      controller.addReplacement(_replacementController.text),
                  icon: const Icon(Icons.check_rounded),
                  label: const Text('保存改行'),
                ),
                OutlinedButton.icon(
                  onPressed: controller.canJoin ? controller.addJoin : null,
                  icon: const Icon(Icons.merge_type_rounded),
                  label: const Text('接上下一行'),
                ),
              ],
            ),
          ],
          if (controller.actionError != null)
            _InlineErrorText(controller.actionError!),
          if (controller.count > 0) ...[
            const SizedBox(height: 12),
            Divider(color: colors.outlineVariant),
            for (final revision in controller.revisions)
              ListTile(
                key: ValueKey('manual-inline-revision-${revision.line}'),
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
                  icon: const Icon(Icons.close_rounded),
                  tooltip: '移除',
                  onPressed: () => controller.remove(revision.line),
                ),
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
  );
}

class _SourceLine extends StatelessWidget {
  const _SourceLine({required this.label, required this.text});

  final String label;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.labelMedium),
          const SizedBox(height: 2),
          Text(
            text,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _InlineErrorText extends StatelessWidget {
  const _InlineErrorText(this.message);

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
