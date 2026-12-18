part of 'outline_workspace.dart';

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
