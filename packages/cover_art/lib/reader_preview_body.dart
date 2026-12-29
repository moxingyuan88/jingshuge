import 'package:material_ui/material_ui.dart';

/// Typography-only renderer; callers supply shared, exporter-aligned paragraphs.
class ReaderPreviewBody extends StatelessWidget {
  const ReaderPreviewBody({
    super.key,
    required this.paragraphs,
    required this.indentEm,
    required this.style,
    this.preserveWhitespace = false,
    this.paragraphGapEm = .2,
  });
  final List<String> paragraphs;
  final double indentEm, paragraphGapEm;
  final TextStyle style;
  final bool preserveWhitespace;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (index, text) in paragraphs.indexed)
        Padding(
          padding: EdgeInsets.only(
            bottom: (style.fontSize ?? 16) * paragraphGapEm,
          ),
          child: Text.rich(
            key: ValueKey('reader-preview-paragraph-$index'),
            TextSpan(
              children: [
                if (indentEm > 0)
                  WidgetSpan(
                    alignment: PlaceholderAlignment.baseline,
                    baseline: TextBaseline.alphabetic,
                    child: SizedBox(width: (style.fontSize ?? 16) * indentEm),
                  ),
                TextSpan(text: text),
              ],
            ),
            textAlign: preserveWhitespace ? TextAlign.start : TextAlign.justify,
            style: style,
          ),
        ),
    ],
  );
}
