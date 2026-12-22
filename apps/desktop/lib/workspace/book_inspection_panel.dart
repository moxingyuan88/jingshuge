import 'package:material_ui/material_ui.dart';

import 'book_inspection.dart';
import 'book_outline_view.dart';
import 'desk_theme.dart';
import 'paged_rows.dart';

class BookInspectionPanel extends StatefulWidget {
  const BookInspectionPanel({
    super.key,
    required this.state,
    this.summaryOnly = false,
    this.volumeStarts = const {},
    this.onVolumeStartsChanged,
    this.interactiveOutline = true,
  });

  final BookInspectionState state;
  final bool summaryOnly;
  final Map<int, String> volumeStarts;
  final ValueChanged<Map<int, String>>? onVolumeStartsChanged;
  final bool interactiveOutline;

  @override
  State<BookInspectionPanel> createState() => _BookInspectionPanelState();
}

class _BookInspectionPanelState extends State<BookInspectionPanel> {
  bool _showCandidates = false;
  int _volumeRevision = 0;

  @override
  void didUpdateWidget(covariant BookInspectionPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.volumeStarts, widget.volumeStarts) ||
        oldWidget.volumeStarts.length != widget.volumeStarts.length ||
        oldWidget.volumeStarts.entries.any(
          (e) => widget.volumeStarts[e.key] != e.value,
        )) {
      _volumeRevision++;
    }
    if (oldWidget.state.inspection != widget.state.inspection) {
      _showCandidates = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final inspection = state.inspection;
    final outline = inspection?.outline;
    if (widget.summaryOnly && outline != null) {
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: Text(
              '书稿已就绪：${outline.volumeCount} 卷、${outline.chapterCount} 章。\n请下一步查看目录。',
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          if (inspection!.nulCharacterCount > 0)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: _Warning(count: inspection.nulCharacterCount),
            ),
        ],
      );
    }
    final candidates = outline == null || _showCandidates;
    final compact = MediaQuery.sizeOf(context).width < 580;
    final title = Text(
      outline != null
          ? '全书 ${outline.volumeCount} 卷   ·   ${outline.chapterCount} 章'
          : inspection == null
          ? state.status == BookInspectionStatus.failed
                ? '检测未完成'
                : '书稿解析'
          : '候选诊断',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: DeskColors.ink,
        fontSize: 20,
        fontWeight: FontWeight.w700,
        fontFamily: Theme.of(context).textTheme.bodyLarge?.fontFamily,
        letterSpacing: 0.8,
      ),
    );
    final selector = _ViewSelector(
      candidates: candidates,
      onChanged: (show) => setState(() => _showCandidates = show),
    );
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(compact ? 10 : 18),
      decoration: BoxDecoration(
        color: DeskColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: DeskColors.line),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stacked = constraints.maxWidth < 465;
          if (constraints.maxHeight < (stacked ? 225 : 150)) {
            return const Center(child: Text('请拉高窗口以显示书稿详情。'));
          }
          final subtitle = outline != null && !candidates
              ? '${outline.loose ? '宽松识别' : '严格识别'}    ·    重复页眉 ${outline.repeatedHeaders} 处    ·    漏号恢复 ${outline.recoveredNumbers} 处'
              : '候选按单行规则匹配，数量不能代表实际章节数。';
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        title,
                        if (inspection != null)
                          Tooltip(
                            message: subtitle,
                            child: Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: DeskColors.inkSoft,
                                fontSize: 12,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (outline != null && !stacked) selector,
                ],
              ),
              if (outline != null && stacked)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: selector,
                  ),
                ),
              SizedBox(height: stacked ? 6 : 12),
              if (state.status == BookInspectionStatus.loading)
                const Row(
                  children: [
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    SizedBox(width: 12),
                    Expanded(child: Text('正在本机检查书稿，可随时更换文件。')),
                  ],
                )
              else if (inspection == null)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      state.status == BookInspectionStatus.failed
                          ? Icons.error_outline_rounded
                          : Icons.info_outline_rounded,
                      size: 18,
                      color: DeskColors.red,
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text(state.message ?? '选择书稿后，将显示分章与分卷结果。')),
                  ],
                )
              else ...[
                if (inspection.nulCharacterCount > 0)
                  _Warning(count: inspection.nulCharacterCount),
                if (outline != null && !outline.numbering.isEmpty)
                  _NumberingWarning(numbering: outline.numbering),
                Expanded(
                  child: IndexedStack(
                    index: candidates ? 1 : 0,
                    sizing: StackFit.expand,
                    children: [
                      if (outline != null)
                        BookOutlineView(
                          key: ValueKey((
                            _volumeRevision,
                            identityHashCode(outline),
                          )),
                          outline: outline,
                          initialVolumeStarts: widget.volumeStarts,
                          onVolumeStartsChanged: widget.interactiveOutline
                              ? widget.onVolumeStartsChanged
                              : null,
                        )
                      else
                        const SizedBox.shrink(),
                      _CandidatePane(
                        key: ObjectKey(inspection),
                        inspection: inspection,
                      ),
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _Warning extends StatelessWidget {
  const _Warning({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final message = '发现 $count 个空字符，已计入字符数。原文未改写，请核查编码或是否混入控制字符。';
    final short = MediaQuery.sizeOf(context).height < 650;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: short ? 4 : 8),
      margin: EdgeInsets.only(bottom: short ? 4 : 10),
      decoration: BoxDecoration(
        color: DeskColors.redSoft,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            color: DeskColors.red,
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Tooltip(
              message: message,
              child: Text(
                message,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: DeskColors.red,
                  fontSize: 12,
                  height: 1.5,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NumberingWarning extends StatelessWidget {
  const _NumberingWarning({required this.numbering});

  final OutlineNumbering numbering;

  @override
  Widget build(BuildContext context) {
    final parts = <String>[
      if (numbering.missing > 0) '缺章号 ${numbering.missing} 处',
      if (numbering.duplicates > 0) '重复章号 ${numbering.duplicates} 处',
    ];
    final message = '目录章号${parts.join('、')}，可能缺章或重复编号，请对照原稿复核。';
    final short = MediaQuery.sizeOf(context).height < 650;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: short ? 4 : 8),
      margin: EdgeInsets.only(bottom: short ? 4 : 10),
      decoration: BoxDecoration(
        color: DeskColors.gold.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          const Icon(Icons.tag_rounded, color: DeskColors.gold, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Tooltip(
              message: message,
              child: Text(
                message,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: DeskColors.gold,
                  fontSize: 12,
                  height: 1.5,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CandidatePane extends StatefulWidget {
  const _CandidatePane({super.key, required this.inspection});

  final BookInspection inspection;

  @override
  State<_CandidatePane> createState() => _CandidatePaneState();
}

class _CandidatePaneState extends State<_CandidatePane> {
  int _anchor = 0;

  @override
  Widget build(BuildContext context) {
    final report = widget.inspection;
    final metrics = [
      _Metric(label: '文件编码', value: report.encoding),
      _Metric(label: '文件大小', value: _byteSize(report.inputBytes)),
      _Metric(label: '字符数', value: formatWordCount(report.characterCount)),
      _Metric(label: '总行数', value: '${report.lineCount}'),
      _Metric(label: '严格候选', value: '${report.strictCandidateCount}'),
      _Metric(label: '宽松补充候选', value: '${report.looseOnlyCandidateCount}'),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth < 610 ? 3 : 6;
        if (constraints.maxHeight < (cols == 3 ? 165 : 110)) {
          return const Center(child: Text('请拉高窗口以显示候选。'));
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var start = 0; start < metrics.length; start += cols)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    for (final item in metrics.skip(start).take(cols))
                      Expanded(child: item),
                  ],
                ),
              ),
            const Divider(color: DeskColors.line, height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                report.candidates.isEmpty && report.previewTruncated
                    ? '候选标题预览已关闭。'
                    : report.candidates.isEmpty
                    ? '当前规则未找到标题候选。'
                    : report.previewTruncated
                    ? '预览前 ${report.candidates.length} 条候选'
                    : '共预览 ${report.candidates.length} 条候选',
                style: const TextStyle(color: DeskColors.inkSoft, fontSize: 12),
              ),
            ),
            Expanded(
              child: PagedRows(
                label: '候选',
                anchor: _anchor,
                onAnchorChanged: (index) => setState(() => _anchor = index),
                count: report.candidates.length,
                rowHeight:
                    56 * MediaQuery.textScalerOf(context).scale(1).clamp(1, 2),
                itemBuilder: (_, i) =>
                    _CandidateRow(candidate: report.candidates[i]),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ViewSelector extends StatelessWidget {
  const _ViewSelector({required this.candidates, required this.onChanged});

  final bool candidates;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: DeskColors.paper,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Wrap(
          children: <Widget>[
            for (final show in <bool>[false, true])
              Semantics(
                selected: candidates == show,
                child: TextButton(
                  onPressed: () => onChanged(show),
                  style: TextButton.styleFrom(
                    backgroundColor: candidates == show
                        ? DeskColors.ink
                        : Colors.transparent,
                    foregroundColor: candidates == show
                        ? DeskColors.paperLight
                        : DeskColors.inkSoft,
                    minimumSize: const Size(82, 34),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    textStyle: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      fontFamily: Theme.of(context)
                          .textTheme
                          .bodyLarge
                          ?.fontFamily,
                    ),
                  ),
                  child: Text(show ? '候选诊断' : '卷章目录'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: DeskColors.ink,
              fontWeight: FontWeight.w600,
              fontSize: 14,
            ),
          ),
        ],
      ),
    );
  }
}

class _CandidateRow extends StatelessWidget {
  const _CandidateRow({required this.candidate});

  final HeadingCandidatePreview candidate;

  @override
  Widget build(BuildContext context) {
    final rule =
        '${candidate.isStrict ? '严格候选' : '宽松补充'} · '
        '${candidate.kindLabel} · ${candidate.ruleLabel}'
        '${candidate.number == null ? '' : ' · 编号 ${candidate.number}'}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 84,
            child: Text(
              '第 ${candidate.lineNumber} 行',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: DeskColors.inkSoft, fontSize: 11),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Tooltip(
                  message: candidate.title,
                  child: Text(
                    candidate.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: DeskColors.ink, fontSize: 13),
                  ),
                ),
                const SizedBox(height: 4),
                Tooltip(
                  message: rule,
                  child: Text(
                    rule,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: DeskColors.inkSoft,
                      fontSize: 10,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _byteSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KiB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MiB';
}
