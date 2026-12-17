import 'package:material_ui/material_ui.dart';

import 'book_inspection.dart';
import 'desk_theme.dart';
import 'paged_rows.dart';

typedef _Match = ({int volume, int index, OutlineChapter chapter});

class BookOutlineView extends StatefulWidget {
  const BookOutlineView({
    super.key,
    required this.outline,
    this.onVolumeStartsChanged,
    this.initialVolumeStarts = const {},
  });

  final BookOutline outline;
  final ValueChanged<Map<int, String>>? onVolumeStartsChanged;
  final Map<int, String> initialVolumeStarts;

  @override
  State<BookOutlineView> createState() => _BookOutlineViewState();
}

class _BookOutlineViewState extends State<BookOutlineView> {
  final _search = TextEditingController();
  int _volumeAnchor = 0;
  int _chapterAnchor = 0;
  int _selected = 0;
  List<_Match>? _matches;
  int? _highlight;
  late final Map<int, String> _volumeNames = {...widget.initialVolumeStarts};

  BookOutline get outline => widget.outline;
  OutlineVolume get volume => outline.volumes[_selected];

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant BookOutlineView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialVolumeStarts != widget.initialVolumeStarts) {
      _volumeNames
        ..clear()
        ..addAll(widget.initialVolumeStarts);
    }
  }

  String _volumeName(int index) {
    final chapters = outline.volumes[index].chapters;
    final startIndex = chapters.isEmpty ? -1 : chapters.first.index;
    final edited = _volumeNames[startIndex];
    if (edited != null && edited.trim().isNotEmpty) {
      return edited.trim();
    }
    final name = outline.volumes[index].name.trim();
    if (name.isNotEmpty) return name;
    return outline.volumeCount == 1 ? '全书' : '第 ${index + 1} 卷';
  }

  void _filter(String input) {
    final query = input.trim().toLowerCase();
    final number = int.tryParse(query);
    setState(() {
      _chapterAnchor = 0;
      _highlight = null;
      _matches = query.isEmpty
          ? null
          : <_Match>[
              for (final (v, volume) in outline.volumes.indexed)
                for (final (i, chapter) in volume.chapters.indexed)
                  if ((number != null && chapter.number == number) ||
                      chapter.title.toLowerCase().contains(query))
                    (volume: v, index: i, chapter: chapter),
            ];
    });
  }

  void _selectVolume(int index, {int? chapter}) {
    _search.clear();
    setState(() {
      _matches = null;
      _selected = index;
      _highlight = chapter;
      _volumeAnchor = index;
      _chapterAnchor = chapter ?? 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final shown = outline.volumes.fold<int>(0, (n, v) => n + v.chapters.length);
    final limited =
        outline.volumes.length < outline.volumeCount ||
        shown < outline.chapterCount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (limited)
          _Notice(
            '目录预览已截断，当前显示 ${outline.volumes.length} / ${outline.volumeCount} 卷、$shown / ${outline.chapterCount} 章。'
            '预览和搜索最多覆盖 512 卷、10000 章，全书统计不受影响。',
          ),
        if (outline.chapterCount == 0)
          const _Notice('未识别出章节，请人工复核原稿的标题格式，也可切换到候选诊断查看。')
        else if (outline.volumes.isEmpty)
          const _Notice('本次没有可显示的卷章明细，请复核原稿。'),
        if (outline.volumes.isNotEmpty)
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 710;
                if (constraints.maxHeight < (wide ? 160 : 194)) {
                  return const Center(child: Text('请拉高窗口以显示目录。'));
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    if (wide) ...<Widget>[
                      SizedBox(
                        width: (constraints.maxWidth * .27).clamp(240.0, 310.0),
                        child: _volumeList(),
                      ),
                      const SizedBox(width: 24),
                    ],
                    Expanded(child: _chapterPane(wide)),
                  ],
                );
              },
            ),
          ),
        if (widget.onVolumeStartsChanged != null && outline.volumes.isNotEmpty)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              key: const ValueKey('edit-volume-start'),
              onPressed: _editVolumeStart,
              icon: const Icon(Icons.edit_outlined, size: 17),
              label: const Text('调整当前卷名与卷首'),
            ),
          ),
      ],
    );
  }

  Future<void> _editVolumeStart() async {
    final chapters = <OutlineChapter>[
      for (final outlineVolume in outline.volumes) ...outlineVolume.chapters,
    ]..sort((a, b) => a.index.compareTo(b.index));
    if (chapters.isEmpty) return;
    final startIndex = volume.chapters.isEmpty
        ? chapters.first.index
        : volume.chapters.first.index;
    final existing = _volumeNames.entries
        .where((entry) => entry.key <= startIndex)
        .fold<MapEntry<int, String>?>(
          null,
          (best, entry) => best == null || entry.key > best.key ? entry : best,
        );
    final nameController = TextEditingController(
      text:
          _volumeNames[startIndex] ??
          (existing?.value.trim().isNotEmpty == true
              ? existing!.value
              : volume.name),
    );
    final initialPosition = chapters.indexWhere(
      (chapter) => chapter.index == startIndex,
    );
    var selectedPosition = initialPosition < 0 ? 0 : initialPosition;
    final selected = await showDialog<({int index, String name})>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('调整当前卷名与卷首'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(labelText: '卷名'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  key: const ValueKey('volume-start-picker'),
                  initialValue: selectedPosition,
                  decoration: const InputDecoration(labelText: '从哪一章开始本卷'),
                  items: [
                    for (var i = 0; i < chapters.length; i++)
                      DropdownMenuItem(
                        value: i,
                        child: Text(
                          '第 ${chapters[i].index + 1} 章 · ${chapters[i].title}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      update(() => selectedPosition = value);
                    }
                  },
                ),
                const SizedBox(height: 8),
                const Text('只提交目录中实际章节的全书序号，导出时从该章拆分新卷。'),
                if (_volumeNames.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('当前手动卷首：${_volumeNames.keys.toList()..sort()}'),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () {
                        update(() {
                          _volumeNames.clear();
                          selectedPosition = initialPosition < 0
                              ? 0
                              : initialPosition;
                          nameController.text = volume.name;
                        });
                      },
                      child: const Text('重置所有分卷调整'),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, (
                index: chapters[selectedPosition].index,
                name: nameController.text.trim(),
              )),
              child: const Text('应用调整'),
            ),
          ],
        ),
      ),
    );
    nameController.dispose();
    if (!mounted || selected == null) return;
    setState(() {
      if (selected.index != startIndex) {
        _volumeNames.remove(startIndex);
      }
      _volumeNames[selected.index] = selected.name;
    });
    widget.onVolumeStartsChanged?.call(Map.unmodifiable(_volumeNames));
  }

  Widget _volumeList() {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: DeskColors.paperLight,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: DeskColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 12, 12, 8),
            child: Row(
              children: <Widget>[
                Icon(Icons.bookmarks_outlined, size: 16, color: DeskColors.red),
                SizedBox(width: 8),
                Text(
                  '卷次',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: DeskColors.ink,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: PagedRows(
                label: '卷次',
                anchor: _volumeAnchor,
                onAnchorChanged: (index) =>
                    setState(() => _volumeAnchor = index),
                rowHeight:
                    61 * MediaQuery.textScalerOf(context).scale(1).clamp(1, 2),
                count: outline.volumes.length,
                itemBuilder: (context, index) {
                  final entry = outline.volumes[index];
                  final active = _selected == index && _matches == null;
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Semantics(
                      selected: active,
                      button: true,
                      child: Material(
                        color: active ? DeskColors.ink : Colors.transparent,
                        borderRadius: BorderRadius.circular(11),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(11),
                          onTap: () => _selectVolume(index),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 13),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Tooltip(
                                  message: _volumeName(index),
                                  child: Text(
                                    _volumeName(index),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: active
                                          ? DeskColors.paperLight
                                          : DeskColors.ink,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '${entry.chapterCount} 章   ·   第 ${entry.startLine} 行起',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: active
                                        ? DeskColors.paper
                                        : DeskColors.inkSoft,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _chooseVolume() async {
    var anchor = _selected;
    final selection = await showDialog<int>(
      context: context,
      builder: (context) => Dialog(
        insetPadding: const EdgeInsets.all(16),
        child: SizedBox(
          width: 400,
          height: 440,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                Row(
                  children: [
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Text(
                        '选择卷次',
                        style: TextStyle(
                          fontSize: 16,
                          color: DeskColors.ink,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '取消选择',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                Expanded(
                  child: StatefulBuilder(
                    builder: (context, update) => PagedRows(
                      label: '卷次',
                      anchor: anchor,
                      onAnchorChanged: (index) => update(() => anchor = index),
                      count: outline.volumes.length,
                      rowHeight: 44,
                      itemBuilder: (context, i) => TextButton(
                        style: TextButton.styleFrom(
                          alignment: Alignment.centerLeft,
                          backgroundColor: i == _selected
                              ? DeskColors.paper
                              : null,
                          textStyle: TextStyle(
                            fontFamily: Theme.of(context)
                                .textTheme
                                .bodyLarge
                                ?.fontFamily,
                            fontSize: 13,
                          ),
                        ),
                        onPressed: () => Navigator.pop(context, i),
                        child: Text(
                          '${_volumeName(i)}  ·  ${outline.volumes[i].chapterCount} 章',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (mounted && selection != null) _selectVolume(selection);
  }

  Widget _volumeMenu() {
    return Row(
      children: <Widget>[
        Expanded(
          child: Tooltip(
            message: '选择卷次',
            child: InkWell(
              onTap: _chooseVolume,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        _volumeName(_selected),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: DeskColors.ink,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    const Icon(Icons.expand_more_rounded, size: 20),
                  ],
                ),
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: '上一卷',
          onPressed: _selected == 0 ? null : () => _selectVolume(_selected - 1),
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        IconButton(
          tooltip: '下一卷',
          onPressed: _selected + 1 == outline.volumes.length
              ? null
              : () => _selectVolume(_selected + 1),
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ],
    );
  }

  Widget _chapterPane(bool wide) {
    final matches = _matches;
    final count = matches?.length ?? volume.chapters.length;
    final heading = matches != null
        ? '找到 $count 章，点击结果定位原卷'
        : '${volume.chapterCount} 章   ·   第 ${volume.startLine} 行起';
    final searchBox = TextField(
      controller: _search,
      onChanged: _filter,
      style: const TextStyle(color: DeskColors.ink, fontSize: 13),
      decoration: InputDecoration(
        hintText: '跨卷搜索章名或章号',
        hintStyle: const TextStyle(fontSize: 12, color: DeskColors.inkSoft),
        prefixIcon: const Icon(Icons.search_rounded, size: 18),
        suffixIcon: _search.text.isEmpty
            ? null
            : IconButton(
                tooltip: '清除搜索',
                onPressed: () {
                  _search.clear();
                  _filter('');
                },
                icon: const Icon(Icons.close_rounded, size: 17),
              ),
        isDense: true,
        filled: true,
        fillColor: DeskColors.paperLight,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: DeskColors.green),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (wide)
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      matches == null ? _volumeName(_selected) : '全书搜索',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'KaiTi',
                        fontWeight: FontWeight.w700,
                        fontSize: 19,
                        color: DeskColors.ink,
                      ),
                    ),
                    Text(
                      heading,
                      style: const TextStyle(fontSize: 11),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(width: 235, child: searchBox),
            ],
          )
        else ...<Widget>[
          _volumeMenu(),
          searchBox,
          const SizedBox(height: 4),
          Text(
            heading,
            style: const TextStyle(fontSize: 11),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
        SizedBox(height: wide ? 12 : 4),
        const Divider(height: 1, color: DeskColors.line),
        if (matches == null &&
            volume.chapters.isNotEmpty &&
            count < volume.chapterCount)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '本卷仅预览前 $count 章。',
              style: const TextStyle(color: DeskColors.red, fontSize: 12),
            ),
          ),
        Expanded(
          child: count == 0
              ? Center(
                  child: Text(
                    matches != null
                        ? '预览目录中没有匹配的章节。'
                        : volume.chapterCount == 0
                        ? '本卷未识别出章节。'
                        : '本卷章节超出预览范围。',
                    textAlign: TextAlign.center,
                  ),
                )
              : PagedRows(
                  key: const ValueKey('outline-chapters'),
                  label: '章节',
                  anchor: _chapterAnchor,
                  onAnchorChanged: (i) => setState(() => _chapterAnchor = i),
                  rowHeight:
                      (wide && matches == null ? 42 : 52) *
                      MediaQuery.textScalerOf(context).scale(1).clamp(1, 2),
                  count: count,
                  itemBuilder: (context, i) {
                    final match = matches?[i];
                    final chapter = match?.chapter ?? volume.chapters[i];
                    return _ChapterRow(
                      chapter: chapter,
                      wide: wide,
                      highlighted: match == null && _highlight == i,
                      volumeName: match == null
                          ? null
                          : _volumeName(match.volume),
                      onTap: match == null
                          ? null
                          : () => _selectVolume(
                              match.volume,
                              chapter: match.index,
                            ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

// Some rules preserve a complete numbered heading as the display title.
// Never prepend a second number to these forms.
final _numberInTitle = RegExp(
  r'第\s*[0-9０-９零〇一二三四五六七八九十百千两]+\s*(?:[章回节话集幕夜日天篇折讲课萌]|$)'
  r'|^(?:chapter|chap\.?|part|book|vol(?:ume)?\.?)\s*(?:[0-9]+|[ivxlcdm]+)\b'
  r'|^【?[0-9０-９零〇一二三四五六七八九十百千两廿卅卌壹贰叁肆伍陆柒捌玖拾佰仟]+】?$',
  caseSensitive: false,
);

class _ChapterRow extends StatelessWidget {
  const _ChapterRow({
    required this.chapter,
    required this.wide,
    required this.highlighted,
    required this.volumeName,
    required this.onTap,
  });

  final OutlineChapter chapter;
  final bool wide;
  final bool highlighted;
  final String? volumeName;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final start = chapter.startLine;
    final end = chapter.endLineInclusive;
    final lines = start == end ? '第 $start 行' : '第 $start–$end 行';
    final title = chapter.title;
    final showNumber =
        chapter.number != null && !_numberInTitle.hasMatch(title);
    const muted = TextStyle(fontSize: 11, color: DeskColors.inkSoft);
    return Material(
      color: highlighted ? DeskColors.redSoft : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: DeskColors.line)),
          ),
          padding: const EdgeInsets.only(left: 4, right: 16),
          child: Row(
            children: <Widget>[
              if (showNumber)
                SizedBox(
                  width: wide ? 90 : 74,
                  child: Text(
                    '第 ${chapter.number} 章',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: DeskColors.red,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Tooltip(
                      message: title,
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: DeskColors.ink,
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    if (volumeName != null || !wide)
                      Text(
                        [?volumeName, if (!wide) lines].join('  ·  '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: muted,
                      ),
                  ],
                ),
              ),
              if (wide) ...<Widget>[
                const SizedBox(width: 12),
                Text(lines, style: muted),
              ],
              if (onTap != null)
                const Icon(
                  Icons.chevron_right_rounded,
                  color: DeskColors.inkSoft,
                  size: 17,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Tooltip(
        message: message,
        child: Text(
          message,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: DeskColors.red,
            fontSize: 12,
            height: 1.6,
          ),
        ),
      ),
    );
  }
}
