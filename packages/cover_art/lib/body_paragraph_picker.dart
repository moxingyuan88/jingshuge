import 'package:material_ui/material_ui.dart';

/// Shared bounded source browser: select visible text rather than memorizing a line.
class BodyParagraphPicker extends StatefulWidget {
  const BodyParagraphPicker({
    super.key,
    required this.read,
    required this.lineCount,
    this.chapters = const [],
    this.initialLine = 1,
  });
  final Future<List<String>> Function(int start, int count) read;
  final int lineCount;
  final List<({String title, int line})> chapters;
  final int initialLine;
  @override
  State<BodyParagraphPicker> createState() => _BodyParagraphPickerState();
}

class _BodyParagraphPickerState extends State<BodyParagraphPicker> {
  late int _start = widget.initialLine.clamp(
    1,
    widget.lineCount > 0 ? widget.lineCount : 1,
  );
  List<String> _rows = [];
  String _query = '';
  String? _error;
  bool _loading = true;
  int _request = 0;
  @override
  void initState() {
    super.initState();
    _load(_start);
  }

  Future<void> _load(int start) async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final count = (widget.lineCount - start + 1).clamp(0, 64);
      final rows = count == 0 ? <String>[] : await widget.read(start, count);
      if (!mounted || request != _request) return;
      setState(() {
        _start = start;
        _rows = rows;
      });
    } catch (_) {
      if (mounted && request == _request)
        setState(() => _error = '正文读取失败，请重试。');
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('选取正文段落'),
    content: SizedBox(
      width: 560,
      height: MediaQuery.sizeOf(context).height * .55,
      child: Column(
        children: [
          if (widget.chapters.isNotEmpty)
            DropdownButtonFormField<int>(
              isExpanded: true,
              decoration: const InputDecoration(labelText: '按章节定位'),
              items: [
                for (final chapter in widget.chapters)
                  DropdownMenuItem(
                    value: chapter.line,
                    child: Text(
                      chapter.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: _loading
                  ? null
                  : (value) {
                      if (value != null) _load(value);
                    },
            ),
          TextField(
            key: const ValueKey('body-picker-filter'),
            onChanged: (value) => setState(() => _query = value.trim()),
            decoration: const InputDecoration(
              labelText: '筛选当前片段文字',
              prefixIcon: Icon(Icons.search),
            ),
          ),
          if (_loading) const LinearProgressIndicator(),
          if (_error != null)
            TextButton(onPressed: () => _load(_start), child: Text(_error!)),
          Expanded(
            child: ListView(
              children: [
                for (var i = 0; i < _rows.length; i++)
                  if (_rows[i].trim().isNotEmpty && _rows[i].contains(_query))
                    ListTile(
                      key: ValueKey('body-picker-line-${_start + i}'),
                      title: Text(
                        _rows[i],
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text('原稿第 ${_start + i} 行'),
                      onTap: _loading || _error != null
                          ? null
                          : () => Navigator.pop(context, _start + i),
                    ),
              ],
            ),
          ),
          Row(
            children: [
              IconButton(
                tooltip: '上一片段',
                onPressed: _loading || _start <= 1
                    ? null
                    : () => _load((_start - 64).clamp(1, _start)),
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Text(
                  '$_start–${_start + _rows.length - 1} / ${widget.lineCount}',
                  textAlign: TextAlign.center,
                ),
              ),
              IconButton(
                tooltip: '下一片段',
                onPressed:
                    _loading ||
                        _start + _rows.length > widget.lineCount ||
                        _rows.isEmpty
                    ? null
                    : () => _load(_start + _rows.length),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
    ],
  );
}
