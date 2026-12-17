import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'book_inspection.dart';
import 'desk_chrome.dart';
import 'desk_theme.dart';

/// The six-column statistics band that opens the “章节分卷” step.
class _StatBand extends StatelessWidget {
  const _StatBand({required this.inspection});

  final BookInspection inspection;

  @override
  Widget build(BuildContext context) {
    final outline = inspection.outline;
    final entries = <(String, String)>[
      ('卷数', '${outline?.volumeCount ?? 0}'),
      ('章节', '${outline?.chapterCount ?? 0}'),
      ('总字数', _groupCount(inspection.characterCount)),
      ('文本格式', inspection.encoding),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 860
            ? 6
            : constraints.maxWidth >= 540
            ? 3
            : 2;
        final width =
            (constraints.maxWidth - (columns - 1) * 7) / columns - .01;
        return Wrap(
          alignment: WrapAlignment.center,
          spacing: 7,
          runSpacing: 7,
          children: [
            for (final (index, entry) in entries.indexed)
              SizedBox(
                width: width,
                child: _StatTile(
                  label: entry.$1,
                  value: entry.$2,
                  highlight: index < 4,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.label,
    required this.value,
    required this.highlight,
  });

  final String label;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      height: 58,
      padding: const EdgeInsets.fromLTRB(11, 7, 10, 7),
      decoration: BoxDecoration(
        color: palette.cardSoft.withValues(alpha: palette.isDark ? .55 : .9),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: palette.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5,
              height: 1.2,
              color: palette.inkFaint,
              fontFamily: DeskType.sans,
              fontFamilyFallback: DeskType.fallback,
              decoration: TextDecoration.none,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: highlight ? 16.5 : 14,
              height: 1.15,
              color: palette.ink,
              fontWeight: FontWeight.w600,
              fontFamily: DeskType.serif,
              fontFamilyFallback: const ['SimSun', 'Microsoft YaHei UI'],
              decoration: TextDecoration.none,
            ),
          ),
        ],
      ),
    );
  }
}

class _FlatChapter {
  _FlatChapter(this.chapter, this.ordinal);

  final OutlineChapter chapter;
  final int ordinal;

  int get index => chapter.index;
  String get title => chapter.title.trim().isEmpty
      ? '第 ${ordinal + 1} 章'
      : chapter.title.trim();
  int get characters => chapter.characterCount;
}

class _VolumeSlice {
  _VolumeSlice({
    required this.startIndex,
    required this.baseName,
    required this.manualName,
    required this.order,
  });

  final int? startIndex;
  final String? baseName;
  final String? manualName;
  final int order;
  final List<_FlatChapter> chapters = <_FlatChapter>[];

  bool get isManual => manualName != null;
  int get characters => chapters.fold(0, (sum, c) => sum + c.characters);

  String displayName(int total) {
    final manual = manualName?.trim() ?? '';
    if (manual.isNotEmpty) return manual;
    final base = baseName?.trim() ?? '';
    if (base.isNotEmpty) return base;
    if (total == 1) return '全书';
    return '第 $order 卷';
  }
}

class _VisibleOutlineRow {
  const _VisibleOutlineRow.volume(this.value) : chapter = null;
  const _VisibleOutlineRow.chapter(this.value, this.chapter);

  final _VolumeSlice value;
  final _FlatChapter? chapter;
}

/// Chapter table and volume editor for step two.
class OutlineWorkspace extends StatefulWidget {
  const OutlineWorkspace({
    super.key,
    required this.inspection,
    this.volumeStarts = const <int, String>{},
    this.onVolumeStartsChanged,
  });

  final BookInspection inspection;
  final Map<int, String> volumeStarts;
  final ValueChanged<Map<int, String>>? onVolumeStartsChanged;

  @override
  State<OutlineWorkspace> createState() => _OutlineWorkspaceState();
}

class _OutlineWorkspaceState extends State<OutlineWorkspace> {
  final _chapterScroll = ScrollController();
  final _volumeSearch = TextEditingController();
  late Map<int, String> _starts = Map<int, String>.of(widget.volumeStarts);
  List<_FlatChapter> _flat = const <_FlatChapter>[];
  List<_VolumeSlice> _volumes = const <_VolumeSlice>[];
  Map<int, String> _volumeNameByChapter = const <int, String>{};
  List<_FlatChapter>? _matches;
  String _query = '';
  bool _searchTruncated = false;
  int? _selected;
  final Set<int> _expandedVolumes = <int>{};

