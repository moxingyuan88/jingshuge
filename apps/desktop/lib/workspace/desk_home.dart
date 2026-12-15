import 'dart:async';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import 'book_inspection.dart';
import 'book_inspection_panel.dart';
import 'desk_theme.dart';
import 'review_flow.dart';

const _bookTypes = XTypeGroup(
  label: '书籍文件',
  extensions: <String>['txt', 'epub', 'docx'],
);

class DeskHome extends StatefulWidget {
  const DeskHome({
    super.key,
    this.engineConnected = false,
    this.bookPicker,
    this.inspectionService,
  });

  final bool engineConnected;
  final BookPicker? bookPicker;
  final BookInspectionService? inspectionService;

  @override
  State<DeskHome> createState() => _DeskHomeState();
}

class _DeskHomeState extends State<DeskHome> {
  XFile? _book;
  bool _isDragging = false;
  bool _isChoosingFile = false;
  int _inspectionRequest = 0;
  BookInspectionState _inspection = const BookInspectionState.idle();

  Future<void> _chooseBook() async {
    if (_isChoosingFile) return;
    setState(() => _isChoosingFile = true);
    XFile? selected;
    try {
      selected = widget.bookPicker == null
          ? await openFile(acceptedTypeGroups: <XTypeGroup>[_bookTypes])
          : await widget.bookPicker!();
    } on Exception {
      if (mounted) _showNotice('打开文件时遇到问题，请稍后重试。');
    } finally {
      if (mounted) setState(() => _isChoosingFile = false);
    }
    if (mounted && selected != null) await _acceptBook(selected);
  }

  Future<void> _acceptBook(XFile selected) async {
    if (!_isSupported(selected.name)) {
      _showNotice('暂时支持 TXT、EPUB 和 DOCX 文件。');
      return;
    }

    final request = ++_inspectionRequest;
    final service = widget.inspectionService;
    setState(() {
      _book = selected;
      _inspection = service == null
          ? BookInspectionState.notice(
              BookInspectionStatus.unavailable,
              widget.engineConnected
                  ? '书稿解析接口尚未接入，书稿已保留在当前案卷。'
                  : 'Rust 引擎尚未连接，书稿解析暂不可用。',
            )
          : const BookInspectionState.loading();
    });
    if (service == null) return;

    try {
      final result = await service(selected.path);
      if (!mounted || request != _inspectionRequest) return;
      setState(() => _inspection = BookInspectionState.ready(result));
    } on Object catch (error, stackTrace) {
      if (!mounted || request != _inspectionRequest) return;
      debugPrint('Book inspection failed: $error\n$stackTrace');
      setState(() {
        _inspection = BookInspectionState.failed(
          error is BookInspectionException
              ? error.message
              : '书稿解析未完成。请检查文件是否可读取，然后重新选择书稿。',
        );
      });
    }
  }

  bool _isSupported(String name) {
    final extension = name.split('.').last.toLowerCase();
    return const <String>{'txt', 'epub', 'docx'}.contains(extension);
  }

  void _onDropDone(DropDoneDetails details) {
    setState(() => _isDragging = false);
    final files = details.files
        .where((file) => _isSupported(file.name))
        .toList();
    if (files.isEmpty) {
      _showNotice('请拖入 TXT、EPUB 或 DOCX 书籍文件。');
      return;
    }
    if (details.files.length > 1) {
      _showNotice('桌面工作台一次处理一本书，已选取第一本支持的文件。');
    }
    unawaited(_acceptBook(files.first));
  }

