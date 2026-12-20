import 'package:material_ui/material_ui.dart';

import '../../../core/engine/book_metadata.dart';

/// 书目信息页：译者、出版社、ISBN、语言、主题与简介，均为直接可见的输入框。
class MetadataPage extends StatefulWidget {
  const MetadataPage({
    super.key,
    required this.onChanged,
    this.initial = const BookMetadataInput(),
  });

  final ValueChanged<BookMetadataInput> onChanged;

  /// Values applied when the page is created, used when a session is restored.
  final BookMetadataInput initial;

  @override
  State<MetadataPage> createState() => _MetadataPageState();
}

class _MetadataPageState extends State<MetadataPage> {
  final _translator = TextEditingController();
  final _publisher = TextEditingController();
  final _isbn = TextEditingController();
  final _language = TextEditingController(text: 'zh-CN');
  final _subjects = TextEditingController();
  final _description = TextEditingController();

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    _translator.text = initial.translator;
    _publisher.text = initial.publisher;
    _isbn.text = initial.isbn;
    if (initial.language.isNotEmpty) _language.text = initial.language;
    _subjects.text = initial.subjects.join('、');
    _description.text = initial.description;
  }

  @override
  void dispose() {
    _translator.dispose();
    _publisher.dispose();
    _isbn.dispose();
    _language.dispose();
    _subjects.dispose();
    _description.dispose();
    super.dispose();
  }

  void _emit() {
    widget.onChanged(
      BookMetadataInput(
        translator: _translator.text,
        publisher: _publisher.text,
        isbn: _isbn.text,
        language: _language.text,
        subjects: BookMetadataInput.splitSubjects(_subjects.text),
        description: _description.text,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      key: const ValueKey('metadata-page'),
      appBar: AppBar(title: const Text('书目信息')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          Text(
            '以下均为可选信息，会写入 EPUB 元数据。',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _translator,
            textInputAction: TextInputAction.next,
            onChanged: (_) => _emit(),
            decoration: const InputDecoration(labelText: '译者（可选）'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _publisher,
            textInputAction: TextInputAction.next,
            onChanged: (_) => _emit(),
            decoration: const InputDecoration(labelText: '出版社（可选）'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _isbn,
            textInputAction: TextInputAction.next,
            onChanged: (_) => _emit(),
            decoration: const InputDecoration(labelText: 'ISBN（可选）'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _language,
            textInputAction: TextInputAction.next,
            onChanged: (_) => _emit(),
            decoration: const InputDecoration(
              labelText: '语言',
              helperText: '留空时使用 zh-CN',
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _subjects,
            textInputAction: TextInputAction.next,
            onChanged: (_) => _emit(),
            decoration: const InputDecoration(
              labelText: '主题（可选）',
              helperText: '多个主题用逗号或顿号分隔',
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _description,
            minLines: 2,
            maxLines: 4,
            onChanged: (_) => _emit(),
            decoration: const InputDecoration(labelText: '简介（可选）'),
          ),
        ],
      ),
    );
  }
}
