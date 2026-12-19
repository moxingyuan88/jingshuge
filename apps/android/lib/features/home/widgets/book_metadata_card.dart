import 'package:material_ui/material_ui.dart';

import '../../../core/engine/book_metadata.dart';

/// Optional OPF metadata the reader can adjust before exporting.
class BookMetadataCard extends StatefulWidget {
  const BookMetadataCard({
    super.key,
    required this.onChanged,
    this.initial = const BookMetadataInput(),
  });

  final ValueChanged<BookMetadataInput> onChanged;

  /// Values applied when the card is created, used when a session is restored.
  final BookMetadataInput initial;

  @override
  State<BookMetadataCard> createState() => _BookMetadataCardState();
}

class _BookMetadataCardState extends State<BookMetadataCard> {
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
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ExpansionTile(
        leading: const Icon(Icons.description_outlined),
        title: const Text('书目信息'),
        subtitle: const Text('译者、出版社、ISBN、主题与简介（可选）'),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              children: [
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
          ),
        ],
      ),
    );
  }
}