  void _showNotice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final book = _book;
    final result = _inspection.inspection;
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final short = constraints.maxHeight < 650;
          final narrow = constraints.maxWidth < 580;
          final margin = narrow
              ? 12.0
              : (constraints.maxWidth * .045).clamp(22.0, 64.0);
          if (constraints.maxWidth < 295 || constraints.maxHeight < 355) {
            return const Center(child: Text('请放大窗口以使用净书阁。'));
          }
          return Column(
            children: [
              _TopBar(
                margin: margin,
                short: short,
                narrow: narrow,
                connected: widget.engineConnected,
                reading: book != null,
              ),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: margin,
                    vertical: short ? 8 : 18,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1320),
                      child: DropTarget(
                        onDragEntered: (_) =>
                            setState(() => _isDragging = true),
                        onDragExited: (_) =>
                            setState(() => _isDragging = false),
                        onDragDone: _onDropDone,
                        child: book == null
                            ? _Welcome(
                                dragging: _isDragging,
                                choosing: _isChoosingFile,
                                onChoose: _chooseBook,
                              )
                            : Column(
                                children: [
                                  _SelectedBookBar(
                                    name: book.name,
                                    result: result,
                                    dragging: _isDragging,
                                    onChoose: _isChoosingFile
                                        ? null
                                        : _chooseBook,
                                    onReview: result == null
                                        ? null
                                        : () async {
                                            await showReviewFlow(
                                              context,
                                              book.path,
                                              result.fingerprint,
                                            );
                                          },
                                  ),
                                  SizedBox(height: short ? 8 : 16),
                                  Expanded(
                                    child: BookInspectionPanel(
                                      key: ObjectKey(_inspection),
                                      state: _inspection,
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

const _slogan = '去芜存菁，净字成书';

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.margin,
    required this.short,
    required this.narrow,
    required this.connected,
    required this.reading,
  });

  final double margin;
  final bool short;
  final bool narrow;
  final bool connected;
  final bool reading;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: short ? 56 : 76,
      padding: EdgeInsets.symmetric(horizontal: margin),
      decoration: const BoxDecoration(
        color: DeskColors.paperLight,
        border: Border(bottom: BorderSide(color: DeskColors.line)),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1320),
          child: Row(
            children: [
              const _BrandMark(),
              if (reading && !narrow) ...[
                const SizedBox(width: 24),
                Container(height: 24, width: 1, color: DeskColors.line),
                const SizedBox(width: 24),
                const Text(
                  _slogan,
                  style: TextStyle(
                    fontFamily: 'KaiTi',
                    fontSize: 17,
                    letterSpacing: 1.8,
                    color: DeskColors.inkSoft,
                  ),
                ),
              ],
              const Spacer(),
              Icon(
                Icons.circle,
                size: 7,
                color: connected ? DeskColors.green : DeskColors.gold,
              ),
              const SizedBox(width: 8),
              Text(
                connected ? '本地处理' : '引擎未连接',
                style: const TextStyle(color: DeskColors.inkSoft, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BrandMark extends StatelessWidget {
  const _BrandMark();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: DeskColors.ink,
            borderRadius: BorderRadius.circular(13),
          ),
          child: const Icon(
            Icons.menu_book_rounded,
            color: DeskColors.paper,
            size: 22,
          ),
        ),
        const SizedBox(width: 12),
        const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              '净书阁',
              style: TextStyle(
                color: DeskColors.ink,
                fontSize: 19,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.5,
                fontFamily: 'KaiTi',
              ),
            ),
            SizedBox(height: 1),
            Text(
              'JING SHU GE',
              style: TextStyle(
                color: DeskColors.gold,
                fontSize: 8,
                letterSpacing: 2.1,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _SelectedBookBar extends StatelessWidget {
  const _SelectedBookBar({
    required this.name,
    required this.result,
    required this.dragging,
    required this.onChoose,
    required this.onReview,
  });

  final String name;
  final BookInspection? result;
  final bool dragging;
  final VoidCallback? onChoose;
  final VoidCallback? onReview;

  @override
  Widget build(BuildContext context) {
    final report = result;
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < 550;
        final info = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Tooltip(
              message: name,
              child: Text(
                dragging ? '松开鼠标，更换书稿' : name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'KaiTi',
                  fontWeight: FontWeight.w700,
                  color: DeskColors.ink,
                  fontSize: narrow ? 19 : 23,
                ),
              ),
            ),
            if (report != null)
              Text(
                '${report.encoding}   ·   ${report.characterCount} 字符   ·   ${report.lineCount} 行',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: DeskColors.inkSoft, fontSize: 12),
              ),
          ],
        );
        final actions = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            OutlinedButton.icon(
              onPressed: onChoose,
              style: OutlinedButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: EdgeInsets.symmetric(
                  horizontal: narrow ? 10 : 16,
                  vertical: 12,
                ),
              ),
              icon: const Icon(Icons.swap_horiz_rounded, size: 18),
              label: const Text('更换书稿'),
            ),
            if (onReview != null) ...[
              const SizedBox(width: 10),
              FilledButton.icon(
                onPressed: onReview,
                style: FilledButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: EdgeInsets.symmetric(
                    horizontal: narrow ? 10 : 16,
                    vertical: 12,
                  ),
                ),
                icon: const Icon(Icons.auto_fix_high_rounded, size: 17),
                label: const Text('清理与导出'),
              ),
            ],
          ],
        );
        return ColoredBox(
          color: dragging ? DeskColors.redSoft : Colors.transparent,
          child: narrow
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    info,
                    const SizedBox(height: 6),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FittedBox(fit: BoxFit.scaleDown, child: actions),
                    ),
                  ],
                )
              : Row(
                  children: [
                    const Icon(
                      Icons.menu_book_rounded,
                      color: DeskColors.red,
                      size: 28,
                    ),
                    const SizedBox(width: 14),
                    Expanded(child: info),
                    const SizedBox(width: 12),
                    actions,
                  ],
                ),
        );
      },
    );
  }
}

