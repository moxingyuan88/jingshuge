import 'dart:async';

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_theme.dart';
import '../../core/engine/book_layout.dart';
import '../../core/engine/book_metadata.dart';
import '../../core/engine/book_probe.dart';
import '../../core/engine/cover_image.dart';
import '../../core/engine/engine_gateway.dart';
import '../../core/engine/export_options.dart';
import '../../core/files/book_picker.dart';
import '../../core/platform/app_platform.dart';
import '../../core/update/update_check.dart';
import 'cover_controller.dart';
import 'home_controller.dart';
import 'home_layout.dart';
import 'manual_revision_controller.dart';
import 'pages/outline_page.dart';
import 'pages/review_page.dart';
import 'session_controller.dart';
import 'settings_page.dart';
import 'widgets/empty_book_card.dart';
import 'widgets/book_metadata_module.dart';
import 'widgets/cleanup_review_module.dart';
import 'widgets/cover_editor_module.dart';
import 'widgets/book_export_card.dart';
import 'widgets/layout_card.dart';
import 'widgets/manual_revision_module.dart';
import 'widgets/probe_card.dart';
import 'widgets/workflow_dock.dart';
import 'workflow_module.dart';

/// 安卓首页：底部悬浮胶囊栏切换五个步骤，每个步骤由可直接操作的模块组成。
class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.platform,
    this.engine,
    this.pickBook,
    this.pickCover,
    this.themeStyle = AppThemeStyle.ochre,
    this.onThemeStyleChanged,
    this.autoCheckUpdates = true,
    this.onAutoCheckUpdatesChanged,
    this.onUpdateChecked,
    this.updateChecker,
  });

  final AppPlatform platform;
  final EngineGateway? engine;
  final BookPicker? pickBook;
  final CoverPicker? pickCover;
  final AppThemeStyle themeStyle;
  final ValueChanged<AppThemeStyle>? onThemeStyleChanged;

  /// 启动时是否最多每七天自动检查一次更新。
  final bool autoCheckUpdates;
  final ValueChanged<bool>? onAutoCheckUpdatesChanged;

  /// 手动检查更新完成后通知宿主记录最近检查时间。
  final VoidCallback? onUpdateChecked;
  final UpdateChecker? updateChecker;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with SingleTickerProviderStateMixin {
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
  String _format = 'epub';
  String? _metadataSource;
  int _draftGeneration = 0;
  int _currentPage = 0;
  final PageController _pageController = PageController();
  AnimationController? _pageSpring;
  int _pageSpringToken = 0;

  /// 切页用近乎临界阻尼的弹簧，落位平滑、几乎不回弹。
  static const SpringDescription _pageSpringDescription = SpringDescription(
    mass: 1,
    stiffness: 500,
    damping: 44,
  );

  static const _dockTabs = <WorkflowDockTab>[
    WorkflowDockTab(
      label: '文件',
      icon: Icons.folder_open_outlined,
      selectedIcon: Icons.folder_open_rounded,
    ),
    WorkflowDockTab(
      label: '清理',
      icon: Icons.cleaning_services_outlined,
      selectedIcon: Icons.cleaning_services_rounded,
    ),
    WorkflowDockTab(
      label: '书籍',
      icon: Icons.menu_book_outlined,
      selectedIcon: Icons.menu_book_rounded,
    ),
    WorkflowDockTab(
      label: '排版',
      icon: Icons.tune_outlined,
      selectedIcon: Icons.tune_rounded,
    ),
    WorkflowDockTab(
      label: '导出',
      icon: Icons.ios_share_outlined,
      selectedIcon: Icons.ios_share_rounded,
    ),
  ];

  static const _pageTitles = <String>['选择文件', '清理正文', '书籍信息', '排版', '导出'];
  static const _pageDescriptions = <String>[
    '导入 TXT、EPUB 或 DOCX，并查看卷章识别结果。',
    '逐条复核清理建议，必要时手工修改。',
    '整理书名、作者、书目信息和封面。',
    '选择排版方案，调整字号、行距和段落格式。',
    '检查书目信息和排版，保存为 EPUB、AZW3 或 KFX 并打开阅读器。',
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
    _listenable = Listenable.merge([
      _controller,
      _manual,
      _cover,
      _session,
      _titleController,
      _authorController,
    ]);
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
      format: _format,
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
    _pageSpring?.dispose();
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _openSettingsPage() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => AppSettingsPage(
          themeStyle: widget.themeStyle,
          onThemeStyleChanged: widget.onThemeStyleChanged,
          autoCheckUpdates: widget.autoCheckUpdates,
          onAutoCheckUpdatesChanged: widget.onAutoCheckUpdatesChanged,
          onUpdateChecked: widget.onUpdateChecked,
          updateChecker: widget.updateChecker,
          openUrl: widget.platform.openUrl,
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

  Future<void> _openOutlinePage() async {
    final book = _controller.probe;
    if (book == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => OutlinePage(book: book)),
    );
  }

  Future<void> _openReviewPage() async {
    if (_controller.probe == null) return;
    if (!_controller.reviewLoaded && !_controller.reviewing) {
      unawaited(_controller.loadReview());
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => ReviewPage(controller: _controller),
      ),
    );
  }

  void _goToPage(int index) {
    if (index < 0 || index >= _dockTabs.length) return;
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
    final position = _pageController.position;
    if (!(_pageSpring?.isAnimating ?? false) && position.haveDimensions) {
      final target = index * position.viewportDimension;
      if ((position.pixels - target).abs() < 0.5) return;
    }
    _springToPage(index);
  }

  /// 用弹簧驱动整页滚动，和底栏胶囊的回弹保持一致，不再是固定时长的线性曲线。
  void _springToPage(int index) {
    final position = _pageController.position;
    if (!position.haveDimensions) {
      _pageController.jumpToPage(index);
      return;
    }
    final target = (index * position.viewportDimension).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    final spring = _pageSpring ??= AnimationController.unbounded(vsync: this)
      ..addListener(_applyPageSpring);
    final token = ++_pageSpringToken;
    spring.stop();
    spring.value = position.pixels;
    spring
        .animateWith(
          SpringSimulation(_pageSpringDescription, position.pixels, target, 0),
        )
        .whenCompleteOrCancel(() {
          // 弹簧在容差内停下时可能还差零点几像素，PageView 会因此同时挂载相邻两页；
          // 停稳后精确落到整页位置。
          if (!mounted || token != _pageSpringToken) return;
          if (!_pageController.hasClients) return;
          final current = _pageController.position;
          _jumpWithoutSnap(
            current,
            target.clamp(current.minScrollExtent, current.maxScrollExtent),
          );
        });
  }

  void _applyPageSpring() {
    final spring = _pageSpring;
    if (spring == null || !_pageController.hasClients) return;
    final position = _pageController.position;
    _jumpWithoutSnap(
      position,
      spring.value.clamp(position.minScrollExtent, position.maxScrollExtent),
    );
  }

  void _jumpWithoutSnap(ScrollPosition position, double pixels) {
    position.jumpTo(pixels);
    // jumpTo 末尾会启动 PageScrollPhysics 吸附到最近整页的弹簧，把跟手的拖动或
    // 正在跑的弹簧位置拉回去；立刻回到 idle，位置就停在这里。
    if (position is ScrollPositionWithSingleContext) {
      position.goIdle();
    }
  }

  void _stopPageSpring() {
    _pageSpringToken++;
    _pageSpring?.stop();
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
          return Stack(
            key: const ValueKey('home-pager'),
            children: [
              NotificationListener<ScrollNotification>(
                onNotification: (notification) {
                  // 手指直接滑页时接管滚动，停掉切页弹簧。
                  if (notification is ScrollStartNotification &&
                      notification.dragDetails != null) {
                    _stopPageSpring();
                  }
                  return false;
                },
                child: PageView(
                  key: const ValueKey('home-pages'),
                  controller: _pageController,
                  onPageChanged: _onPageChanged,
                  children: [
                    for (var page = 0; page < _dockTabs.length; page++)
                      _tabPage(context, media, plan, page),
                  ],
                ),
              ),
              Positioned(
                left: 12,
                right: 12,
                bottom: media.padding.bottom + 10,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: WorkflowDock(
                      key: const ValueKey('workflow-floating-bar'),
                      controller: _pageController,
                      currentIndex: _currentPage,
                      tabs: _dockTabs,
                      onSelect: _goToPage,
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
            children: _fileTab(context),
          ),
        ),
        SizedBox(width: gap),
        SizedBox(
          width: secondary.width,
          child: ListView(
            padding: EdgeInsets.only(top: 12, bottom: bottom),
            children: [
              ..._cleanupTab(context),
              ..._bookTab(context),
              ..._layoutTab(context),
              ..._exportTab(context),
            ],
          ),
        ),
      ],
    );
  }

  Widget _tabPage(
    BuildContext context,
    MediaQueryData media,
    HomeLayoutPlan plan,
    int page,
  ) {
    final book = _controller.probe;
    final cards = switch (page) {
      0 => _fileTab(context),
      1 => _cleanupTab(context),
      2 => _bookTab(context),
      3 => _layoutTab(context),
      _ => _exportTab(context),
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
        media.padding.bottom + 104,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _WorkflowPageHeader(
            title: _pageTitles[page],
            description: _pageDescriptions[page],
            bookSummary: book == null
                ? null
                : '${book.name} · ${book.volumeCount} 卷 · ${book.chapterCount} 章',
          ),
          ...cards,
        ],
      ),
    );
  }

  Widget _emptyTab(int page) => EmptyBookCard(
    key: ValueKey('empty-book-$page'),
    busy: _controller.probing,
    onPick: _pickAndAnalyze,
  );

  List<Widget> _fileTab(BuildContext context) {
    final book = _controller.probe;
    final hasBook = book != null;
    final colors = Theme.of(context).colorScheme;
    final chapters = book == null
        ? const <BookChapter>[]
        : [for (final volume in book.volumes) ...volume.chapters]
              .take(3)
              .toList();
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
            ? colors.primary
            : colors.onSurfaceVariant,
        children: [
          ProbeCard(
            busy: _controller.probing,
            onPick: _pickAndAnalyze,
            result: book,
            error: _controller.probeError,
          ),
        ],
      ),
      if (hasBook)
        WorkflowModule(
          key: const ValueKey('module-outline'),
          icon: Icons.account_tree_outlined,
          title: '章节结构',
          summary: '${book.volumeCount} 卷 · ${book.chapterCount} 章',
          status: book.chapterCount == 0 ? '待整理' : '已识别',
          statusColor: book.chapterCount == 0
              ? colors.onSurfaceVariant
              : colors.primary,
          children: [
            if (chapters.isEmpty)
              Text(
                '暂未识别到章节标题。',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: colors.onSurfaceVariant),
              )
            else ...[
              for (final chapter in chapters)
                ListTile(
                  key: ValueKey('outline-preview-${chapter.startLine}'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.menu_book_outlined),
                  title: Text(
                    chapter.displayTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text('第 ${chapter.startLine} 行'),
                ),
            ],
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _openOutlinePage,
                icon: const Icon(Icons.open_in_full_rounded, size: 18),
                label: const Text('查看完整目录'),
              ),
            ),
          ],
        ),
    ];
  }

  List<Widget> _cleanupTab(BuildContext context) {
    if (_controller.probe == null) return [_emptyTab(1)];
    final colors = Theme.of(context).colorScheme;
    return [
      WorkflowModule(
        key: const ValueKey('module-cleanup-review'),
        icon: Icons.cleaning_services_rounded,
        title: '清理建议',
        summary: _controller.reviewLoaded
            ? '共 ${_controller.reviewTotal} 条 · 已采纳 ${_controller.acceptedLines.length} 条'
            : '建议默认不采纳，可在这里直接复核',
        status: _controller.reviewing
            ? '分析中'
            : _controller.reviewLoaded
            ? '已载入'
            : '待分析',
        statusColor: _controller.reviewing || _controller.reviewLoaded
            ? colors.primary
            : colors.onSurfaceVariant,
        children: [
          CleanupReviewModule(
            controller: _controller,
            onOpenFullReview: _openReviewPage,
          ),
        ],
      ),
      WorkflowModule(
        key: const ValueKey('module-cleanup-manual'),
        icon: Icons.edit_note_rounded,
        title: '手工修订',
        summary: _manual.count == 0
            ? '按行号改写或接上下一行'
            : '已添加 ${_manual.count} 条修订',
        status: _manual.count == 0 ? '就地编辑' : '${_manual.count} 处',
        statusColor: _manual.count == 0
            ? colors.onSurfaceVariant
            : colors.primary,
        children: [ManualRevisionModule(controller: _manual)],
      ),
    ];
  }

  List<Widget> _bookTab(BuildContext context) {
    if (_controller.probe == null) return [_emptyTab(2)];
    final colors = Theme.of(context).colorScheme;
    final title = _titleController.text.trim();
    final author = _authorController.text.trim();
    final metadataFilled =
        _metadata.translator.trim().isNotEmpty ||
        _metadata.publisher.trim().isNotEmpty ||
        _metadata.isbn.trim().isNotEmpty ||
        _metadata.subjects.isNotEmpty ||
        _metadata.description.trim().isNotEmpty;
    final hasCover = _cover.cover != null;
    return [
      WorkflowModule(
        key: const ValueKey('module-title-author'),
        icon: Icons.drive_file_rename_outline_rounded,
        title: '书名与作者',
        summary: title.isEmpty
            ? '直接填写导出和封面所需信息'
            : '《$title》${author.isEmpty ? '' : ' · $author'}',
        status: title.isEmpty ? '待填写' : '已填写',
        statusColor: title.isEmpty ? colors.onSurfaceVariant : colors.primary,
        children: [
          TextField(
            key: const ValueKey('book-title-field'),
            controller: _titleController,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: '书名',
              helperText: '导出前需要填写',
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('book-author-field'),
            controller: _authorController,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(labelText: '作者（可选）'),
          ),
        ],
      ),
      WorkflowModule(
        key: const ValueKey('module-book-metadata'),
        icon: Icons.description_outlined,
        title: '书目信息',
        summary: '译者、出版社、ISBN、语言、主题和简介',
        status: metadataFilled ? '已填写' : '可选',
        statusColor: metadataFilled ? colors.primary : colors.onSurfaceVariant,
        children: [
          BookMetadataModule(
            key: ValueKey('metadata-$_draftGeneration'),
            initial: _metadata,
            onChanged: (metadata) {
              setState(() => _metadata = metadata);
              _scheduleSave();
            },
          ),
        ],
      ),
      WorkflowModule(
        key: const ValueKey('module-book-cover'),
        icon: Icons.image_outlined,
        title: '封面',
        summary: hasCover ? '封面已设置，可直接更换或生成' : '图片选择和模板生成都在本模块',
        status: hasCover ? '已设置' : '未设置',
        statusColor: hasCover ? colors.primary : colors.onSurfaceVariant,
        children: [
          CoverEditorModule(
            controller: _cover,
            title: _titleController.text,
            author: _authorController.text,
          ),
        ],
      ),
    ];
  }

  List<Widget> _layoutTab(BuildContext context) {
    if (_controller.probe == null) return [_emptyTab(3)];
    return [
      WorkflowModule(
        key: const ValueKey('module-layout'),
        icon: Icons.tune_rounded,
        title: '排版设置',
        summary: describeLayout(_layout),
        status: 'EPUB',
        children: [
          LayoutCard(
            key: ValueKey('layout-$_draftGeneration'),
            initial: _layout,
            onChanged: (layout) {
              setState(() => _layout = layout);
              _scheduleSave();
            },
          ),
        ],
      ),
    ];
  }

  List<Widget> _exportTab(BuildContext context) {
    if (_controller.probe == null) return [_emptyTab(4)];
    final colors = Theme.of(context).colorScheme;
    return [
      WorkflowModule(
        key: const ValueKey('module-export'),
        icon: Icons.ios_share_rounded,
        title: '导出电子书',
        summary: '选择格式，检查书目信息和排版后保存',
        status: _controller.exporting ? '导出中' : '就绪',
        statusColor: _controller.exporting ? colors.tertiary : colors.primary,
        children: [
          BookExportCard(
            title: _titleController.text.trim(),
            author: _authorController.text.trim(),
            reviewLoaded: _controller.reviewLoaded,
            acceptedCount: _controller.acceptedLines.length,
            layoutSummary: describeLayout(_layout),
            format: _format,
            busy: _controller.exporting,
            status: _controller.exportMessage,
            onFormatChanged: (value) => setState(() => _format = value),
            onEditTitleAuthor: () => _goToPage(2),
            onOpenReview: () => _goToPage(1),
            onExport: _export,
          ),
        ],
      ),
    ];
  }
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
          Text(
            title,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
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
