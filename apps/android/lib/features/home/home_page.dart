import 'package:material_ui/material_ui.dart';

import '../../app/app_theme.dart';
import '../../core/engine/book_layout.dart';
import '../../core/engine/book_metadata.dart';
import '../../core/engine/cover_image.dart';
import '../../core/engine/engine_gateway.dart';
import '../../core/engine/export_options.dart';
import '../../core/files/book_picker.dart';
import '../../core/platform/app_platform.dart';
import 'cover_controller.dart';
import 'home_controller.dart';
import 'home_layout.dart';
import 'manual_revision_controller.dart';
import 'session_controller.dart';
import 'settings_page.dart';
import 'widgets/book_metadata_card.dart';
import 'widgets/cover_card.dart';
import 'widgets/epub_export_card.dart';
import 'widgets/layout_card.dart';
import 'widgets/manual_revision_card.dart';
import 'widgets/outline_card.dart';
import 'widgets/probe_card.dart';
import 'widgets/review_card.dart';
import 'workflow_module.dart';

/// Compact home page used by the Android base framework.
class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.platform,
    this.engine,
    this.pickBook,
    this.pickCover,
    this.themeStyle = AppThemeStyle.ochre,
    this.onThemeStyleChanged,
  });

  final AppPlatform platform;
  final EngineGateway? engine;
  final BookPicker? pickBook;
  final CoverPicker? pickCover;
  final AppThemeStyle themeStyle;
  final ValueChanged<AppThemeStyle>? onThemeStyleChanged;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final EngineGateway _engine;
  late final HomeController _controller;
  late final ManualRevisionController _manual;
  late final CoverController _cover;
  late final SessionController _session;
  late final Listenable _listenable;
  late final Listenable _saveListenable;
  final _titleController = TextEditingController();
  final _authorController = TextEditingController();
  BookMetadataInput _metadata = const BookMetadataInput();
  BookLayoutInput _layout = const BookLayoutInput();
  String? _metadataSource;
  int _draftGeneration = 0;
  int _currentPage = 0;
  final PageController _pageController = PageController();

  static const _workflowLabels = <String>['文件', '清理', '书籍', '排版'];
  static const _workflowTitles = <String>['选择文件', '清理正文', '书籍信息', '排版与导出'];
  static const _workflowDescriptions = <String>[
    '导入 TXT、EPUB 或 DOCX，并查看卷章识别结果。',
    '逐条复核清理建议，必要时手工修改。',
    '整理书名、作者、书目信息和封面。',
    '选择排版方案并保存为 EPUB。',
  ];

  @override
  void initState() {
    super.initState();
    _engine = widget.engine ?? RustEngineGateway(widget.platform);
    _controller = HomeController(
      platform: widget.platform,
      engine: _engine,
      pickBook: widget.pickBook,
    );
    _manual = ManualRevisionController(
      engine: _engine,
      currentBook: () => _controller.probe,
    );
    _cover = CoverController(picker: widget.pickCover);
    _session = SessionController(
      platform: widget.platform,
      engine: _engine,
      home: _controller,
      manual: _manual,
      cover: _cover,
    );
    _listenable = Listenable.merge([_controller, _manual, _cover, _session]);
    _saveListenable = Listenable.merge([_controller, _manual, _cover])
      ..addListener(_scheduleSave);
    _titleController.addListener(_scheduleSave);
    _authorController.addListener(_scheduleSave);
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    await _controller.start();
    await _session.restore();
    final restored = _session.takeRestored();
    if (restored == null) return;
    _metadataSource = _controller.probe?.path;
    _metadata = restored.metadata;
    _layout = restored.layout;
    _draftGeneration++;
    _titleController.text = restored.title;
    _authorController.text = restored.author;
    if (mounted) {
      setState(() {});
      if (_controller.probe != null) _goToPage(1);
    }
    _scheduleSave();
  }

  void _scheduleSave() => _session.scheduleSave(
    title: _titleController.text,
    author: _authorController.text,
    metadata: _metadata,
    layout: _layout,
    template: _cover.template,
  );

  Future<void> _pickAndAnalyze() async {
    await _controller.pickAndProbe();
    final book = _controller.probe;
    if (book == null) return;
    if (_metadataSource != book.path) {
      _metadataSource = book.path;
      _titleController.text = book.suggestedTitle?.trim().isNotEmpty == true
          ? book.suggestedTitle!.trim()
          : book.name.replaceFirst(RegExp(r'\.[^.]+$'), '');
      _authorController.text = book.suggestedAuthor ?? '';
      _manual.clearAll();
      _cover.clear();
    }
    await _controller.loadReview();
    _scheduleSave();
    if (mounted) _goToPage(1);
  }

  Future<void> _export() => _controller.exportEpub(
    ExportOptions(
      title: _titleController.text,
      author: _authorController.text,
      metadata: _metadata,
      layout: _layout,
      coverPng: _cover.cover?.bytes,
      manualRevisions: _manual.revisions,
    ),
  );

  @override
  void dispose() {
    _saveListenable.removeListener(_scheduleSave);
    _titleController.removeListener(_scheduleSave);
    _authorController.removeListener(_scheduleSave);
    _controller.dispose();
    _manual.dispose();
    _cover.dispose();
    _session.dispose();
    _titleController.dispose();
    _authorController.dispose();
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _openSettingsPage() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => AppSettingsPage(
          themeStyle: widget.themeStyle,
          onThemeStyleChanged: widget.onThemeStyleChanged,
          engineReady: _controller.engineReady,
          engineMessage: _controller.engineMessage,
          engineLibrary: _controller.engineLibrary,
          platformId: _controller.platformId,
          storageMessage: _controller.storageMessage,
          privateCopyMessage: _controller.privateCopyMessage,
          sessionRestoring: _session.restoring,
          sessionNotice: _session.notice,
          sessionError: _session.saveError,
        ),
      ),
    );
  }

  void _goToPage(int index) {
    if (index < 0 || index >= _workflowLabels.length) return;
    if (index > 0 && _controller.probe == null) return;
    if (_currentPage != index && mounted) {
      setState(() => _currentPage = index);
    }
    if (!_pageController.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pageController.hasClients) {
          _pageController.jumpToPage(index);
        }
      });
      return;
    }
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  void _onPageChanged(int index) {
    if (!mounted || _currentPage == index) return;
    setState(() => _currentPage = index);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('净书阁'),
        actions: [
          IconButton(
            key: const ValueKey('settings-page'),
            tooltip: '设置',
            onPressed: _openSettingsPage,
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: AnimatedBuilder(
        animation: _listenable,
        builder: (context, _) {
          final media = MediaQuery.of(context);
          final plan = planHomeLayout(
            size: media.size,
            safeInsets: media.padding,
            features: media.displayFeatures,
            hasBook: _controller.probe != null,
          );
          if (plan.secondary != null) {
            return _buildTwoPane(context, media, plan);
          }
          final hasBook = _controller.probe != null;
          return Stack(
            key: const ValueKey('home-pager'),
            children: [
              Padding(
                padding: EdgeInsets.only(bottom: media.padding.bottom + 92),
                child: PageView(
                  key: const ValueKey('home-pages'),
                  controller: _pageController,
                  physics: hasBook
                      ? const PageScrollPhysics()
                      : const NeverScrollableScrollPhysics(),
                  onPageChanged: _onPageChanged,
                  children: [
                    for (var page = 0; page < _workflowLabels.length; page++)
                      _workflowPage(context, media, plan, page),
                  ],
                ),
              ),
              Positioned(
                left: 12,
                right: 12,
                bottom: media.padding.bottom + 12,
                child: _WorkflowDock(
                  key: const ValueKey('workflow-floating-bar'),
                  labels: _workflowLabels,
                  currentPage: _currentPage,
                  enabled: hasBook,
                  onSelect: _goToPage,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildTwoPane(
    BuildContext context,
    MediaQueryData media,
    HomeLayoutPlan plan,
  ) {
    final secondary = plan.secondary!;
    final bottom = media.padding.bottom + 24;
    final gap = secondary.left - (plan.primary.left + plan.primary.width);
    return Row(
      key: const ValueKey('home-two-pane'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: plan.primary.left),
        SizedBox(
          width: plan.primary.width,
          child: ListView(
            padding: EdgeInsets.only(top: 12, bottom: bottom),
            children: _leftCards(context),
          ),
        ),
        SizedBox(width: gap),
        SizedBox(
          width: secondary.width,
          child: ListView(
            padding: EdgeInsets.only(top: 12, bottom: bottom),
            children: _rightCards(context),
          ),
        ),
      ],
    );
  }

  Widget _workflowPage(
    BuildContext context,
    MediaQueryData media,
    HomeLayoutPlan plan,
    int page,
  ) {
    final book = _controller.probe;
    final cards = switch (page) {
      0 => _leftCards(context),
      1 => _cleanupCards(),
      2 => _bookInfoCards(),
      _ => _layoutAndExportCards(),
    };
    final rightPadding =
        (media.size.width - plan.primary.left - plan.primary.width).clamp(
          0.0,
          media.size.width,
        );
    return SingleChildScrollView(
      key: ValueKey<String>('workflow-scroll-$page'),
      padding: EdgeInsets.fromLTRB(
        plan.primary.left,
        14,
        rightPadding,
        media.padding.bottom + 20,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _WorkflowPageHeader(
            title: _workflowTitles[page],
            description: _workflowDescriptions[page],
            bookSummary: book == null
                ? null
                : '${book.name} · ${book.volumeCount} 卷 · ${book.chapterCount} 章',
          ),
          ...cards,
        ],
      ),
    );
  }

  List<Widget> _leftCards(BuildContext context) {
    final book = _controller.probe;
    final hasBook = book != null;
    return [
      WorkflowModule(
        key: const ValueKey('module-manuscript'),
        icon: Icons.folder_open_rounded,
        title: '书稿',
        summary: hasBook
            ? '${book.volumeCount} 卷 · ${book.chapterCount} 章 · ${book.name}'
            : '导入 TXT、EPUB 或 DOCX，查看解析结果',
        status: _controller.probing
            ? '读取中'
            : hasBook
            ? '已载入'
            : '待导入',
        statusColor: _controller.probing || hasBook
            ? Theme.of(context).colorScheme.primary
            : Theme.of(context).colorScheme.onSurfaceVariant,
        children: [
          ProbeCard(
            busy: _controller.probing,
            onPick: _pickAndAnalyze,
            result: book,
            error: _controller.probeError,
          ),
        ],
      ),
      if (book != null)
        WorkflowModule(
          key: const ValueKey('module-outline'),
          icon: Icons.account_tree_outlined,
          title: '章节结构',
          summary: '${book.volumeCount} 卷 · ${book.chapterCount} 章',
          status: book.chapterCount == 0 ? '待整理' : '已识别',
          children: [OutlineCard(book: book)],
        ),
    ];
  }

  List<Widget> _cleanupCards() => [
    WorkflowModule(
      key: const ValueKey('module-cleanup-review'),
      icon: Icons.cleaning_services_rounded,
      title: '清理建议',
      summary: _controller.reviewLoaded
          ? '${_controller.reviewTotal} 条建议 · 已采纳 ${_controller.acceptedLines.length} 条'
          : '逐项检查建议，决定是否采纳',
      status: _controller.reviewing
          ? '分析中'
          : _controller.reviewLoaded
          ? '已载入'
          : '待分析',
      statusColor: Theme.of(context).colorScheme.primary,
      children: [
        ReviewCard(
          loaded: _controller.reviewLoaded,
          loading: _controller.reviewing,
          total: _controller.reviewTotal,
          rows: _controller.reviewRows,
          acceptedLines: _controller.acceptedLines,
          error: _controller.reviewError,
          onLoad: _controller.loadReview,
          onLoadMore: _controller.loadMoreReview,
          onToggle: _controller.setSuggestionAccepted,
        ),
      ],
    ),
    WorkflowModule(
      key: const ValueKey('module-cleanup-manual'),
      icon: Icons.edit_note_rounded,
      title: '手工修订',
      summary: '按行修改正文，修订会随书稿保存',
      status: _manual.revisions.isEmpty
          ? '未修改'
          : '${_manual.revisions.length} 处',
      children: [ManualRevisionCard(controller: _manual)],
    ),
  ];

  List<Widget> _bookInfoCards() => [
    WorkflowModule(
      key: const ValueKey('module-book-metadata'),
      icon: Icons.menu_book_rounded,
      title: '书目信息',
      summary: '书名、作者及出版资料',
      status: _titleController.text.trim().isEmpty ? '待填写' : '可编辑',
      children: [
        BookMetadataCard(
          key: ValueKey('metadata-$_draftGeneration'),
          initial: _metadata,
          onChanged: (metadata) {
            _metadata = metadata;
            _scheduleSave();
          },
        ),
      ],
    ),
    WorkflowModule(
      key: const ValueKey('module-book-cover'),
      icon: Icons.image_outlined,
      title: '封面',
      summary: '选择图片或生成模板封面',
      status: _cover.cover == null ? '未设置' : '已设置',
      children: [
        CoverCard(
          controller: _cover,
          onGenerateTemplate: () => _cover.generateFromTemplate(
            title: _titleController.text,
            author: _authorController.text,
          ),
        ),
      ],
    ),
  ];

  List<Widget> _layoutAndExportCards() => [
    WorkflowModule(
      key: const ValueKey('module-layout'),
      icon: Icons.tune_rounded,
      title: '排版设置',
      summary: '阅读器预设、字号、行距和段落格式',
      status: 'EPUB',
      children: [
        LayoutCard(
          key: ValueKey('layout-$_draftGeneration'),
          initial: _layout,
          onChanged: (layout) {
            _layout = layout;
            _scheduleSave();
          },
        ),
      ],
    ),
    WorkflowModule(
      key: const ValueKey('module-export'),
      icon: Icons.file_download_outlined,
      title: '导出 EPUB',
      summary: '检查书目信息和排版后保存',
      status: _controller.exporting ? '导出中' : '就绪',
      statusColor: _controller.exporting
          ? Theme.of(context).colorScheme.tertiary
          : Theme.of(context).colorScheme.primary,
      children: [
        EpubExportCard(
          titleController: _titleController,
          authorController: _authorController,
          busy: _controller.exporting,
          status: _controller.exportMessage,
          onExport: _export,
        ),
      ],
    ),
  ];

  List<Widget> _rightCards(BuildContext context) => [
    ..._cleanupCards(),
    ..._bookInfoCards(),
    ..._layoutAndExportCards(),
  ];
}

class _WorkflowPageHeader extends StatelessWidget {
  const _WorkflowPageHeader({
    required this.title,
    required this.description,
    this.bookSummary,
  });

  final String title;
  final String description;
  final String? bookSummary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.headlineSmall),
          const SizedBox(height: 4),
          Text(
            description,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          if (bookSummary != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: colors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: colors.outlineVariant),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.menu_book_outlined,
                    size: 17,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      bookSummary!,
                      key: const ValueKey('workflow-book-summary'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _WorkflowDock extends StatelessWidget {
  const _WorkflowDock({
    super.key,
    required this.labels,
    required this.currentPage,
    required this.enabled,
    required this.onSelect,
  });

  final List<String> labels;
  final int currentPage;
  final bool enabled;
  final ValueChanged<int> onSelect;

  static const _icons = <IconData>[
    Icons.folder_open_outlined,
    Icons.cleaning_services_outlined,
    Icons.menu_book_outlined,
    Icons.tune_outlined,
  ];
  static const _selectedIcons = <IconData>[
    Icons.folder_open_rounded,
    Icons.cleaning_services_rounded,
    Icons.menu_book_rounded,
    Icons.tune_rounded,
  ];

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainerLowest.withValues(alpha: .96),
      elevation: 7,
      shadowColor: colors.shadow.withValues(alpha: .22),
      borderRadius: BorderRadius.circular(30),
      child: Container(
        height: 68,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: colors.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: NavigationBarTheme(
          data: NavigationBarThemeData(
            height: 68,
            backgroundColor: Colors.transparent,
            elevation: 0,
            indicatorColor: colors.secondaryContainer,
            indicatorShape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(23),
            ),
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            labelPadding: const EdgeInsets.only(top: 1),
            iconTheme: WidgetStateProperty.resolveWith(
              (states) => IconThemeData(
                size: 21,
                color: states.contains(WidgetState.selected)
                    ? colors.onSecondaryContainer
                    : colors.onSurfaceVariant,
              ),
            ),
            labelTextStyle: WidgetStateProperty.resolveWith(
              (states) => Theme.of(context).textTheme.labelSmall?.copyWith(
                color: states.contains(WidgetState.selected)
                    ? colors.onSecondaryContainer
                    : colors.onSurfaceVariant,
                fontWeight: states.contains(WidgetState.selected)
                    ? FontWeight.w700
                    : FontWeight.w500,
              ),
            ),
          ),
          child: NavigationBar(
            key: const ValueKey('workflow-navigation-bar'),
            selectedIndex: currentPage,
            animationDuration: const Duration(milliseconds: 360),
            onDestinationSelected: (index) {
              if (index == 0 || enabled) onSelect(index);
            },
            destinations: [
              for (var index = 0; index < labels.length; index++)
                NavigationDestination(
                  key: ValueKey('workflow-dock-$index'),
                  icon: Icon(_icons[index]),
                  selectedIcon: Icon(_selectedIcons[index]),
                  label: labels[index],
                  enabled: index == 0 || enabled,
                  tooltip: labels[index],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
