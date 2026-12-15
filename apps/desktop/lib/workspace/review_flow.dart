import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../src/rust/api.dart' as bridge;
import 'desk_theme.dart';
import 'paged_rows.dart';

/// Expired decisions are deliberately scoped to one open review, never a path.
Future<void> showReviewFlow(
  BuildContext context,
  String path,
  String fingerprint,
) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => ReviewFlow(path: path, fingerprint: fingerprint),
);

typedef ReviewLoader = Future<bridge.ReviewPage> Function({
  required String path,
  required String fingerprint,
  required List<String> allowlist,
  required int offset,
});
typedef BookWriter = Future<bridge.ExportReceipt> Function({
  required String path,
  required String fingerprint,
  required String output,
  required String title,
  required List<String> allowlist,
  required List<bridge.ReviewEdit> edits,
  required List<bridge.ReviewEdit> manualEdits,
  required List<int> joins,
});

Future<String?> _chooseDestination(String name, String ext) async {
  final location = await getSaveLocation(
    suggestedName: '$name-整理.$ext',
    acceptedTypeGroups: [
      XTypeGroup(
        label: ext == 'epub' ? 'EPUB 电子书' : 'UTF-8 文本',
        extensions: [ext],
      ),
    ],
  );
  return location?.path;
}

class ReviewFlow extends StatefulWidget {
  const ReviewFlow({
    super.key,
    required this.path,
    required this.fingerprint,
    this.load = bridge.reviewBook,
    this.preview = bridge.previewBodyLine,
    this.write,
    this.pick = _chooseDestination,
  });

  final String path;
  final String fingerprint;
  final ReviewLoader load;
  final Future<bridge.BodyLine> Function({
    required String path,
    required String fingerprint,
    required List<String> allowlist,
    required int line,
  })
  preview;
  final BookWriter? write;
  final Future<String?> Function(String name, String ext) pick;

  @override
  State<ReviewFlow> createState() => _ReviewFlowState();
}

enum _Tab { review, manual, protect, save }

class _ReviewFlowState extends State<ReviewFlow> {
  static const _groupSize = 128;
  late final String _name = widget.path
      .split(RegExp(r'[/\\]'))
      .last
      .replaceFirst(RegExp(r'\.[^.]+$'), '');
  late final _title = TextEditingController(text: _name);
  final _word = TextEditingController();
  final _edit = TextEditingController();
  final _decisions = <int, String>{};
  final _manual = <int, String?>{};
  final _line = TextEditingController();
  int get _count => _decisions.length + _manual.length;
  final _protected = <String>[];
  final _draft = <String>[];
  int _wordAnchor = 0;
  _Tab _tab = _Tab.review;
  bridge.ReviewPage? _page;
  int _index = 0;
  bool _busy = true;
  bool _saving = false;
  bridge.ExportTask? _task;
  Timer? _timer;
  String _stage = '';
  bool _stopping = false;
  bool _previewingLine = false;
  bool _epub = true;
  String? _error;
  String? _saved;
  bool _confirm = false;
  bool _confirmAll = false;
  bool _confirmExit = false;
  VoidCallback? _pendingNavigation;

  @override
  void initState() {
    super.initState();
    _load(0);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _task?.cancel();
    _word.dispose();
    _line.dispose();
    _edit.dispose();
    _title.dispose();
    super.dispose();
  }

  bridge.ReviewRow? get _current =>
      (_page?.rows.isEmpty ?? true) ? null : _page!.rows[_index];

  bool get _editing {
    final row = _current;
    return row != null &&
        _edit.text != (_decisions[row.line] ?? row.replacement);
  }

  // Leaving a row must not discard an unconfirmed replacement, or silently
  // substitute a proposed deletion for a hand-edited line during bulk approval.
  void _beforeLeaving(VoidCallback action) {
    if (_editing) {
      setState(() => _pendingNavigation = action);
    } else {
      action();
    }
  }

  void _resolveEdit({required bool accept}) {
    final action = _pendingNavigation!;
    final row = _current!;
    setState(() {
      if (accept) _decisions[row.line] = _edit.text;
      _edit.text = _decisions[row.line] ?? row.replacement;
      _pendingNavigation = null;
    });
    action();
  }

