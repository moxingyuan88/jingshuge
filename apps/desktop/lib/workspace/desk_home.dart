import 'dart:async';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import 'book_inspection.dart';
import 'book_inspection_panel.dart';
import 'desk_theme.dart';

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
  int _selectedNavigation = 0;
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
    final isTxt = selected.name.toLowerCase().endsWith('.txt');
    setState(() {
      _book = selected;
      _inspection = !isTxt
          ? const BookInspectionState.notice(
              BookInspectionStatus.unsupported,
              '当前仅开放 TXT 分章与候选诊断。EPUB、DOCX 的解析将在后续阶段接入。',
            )
          : service == null
          ? BookInspectionState.notice(
              BookInspectionStatus.unavailable,
              widget.engineConnected
                  ? '书稿解析接口尚未接入，书稿已保留在当前案卷。'
                  : 'Rust 引擎尚未连接，书稿解析暂不可用。',
            )
          : const BookInspectionState.loading();
    });
    if (!isTxt || service == null) return;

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
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final showRail = constraints.maxWidth >= 1040;
          return Row(
            children: <Widget>[
              if (showRail)
                _NavigationRail(
                  selectedIndex: _selectedNavigation,
                  onSelect: (index) {
                    setState(() => _selectedNavigation = index);
                    if (index != 0) {
                      _showNotice('这一部分会在后续阶段逐步开放。');
                    }
                  },
                ),
              Expanded(
                child: Column(
                  children: <Widget>[
                    _TopBar(compact: !showRail),
                    Expanded(
                      child: _MainContent(
                        book: _book,
                        engineConnected: widget.engineConnected,
                        isDragging: _isDragging,
                        isChoosingFile: _isChoosingFile,
                        inspection: _inspection,
                        onChooseBook: _chooseBook,
                        onDragChanged: (value) =>
                            setState(() => _isDragging = value),
                        onDropDone: _onDropDone,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _NavigationRail extends StatelessWidget {
  const _NavigationRail({required this.selectedIndex, required this.onSelect});

  final int selectedIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 224,
      color: DeskColors.paperLight,
      padding: const EdgeInsets.fromLTRB(22, 26, 16, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const _BrandMark(),
          const SizedBox(height: 42),
          const Padding(
            padding: EdgeInsets.only(left: 12, bottom: 12),
            child: Text(
              '书房',
              style: TextStyle(
                color: DeskColors.inkSoft,
                fontSize: 11,
                letterSpacing: 2,
              ),
            ),
          ),
          _NavItem(
            icon: Icons.auto_stories_rounded,
            label: '案卷总览',
            selected: selectedIndex == 0,
            onTap: () => onSelect(0),
          ),
          const SizedBox(height: 6),
          _NavItem(
            icon: Icons.tune_rounded,
            label: '清理规矩',
            selected: selectedIndex == 1,
            onTap: () => onSelect(1),
          ),
          const SizedBox(height: 6),
          _NavItem(
            icon: Icons.history_rounded,
            label: '处理记录',
            selected: selectedIndex == 2,
            onTap: () => onSelect(2),
          ),
          const Spacer(),
          Container(height: 1, color: DeskColors.line),
          const SizedBox(height: 16),
          _NavItem(
            icon: Icons.settings_outlined,
            label: '偏好设置',
            selected: selectedIndex == 3,
            onTap: () => onSelect(3),
          ),
          const SizedBox(height: 18),
          const Padding(
            padding: EdgeInsets.only(left: 12),
            child: Text(
              '桌面版 · 分章预览',
              style: TextStyle(color: DeskColors.inkSoft, fontSize: 11),
            ),
          ),
        ],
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

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? const Color(0xFFE9E8DC) : Colors.transparent,
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            children: <Widget>[
              Icon(
                icon,
                size: 18,
                color: selected ? DeskColors.red : DeskColors.inkSoft,
              ),
              const SizedBox(width: 12),
              Text(
                label,
                style: TextStyle(
                  color: selected ? DeskColors.ink : DeskColors.inkSoft,
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 78,
      padding: EdgeInsets.symmetric(horizontal: compact ? 22 : 42),
      decoration: const BoxDecoration(
        color: DeskColors.paper,
        border: Border(bottom: BorderSide(color: DeskColors.line, width: 0.8)),
      ),
      child: Row(
        children: <Widget>[
          if (compact) ...<Widget>[
            const Icon(
              Icons.menu_book_rounded,
              color: DeskColors.red,
              size: 19,
            ),
            const SizedBox(width: 10),
            const Text(
              '净书阁',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                fontFamily: 'KaiTi',
              ),
            ),
          ] else ...<Widget>[
            const Text(
              '书房  /  案卷总览',
              style: TextStyle(
                color: DeskColors.inkSoft,
                fontSize: 12,
                letterSpacing: 0.5,
              ),
            ),
          ],
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: DeskColors.paperLight,
              borderRadius: BorderRadius.circular(30),
              border: Border.all(color: DeskColors.line),
            ),
            child: const Row(
              children: <Widget>[
                Icon(Icons.circle, color: DeskColors.gold, size: 7),
                SizedBox(width: 8),
                Text(
                  '本地处理',
                  style: TextStyle(color: DeskColors.inkSoft, fontSize: 11),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: DeskColors.surface,
              shape: BoxShape.circle,
              border: Border.all(color: DeskColors.line),
            ),
            child: const Icon(
              Icons.person_outline_rounded,
              color: DeskColors.inkSoft,
              size: 18,
            ),
          ),
        ],
      ),
    );
  }
}

class _MainContent extends StatelessWidget {
  const _MainContent({
    required this.book,
    required this.engineConnected,
    required this.isDragging,
    required this.isChoosingFile,
    required this.inspection,
    required this.onChooseBook,
    required this.onDragChanged,
    required this.onDropDone,
  });

  final XFile? book;
  final bool engineConnected;
  final bool isDragging;
  final bool isChoosingFile;
  final BookInspectionState inspection;
  final VoidCallback onChooseBook;
  final ValueChanged<bool> onDragChanged;
  final OnDragDoneCallback onDropDone;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 740;
        final ready = inspection.inspection?.outline != null;
        return SingleChildScrollView(
          key: ValueKey(ready),
          padding: EdgeInsets.fromLTRB(
            compact ? 20 : 42,
            30,
            compact ? 20 : 42,
            40,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1240),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (ready)
                    DropTarget(
                      onDragEntered: (_) => onDragChanged(true),
                      onDragExited: (_) => onDragChanged(false),
                      onDragDone: onDropDone,
                      child: _SelectedBookBar(
                        name: book!.name,
                        inspection: inspection.inspection!,
                        dragging: isDragging,
                        onChooseBook: isChoosingFile ? null : onChooseBook,
                      ),
                    )
                  else ...<Widget>[
                    _WelcomeBanner(compact: compact),
                    const SizedBox(height: 30),
                    _ProcessLine(compact: compact),
                    const SizedBox(height: 24),
                    if (compact) ...<Widget>[
                      _ImportPanel(
                        book: book,
                        isDragging: isDragging,
                        isChoosingFile: isChoosingFile,
                        onChooseBook: onChooseBook,
                        onDragChanged: onDragChanged,
                        onDropDone: onDropDone,
                      ),
                      const SizedBox(height: 18),
                      _AsidePanel(
                        book: book,
                        engineConnected: engineConnected,
                        inspection: inspection,
                      ),
                    ] else ...<Widget>[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Expanded(
                            flex: 7,
                            child: _ImportPanel(
                              book: book,
                              isDragging: isDragging,
                              isChoosingFile: isChoosingFile,
                              onChooseBook: onChooseBook,
                              onDragChanged: onDragChanged,
                              onDropDone: onDropDone,
                            ),
                          ),
                          const SizedBox(width: 18),
                          Expanded(
                            flex: 4,
                            child: _AsidePanel(
                              book: book,
                              engineConnected: engineConnected,
                              inspection: inspection,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                  if (book != null) ...<Widget>[
                    const SizedBox(height: 20),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 260),
                      child: BookInspectionPanel(
                        key: ObjectKey(inspection),
                        state: inspection,
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  const _FooterNote(),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SelectedBookBar extends StatelessWidget {
  const _SelectedBookBar({
    required this.name,
    required this.inspection,
    required this.dragging,
    required this.onChooseBook,
  });

  final String name;
  final BookInspection inspection;
  final bool dragging;
  final VoidCallback? onChooseBook;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      decoration: BoxDecoration(
        color: dragging ? DeskColors.redSoft : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: <Widget>[
          if (MediaQuery.sizeOf(context).width >= 510) ...<Widget>[
            Container(
              width: 50,
              height: 58,
              decoration: BoxDecoration(
                color: DeskColors.ink,
                borderRadius: BorderRadius.circular(9),
              ),
              child: const Icon(
                Icons.menu_book_rounded,
                color: DeskColors.paper,
              ),
            ),
            const SizedBox(width: 16),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Tooltip(
                  message: name,
                  child: Text(
                    dragging ? '松开鼠标，更换书稿' : name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'KaiTi',
                      fontWeight: FontWeight.w700,
                      color: DeskColors.ink,
                      fontSize: 23,
                    ),
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  '${inspection.encoding}   ·   ${inspection.characterCount} 字符   ·   ${inspection.lineCount} 行',
                  style: const TextStyle(
                    color: DeskColors.inkSoft,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          OutlinedButton.icon(
            onPressed: onChooseBook,
            icon: const Icon(Icons.swap_horiz_rounded, size: 18),
            label: const Text('更换书稿'),
          ),
        ],
      ),
    );
  }
}

class _WelcomeBanner extends StatelessWidget {
  const _WelcomeBanner({required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                '一册一案，慢工细理',
                style: TextStyle(
                  color: DeskColors.red,
                  fontSize: 11,
                  letterSpacing: 2.2,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 9),
              Text(
                '让文字，归于清朗。',
                style: TextStyle(
                  color: DeskColors.ink,
                  fontFamily: 'KaiTi',
                  fontSize: compact ? 27 : 33,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.5,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                '从一本书开始，整理章节、卷次与杂乱字句。',
                style: TextStyle(color: DeskColors.inkSoft, fontSize: 13),
              ),
            ],
          ),
        ),
        if (!compact) const SizedBox(width: 24),
        if (!compact) const _SealDecoration(),
      ],
    );
  }
}

class _SealDecoration extends StatelessWidget {
  const _SealDecoration();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 94,
      height: 94,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: DeskColors.line, width: 1.2),
      ),
      child: Center(
        child: Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: DeskColors.gold.withValues(alpha: 0.65),
              width: 1,
            ),
          ),
          child: const Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Text(
                '净',
                style: TextStyle(
                  color: DeskColors.red,
                  fontFamily: 'KaiTi',
                  fontSize: 25,
                  height: 1.1,
                ),
              ),
              Text(
                '字 · 归 真',
                style: TextStyle(
                  color: DeskColors.gold,
                  fontSize: 7,
                  letterSpacing: 1.3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProcessLine extends StatelessWidget {
  const _ProcessLine({required this.compact});

  final bool compact;
  static const _steps = <String>['导入', '识别', '分章', '校阅', '分卷', '导出'];

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 12 : 24,
        vertical: 18,
      ),
      decoration: BoxDecoration(
        color: DeskColors.paperLight.withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: DeskColors.line),
      ),
      child: Row(
        children: <Widget>[
          for (var index = 0; index < _steps.length; index++) ...<Widget>[
            Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 260),
                    width: compact ? 23 : 26,
                    height: compact ? 23 : 26,
                    decoration: BoxDecoration(
                      color: index == 0 ? DeskColors.ink : Colors.transparent,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: index == 0 ? DeskColors.ink : DeskColors.line,
                      ),
                    ),
                    child: Center(
                      child: Text(
                        '${index + 1}',
                        style: TextStyle(
                          color: index == 0
                              ? DeskColors.paperLight
                              : DeskColors.inkSoft,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  if (!compact) ...<Widget>[
                    const SizedBox(width: 8),
                    Text(
                      _steps[index],
                      style: TextStyle(
                        color: index == 0 ? DeskColors.ink : DeskColors.inkSoft,
                        fontSize: 12,
                        fontWeight: index == 0
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (index < _steps.length - 1)
              Container(
                width: compact ? 10 : 24,
                height: 1,
                color: DeskColors.line,
              ),
          ],
        ],
      ),
    );
  }
}

class _ImportPanel extends StatelessWidget {
  const _ImportPanel({
    required this.book,
    required this.isDragging,
    required this.isChoosingFile,
    required this.onChooseBook,
    required this.onDragChanged,
    required this.onDropDone,
  });

  final XFile? book;
  final bool isDragging;
  final bool isChoosingFile;
  final VoidCallback onChooseBook;
  final ValueChanged<bool> onDragChanged;
  final OnDragDoneCallback onDropDone;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: DeskColors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: DeskColors.line),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: DeskColors.ink.withValues(alpha: 0.035),
            blurRadius: 26,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '开一卷新书',
                      style: TextStyle(
                        color: DeskColors.ink,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        fontFamily: 'KaiTi',
                        letterSpacing: 0.8,
                      ),
                    ),
                    SizedBox(height: 5),
                    Text(
                      '选择一份书稿，放入当前案卷。',
                      style: TextStyle(color: DeskColors.inkSoft, fontSize: 12),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: DeskColors.redSoft,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Text(
                  '单本处理',
                  style: TextStyle(
                    color: DeskColors.red,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          DropTarget(
            onDragEntered: (_) => onDragChanged(true),
            onDragExited: (_) => onDragChanged(false),
            onDragDone: onDropDone,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 23),
              decoration: BoxDecoration(
                color: isDragging
                    ? const Color(0xFFF1EADC)
                    : DeskColors.paperLight,
                borderRadius: BorderRadius.circular(17),
                border: Border.all(
                  color: isDragging ? DeskColors.gold : DeskColors.line,
                  width: isDragging ? 1.6 : 1,
                  style: BorderStyle.solid,
                ),
              ),
              child: Column(
                children: <Widget>[
                  Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      color: DeskColors.surface,
                      shape: BoxShape.circle,
                      border: Border.all(color: DeskColors.line),
                    ),
                    child: Icon(
                      book == null
                          ? Icons.file_upload_outlined
                          : Icons.description_outlined,
                      color: DeskColors.red,
                      size: 25,
                    ),
                  ),
                  const SizedBox(height: 13),
                  Text(
                    book == null ? '将书稿轻放于此' : '书稿已收入案卷',
                    style: const TextStyle(
                      color: DeskColors.ink,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    book == null ? '也可以从电脑中选择一本书' : book!.name,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: DeskColors.inkSoft,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 17),
                  if (book == null)
                    FilledButton.icon(
                      onPressed: isChoosingFile ? null : onChooseBook,
                      icon: isChoosingFile
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: DeskColors.paperLight,
                              ),
                            )
                          : const Icon(Icons.folder_open_outlined, size: 17),
                      label: Text(isChoosingFile ? '正在打开…' : '选择书籍文件'),
                    )
                  else
                    OutlinedButton.icon(
                      onPressed: onChooseBook,
                      icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                      label: const Text('更换书稿'),
                    ),
                  const SizedBox(height: 12),
                  const Text(
                    '可选择 TXT、EPUB、DOCX    ·    目前仅解析 TXT',
                    style: TextStyle(color: DeskColors.inkSoft, fontSize: 10),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          const Row(
            children: <Widget>[
              Icon(
                Icons.info_outline_rounded,
                color: DeskColors.gold,
                size: 17,
              ),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  '导入 TXT 后自动分章、分卷，可切换查看候选诊断。',
                  style: TextStyle(color: DeskColors.inkSoft, fontSize: 11),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AsidePanel extends StatelessWidget {
  const _AsidePanel({
    required this.book,
    required this.engineConnected,
    required this.inspection,
  });

  final XFile? book;
  final bool engineConnected;
  final BookInspectionState inspection;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(21),
          decoration: BoxDecoration(
            color: const Color(0xFFECE8DA),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: DeskColors.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Row(
                children: <Widget>[
                  Icon(
                    Icons.bookmark_border_rounded,
                    color: DeskColors.red,
                    size: 18,
                  ),
                  SizedBox(width: 8),
                  Text(
                    '案卷札记',
                    style: TextStyle(
                      color: DeskColors.ink,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      fontFamily: 'KaiTi',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _FactLine(label: '当前稿件', value: book?.name ?? '尚未选择'),
              const SizedBox(height: 13),
              _FactLine(
                label: '引擎状态',
                value: engineConnected ? 'Rust 内核在线' : '尚未连接',
              ),
              const SizedBox(height: 13),
              _FactLine(
                label: '书稿解析',
                value: switch (inspection.status) {
                  BookInspectionStatus.idle => '等待书稿导入',
                  BookInspectionStatus.loading => '正在识别章节',
                  BookInspectionStatus.ready => '候选检测完成',
                  BookInspectionStatus.unsupported => '该格式尚未开放',
                  BookInspectionStatus.unavailable => '暂不可用',
                  BookInspectionStatus.failed => '检测未完成',
                },
              ),
              const SizedBox(height: 18),
              Container(height: 1, color: DeskColors.line),
              const SizedBox(height: 14),
              Text(
                book == null
                    ? '书稿就绪后，将从章节识别开始。每一步都可回看、可复核。'
                    : '卷章目录按整本上下文生成。候选诊断可用于复核单行标题规则。',
                style: const TextStyle(
                  color: DeskColors.inkSoft,
                  fontSize: 11,
                  height: 1.8,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: DeskColors.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: DeskColors.line),
          ),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '本阶段',
                style: TextStyle(
                  color: DeskColors.ink,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              SizedBox(height: 12),
              _MilestoneLine(icon: Icons.check_circle, text: '桌面工作区与书籍导入'),
              SizedBox(height: 9),
              _MilestoneLine(icon: Icons.check_circle, text: 'TXT 分章、分卷与目录预览'),
              SizedBox(height: 9),
              _MilestoneLine(icon: Icons.circle_outlined, text: '校阅、清理与导出'),
            ],
          ),
        ),
      ],
    );
  }
}

class _FactLine extends StatelessWidget {
  const _FactLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(
          width: 66,
          child: Text(
            label,
            style: const TextStyle(color: DeskColors.inkSoft, fontSize: 11),
          ),
        ),
        Expanded(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: DeskColors.ink,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _MilestoneLine extends StatelessWidget {
  const _MilestoneLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final color = icon == Icons.check_circle
        ? DeskColors.green
        : DeskColors.gold;
    return Row(
      children: <Widget>[
        Icon(icon, color: color, size: 15),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(color: DeskColors.inkSoft, fontSize: 10.5),
          ),
        ),
      ],
    );
  }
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