  BookOutline get outline => widget.inspection.outline!;

  @override
  void initState() {
    super.initState();
    _rebuild();
  }

  @override
  void didUpdateWidget(covariant OutlineWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.inspection != widget.inspection ||
        oldWidget.volumeStarts != widget.volumeStarts) {
      _starts = Map<int, String>.of(widget.volumeStarts);
      _rebuild();
    }
  }

  @override
  void dispose() {
    _chapterScroll.dispose();
    _volumeSearch.dispose();
    super.dispose();
  }

  void _rebuild() {
    final list = <_FlatChapter>[];
    for (final volume in outline.volumes) {
      for (final chapter in volume.chapters) {
        list.add(_FlatChapter(chapter, list.length));
      }
    }
    _flat = list;

    final boundaries = <int, ({String? name, bool manual})>{};
    for (final volume in outline.volumes) {
      if (volume.chapters.isEmpty) continue;
      boundaries[volume.chapters.first.index] = (
        name: volume.name,
        manual: false,
      );
    }
    for (final entry in _starts.entries) {
      boundaries[entry.key] = (name: boundaries[entry.key]?.name, manual: true);
    }

    final volumes = <_VolumeSlice>[];
    final volumeNameByChapter = <int, String>{};
    for (final flat in list) {
      final boundary = boundaries[flat.index];
      if (boundary != null || volumes.isEmpty) {
        volumes.add(
          _VolumeSlice(
            startIndex: flat.index,
            baseName: boundary?.name,
            manualName: _starts.containsKey(flat.index)
                ? _starts[flat.index]
                : null,
            order: volumes.length + 1,
          ),
        );
      }
      volumes.last.chapters.add(flat);
      volumeNameByChapter[flat.index] = volumes.last.displayName(
        volumes.length,
      );
    }
    // Keep an explicitly edited empty boundary visible if the outline has no
    // chapters at all, but never fabricate chapter rows.
    _volumes = volumes;
    _volumeNameByChapter = volumeNameByChapter;
  }

  void _publish() {
    widget.onVolumeStartsChanged?.call(Map<int, String>.unmodifiable(_starts));
  }

  void _goToChapter(int chapterIndex) {
    final volume = _volumes
        .where(
          (slice) =>
              slice.chapters.any((chapter) => chapter.index == chapterIndex),
        )
        .firstOrNull;
    if (volume == null) return;
    setState(() {
      _selected = chapterIndex;
      _expandedVolumes.add(volume.startIndex ?? -1);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_chapterScroll.hasClients) return;
      final chapterHeight = _rowHeight(context);
      var offset = 0.0;
      for (final item in _visibleRows()) {
        if (item.chapter?.index == chapterIndex) break;
        offset += item.chapter == null ? 42 : chapterHeight;
      }
      final target = offset.clamp(0.0, _chapterScroll.position.maxScrollExtent);
      _chapterScroll.animateTo(
        target,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    });
  }

  List<_VisibleOutlineRow> _visibleRows() {
    final rows = <_VisibleOutlineRow>[];
    for (final volume in _volumes) {
      rows.add(_VisibleOutlineRow.volume(volume));
      if (_expandedVolumes.contains(volume.startIndex ?? -1)) {
        for (final chapter in volume.chapters) {
          rows.add(_VisibleOutlineRow.chapter(volume, chapter));
        }
      }
    }
    return rows;
  }

  void _search() {
    final query = _volumeSearch.text.trim();
    final lower = query.toLowerCase();
    final number = int.tryParse(lower);
    final found = <_FlatChapter>[];
    for (final chapter in _flat) {
      if ((number != null && chapter.chapter.number == number) ||
          chapter.title.toLowerCase().contains(lower)) {
        found.add(chapter);
        if (found.length > 150) break;
      }
    }
    setState(() {
      _query = query;
      _matches = query.isEmpty ? null : found;
      _searchTruncated = found.length > 150;
    });
  }

  Future<void> _setVolumeStart(_FlatChapter chapter) async {
    final current = _volumes
        .where((volume) => volume.startIndex == chapter.index)
        .map((volume) => volume.displayName(_volumes.length))
        .firstOrNull;
    final name = await _askVolumeName(
      title: '设为卷首',
      hint: '新卷从「${chapter.title}」开始。',
      initial: current ?? '第 ${_volumes.length + 1} 卷',
      startLabel: '第 ${chapter.index + 1} 章 · ${chapter.title}',
      allowReset: _starts.containsKey(chapter.index),
    );
    if (name == null || !mounted) return;
    setState(() {
      if (name == _resetMarker) {
        _starts.remove(chapter.index);
      } else {
        _starts[chapter.index] = name;
      }
      _rebuild();
    });
    _publish();
    _goToChapter(chapter.index);
  }

  Future<void> _editVolume(_VolumeSlice volume) async {
    final start = volume.startIndex;
    final name = await _askVolumeName(
      title: '调整卷名',
      hint: '卷名只影响目录和导出导航。',
      initial: volume.displayName(_volumes.length),
      startLabel: start == null ? null : '从第 ${start + 1} 章开始（可在下方搜索其他章节设为卷首）',
      allowReset: false,
    );
    if (name == null || !mounted || start == null) return;
    setState(() {
      if (name.trim().isEmpty) {
        _starts.remove(start);
      } else {
        _starts[start] = name.trim();
      }
      _rebuild();
    });
    _publish();
  }

  Future<String?> _askVolumeName({
    required String title,
    required String hint,
    required String initial,
    String? startLabel,
    required bool allowReset,
  }) => showDialog<String>(
    context: context,
    builder: (_) => _VolumeNameDialog(
      title: title,
      hint: hint,
      initial: initial,
      startLabel: startLabel,
      allowReset: allowReset,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final small = MediaQuery.sizeOf(context).width < 800;
    final oversized = <int>[
      for (final volume in outline.volumes)
        for (final chapter in volume.chapters)
          if (chapter.effectiveBodyUnits > 20000) chapter.effectiveBodyUnits,
    ];
    final largestChapter = oversized.isEmpty ? 0 : oversized.reduce(math.max);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StatBand(inspection: widget.inspection),
        if (widget.inspection.nulCharacterCount > 0) ...[
          const SizedBox(height: 8),
          DeskNotice(
            '发现 ${widget.inspection.nulCharacterCount} 个空字符，已计入字符数。原文未改写，请核查编码或是否混入控制字符。',
            kind: DeskNoticeKind.warning,
          ),
        ],
        if (outline.loose) ...[
          const SizedBox(height: 8),
          const DeskNotice(
            '目录由宽松规则补充识别，建议逐章确认标题和分卷；导出仍使用全书正文。',
            kind: DeskNoticeKind.warning,
          ),
        ],
        if (oversized.isNotEmpty) ...[
          const SizedBox(height: 8),
          DeskNotice(
            '当前目录中发现 ${oversized.length} 个超过 2 万字的章节（最长约 ${_groupCount(largestChapter)} 字），建议复核分章；超大单章可能影响排版与阅读。',
            kind: DeskNoticeKind.warning,
          ),
        ],
        const SizedBox(height: 10),
        Expanded(
          child: small
              ? SingleChildScrollView(
                  child: Column(
                    children: [
                      _chapterCard(context, height: math.max(320, 640)),
                      const SizedBox(height: 12),
                      _volumeCard(context),
                    ],
                  ),
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(flex: 5, child: _chapterCard(context)),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: math.min(
                        420,
                        MediaQuery.sizeOf(context).width * .34,
                      ),
                      child: _volumeCard(context),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  double _rowHeight(BuildContext context) =>
      34 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.55);

  Widget _chapterCard(BuildContext context, {double? height}) {
    final visibleRows = _visibleRows();
    final card = DeskCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DeskSectionTitle(
            '章节结构',
            note:
                '共 ${outline.volumeCount} 卷 ${outline.chapterCount} 章 · 点击章节可定位',
            compact: true,
          ),
          const SizedBox(height: 8),
          _chapterHeader(context),
          Divider(height: 1, color: context.palette.line),
          Expanded(
            child: outline.volumes.isEmpty
                ? const Center(child: Text('本次没有可显示的卷章明细，请复核原稿。'))
                : ListView.builder(
                    key: const ValueKey('outline-chapters'),
                    controller: _chapterScroll,
                    itemCount: visibleRows.length,
                    itemBuilder: (context, row) {
                      final item = visibleRows[row];
                      return item.chapter == null
                          ? _outlineVolumeRow(context, item.value)
                          : _chapterRow(context, item.chapter!, indented: true);
                    },
                  ),
          ),
          const SizedBox(height: 6),
          DeskNotice(
            '点击卷名展开章节；点击章节可定位。目录最多预览 512 卷、合计 10,000 章。',
            kind: DeskNoticeKind.info,
          ),
        ],
      ),
    );
    return height == null ? card : SizedBox(height: height, child: card);
  }

  Widget _chapterHeader(BuildContext context) {
    final palette = context.palette;
    final style = TextStyle(
      fontSize: 11.5,
      fontWeight: FontWeight.w600,
      color: palette.inkSoft,
      fontFamily: DeskType.sans,
      fontFamilyFallback: DeskType.fallback,
      decoration: TextDecoration.none,
    );
    return Container(
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: palette.paperDeep.withValues(alpha: palette.isDark ? .55 : .7),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Row(
        children: [
          SizedBox(width: 38, child: Text('编号', style: style)),
          Expanded(child: Text('标题', style: style)),
          SizedBox(
            width: 56,
            child: Text('字数', textAlign: TextAlign.right, style: style),
          ),
        ],
      ),
    );
  }

  Widget _outlineVolumeRow(BuildContext context, _VolumeSlice volume) {
    final palette = context.palette;
    final key = volume.startIndex ?? -1;
    final expanded = _expandedVolumes.contains(key);
    return Material(
      color: palette.cinnabarWash.withValues(alpha: expanded ? .55 : .22),
      child: InkWell(
        onTap: () => setState(() {
          if (!_expandedVolumes.add(key)) _expandedVolumes.remove(key);
        }),
        child: Container(
          height: 42,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: palette.lineSoft)),
          ),
          child: Row(
            children: [
              Icon(
                expanded
                    ? Icons.expand_more_rounded
                    : Icons.chevron_right_rounded,
                size: 20,
                color: palette.cinnabar,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Tooltip(
                  message: volume.displayName(_volumes.length),
                  child: Text(
                    volume.displayName(_volumes.length),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: DeskType.serif,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: palette.ink,
                    ),
                  ),
                ),
              ),
              Text(
                '${volume.chapters.length} 章',
                style: TextStyle(fontSize: 11.5, color: palette.inkFaint),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chapterRow(
    BuildContext context,
    _FlatChapter flat, {
    bool indented = false,
  }) {
    final palette = context.palette;
    final selected = _selected == flat.index;
    final numberLabel = (flat.chapter.number ?? flat.ordinal + 1)
        .toString()
        .padLeft(3, '0');
    final textStyle = TextStyle(
      fontSize: 13.5,
      height: 1.25,
      color: palette.ink,
      fontFamily: DeskType.sans,
      fontFamilyFallback: DeskType.fallback,
      decoration: TextDecoration.none,
    );
    return Material(
      color: selected ? palette.cinnabarWash : Colors.transparent,
      child: InkWell(
        onTap: () => setState(() => _selected = flat.index),
        child: Container(
          height: _rowHeight(context),
          padding: EdgeInsets.only(left: indented ? 32 : 4, right: 4),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: palette.lineSoft, width: .75),
              left: selected
                  ? BorderSide(color: palette.cinnabar, width: 2.5)
                  : BorderSide.none,
            ),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 38,
                child: Text(
                  numberLabel,
                  style: textStyle.copyWith(
                    fontSize: 11,
                    color: palette.inkFaint,
                    fontFamily: DeskType.sans,
                  ),
                ),
              ),
              Expanded(
                child: Tooltip(
                  message:
                      '${_volumeNameByChapter[flat.index] ?? ''} · ${flat.title}',
                  child: Text(
                    flat.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textStyle,
                  ),
                ),
              ),
              SizedBox(
                width: 56,
                child: Text(
                  flat.characters > 0 ? _groupCount(flat.characters) : '—',
                  textAlign: TextAlign.right,
                  style: textStyle.copyWith(
                    fontSize: 11.5,
                    color: palette.inkSoft,
                    fontFamily: DeskType.sans,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _volumeCard(BuildContext context) {
    final palette = context.palette;
    return DeskCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DeskSectionTitle(
            '分卷',
            note: '${_volumes.length} 卷',
            compact: true,
            trailing: IconButton(
              tooltip: '重置分卷',
              icon: const Icon(Icons.restart_alt_rounded, size: 17),
              onPressed: _starts.isEmpty && _matches == null
                  ? null
                  : () {
                      setState(() {
                        _starts.clear();
                        _volumeSearch.clear();
                        _matches = null;
                        _query = '';
                        _rebuild();
                      });
                      _publish();
                    },
            ),
          ),
          if (_volumes.length == 1 && _starts.isEmpty) ...[
            const SizedBox(height: 6),
            Text(
              '只有一卷。想分卷：在下面搜章节名，点「设为卷首」。',
              style: TextStyle(
                fontSize: 11.5,
                height: 1.5,
                color: palette.inkFaint,
                fontFamily: DeskType.sans,
                fontFamilyFallback: DeskType.fallback,
                decoration: TextDecoration.none,
              ),
            ),
          ],
          const SizedBox(height: 7),
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: palette.line),
              color: palette.cardRaised.withValues(alpha: .4),
            ),
            child: Column(
              children: [
                Container(
                  height: 30,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    color: palette.paperDeep.withValues(
                      alpha: palette.isDark ? .55 : .75,
                    ),
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(5),
                    ),
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 26,
                        child: Text('序', style: _volumeHeaderStyle(palette)),
                      ),
                      Expanded(
                        child: Text('卷名', style: _volumeHeaderStyle(palette)),
                      ),
                      SizedBox(
                        width: 42,
                        child: Text(
                          '章数',
                          textAlign: TextAlign.right,
                          style: _volumeHeaderStyle(palette),
                        ),
                      ),
                      SizedBox(
                        width: 42,
                        child: Text(
                          '操作',
                          textAlign: TextAlign.right,
                          style: _volumeHeaderStyle(palette),
                        ),
                      ),
                    ],
                  ),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 236),
                  child: _volumes.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(18),
                          child: Text(
                            '暂无分卷信息。',
                            style: TextStyle(color: palette.inkFaint),
                          ),
                        )
                      : ListView.separated(
                          shrinkWrap: true,
                          primary: false,
                          itemCount: _volumes.length,
                          separatorBuilder: (_, _) =>
                              Divider(height: 1, color: palette.lineSoft),
                          itemBuilder: (context, index) =>
                              _volumeRow(context, _volumes[index]),
                        ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _volumeSearch,
            onSubmitted: (_) => _search(),
            style: const TextStyle(fontSize: 12.5),
            decoration: const InputDecoration(
              hintText: '搜章节，加卷首',
              isDense: true,
              contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _search,
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 9,
                    ),
                  ),
                  child: const Text('查找'),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: TextButton(
                  onPressed: _starts.isEmpty && _matches == null
                      ? null
                      : () {
                          _volumeSearch.clear();
                          setState(() {
                            _matches = null;
                            _query = '';
                            _starts.clear();
                            _rebuild();
                          });
                          _publish();
                        },
                  child: const Text('重置'),
                ),
              ),
            ],
          ),
          if (_query.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              _matches == null || _matches!.isEmpty
                  ? '没有找到匹配的章节。'
                  : _searchTruncated
                  ? '只显示前 150 条匹配，可输入更精确的标题。'
                  : '找到 ${_matches!.length} 条，点击「设为卷首」拆分新卷。',
              style: TextStyle(
                fontSize: 11.5,
                color: palette.inkFaint,
                fontFamily: DeskType.sans,
                fontFamilyFallback: DeskType.fallback,
                decoration: TextDecoration.none,
              ),
            ),
            if (_matches != null && _matches!.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(top: 6),
                constraints: const BoxConstraints(maxHeight: 150),
                decoration: BoxDecoration(
                  border: Border.all(color: palette.line),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: ListView.separated(
                  shrinkWrap: true,
                  primary: false,
                  itemCount: _matches!.length,
                  separatorBuilder: (_, _) =>
                      Divider(height: 1, color: palette.lineSoft),
                  itemBuilder: (context, index) {
                    final chapter = _matches![index];
                    return InkWell(
                      onTap: () => _goToChapter(chapter.index),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(9, 5, 6, 5),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                chapter.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: palette.ink,
                                  fontFamily: DeskType.sans,
                                  fontFamilyFallback: DeskType.fallback,
                                  decoration: TextDecoration.none,
                                ),
                              ),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 2,
                                ),
                                minimumSize: const Size(0, 26),
                                foregroundColor: palette.cinnabar,
                              ),
                              onPressed: () => _setVolumeStart(chapter),
                              child: const Text('设为卷首'),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
          const SizedBox(height: 8),
          Divider(height: 1, color: palette.lineSoft),
          const SizedBox(height: 7),
          Text(
            '分卷调整绑定当前书稿；导出时会按手动卷首重新拆分。',
            style: TextStyle(
              fontSize: 11,
              height: 1.45,
              color: palette.inkFaint,
              fontFamily: DeskType.sans,
              fontFamilyFallback: DeskType.fallback,
              decoration: TextDecoration.none,
            ),
          ),
        ],
      ),
    );
  }

  TextStyle _volumeHeaderStyle(DeskPalette palette) => TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w600,
    color: palette.inkSoft,
    fontFamily: DeskType.sans,
    fontFamilyFallback: DeskType.fallback,
    decoration: TextDecoration.none,
  );

  Widget _volumeRow(BuildContext context, _VolumeSlice volume) {
    final palette = context.palette;
    return InkWell(
      onTap: volume.startIndex == null ? null : () => _editVolume(volume),
      child: SizedBox(
        height: 42,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              SizedBox(
                width: 30,
                child: Text(
                  '${volume.order}',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: palette.inkFaint,
                    fontFamily: DeskType.sans,
                    fontFamilyFallback: DeskType.fallback,
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
              Expanded(
                child: Tooltip(
                  message: volume.displayName(_volumes.length),
                  child: Text(
                    volume.displayName(_volumes.length),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.2,
                      color: palette.ink,
                      fontWeight: volume.isManual
                          ? FontWeight.w600
                          : FontWeight.w400,
                      fontFamily: DeskType.serif,
                      fontFamilyFallback: const [
                        'SimSun',
                        'Microsoft YaHei UI',
                      ],
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: 42,
                child: Text(
                  '${volume.chapters.length}',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: palette.inkSoft,
                    fontFamily: DeskType.sans,
                    fontFamilyFallback: DeskType.fallback,
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
              SizedBox(
                width: 42,
                child: IconButton(
                  tooltip: '调整卷名',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 30,
                    height: 30,
                  ),
                  icon: Icon(
                    Icons.edit_outlined,
                    size: 14,
                    color: palette.inkFaint,
                  ),
                  onPressed: volume.startIndex == null
                      ? null
                      : () => _editVolume(volume),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VolumeNameDialog extends StatefulWidget {
  const _VolumeNameDialog({
    required this.title,
    required this.hint,
    required this.initial,
    required this.startLabel,
    required this.allowReset,
  });

  final String title;
  final String hint;
  final String initial;
  final String? startLabel;
  final bool allowReset;

  @override
  State<_VolumeNameDialog> createState() => _VolumeNameDialogState();
}

class _VolumeNameDialogState extends State<_VolumeNameDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: 390,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.hint),
          if (widget.startLabel != null) ...[
            const SizedBox(height: 8),
            Text(
              widget.startLabel!,
              style: TextStyle(fontSize: 12, color: context.palette.inkFaint),
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            autofocus: true,
            decoration: const InputDecoration(labelText: '卷名'),
            onSubmitted: (_) => Navigator.pop(context, _controller.text),
          ),
          if (widget.allowReset)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => Navigator.pop(context, _resetMarker),
                child: const Text('恢复原有分卷'),
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _controller.text.trim()),
        child: const Text('应用'),
      ),
    ],
  );
}

const _resetMarker = '\u0000__jingshuge_reset_volume__';

String _groupCount(int value) {
  final text = value.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    if (i > 0 && (text.length - i) % 3 == 0) buffer.write(',');
    buffer.write(text[i]);
  }
  return buffer.toString();
}
