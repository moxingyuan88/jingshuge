part of 'review_flow.dart';

class _SplitDialog extends StatefulWidget {
  const _SplitDialog({
    required this.chapter,
    required this.loadLines,
    required this.loadPlan,
    required this.preview,
  });

  final _LargeChapter chapter;
  final Future<bridge.BodyRange> Function(int startLine, int count) loadLines;
  final Future<bridge.SplitPlan> Function() loadPlan;
  final Future<bridge.SplitPreview> Function(int line, String heading) preview;

  @override
  State<_SplitDialog> createState() => _SplitDialogState();
}

class _SplitDialogState extends State<_SplitDialog> {
  static const _pageSize = 120;
  final _line = TextEditingController();
  final _heading = TextEditingController();
  final _body = <String>[];
  bridge.SplitPlan? _plan;
  String? _planError;
  int _bodyStart = 0;
  int _lineValue = 0;
  int _bodyRequest = 0;
  bool _planLoading = true;
  bool _bodyLoading = false;
  bool _more = false;
  bool _applying = false;
  String? _error;
  String? _bodyError;

  int get _start => widget.chapter.startLine;
  int get _end => widget.chapter.endLineInclusive;

  @override
  void initState() {
    super.initState();
    _heading.text = _defaultSplitHeading(
      widget.chapter.chapter,
      widget.chapter.chapterIndex,
    );
    _lineValue = _start + 1;
    _line.text = '$_lineValue';
    unawaited(_loadPlan());
    unawaited(_loadBody(_lineValue));
  }

  @override
  void dispose() {
    _line.dispose();
    _heading.dispose();
    super.dispose();
  }

