part of 'review_flow.dart';

class _LineDialog extends StatefulWidget {
  const _LineDialog({
    required this.line,
    required this.original,
    required this.next,
    this.canRemove = false,
    this.initialReplacement,
  });
  final int line;
  final String original;
  final String? next;
  final bool canRemove;
  final String? initialReplacement;
  @override
  State<_LineDialog> createState() => _LineDialogState();
}

({int width, int height})? _pngDimensions(Uint8List bytes) {
  if (bytes.length < 45) return null;
  final data = ByteData.sublistView(bytes);
  var offset = 8;
  int? width;
  int? height;
  var sawIdat = false;
  var sawIend = false;
  while (offset + 12 <= bytes.length) {
    final length = data.getUint32(offset, Endian.big);
    final end = offset + 12 + length;
    if (end > bytes.length) return null;
    final type = String.fromCharCodes(bytes, offset + 4, offset + 8);
    if (offset == 8) {
      if (type != 'IHDR' || length != 13) return null;
      width = data.getUint32(offset + 8, Endian.big);
      height = data.getUint32(offset + 12, Endian.big);
      if (width == 0 ||
          height == 0 ||
          width > 16384 ||
          height > 16384 ||
          width * height > 64000000) {
        return null;
      }
    } else if (type == 'IHDR') {
      return null;
    } else if (type == 'IDAT') {
      sawIdat = true;
    } else if (type == 'IEND') {
      if (length != 0) return null;
      sawIend = true;
      offset = end;
      break;
    }
    offset = end;
  }
  if (width == null ||
      height == null ||
      !sawIdat ||
      !sawIend ||
      offset != bytes.length) {
    return null;
  }
  return (width: width, height: height);
}

bool _validBodyEdit(String value) {
  if (value.isEmpty) return true;
  if (value.contains('\r') ||
      value.contains('\x00') ||
      utf8.encode(value).length > 256 * 1024) {
    return false;
  }
  final lines = value.split('\n');
  return lines.length <= 64 &&
      lines.every((s) => s.trim().isNotEmpty && utf8.encode(s).length <= 16384);
}

class _LineDialogState extends State<_LineDialog> {
  String? _invalid;
  void _submit() {
    final value = _replacement.text
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n');
    final replacement = value.endsWith('\n')
        ? value.substring(0, value.length - 1)
        : value;
    if (value == '\n' || !_validBodyEdit(replacement)) {
      setState(() => _invalid = '最多 64 个非空行，每行 16 KiB，合计 256 KiB。');
      return;
    }
    Navigator.pop(context, (replacement: replacement, remove: false));
  }

  late final TextEditingController _replacement = TextEditingController(
    text: widget.initialReplacement ?? widget.original,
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
              decoration: InputDecoration(
                errorText: _invalid,
                errorMaxLines: 3,
                labelText: '修订内容（可多行；留空删除此行；最多 64 行）',
                helperText: '每行需为正文，原稿章节标题和分隔线不可编辑。',
              ),
            ),
            const SizedBox(height: 10),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: _replacement,
              builder: (context, value, _) =>
                  Text('保存后：${value.text.isEmpty ? '删除此行' : value.text}'),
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
      if (widget.canRemove)
        OutlinedButton(
          key: const ValueKey('body-remove-manual'),
          onPressed: () =>
              Navigator.pop(context, (replacement: null, remove: true)),
          child: const Text('撤销该行修订'),
        ),
      if (widget.next != null)
        OutlinedButton(
          onPressed: () =>
              Navigator.pop(context, (replacement: null, remove: false)),
          child: const Text('与下一行接句'),
        ),
      FilledButton(onPressed: _submit, child: const Text('加入修订')),
    ],
  );
}