class _Welcome extends StatelessWidget {
  const _Welcome({
    required this.dragging,
    required this.choosing,
    required this.onChoose,
  });

  final bool dragging;
  final bool choosing;
  final VoidCallback onChoose;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 820;
        final short = constraints.maxHeight < 470;
        final tiny = constraints.maxHeight < 350;
        final introduction = Column(
          crossAxisAlignment: wide
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                _slogan,
                maxLines: 1,
                style: TextStyle(
                  fontFamily: 'KaiTi',
                  color: DeskColors.ink,
                  fontSize: wide ? 44 : 32,
                  height: 1.35,
                  fontWeight: FontWeight.bold,
                  letterSpacing: wide ? 1.8 : 1,
                ),
              ),
            ),
            if (!short) ...[
              const SizedBox(height: 12),
              const Text(
                '导入书稿，核对卷章，再预览清理结果。',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: DeskColors.inkSoft, fontSize: 14),
              ),
            ],
          ],
        );
        final drop = AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          decoration: BoxDecoration(
            color: dragging ? DeskColors.redSoft : DeskColors.surface,
            border: Border.all(
              color: dragging ? DeskColors.red : DeskColors.line,
            ),
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: DeskColors.ink.withValues(alpha: .04),
                blurRadius: 26,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          padding: const EdgeInsets.all(12),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!tiny) ...[
                  Container(
                    width: short ? 52 : 72,
                    height: short ? 52 : 72,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: DeskColors.redSoft,
                    ),
                    child: const Icon(
                      Icons.file_upload_outlined,
                      color: DeskColors.red,
                      size: 30,
                    ),
                  ),
                  SizedBox(height: short ? 10 : 20),
                ],
                Text(
                  dragging ? '松开鼠标，导入书稿' : '将书稿轻放于此',
                  style: const TextStyle(
                    fontFamily: 'KaiTi',
                    color: DeskColors.ink,
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                SizedBox(height: short ? 6 : 10),
                const Text(
                  'TXT、EPUB、DOCX    ·    单本处理',
                  style: TextStyle(fontSize: 12, color: DeskColors.inkSoft),
                ),
                SizedBox(height: short ? 12 : 24),
                FilledButton.icon(
                  onPressed: choosing ? null : onChoose,
                  icon: const Icon(Icons.folder_open_outlined, size: 18),
                  label: Text(choosing ? '正在打开…' : '选择书籍文件'),
                ),
              ],
            ),
          ),
        );
        final steps = const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Step('01', '导入书稿', '识别文字编码，提取文档内容。'),
            _Step('02', '核对目录', '查看卷章划分，搜索标题与章号。'),
            _Step('03', '清理与导出', '核对清理结果，另存整理后的书稿。'),
          ],
        );
        return Center(
          child: SizedBox(
            width: wide ? 1090 : 600,
            height: wide ? 490 : 540,
            child: Column(
              children: [
                Expanded(
                  child: wide
                      ? Row(
                          children: [
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  introduction,
                                  if (!short) ...[
                                    const SizedBox(height: 35),
                                    steps,
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 44),
                            Expanded(child: drop),
                          ],
                        )
                      : Column(
                          children: [
                            introduction,
                            SizedBox(height: short ? 12 : 26),
                            Expanded(child: drop),
                          ],
                        ),
                ),
                if (!tiny) ...[
                  SizedBox(height: short ? 14 : 24),
                  const _FooterNote(),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Step extends StatelessWidget {
  const _Step(this.number, this.title, this.note);
  final String number;
  final String title;
  final String note;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      children: [
        Text(
          number,
          style: const TextStyle(
            fontSize: 14,
            color: DeskColors.red,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(width: 14),
        SizedBox(
          width: 80,
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 15,
              color: DeskColors.ink,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Text(
            note,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12),
          ),
        ),
      ],
    ),
  );
}

class _FooterNote extends StatelessWidget {
  const _FooterNote();

  @override
  Widget build(BuildContext context) {
    return const Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        Icon(Icons.shield_outlined, color: DeskColors.inkSoft, size: 14),
        SizedBox(width: 7),
        Flexible(
          child: Text(
            '书稿仅在本机解析，不会上传或改写原文件。',
            style: TextStyle(color: DeskColors.inkSoft, fontSize: 10),
          ),
        ),
      ],
    );
  }
}
