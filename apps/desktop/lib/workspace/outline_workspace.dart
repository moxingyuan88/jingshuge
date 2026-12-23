import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'book_inspection.dart';
import 'desk_chrome.dart';
import 'desk_theme.dart';

part 'outline_workspace_presentation.dart';
part 'outline_workspace_widgets.dart';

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
              fontSize: DeskType.caption,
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
              fontSize: highlight ? DeskType.section : DeskType.body,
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
  String get title {
    final heading = chapter.heading.trim();
    if (heading.isNotEmpty) return heading;
    final title = chapter.title.trim();
    return title.isEmpty ? '第 ${ordinal + 1} 章' : title;
  }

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
  void _updateView(VoidCallback change) => setState(change);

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

  int? _queryNumber(String query) {
    final direct = int.tryParse(query);
    if (direct != null) return direct;
    final match = RegExp(r'^第?\s*([0-9]+)\s*章?$').firstMatch(query);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  void _search() {
    final query = _volumeSearch.text.trim();
    final lower = query.toLowerCase();
    final compactQuery = lower.replaceAll(RegExp(r'\s+'), '');
    final number = _queryNumber(lower);
    final found = <_FlatChapter>[];
    for (final chapter in _flat) {
      final title = chapter.title.toLowerCase();
      if ((number != null && chapter.chapter.number == number) ||
          title.contains(lower) ||
          (compactQuery.isNotEmpty &&
              title.replaceAll(RegExp(r'\s+'), '').contains(compactQuery))) {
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
      startLabel: '目录第 ${chapter.index + 1} 章',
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
            '当前目录中发现 ${oversized.length} 个超过 2 万字的章节（最长约 ${_groupCount(largestChapter)}），建议复核分章；超大单章可能影响排版与阅读。',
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
}
