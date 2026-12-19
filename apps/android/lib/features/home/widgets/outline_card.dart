import 'package:material_ui/material_ui.dart';

import '../../../core/engine/book_probe.dart';

class OutlineCard extends StatelessWidget {
  const OutlineCard({super.key, required this.book});

  final BookProbeResult book;

  @override
  Widget build(BuildContext context) {
    final chapters = [for (final volume in book.volumes) ...volume.chapters];
    final volumeTiles = <Widget>[];
    var remaining = 100;
    for (var index = 0; index < book.volumes.length; index++) {
      final volume = book.volumes[index];
      final visibleChapters = volume.chapters.take(remaining).toList();
      remaining -= visibleChapters.length;
      volumeTiles.add(
        ExpansionTile(
          title: Text(
            volume.name.isEmpty ? '第 ${index + 1} 卷' : volume.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text('${volume.chapters.length} 章'),
          children: [
            for (final chapter in visibleChapters)
              ListTile(
                dense: true,
                leading: Text('${chapter.startLine}'),
                title: Text(
                  chapter.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Text('${chapter.characterCount} 字'),
              ),
          ],
        ),
      );
      if (remaining == 0) break;
    }
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ExpansionTile(
        leading: const Icon(Icons.menu_book_outlined),
        title: const Text('章节预览'),
        subtitle: Text('${book.volumeCount} 卷 · ${book.chapterCount} 章'),
        children: [
          if (chapters.isEmpty) const ListTile(title: Text('暂未识别到章节标题。')),
          ...volumeTiles,
          if (chapters.length > 100)
            ListTile(title: Text('仅显示前 100 章，共 ${chapters.length} 章。')),
        ],
      ),
    );
  }
}
