import 'package:material_ui/material_ui.dart';

import '../../../core/engine/book_probe.dart';
import '../manual_revision_controller.dart';

class SuggestionEditor extends StatefulWidget {
  const SuggestionEditor({
    super.key,
    required this.row,
    required this.chapter,
    required this.manual,
  });
  final CleanupSuggestion row;
  final String chapter;
  final ManualRevisionController manual;
  @override
  State<SuggestionEditor> createState() => _SuggestionEditorState();
}

class _SuggestionEditorState extends State<SuggestionEditor> {
  late final _text = TextEditingController(
    text:
        widget.manual.revisionFor(widget.row.line)?.replacement ??
        widget.row.original,
  );
  String? _error;
  bool _saving = false;
  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final book = widget.manual.currentBook();
      if (book == null) throw StateError('没有载入书稿');
      // Validate the fingerprint and editing guards before storing an edit.
      await widget.manual.engine.previewLine(book, widget.row.line);
      if (!mounted) return;
      if (widget.manual.saveReplacementAt(widget.row.line, _text.text)) {
        Navigator.of(context).pop(true);
      } else {
        setState(() => _error = widget.manual.actionError);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = '此行不可修订或原稿已变更；保留原有决定。标题、结构分隔线需在结构整理中处理。');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('编辑后采用')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('${widget.chapter} · 原稿第 ${widget.row.line} 行'),
        const SizedBox(height: 12),
        const Text('原文'),
        SelectableText(widget.row.original),
        const SizedBox(height: 16),
        TextField(
          key: const ValueKey('review-editor-text'),
          controller: _text,
          minLines: 4,
          maxLines: 12,
          decoration: const InputDecoration(
            labelText: '改写后的正文',
            border: OutlineInputBorder(),
          ),
        ),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        const SizedBox(height: 12),
        const Text('保存后返回复核并进入下一条；返回或取消不改变原有决定。'),
      ],
    ),
    bottomNavigationBar: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                key: const ValueKey('review-editor-save'),
                onPressed: _saving ? null : _save,
                child: const Text('保存并返回'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
