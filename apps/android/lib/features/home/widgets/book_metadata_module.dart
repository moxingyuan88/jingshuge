import 'package:material_ui/material_ui.dart';

import '../../../core/engine/book_metadata.dart';

/// Keeps the common EPUB metadata fields visible in the book workflow.
class BookMetadataModule extends StatelessWidget {
  const BookMetadataModule({
    super.key,
    required this.initial,
    required this.onChanged,
  });

  final BookMetadataInput initial;
  final ValueChanged<BookMetadataInput> onChanged;

  void _emit({
    String? translator,
    String? publisher,
    String? isbn,
    String? language,
    String? subjects,
    String? description,
  }) {
    onChanged(
      BookMetadataInput(
        translator: translator ?? initial.translator,
        publisher: publisher ?? initial.publisher,
        isbn: isbn ?? initial.isbn,
        language: language ?? initial.language,
        subjects: subjects == null
            ? initial.subjects
            : BookMetadataInput.splitSubjects(subjects),
        description: description ?? initial.description,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        '可选信息会写入 EPUB，直接填写即可。',
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
      const SizedBox(height: 10),
      TextFormField(
        key: const ValueKey('metadata-translator-field'),
        initialValue: initial.translator,
        textInputAction: TextInputAction.next,
        decoration: const InputDecoration(labelText: '译者'),
        onChanged: (value) => _emit(translator: value),
      ),
      const SizedBox(height: 8),
      TextFormField(
        key: const ValueKey('metadata-publisher-field'),
        initialValue: initial.publisher,
        textInputAction: TextInputAction.next,
        decoration: const InputDecoration(labelText: '出版社'),
        onChanged: (value) => _emit(publisher: value),
      ),
      const SizedBox(height: 8),
      TextFormField(
        key: const ValueKey('metadata-isbn-field'),
        initialValue: initial.isbn,
        textInputAction: TextInputAction.next,
        decoration: const InputDecoration(labelText: 'ISBN'),
        onChanged: (value) => _emit(isbn: value),
      ),
      const SizedBox(height: 8),
      TextFormField(
        key: const ValueKey('metadata-language-field'),
        initialValue: initial.language,
        textInputAction: TextInputAction.next,
        decoration: const InputDecoration(
          labelText: '语言',
          helperText: 'EPUB 留空时优先沿用原书语言',
        ),
        onChanged: (value) => _emit(language: value),
      ),
      const SizedBox(height: 8),
      TextFormField(
        key: const ValueKey('metadata-subjects-field'),
        initialValue: initial.subjects.join('、'),
        textInputAction: TextInputAction.next,
        decoration: const InputDecoration(
          labelText: '主题',
          helperText: '多个主题用逗号或顿号分隔',
        ),
        onChanged: (value) => _emit(subjects: value),
      ),
      const SizedBox(height: 8),
      TextFormField(
        key: const ValueKey('metadata-description-field'),
        initialValue: initial.description,
        minLines: 2,
        maxLines: 4,
        decoration: const InputDecoration(labelText: '简介'),
        onChanged: (value) => _emit(description: value),
      ),
    ],
  );
}
