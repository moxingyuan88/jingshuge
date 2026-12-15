import 'package:material_ui/material_ui.dart';

import 'book_inspection.dart';
import 'book_outline_view.dart';
import 'desk_theme.dart';

class BookInspectionPanel extends StatefulWidget {
  const BookInspectionPanel({super.key, required this.state});

  final BookInspectionState state;

  @override
  State<BookInspectionPanel> createState() => _BookInspectionPanelState();
}

class _BookInspectionPanelState extends State<BookInspectionPanel> {
  bool _showCandidates = false;

  @override
  void didUpdateWidget(BookInspectionPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state.inspection != widget.state.inspection) {
      _showCandidates = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final inspection = state.inspection;
    final outline = inspection?.outline;
    final candidates = outline == null || _showCandidates;
    final compact = MediaQuery.sizeOf(context).width < 530;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(compact ? 14 : 22),
      decoration: BoxDecoration(
        color: DeskColors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: DeskColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: 16,
              runSpacing: 12,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      outline != null
                          ? '全书 ${outline.volumeCount} 卷   ·   ${outline.chapterCount} 章'
                          : inspection == null
                          ? '书稿解析'
                          : '候选诊断',
                      style: const TextStyle(
                        color: DeskColors.ink,
                        fontSize: 21,
                        fontWeight: FontWeight.w700,
                        fontFamily: 'KaiTi',
                        letterSpacing: 0.8,
                      ),
                    ),
                    if (inspection != null) ...<Widget>[
                      const SizedBox(height: 6),
                      Text(
                        outline != null && !candidates
                            ? '${outline.loose ? '宽松识别' : '严格识别'}    ·    重复页眉 ${outline.repeatedHeaders} 处    ·    漏号恢复 ${outline.recoveredNumbers} 处'
                            : '候选按单行规则匹配，数量不能代表实际章节数。',
                        style: const TextStyle(
                          color: DeskColors.inkSoft,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
                if (outline != null)
                  _ViewSelector(
                    candidates: candidates,
                    onChanged: (show) => setState(() => _showCandidates = show),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          if (state.status == BookInspectionStatus.loading)
            const Row(
              children: <Widget>[
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 12),
                Expanded(child: Text('正在本机检查书稿，可随时更换文件。')),
              ],
            )
          else if (inspection != null) ...<Widget>[
            if (candidates)
              Wrap(
                spacing: 24,
                runSpacing: 16,
                children: <Widget>[
                  _Metric(label: '文件编码', value: inspection.encoding),
                  _Metric(
                    label: '文件大小',
                    value: _byteSize(inspection.inputBytes),
                  ),
                  _Metric(label: '字符数', value: '${inspection.characterCount}'),
                  _Metric(label: '总行数', value: '${inspection.lineCount}'),
                  _Metric(
                    label: '严格候选',
                    value: '${inspection.strictCandidateCount}',
                  ),
                  _Metric(
                    label: '宽松补充候选',
                    value: '${inspection.looseOnlyCandidateCount}',
                  ),
                ],
              ),
            if (inspection.nulCharacterCount > 0) ...<Widget>[
              if (candidates) const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: DeskColors.redSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Icon(
                      Icons.warning_amber_rounded,
                      color: DeskColors.red,
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '发现 ${inspection.nulCharacterCount} 个空字符，已计入字符数。'
                        '原文未改写，请核查编码或是否混入控制字符。',
                        style: const TextStyle(
                          color: DeskColors.red,
                          fontSize: 12,
                          height: 1.6,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (outline != null) ...<Widget>[
              if (!candidates && inspection.nulCharacterCount > 0)
                const SizedBox(height: 16),
              Visibility(
                key: ObjectKey(outline),
                visible: !candidates,
                maintainState: true,
                child: BookOutlineView(outline: outline),
              ),
            ],
            if (candidates) ...<Widget>[
              const SizedBox(height: 22),
              const Divider(color: DeskColors.line, height: 1),
              const SizedBox(height: 16),
              Text(
                inspection.candidates.isEmpty && inspection.previewTruncated
                    ? '候选标题预览已关闭。'
                    : inspection.candidates.isEmpty
                    ? '当前规则未找到标题候选。'
                    : inspection.previewTruncated
                    ? '预览前 ${inspection.candidates.length} 条候选'
                    : '共预览 ${inspection.candidates.length} 条候选',
                style: const TextStyle(color: DeskColors.inkSoft, fontSize: 12),
              ),
              if (inspection.candidates.isNotEmpty) ...<Widget>[
                const SizedBox(height: 10),
                SizedBox(
                  height: (inspection.candidates.length * 72.0).clamp(72, 360),
                  child: ListView.separated(
                    itemCount: inspection.candidates.length,
                    separatorBuilder: (_, _) =>
                        const Divider(height: 1, color: DeskColors.line),
                    itemBuilder: (_, index) =>
                        _CandidateRow(candidate: inspection.candidates[index]),
                  ),
                ),
              ],
            ],
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(
                  state.status == BookInspectionStatus.failed
                      ? Icons.error_outline_rounded
                      : Icons.info_outline_rounded,
                  size: 18,
                  color: DeskColors.red,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    state.message ?? '选择 TXT 书稿后，将显示分章与分卷结果。',
                    style: const TextStyle(color: DeskColors.inkSoft),
                  ),
                ),
              ],
            ),
        ],
      ),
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
                    minimumSize: const Size(96, 38),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      fontFamily: 'Microsoft YaHei UI',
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
      width: 130,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(label, style: const TextStyle(fontSize: 11)),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(
              color: DeskColors.ink,
              fontWeight: FontWeight.w600,
              fontSize: 17,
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
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 68,
            child: Text(
              '第 ${candidate.lineNumber} 行',
              style: const TextStyle(color: DeskColors.inkSoft, fontSize: 11),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  candidate.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: DeskColors.ink, fontSize: 13),
                ),
                const SizedBox(height: 4),
                Text(
                  '${candidate.isStrict ? '严格候选' : '宽松补充'} · '
                  '${candidate.kindLabel} · ${candidate.ruleLabel}'
                  '${candidate.number == null ? '' : ' · 编号 ${candidate.number}'}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: DeskColors.inkSoft,
                    fontSize: 10,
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
