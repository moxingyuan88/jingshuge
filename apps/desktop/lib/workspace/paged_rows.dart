import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'desk_theme.dart';

/// Fits whole rows inside a bounded pane. The anchor is an item index, so the
/// same result stays visible when the window changes height or width.
class PagedRows extends StatelessWidget {
  const PagedRows({
    super.key,
    required this.label,
    required this.anchor,
    required this.onAnchorChanged,
    required this.count,
    required this.rowHeight,
    required this.itemBuilder,
  });

  final String label;
  final int anchor;
  final ValueChanged<int> onAnchorChanged;
  final int count;
  final double rowHeight;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) {
    if (count == 0) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        const controls = 40.0;
        final height = constraints.maxHeight;
        final paged = count * rowHeight > height;
        final size = paged
            ? math.max(1, ((height - controls) / rowHeight).floor())
            : count;
        final page = anchor.clamp(0, count - 1) ~/ size;
        final pages = (count + size - 1) ~/ size;
        final start = page * size;
        final end = math.min(start + size, count);
        if (height < rowHeight + (pages > 1 ? controls : 0)) {
          return const Center(
            child: Text(
              '请拉高窗口以显示内容。',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = start; i < end; i++)
              SizedBox(height: rowHeight, child: itemBuilder(context, i)),
            if (pages > 1) ...[
              const Spacer(),
              SizedBox(
                height: controls,
                child: _Pager(
                  label: label,
                  page: page,
                  pages: pages,
                  onSelect: (p) => onAnchorChanged(p * size),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _Pager extends StatelessWidget {
  const _Pager({
    required this.label,
    required this.page,
    required this.pages,
    required this.onSelect,
  });

  final String label;
  final int page;
  final int pages;
  final ValueChanged<int> onSelect;

  Future<void> _jump(BuildContext context) async {
    final selected = await showDialog<int>(
      context: context,
      builder: (_) => _PageDialog(label: label, pages: pages),
    );
    if (context.mounted && selected != null) onSelect(selected - 1);
  }

  @override
  Widget build(BuildContext context) {
    Widget button(String tooltip, IconData icon, int target) => IconButton(
      tooltip: '$label$tooltip',
      style: IconButton.styleFrom(
        minimumSize: const Size.square(30),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.all(4),
        foregroundColor: DeskColors.ink,
      ),
      onPressed: target < 0 || target >= pages || target == page
          ? null
          : () => onSelect(target),
      icon: Icon(icon, size: 18),
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        button('首页', Icons.first_page_rounded, 0),
        button('上一页', Icons.chevron_left_rounded, page - 1),
        Flexible(
          child: Tooltip(
            message: '$label跳页',
            child: TextButton(
              onPressed: () => _jump(context),
              style: TextButton.styleFrom(
                minimumSize: const Size(56, 30),
                padding: const EdgeInsets.symmetric(horizontal: 5),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: TextStyle(
                  fontFamily: Theme.of(context).textTheme.bodyLarge?.fontFamily,
                  fontSize: 12,
                ),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('${page + 1} / $pages'),
              ),
            ),
          ),
        ),
        button('下一页', Icons.chevron_right_rounded, page + 1),
        button('末页', Icons.last_page_rounded, pages - 1),
      ],
    );
  }
}

class _PageDialog extends StatefulWidget {
  const _PageDialog({required this.label, required this.pages});

  final String label;
  final int pages;

  @override
  State<_PageDialog> createState() => _PageDialogState();
}

class _PageDialogState extends State<_PageDialog> {
  int? _page;

  @override
  Widget build(BuildContext context) {
    final valid = _page != null && _page! > 0 && _page! <= widget.pages;
    void submit() {
      if (valid) Navigator.pop(context, _page);
    }

    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      child: SizedBox(
        width: 300,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '跳转至${widget.label}页码',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: DeskColors.ink,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                autofocus: true,
                keyboardType: TextInputType.number,
                onChanged: (value) =>
                    setState(() => _page = int.tryParse(value.trim())),
                onSubmitted: (_) => submit(),
                decoration: InputDecoration(
                  hintText: '请输入 1 至 ${widget.pages}',
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: valid ? submit : null,
                    child: const Text('跳转'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
