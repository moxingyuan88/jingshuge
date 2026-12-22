import 'package:material_ui/material_ui.dart';

import '../../../core/engine/book_probe.dart';
import '../widgets/module_group.dart';

/// 章节结构页：直接列出卷与章节，不需要逐级展开。
class OutlinePage extends StatelessWidget {
  const OutlinePage({super.key, required this.book});

  final BookProbeResult book;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final chapters = [for (final volume in book.volumes) ...volume.chapters];
    final sections = <Widget>[];
    var remaining = 100;
    for (var index = 0; index < book.volumes.length && remaining > 0; index++) {
      final volume = book.volumes[index];
      final visible = volume.chapters.take(remaining).toList();
      remaining -= visible.length;
      if (visible.isEmpty) continue;
      final name = volume.name.isEmpty ? '第 ${index + 1} 卷' : volume.name;
      sections.add(ModuleSectionLabel('$name · ${volume.chapters.length} 章'));
      sections.add(
        ModuleGroup(
          children: [
            for (final chapter in visible)
              ListTile(
                dense: true,
                leading: Text('${chapter.startLine}'),
                title: Text(
                  chapter.displayTitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Text(formatWordCount(chapter.characterCount)),
              ),
          ],
        ),
      );
    }
    return Scaffold(
      key: const ValueKey('outline-page'),
      appBar: AppBar(title: const Text('章节结构')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: colors.outlineVariant.withValues(alpha: .8),
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.menu_book_outlined, size: 20, color: colors.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        book.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${book.volumeCount} 卷 · ${book.chapterCount} 章',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (chapters.isEmpty)
            const ModuleGroup(children: [ListTile(title: Text('暂未识别到章节标题。'))])
          else
            ...sections,
          if (chapters.length > 100)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '仅显示前 100 章，共 ${chapters.length} 章。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