  Future<void> _loadPlan() async {
    try {
      final plan = await widget.loadPlan();
      if (!mounted) return;
      setState(() {
        _plan = plan;
        _planLoading = false;
        _planError = null;
      });
      final cuts = plan.cuts;
      if (cuts.isNotEmpty && _lineValue == _start + 1) {
        _selectCut(cuts.first);
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _planLoading = false;
          _planError = engineFailure(error, '未能获取切分方案。').message;
        });
      }
    }
  }

  Future<void> _loadBody(int start, {bool append = false}) async {
    if (start > _end) {
      if (mounted) setState(() => _more = false);
      return;
    }
    final request = ++_bodyRequest;
    final count = math.min(_pageSize, _end - start + 1);
    setState(() {
      _bodyLoading = true;
      if (!append) _bodyError = null;
    });
    try {
      final range = await widget.loadLines(start, count);
      if (!mounted || request != _bodyRequest) return;
      setState(() {
        if (!append) {
          _bodyStart = start;
          _body.clear();
        }
        _body.addAll(range.lines);
        _more = _body.isEmpty ? false : _bodyStart + _body.length - 1 < _end;
        _bodyLoading = false;
      });
    } on Object catch (error) {
      if (!mounted || request != _bodyRequest) return;
      setState(() {
        _bodyLoading = false;
        _bodyError = engineFailure(error, '正文读取失败。').message;
      });
    }
  }

  bridge.SplitCut? _plannedCut(int line) {
    for (final cut in _plan?.cuts ?? const <bridge.SplitCut>[]) {
      if (cut.line == line) return cut;
    }
    return null;
  }

  void _selectCut(bridge.SplitCut cut) {
    if (cut.line <= _start || cut.line > _end) {
      setState(() => _error = '切分行必须位于该章正文内（第 ${_start + 1}-$_end 行）。');
      return;
    }
    setState(() {
      _lineValue = cut.line;
      _line.text = '${cut.line}';
      _heading.text = cut.heading;
      _error = null;
    });
    unawaited(_loadBody(math.max(_start + 1, cut.line - 40)));
  }

  void _selectLine(int line, {bool loadBody = true}) {
    if (line <= _start || line > _end) {
      setState(() => _error = '切分行必须位于该章正文内（第 ${_start + 1}-$_end 行）。');
      return;
    }
    final planned = _plannedCut(line);
    setState(() {
      _lineValue = line;
      _line.text = '$line';
      if (planned != null) _heading.text = planned.heading;
      _error = null;
    });
    if (loadBody) {
      unawaited(_loadBody(math.max(_start + 1, line - 40)));
    }
  }

  void _jumpToLine() {
    final line = int.tryParse(_line.text.trim());
    if (line == null) {
      setState(() => _error = '请输入从 1 开始的原稿行号。');
      return;
    }
    _selectLine(line);
  }

  String? get _selectedPreview {
    final cut = _plannedCut(_lineValue);
    if (cut != null) return cut.preview;
    final index = _lineValue - _bodyStart;
    if (index >= 0 && index < _body.length) {
      final preview = _body[index].trim();
      return preview.isEmpty ? null : preview;
    }
    return null;
  }

  void _applyMany(List<bridge.SplitCut> cuts) {
    if (cuts.isEmpty) {
      setState(() => _error = '没有可应用的切分点。');
      return;
    }
    final entries = <_SplitEntry>[];
    for (final cut in cuts) {
      if (cut.line <= _start || cut.line > _end) {
        setState(() => _error = '切分行必须位于该章正文内（第 ${_start + 1}-$_end 行）。');
        return;
      }
      if (cut.heading.trim().isEmpty || cut.replacement.isEmpty) {
        setState(() => _error = '建议切分方案缺少标题行，请手动选行并校验。');
        return;
      }
      entries.add(
        _SplitEntry(
          line: cut.line,
          chapterIndex: widget.chapter.chapterIndex,
          heading: cut.heading,
          replacement: cut.replacement,
          secondUnits: cut.units,
          natural: cut.natural,
        ),
      );
    }
    Navigator.of(context).pop(entries);
  }

  Future<void> _apply() async {
    final line = int.tryParse(_line.text.trim());
    if (line == null || line <= _start || line > _end) {
      setState(() => _error = '切分行必须位于该章正文内（第 ${_start + 1}-$_end 行）。');
      return;
    }
    final heading = _heading.text.trim();
    if (heading.isEmpty) {
      setState(() => _error = '请填写新章节标题行。');
      return;
    }
    setState(() {
      _applying = true;
      _error = null;
    });
    try {
      final result = await widget.preview(line, heading);
      if (!mounted) return;
      final planned = _plannedCut(line);
      Navigator.of(context).pop([
        _SplitEntry(
          line: result.line,
          chapterIndex: widget.chapter.chapterIndex,
          heading: result.heading,
          replacement: result.replacement,
          firstUnits: result.firstUnits,
          secondUnits: result.secondUnits,
          natural: planned != null && planned.heading == heading
              ? planned.natural
              : false,
        ),
      ]);
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _applying = false;
          _error = engineFailure(error, '切分未能通过校验，请换一行或调整标题。').message;
        });
      }
    }
  }

  Widget _planWidget() {
    final palette = context.palette;
    final plan = _plan;
    if (_planLoading) {
      return Text(
        '正在生成建议方案（自然边界优先、最少刀数）…',
        style: TextStyle(fontSize: DeskType.label, color: palette.inkSoft),
      );
    }
    if (plan == null) {
      return Text(
        '${_planError ?? '未能获取切分方案。'}仍可在下方点选正文行并手工填写标题后校验。',
        style: TextStyle(fontSize: DeskType.label, color: palette.warning),
      );
    }
    final accent = plan.mode == 'suggest' ? palette.jade : palette.warning;
    final label = switch (plan.mode) {
      'keep' => '建议确认保留',
      'both' => '可切，但建议保留',
      _ => '建议切分',
    };
    final cuts = plan.cuts;
    final maxSegment = plan.segments.fold<int>(0, math.max);
    final residual = plan.segments
        .where((units) => units > _largeChapterThreshold)
        .length;
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.07),
        border: Border.all(color: accent.withValues(alpha: 0.28)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: DeskType.caption,
                    fontWeight: FontWeight.w600,
                    color: accent,
                    fontFamily: DeskType.sans,
                    fontFamilyFallback: DeskType.fallback,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  plan.reason,
                  style: TextStyle(
                    fontSize: DeskType.label,
                    height: 1.35,
                    color: palette.ink,
                    fontFamily: DeskType.sans,
                    fontFamilyFallback: DeskType.fallback,
                  ),
                ),
              ),
            ],
          ),
          if (cuts.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              '建议切分 ${cuts.length} 处，共 ${plan.segments.length} 段，最长约 ${formatWordCount(maxSegment)}。自然切点 ${plan.naturalCuts} 处，段落切点 ${plan.paragraphCuts} 处。',
              style: TextStyle(
                fontSize: DeskType.label,
                fontWeight: FontWeight.w600,
                color: palette.ink,
                fontFamily: DeskType.sans,
                fontFamilyFallback: DeskType.fallback,
              ),
            ),
            if (residual > 0) ...[
              const SizedBox(height: 3),
              Text(
                '预计仍有 $residual 段超过 2 万字：可应用后继续切分，或直接确认保留。',
                style: TextStyle(
                  fontSize: DeskType.caption,
                  fontWeight: FontWeight.w600,
                  color: palette.warning,
                  fontFamily: DeskType.sans,
                  fontFamilyFallback: DeskType.fallback,
                ),
              ),
            ],
          ] else ...[
            const SizedBox(height: 5),
            Text(
              plan.mode == 'keep'
                  ? '本章没有建议切点，默认保留。手动切分时，请选行、填写标题并校验。'
                  : '未找到可批量应用的切点，或新章会影响后续目录。可保留原文或手动选行切分。',
              style: TextStyle(
                fontSize: DeskType.label,
                color: palette.inkSoft,
                fontFamily: DeskType.sans,
                fontFamilyFallback: DeskType.fallback,
              ),
            ),
          ],
          if (cuts.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final cut in cuts)
                  OutlinedButton(
                    key: ValueKey('split-suggestion-${cut.line}'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      minimumSize: const Size(0, 30),
                      backgroundColor: _lineValue == cut.line
                          ? palette.cinnabarWash
                          : null,
                      textStyle: const TextStyle(fontSize: DeskType.caption),
                    ),
                    onPressed: () => _selectCut(cut),
                    child: Text(
                      '第 ${cut.line} 行 · ${cut.natural ? '自然' : '段落'} · 新章约 ${formatWordCount(cut.units)}',
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '「自然」按卷、部、篇、章、节等标题切分；「段落」在长段内补充切点。',
              style: TextStyle(
                fontSize: DeskType.caption,
                color: palette.inkSoft,
                fontFamily: DeskType.sans,
                fontFamilyFallback: DeskType.fallback,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _bodyView() {
    final palette = context.palette;
    if (_bodyLoading && _body.isEmpty) {
      return const SizedBox(
        height: 220,
        child: Center(
          child: DeskLoadingIndicator(title: '正在读取正文', detail: '请稍候。'),
        ),
      );
    }
    if (_bodyError != null && _body.isEmpty) {
      return SizedBox(
        height: 220,
        child: Center(
          child: Text(
            '正文暂不可读：$_bodyError',
            style: TextStyle(color: palette.warning),
          ),
        ),
      );
    }
    return Container(
      height: 220,
      decoration: BoxDecoration(
        color: palette.cardSoft,
        border: Border.all(color: palette.line),
        borderRadius: BorderRadius.circular(8),
      ),
      child: ListView.builder(
        itemCount: _body.length + (_more ? 1 : 0),
        itemBuilder: (_, index) {
          if (index == _body.length) {
            return Center(
              child: TextButton(
                onPressed: _bodyLoading
                    ? null
                    : () => _loadBody(_bodyStart + _body.length, append: true),
                child: Text(_bodyLoading ? '正在读取…' : '加载更多正文'),
              ),
            );
          }
          final line = _bodyStart + index;
          final text = _body[index];
          final selectable = text.trim().isNotEmpty;
          final selected = line == _lineValue;
          final planned = _plannedCut(line);
          return InkWell(
            key: ValueKey('split-body-$line'),
            onTap: selectable ? () => _selectLine(line, loadBody: false) : null,
            child: Container(
              color: selected ? palette.cinnabarWash : null,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 44,
                    child: Text(
                      '$line',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: DeskType.caption,
                        color: selected ? palette.cinnabar : palette.inkFaint,
                        fontFamily: DeskType.sans,
                        fontFamilyFallback: DeskType.fallback,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      text,
                      maxLines: 5,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: DeskType.label,
                        color: selectable ? palette.ink : palette.inkFaint,
                        fontFamily: DeskType.sans,
                        fontFamilyFallback: DeskType.fallback,
                      ),
                    ),
                  ),
                  if (planned != null)
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: Text(
                        planned.natural ? '自然切点' : '段落切点',
                        style: TextStyle(
                          fontSize: DeskType.caption,
                          fontWeight: FontWeight.w600,
                          color: planned.natural
                              ? palette.jade
                              : palette.warning,
                          fontFamily: DeskType.sans,
                          fontFamilyFallback: DeskType.fallback,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final preview = _selectedPreview;
    final plan = _plan;
    final cuts = plan?.cuts ?? const <bridge.SplitCut>[];
    final natural = cuts.where((cut) => cut.natural).toList();
    final showNatural = natural.isNotEmpty && natural.length < cuts.length;
    return AlertDialog(
      scrollable: true,
      title: Text('人工切分 · ${widget.chapter.position}'),
      content: SizedBox(
        width: 640,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${widget.chapter.displayTitle} · 约 ${formatWordCount(widget.chapter.units)} · 第 $_start-$_end 行',
              style: TextStyle(
                fontSize: DeskType.body,
                fontWeight: FontWeight.w600,
                color: palette.ink,
                fontFamily: DeskType.sans,
                fontFamilyFallback: DeskType.fallback,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '应用建议或手动选行，在所选行前插入新章标题，不改变原有章节顺序。应用后可继续切分，也可取消并确认保留。',
              style: TextStyle(
                fontSize: DeskType.label,
                color: palette.inkSoft,
                fontFamily: DeskType.sans,
                fontFamilyFallback: DeskType.fallback,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              '建议方案（自然边界优先、最少刀数）',
              style: TextStyle(
                fontSize: DeskType.label,
                fontWeight: FontWeight.w600,
                color: palette.ink,
                fontFamily: DeskType.sans,
                fontFamilyFallback: DeskType.fallback,
              ),
            ),
            const SizedBox(height: 4),
            _planWidget(),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('split-line'),
                    controller: _line,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: '切分行（原稿行号）',
                      helperText: '请选择本章正文中的非空行。',
                    ),
                    onChanged: (value) {
                      final line = int.tryParse(value.trim());
                      if (line != null && line != _lineValue) {
                        setState(() => _lineValue = line);
                      }
                    },
                    onSubmitted: (_) => _jumpToLine(),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: _bodyLoading ? null : _jumpToLine,
                  child: const Text('定位正文'),
                ),
              ],
            ),
            if (preview != null) ...[
              const SizedBox(height: 3),
              Text(
                '切分点预览：$preview',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: DeskType.label,
                  color: palette.inkSoft,
                  fontFamily: DeskType.sans,
                  fontFamilyFallback: DeskType.fallback,
                ),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              '正文（点选一行作为切分点）',
              style: TextStyle(
                fontSize: DeskType.label,
                fontWeight: FontWeight.w600,
                color: palette.ink,
                fontFamily: DeskType.sans,
                fontFamilyFallback: DeskType.fallback,
              ),
            ),
            const SizedBox(height: 4),
            _bodyView(),
            if (_bodyError != null && _body.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                _bodyError!,
                style: TextStyle(
                  fontSize: DeskType.label,
                  color: palette.warning,
                ),
              ),
            ],
            const SizedBox(height: 10),
            Text(
              '新章节标题行',
              style: TextStyle(
                fontSize: DeskType.label,
                fontWeight: FontWeight.w600,
                color: palette.ink,
                fontFamily: DeskType.sans,
                fontFamilyFallback: DeskType.fallback,
              ),
            ),
            const SizedBox(height: 4),
            TextField(
              key: const ValueKey('split-heading'),
              controller: _heading,
              maxLength: 120,
              decoration: const InputDecoration(
                helperText: '选择建议切点后按原标题或章号自动填写。无法识别时，请按原书格式填写，如「第十章 标题」。',
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
            if (_error != null) ...[
              const SizedBox(height: 6),
              Text(
                _error!,
                key: const ValueKey('split-error'),
                style: TextStyle(
                  fontSize: DeskType.label,
                  fontWeight: FontWeight.w600,
                  color: palette.cinnabar,
                  fontFamily: DeskType.sans,
                  fontFamilyFallback: DeskType.fallback,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _applying ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        if (showNatural)
          OutlinedButton(
            key: const ValueKey('split-apply-natural'),
            onPressed: _applying ? null : () => _applyMany(natural),
            child: Text('仅应用自然切点（${natural.length} 处）'),
          ),
        if (cuts.isNotEmpty)
          FilledButton(
            key: const ValueKey('split-apply-all'),
            onPressed: _applying ? null : () => _applyMany(cuts),
            child: Text(
              plan!.mode == 'both'
                  ? '仍要切分：应用全部（${cuts.length} 处）'
                  : '应用全部建议（${cuts.length} 处）',
            ),
          ),
        if (cuts.isEmpty)
          FilledButton(
            key: const ValueKey('split-apply'),
            onPressed: _applying ? null : _apply,
            child: Text(_applying ? '校验中…' : '校验并应用切分'),
          )
        else
          OutlinedButton(
            key: const ValueKey('split-apply'),
            onPressed: _applying ? null : _apply,
            child: Text(_applying ? '校验中…' : '校验并应用切分'),
          ),
      ],
    );
  }
}