  void _goToRow(int index) {
    if (index == _index) return;
    _beforeLeaving(() => setState(() => _select(index)));
  }

  void _select(int i) {
    _index = i;
    final row = _current;
    _edit.text = row == null ? '' : _decisions[row.line] ?? row.replacement;
    _confirmAll = false;
  }

  void _notice(Object e) {
    _error = e is String ? e : '操作未完成，请检查文件权限和书稿格式。';
  }

  Future<void> _load(
    int offset, {
    bool applyWords = false,
    bool last = false,
  }) async {
    setState(() {
      _busy = true;
      _error = null;
      _confirm = false;
      _saved = null;
    });
    try {
      final result = await widget.load(
        path: widget.path,
        fingerprint: widget.fingerprint,
        allowlist: List.of(applyWords ? _draft : _protected),
        offset: offset,
      );
      if (!mounted) return;
      setState(() {
        if (applyWords) {
          _protected
            ..clear()
            ..addAll(_draft);
          _decisions.clear();
          _manual.clear();
        }
        _page = result;
        _select(last && result.rows.isNotEmpty ? result.rows.length - 1 : 0);
        _tab = _Tab.review;
      });
    } on Object catch (e) {
      if (mounted) setState(() => _notice(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _switch(_Tab tab) {
    setState(() {
      _tab = tab;
      _confirm = _confirmAll = _confirmExit = false;
      _saved = _error = null;
      if (tab == _Tab.protect) {
        _draft
          ..clear()
          ..addAll(_protected);
        _word.clear();
        _wordAnchor = 0;
      }
    });
  }

  Future<void> _save() async {
    if (_busy) return;
    final ext = _epub ? 'epub' : 'txt';
    if (_epub && _title.text.trim().isEmpty) {
      setState(() => _error = '请填写 EPUB 书名。');
      return;
    }
    setState(() {
      _error = _saved = null;
      _saving = _busy = true;
    });
    try {
      final picked = await widget.pick(_name, ext);
      if (!mounted || picked == null) return;
      final leaf = picked.split(RegExp(r'[/\\]')).last;
      final output = leaf.contains('.') ? picked : '$picked.$ext';
      if (!output.toLowerCase().endsWith('.$ext')) {
        throw '请选择扩展名为 .$ext 的新文件。';
      }
      final write = widget.write ?? _startTask().run;
      final receipt = await write(
        path: widget.path,
        fingerprint: widget.fingerprint,
        output: output,
        title: _title.text.trim(),
        allowlist: List.of(_protected),
        edits: [
          for (final e in _decisions.entries)
            bridge.ReviewEdit(line: e.key, replacement: e.value),
        ],
        manualEdits: [
          for (final e in _manual.entries)
            if (e.value != null)
              bridge.ReviewEdit(line: e.key, replacement: e.value!),
        ],
        joins: [
          for (final e in _manual.entries)
            if (e.value == null) e.key,
        ],
      );
      if (!mounted) return;
      setState(() {
        _saved =
            '已另存 · ${receipt.volumes} 卷 ${receipt.chapters} 章 · 已应用 $_count 条修订\n$output';
      });
    } on Object catch (e) {
      if (mounted) setState(() => _notice(e));
    } finally {
      _timer?.cancel();
      _task?.dispose();
      _task = null;
      if (mounted) setState(() => _busy = _saving = false);
    }
  }

  bridge.ExportTask _startTask() {
    final task = bridge.createExportTask();
    setState(() {
      _task = task;
      _stage = '';
      _stopping = false;
    });
    _timer = Timer.periodic(const Duration(milliseconds: 150), (_) {
      final stage = task.stage();
      if (stage != _stage) setState(() => _stage = stage);
    });
    return task;
  }

  void _cancelExport() {
    _task?.cancel();
    setState(() => _stopping = true);
  }

  void _close() {
    if (_busy) return;
    if (_pendingNavigation != null) {
      setState(() => _pendingNavigation = null);
    } else if (!_confirmExit && (_editing || (_count > 0 && _saved == null))) {
      setState(() => _confirmExit = true);
    } else {
      Navigator.of(context).pop();
    }
  }

  bool _occupied(int line) =>
      _decisions.containsKey(line) ||
      _manual.containsKey(line) ||
      (_manual.containsKey(line - 1) && _manual[line - 1] == null);

  Future<void> _previewLine() async {
    final line = int.tryParse(_line.text.trim());
    if (line == null || line < 1 || line > 0xffffffff) {
      setState(() => _error = '请输入从 1 开始的原稿行号。');
      return;
    }
    if (_occupied(line)) {
      setState(() => _error = '第 $line 行已有修订，请先撤销对应的修订。');
      return;
    }
    setState(() => _previewingLine = true);
    try {
      final body = await widget.preview(
        path: widget.path,
        fingerprint: widget.fingerprint,
        allowlist: List.of(_protected),
        line: line,
      );
      if (!mounted) return;
      final result = await showDialog<({String? replacement})>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _LineDialog(
          line: line,
          original: body.original,
          next: _occupied(line + 1) ? null : body.next,
        ),
      );
      if (mounted && result != null) {
        setState(() {
          _manual[line] = result.replacement;
          _line.clear();
        });
      }
    } on Object catch (e) {
      if (mounted) setState(() => _notice(e));
    } finally {
      if (mounted) setState(() => _previewingLine = false);
    }
  }

  Widget _bodyEditor() {
    final rows = _manual.entries.toList().reversed.toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('body-line'),
                controller: _line,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '原稿行号（从 1 开始）'),
                onSubmitted: (_) => _previewLine(),
              ),
            ),
            FilledButton(
              onPressed: _previewingLine ? null : _previewLine,
              child: Text(_previewingLine ? '正在核对…' : '预览原文'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text('待导出正文修订 · ${rows.length} 条'),
        Expanded(
          child: rows.isEmpty
              ? const Center(child: Text('预览后可改写本行，或与下一行直接相接。'))
              : ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (_, index) {
                    final row = rows[index];
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        row.value == null
                            ? '第 ${row.key}–${row.key + 1} 行接句'
                            : '第 ${row.key} 行改为 ${row.value}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: TextButton(
                        onPressed: () =>
                            setState(() => _manual.remove(row.key)),
                        child: const Text('撤销'),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final small = size.width < 610;
    return PopScope(
      canPop:
          !_busy &&
          (_confirmExit || (!_editing && (_count == 0 || _saved != null))),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) _close();
      },
      child: Dialog(
        insetPadding: EdgeInsets.all(small ? 8 : 22),
        backgroundColor: DeskColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 962, maxHeight: 626),
          child: Padding(
            padding: EdgeInsets.all(small ? 12 : 24),
            child: LayoutBuilder(
              builder: (context, box) {
                final short = box.maxHeight < 436;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            '清理与导出',
                            style: TextStyle(
                              fontFamily: 'KaiTi',
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              color: DeskColors.ink,
                            ),
                          ),
                        ),
                        if (!small)
                          Expanded(
                            flex: 2,
                            child: Text(
                              _name,
                              textAlign: TextAlign.right,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        IconButton(
                          tooltip: '关闭复核',
                          onPressed: _busy ? null : _close,
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                    if (box.maxHeight < 323 || box.maxWidth < 260)
                      const Expanded(child: Center(child: Text('请放大窗口或收起键盘。')))
                    else if (_pendingNavigation != null)
                      Expanded(
                        child: _message(
                          '第 ${_current!.line} 行的手工修订尚未采纳。\n放弃修改会恢复这行上一次的选择。',
                          [
                            TextButton(
                              onPressed: () =>
                                  setState(() => _pendingNavigation = null),
                              child: const Text('继续编辑'),
                            ),
                            OutlinedButton(
                              onPressed: () => _resolveEdit(accept: false),
                              child: const Text('放弃修改'),
                            ),
                            FilledButton(
                              onPressed: () => _resolveEdit(accept: true),
                              child: const Text('采纳并继续'),
                            ),
                          ],
                        ),
                      )
                    else if (_confirmExit)
                      Expanded(
                        child: _message(
                          _editing
                              ? '本次手工修订尚未采纳，关闭后将丢失修改和未导出的选择。'
                              : '本次选择未导出，关闭后将丢失。',
                          [
                            TextButton(
                              onPressed: () =>
                                  setState(() => _confirmExit = false),
                              child: const Text('继续复核'),
                            ),
                            FilledButton(
                              onPressed: _close,
                              child: const Text('放弃并关闭'),
                            ),
                          ],
                        ),
                      )
                    else ...[
                      if (!short) const SizedBox(height: 8),
                      Row(
                        children: [
                          _tabButton(_Tab.review, '建议复核'),
                          _tabButton(_Tab.manual, '正文'),
                          _tabButton(_Tab.protect, '白名单'),
                          _tabButton(_Tab.save, '导出'),
                          if (!small) ...[
                            const Spacer(),
                            Text(
                              '已采纳 ${_decisions.length} / ${_page?.total ?? 0} 条',
                              style: const TextStyle(
                                color: DeskColors.red,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const Divider(height: 18, color: DeskColors.line),
                      Expanded(
                        child: _busy
                            ? Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                    const SizedBox(height: 14),
                                    if (_task != null) ...[
                                      Text(
                                        _stopping
                                            ? '正在停止，等待引擎确认…'
                                            : _stage.isEmpty
                                            ? '正在另存新文件…'
                                            : '正在$_stage…',
                                      ),
                                      TextButton(
                                        onPressed: _stopping
                                            ? null
                                            : _cancelExport,
                                        child: const Text('取消另存'),
                                      ),
                                    ] else
                                      Text(_saving ? '正在另存新文件…' : '正在本机检查书稿…'),
                                  ],
                                ),
                              )
                            : _error != null
                            ? _message(_error!, [
                                if (_page != null)
                                  TextButton(
                                    onPressed: () =>
                                        setState(() => _error = null),
                                    child: const Text('返回'),
                                  ),
                                if (_page == null)
                                  FilledButton(
                                    onPressed: () => _load(0),
                                    child: const Text('重新检查'),
                                  ),
                              ])
                            : switch (_tab) {
                                _Tab.review => _review(
                                  box.maxWidth >= 715,
                                  short,
                                ),
                                _Tab.manual => _bodyEditor(),
                                _Tab.protect => _words(),
                                _Tab.save => _export(short),
                              },
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _tabButton(_Tab tab, String text) => TextButton(
    onPressed: _busy || _page == null || _tab == tab
        ? null
        : () => _beforeLeaving(() => _switch(tab)),
    style: TextButton.styleFrom(
      disabledForegroundColor: DeskColors.ink,
      backgroundColor: _tab == tab ? DeskColors.paper : null,
      padding: const EdgeInsets.symmetric(horizontal: 11),
      minimumSize: const Size(60, 38),
    ),
    child: Text(text),
  );

  Widget _message(String text, List<Widget> actions) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Tooltip(
            message: text,
            child: Text(
              text,
              textAlign: TextAlign.center,
              maxLines: 5,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, color: DeskColors.ink),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          alignment: WrapAlignment.center,
          children: actions,
        ),
      ],
    ),
  );

  Widget _review(bool wide, bool short) {
    final page = _page!;
    final row = _current;
    if (row == null) {
      return _message('未发现需要复核的清理建议。\n仍可将书稿另存为 TXT 或 EPUB。', [
        FilledButton(
          onPressed: () => _switch(_Tab.save),
          child: const Text('前往导出'),
        ),
      ]);
    }
    if (_confirmAll) {
      return _message(
        '将采纳第 ${page.offset + 1}–${page.offset + page.rows.length} 条建议。\n删除和替换只会写到新文件，已确认的手工修订会保留。',
        [
          TextButton(
            onPressed: () => setState(() => _confirmAll = false),
            child: const Text('返回复核'),
          ),
          FilledButton(
            onPressed: () => setState(() {
              for (final item in page.rows) {
                _decisions.putIfAbsent(item.line, () => item.replacement);
              }
              _select(_index);
            }),
            child: const Text('确认采纳本组'),
          ),
        ],
      );
    }
    final active = _decisions.containsKey(row.line);
    final editing = _editing;
    final position = page.offset + _index;
    final earlier = position > 0;
    final later = position + 1 < page.total;
    final grouped = page.total > _groupSize;
    final groupNumber = page.offset ~/ _groupSize + 1;
    final groupCount = (page.total + _groupSize - 1) ~/ _groupSize;
    void changeGroup(int direction, {bool last = false}) {
      final offset = page.offset + direction * _groupSize;
      if (offset < 0 || offset >= page.total) return;
      _beforeLeaving(() => _load(offset, last: last));
    }

    void step(int direction) {
      final i = _index + direction;
      if (i >= 0 && i < page.rows.length) {
        _goToRow(i);
      } else {
        changeGroup(direction, last: direction < 0);
      }
    }

    Widget groupButton(String label, int direction, bool enabled) => TextButton(
      onPressed: enabled ? () => changeGroup(direction) : null,
      style: TextButton.styleFrom(
        minimumSize: const Size(60, 32),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Text(label),
    );

    final groups = SizedBox(
      height: 36,
      child: Row(
        children: [
          groupButton('上一组', -1, groupNumber > 1),
          Expanded(
            child: Tooltip(
              message:
                  '待核对行每组最多 $_groupSize 条，本组为第 ${page.offset + 1}–${page.offset + page.rows.length} 条',
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '第 $groupNumber / $groupCount 组',
                  style: const TextStyle(
                    fontSize: 12,
                    color: DeskColors.inkSoft,
                  ),
                ),
              ),
            ),
          ),
          groupButton('下一组', 1, groupNumber < groupCount),
        ],
      ),
    );

    final controls = Row(
      children: [
        IconButton(
          tooltip: '上一条',
          onPressed: earlier ? () => step(-1) : null,
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('${position + 1} / ${page.total}'),
          ),
        ),
        IconButton(
          tooltip: '下一条',
          onPressed: later ? () => step(1) : null,
          icon: const Icon(Icons.chevron_right_rounded),
        ),
        const Spacer(),
        TextButton(
          onPressed: () =>
              _beforeLeaving(() => setState(() => _confirmAll = true)),
          child: const Text('采纳本组'),
        ),
      ],
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (wide) ...[
          SizedBox(
            width: 278,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (grouped)
                  groups
                else if (!short)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(8, 6, 0, 9),
                    child: Text('待核对行  ·  每组最多 128 条'),
                  ),
                Expanded(
                  child: PagedRows(
                    label: '清理建议',
                    anchor: _index,
                    count: page.rows.length,
                    rowHeight: 50,
                    onAnchorChanged: _goToRow,
                    itemBuilder: (context, i) {
                      final item = page.rows[i];
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Material(
                          borderRadius: BorderRadius.circular(10),
                          color: i == _index
                              ? DeskColors.ink
                              : DeskColors.paperLight,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => _goToRow(i),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    _decisions.containsKey(item.line)
                                        ? Icons.check_circle_rounded
                                        : Icons.circle_outlined,
                                    size: 17,
                                    color: i == _index
                                        ? DeskColors.paper
                                        : DeskColors.green,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      '第 ${item.line} 行    ${item.reason}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: i == _index
                                            ? DeskColors.paper
                                            : DeskColors.ink,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                controls,
              ],
            ),
          ),
          const VerticalDivider(width: 36, color: DeskColors.line),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!wide && grouped) groups,
              if (!wide) SizedBox(height: short ? 34 : 40, child: controls),
              SizedBox(
                height: 32,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '第 ${row.line} 行  ·  ${row.reason}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          color: DeskColors.ink,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    Text(
                      editing
                          ? '待采纳'
                          : active
                          ? '已采纳'
                          : '保留原文',
                      style: TextStyle(
                        color: active ? DeskColors.red : DeskColors.green,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              if (!short) const SizedBox(height: 10),
              Expanded(
                child: _Passage(key: ValueKey(row.line), text: row.original),
              ),
              SizedBox(height: short ? 4 : 12),
              if (!short)
                Text(row.deleteLine ? '建议删除整行，也可输入修订内容' : '建议替换为以下内容，可直接修改'),
              SizedBox(
                height: short ? 46 : 63,
                child: Center(
                  child: TextField(
                    key: const ValueKey('revision'),
                    controller: _edit,
                    maxLines: 1,
                    onChanged: (_) {
                      if (editing != _editing) setState(() {});
                    },
                    decoration: const InputDecoration(
                      isDense: true,
                      border: OutlineInputBorder(),
                      hintText: '留空并采纳会删除这一行',
                    ),
                  ),
                ),
              ),
              if (!short)
                const Text(
                  '仅采纳的修订会写入新文件。更改后请重新采纳。',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12),
                ),
              SizedBox(height: short ? 4 : 14),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Row(
                  children: [
                    OutlinedButton(
                      onPressed: () => setState(() {
                        _decisions.remove(row.line);
                        _edit.text = row.replacement;
                      }),
                      child: const Text('保留原文'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () =>
                          setState(() => _decisions[row.line] = _edit.text),
                      child: const Text('采纳修订'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _addWord() {
    final word = _word.text.trim();
    if (word.isEmpty) return;
    setState(() {
      if (!_draft.contains(word)) _draft.add(word);
      _wordAnchor = _draft.indexOf(word);
      _word.clear();
      _confirm = false;
    });
  }

  Widget _words() {
    if (_confirm) {
      return _message('更新白名单会重新检查书稿，并清除已采纳的 $_count 条修订。', [
        TextButton(
          onPressed: () => setState(() => _confirm = false),
          child: const Text('返回白名单'),
        ),
        FilledButton(
          onPressed: () => _load(0, applyWords: true),
          child: const Text('确认重新检查'),
        ),
      ]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          '包含关键词的整行会保留。应用后仅在这次复核中生效。',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _word,
                onSubmitted: (_) => _addWord(),
                decoration: const InputDecoration(
                  isDense: true,
                  border: OutlineInputBorder(),
                  hintText: '输入要保护的文字',
                ),
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton(onPressed: _addWord, child: const Text('添加')),
          ],
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _draft.isEmpty
              ? const Center(child: Text('还没有保护词'))
              : PagedRows(
                  label: '白名单',
                  anchor: _wordAnchor,
                  count: _draft.length,
                  rowHeight: 46,
                  onAnchorChanged: (i) => setState(() => _wordAnchor = i),
                  itemBuilder: (context, i) => Row(
                    children: [
                      const Icon(
                        Icons.shield_outlined,
                        size: 17,
                        color: DeskColors.green,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _draft[i],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(
                        tooltip: '移除保护词',
                        onPressed: () => setState(() {
                          _draft.removeAt(i);
                          _wordAnchor = 0;
                        }),
                        icon: const Icon(Icons.close_rounded, size: 18),
                      ),
                    ],
                  ),
                ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton(
            onPressed: () {
              _addWord();
              if (_draft.length == _protected.length &&
                  _draft.toSet().containsAll(_protected)) {
                _switch(_Tab.review);
              } else if (_count > 0) {
                setState(() => _confirm = true);
              } else {
                _load(0, applyWords: true);
              }
            },
            child: const Text('应用白名单'),
          ),
        ),
      ],
    );
  }

  Widget _export(bool short) {
    if (_saved != null) {
      return _message(_saved!, [
        OutlinedButton(
          onPressed: () => setState(() => _saved = null),
          child: const Text('另存一份'),
        ),
        FilledButton(onPressed: _close, child: const Text('完成')),
      ]);
    }
    final extracted = !widget.path.toLowerCase().endsWith('.txt');
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 615),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              children: [
                for (final epub in [true, false]) ...[
                  Expanded(
                    child: ChoiceChip(
                      label: Text(epub ? 'EPUB 电子书' : 'TXT 文本'),
                      selected: _epub == epub,
                      onSelected: (_) => setState(() => _epub = epub),
                    ),
                  ),
                ],
              ],
            ),
            SizedBox(height: short ? 6 : 19),
            if (_epub)
              TextField(
                controller: _title,
                decoration: const InputDecoration(
                  labelText: '电子书名',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            SizedBox(height: short ? 8 : 20),
            Text(
              '将应用 $_count 条修订，其余行按原文保留。',
              maxLines: 2,
              style: const TextStyle(
                color: DeskColors.ink,
                fontWeight: FontWeight.w600,
              ),
            ),
            Flexible(
              child: Text(
                extracted
                    ? '仅导出提取的文字，不含原书插图、样式和附件。请另选新文件名。'
                    : _epub
                    ? '按整理后的正文生成卷章导航。只另存新文件，原稿不会改写。'
                    : '按 UTF-8 编码另存，保留未修改行的原始换行。不会覆盖已有文件。',
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            SizedBox(height: short ? 6 : 24),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                icon: const Icon(Icons.save_alt_rounded, size: 18),
                onPressed: _save,
                label: const Text('选择位置并导出'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LineDialog extends StatefulWidget {
  const _LineDialog({
    required this.line,
    required this.original,
    required this.next,
  });
  final int line;
  final String original;
  final String? next;
  @override
  State<_LineDialog> createState() => _LineDialogState();
}

class _LineDialogState extends State<_LineDialog> {
  late final TextEditingController _replacement = TextEditingController(
    text: widget.original,
  );
  @override
  void dispose() {
    _replacement.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('原稿第 ${widget.line} 行'),
    content: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('指纹核对后的原文'),
            const SizedBox(height: 6),
            SelectableText(widget.original),
            const SizedBox(height: 14),
            TextField(
              key: const ValueKey('body-replacement'),
              controller: _replacement,
              minLines: 3,
              maxLines: 8,
              decoration: const InputDecoration(labelText: '修订内容（留空可删除此行）'),
            ),
            if (widget.next != null)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Text(
                  '下一行：${widget.next}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      if (widget.next != null)
        OutlinedButton(
          onPressed: () => Navigator.pop(context, (replacement: null)),
          child: const Text('与下一行接句'),
        ),
      FilledButton(
        onPressed: () =>
            Navigator.pop(context, (replacement: _replacement.text)),
        child: const Text('加入修订'),
      ),
    ],
  );
}

/// Paginate long source lines locally, without a draggable viewport.
class _Passage extends StatefulWidget {
  const _Passage({super.key, required this.text});
  final String text;
  @override
  State<_Passage> createState() => _PassageState();
}

class _PassageState extends State<_Passage> {
  int _page = 0;
  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: DeskColors.paperLight,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: DeskColors.line),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: LayoutBuilder(
          builder: (context, box) {
            const style = TextStyle(
              color: DeskColors.ink,
              fontSize: 14,
              height: 1.55,
            );
            final amount =
                (box.maxHeight /
                        (MediaQuery.textScalerOf(context).scale(14) * 1.55))
                    .floor();
            if (amount < 1) return const SizedBox.shrink();
            final painter = TextPainter(
              text: TextSpan(
                text: widget.text,
                style: DefaultTextStyle.of(context).style.merge(style),
              ),
              textDirection: TextDirection.ltr,
              textScaler: MediaQuery.textScalerOf(context),
            )..layout(maxWidth: box.maxWidth);
            final metrics = painter.computeLineMetrics();
            if (metrics.length <= amount) {
              painter.dispose();
              return Text(widget.text, style: style, maxLines: amount);
            }
            final n = (amount - 2).clamp(1, amount);
            final pages = (metrics.length + n - 1) ~/ n;
            final page = _page.clamp(0, pages - 1);
            int offset(int line) {
              if (line >= metrics.length) return widget.text.length;
              final m = metrics[line];
              return painter
                  .getPositionForOffset(Offset(0, m.baseline - m.ascent / 2))
                  .offset;
            }

            final text = widget.text.substring(
              offset(n * page),
              offset(n * (page + 1)),
            );
            painter.dispose();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Text(text, style: style, maxLines: n),
                ),
                if (box.maxHeight >= 30)
                  SizedBox(
                    height: 28,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        IconButton(
                          padding: EdgeInsets.zero,
                          tooltip: '原文上页',
                          onPressed: page > 0
                              ? () => setState(() => _page = page - 1)
                              : null,
                          icon: const Icon(Icons.chevron_left, size: 17),
                        ),
                        Text('${page + 1} / $pages'),
                        IconButton(
                          padding: EdgeInsets.zero,
                          tooltip: '原文下页',
                          onPressed: page + 1 < pages
                              ? () => setState(() => _page = page + 1)
                              : null,
                          icon: const Icon(Icons.chevron_right, size: 17),
                        ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
