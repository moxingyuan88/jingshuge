import 'package:jingshuge_cleanup_review/cleanup_review.dart'
    show oversizedChapterUnits;
import 'package:jingshuge_cover_art/outline_folding.dart';
import 'package:jingshuge_cover_art/choice_controls.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/engine/book_probe.dart';

/// 章节结构页：多卷按卷折叠（空名显示第 N 卷）；单卷只显示头尾各 20 章，
/// 中间点击展开；卷内超过 50 章同样按头尾折叠。
class OutlinePage extends StatelessWidget {
  const OutlinePage({super.key, required this.book, this.pendingLargeCount});

  final BookProbeResult book;
  final int? pendingLargeCount;

  @override
  Widget build(BuildContext context) => Scaffold(
    key: const ValueKey('outline-page'),
    appBar: AppBar(title: const Text('章节结构')),
    body: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      child: OutlineContents(book: book, pendingLargeCount: pendingLargeCount),
    ),
  );
}

class OutlineContents extends StatelessWidget {
  const OutlineContents({
    super.key,
    required this.book,
    this.pendingLargeCount,
    this.onConfirmLarge,
  });
  final BookProbeResult book;
  final int? pendingLargeCount;
  final VoidCallback? onConfirmLarge;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final totalChapters = book.volumes.fold<int>(
      0,
      (sum, volume) => sum + volume.chapters.length,
    );
    final groups = [
      for (var i = 0; i < book.volumes.length; i++)
        OutlineGroup<BookChapter>(
          name: book.volumes[i].name,
          displayName: book.volumes[i].name.trim().isNotEmpty
              ? book.volumes[i].name.trim()
              : (book.volumes.length == 1 ? '全书' : '第 ${i + 1} 卷'),
          chapters: book.volumes[i].chapters,
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          margin: const EdgeInsets.only(bottom: 12),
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
        Text(
          '结构检查 · 超大章未确认 ${pendingLargeCount ?? book.volumes.expand((v) => v.chapters).where((c) => c.effectiveBodyUnits > oversizedChapterUnits).length} 个（超过 2 万字）',
        ),
        const Text('请检查目录与章界，确认后继续整理。'),
        if ((pendingLargeCount ?? 0) > 0 && onConfirmLarge != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: ChoiceButton(
              key: const ValueKey('outline-confirm-large'),
              label: '确认保留现有结构',
              icon: Icons.check_rounded,
              selected: false,
              onTap: onConfirmLarge,
            ),
          ),
        const SizedBox(height: 8),
        if (totalChapters > 0) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 0, 2, 10),
            child: Text(
              '点卷名展开或收起；长卷与单卷目录只显示头尾各 20 章，点「展开中间」查看其余章节。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: colors.outlineVariant.withValues(alpha: .7),
              ),
            ),
            child: CollapsibleOutline<BookChapter>(
              groups: groups,
              titleOf: (chapter) => chapter.displayTitle,
              subtitleOf: (chapter) => '第 ${chapter.startLine} 行',
              trailingOf: (chapter) => formatWordCount(chapter.characterCount),
            ),
          ),
        ] else
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: colors.outlineVariant),
            ),
            child: Text('暂未识别到章节标题。', style: theme.textTheme.bodyMedium),
          ),
      ],
    );
  }
}
