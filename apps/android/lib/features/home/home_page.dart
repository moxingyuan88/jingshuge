import 'dart:async';

import 'package:file_selector/file_selector.dart' show XFile;
import 'package:flutter/services.dart'
    show MethodChannel, MissingPluginException, PlatformException;

import 'dart:typed_data';

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/physics.dart';
import 'package:jingshuge_cover_art/book_arrival.dart';
import 'package:jingshuge_reader_profile/reader_profile.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_theme.dart';
import '../../app/theme_print.dart';
import '../../core/engine/book_layout.dart';
import '../../core/engine/book_metadata.dart';
import '../../core/engine/book_probe.dart';
import '../../core/engine/cover_image.dart';
import '../../core/engine/cover_template.dart';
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
    this.simpleMode = false,
    this.onSimpleModeChanged,
    this.themeStyle = AppThemeStyle.ochre,
    this.onThemeStyleChanged,
    this.themeMode = ThemeMode.system,
    this.onThemeModeChanged,
    this.autoCheckUpdates = true,
    this.onAutoCheckUpdatesChanged,
    this.onUpdateChecked,
    this.updateChecker,
  });

  final AppPlatform platform;
  final EngineGateway? engine;
  final BookPicker? pickBook;
  final CoverPicker? pickCover;

  /// 常驻简单模式：整屏只保留放入书稿、作品信息和导出。
  final bool simpleMode;
  final ValueChanged<bool>? onSimpleModeChanged;
  final AppThemeStyle themeStyle;
  final ValueChanged<AppThemeStyle>? onThemeStyleChanged;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode>? onThemeModeChanged;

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
  String? _simpleError;
  Offset? _pickRelease;
  Offset? _arrivalOrigin;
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
    '导入后可查看分卷和章节目录。',
    '勾选要采纳的建议，或按行修订。',
    '填写书名，按需补充作者、书目和封面。',
    '选择阅读器预设，或自定义排版。',
    '核对书目和排版，选择导出格式。',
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
    _bootstrap().then((_) {
      if (!mounted) return;
      _incoming.setMethodCallHandler((call) async {
        if (call.method == 'bookAvailable') await _receiveBooks();
      });
      unawaited(_receiveBooks());
    });
  }

  static const _incoming = MethodChannel('jingshuge/incoming_books');
  bool _receiving = false;
  bool _anotherBook = false;

  Future<void> _receiveBooks() async {
    if (_receiving) {
      _anotherBook = true;
      return;
    }
    _receiving = true;
    try {
      do {
        _anotherBook = false;
        final item = await _incoming.invokeMapMethod<String, String>(
          'takeBook',
        );
        if (item == null || !mounted) continue;
        final path = item['path'];
        final name = item['name'];
        if (path == null || name == null) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(item['error'] ?? '无法打开分享文件。')));
          continue;
        }
        try {
          if (_controller.probing || _controller.exporting) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text('当前书稿正在处理，请稍后重新分享。')));
            continue;
          }
          final replace = _controller.probe != null;
          final accept = await showDialog<bool>(
            context: context,
            builder: (dialog) => AlertDialog(
              title: Text(replace ? '更换当前书稿？' : '导入分享的书稿？'),
              content: SingleChildScrollView(
                child: Text(replace ? '$name\n\n导入后会切换到新书，当前编辑进度将被替换。' : name),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialog, false),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialog, true),
                  child: const Text('导入'),
                ),
              ],
            ),
          );
          if (!mounted || accept != true) continue;
          Navigator.of(context).popUntil((route) => route.isFirst);
          await _pickAndAnalyze(shared: XFile(path, name: name));
          if (mounted && _controller.probeError != null) {
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text(_controller.probeError!)));
          }
        } finally {
          if (_controller.probe?.path != path) {
            await _incoming.invokeMethod<void>('releaseBook', path);
          }
        }
      } while (mounted && _anotherBook);
    } on MissingPluginException {
      // Widget tests and hosts without Android file intents.
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('分享失败，请重新选择文件。')));
      }
    } finally {
      _receiving = false;
    }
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

  // A button consumes this release in the same pointer dispatch. A scroll or
  // cancelled gesture must not leave a location for keyboard activation.
  Widget _pickTarget(Widget button) => Listener(
    onPointerUp: (event) {
      _pickRelease = event.position;
      scheduleMicrotask(() => _pickRelease = null);
    },
    child: button,
  );

  Future<void> _pickAndAnalyze({XFile? shared}) async {
    if (_controller.probing) return;
    _arrivalOrigin = widget.simpleMode ? _pickRelease : null;
    _pickRelease = null;
    final previous = _controller.importRequest;
    await _controller.pickAndProbe(
      incoming: shared == null ? null : () async => shared,
    );
    if (shared != null && _controller.probeError != null) return;
    if (!mounted) return;
    final book = _controller.probe;
    if (previous == _controller.importRequest || book == null) {
      _arrivalOrigin = null;
      return;
    }
    if (_metadataSource != book.path) {
      _metadataSource = book.path;
      _titleController.text = book.suggestedTitle?.trim().isNotEmpty == true
          ? book.suggestedTitle!.trim()
          : book.name.replaceFirst(RegExp(r'\.[^.]+$'), '');
      _authorController.text = book.suggestedAuthor ?? '';
      _metadata = book.metadata;
      final isEpub = book.sourceFormat.toLowerCase() == 'epub';
      if (isEpub && _layout.mergeLines) {
        _layout = BookLayoutInput(
          fontSizePercent: _layout.fontSizePercent,
          lineHeightPercent: _layout.lineHeightPercent,
          pageMarginTenths: _layout.pageMarginTenths,
          firstLineIndentTenths: _layout.firstLineIndentTenths,
          readerLayout: _layout.readerLayout,
          readerProfile: _layout.readerProfile,
          tocPage: _layout.tocPage,
          mergeLines: false,
          refreshIdentifier: _layout.refreshIdentifier,
          preserveSourceCss: _layout.preserveSourceCss,
        );
      }
      _draftGeneration++;
      _manual.clearAll();
      _cover.clear();
    }
    await _controller.loadReview();
    _scheduleSave();
    if (mounted && !widget.simpleMode) _goToPage(1);
  }

  Future<void> _export() async {
    final ok = await _controller.exportEpub(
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
    if (!mounted || !ok) return;
    final message = _controller.exportMessage;
    await _resetWorkbench();
    if (mounted && message != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  void _selectReaderProfile(ReaderProfile profile) {
    if (profile == _layout.readerProfile) return;
    setState(() {
      _layout = BookLayoutInput(
        fontSizePercent: _layout.fontSizePercent,
        lineHeightPercent: _layout.lineHeightPercent,
        pageMarginTenths: _layout.pageMarginTenths,
        firstLineIndentTenths: _layout.firstLineIndentTenths,
        readerLayout: profile.readerLayout ?? _layout.readerLayout,
        readerProfile: profile,
        tocPage: profile.tocPage ?? _layout.tocPage,
        mergeLines: profile.mergeLines ?? _layout.mergeLines,
        refreshIdentifier: _layout.refreshIdentifier,
        preserveSourceCss: _layout.preserveSourceCss,
      );
    });
    _scheduleSave();
  }

  Future<void> _simpleExport() async {
    if (_controller.probing || _controller.exporting) return;
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      setState(() => _simpleError = '请填写书名。');
      return;
    }
    setState(() => _simpleError = null);
    final hasSourceCover = _controller.probe?.hasSourceCover ?? false;
    if (_cover.cover == null && !hasSourceCover) {
      await _cover.generateFromTemplate(
        title: title,
        author: _authorController.text,
      );
      if (!mounted) return;
      if (_cover.error != null) {
        setState(() => _simpleError = _cover.error);
        return;
      }
    }
    final ok = await _controller.exportEpub(
      ExportOptions(
        title: title,
        author: _authorController.text,
        metadata: _metadata,
        layout: _layout,
        coverPng: _cover.cover?.bytes,
        format: _format,
      ),
      autoClean: true,
    );
    if (!mounted || !ok) return;
    final message = _controller.exportMessage;
    await _resetWorkbench();
    if (mounted && message != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _resetWorkbench() async {
    _session.cancelScheduled();
    _cover.clear();
    _manual.clearAll();
    _controller.clearWorkbench();
    _arrivalOrigin = null;
    _metadataSource = null;
    _metadata = const BookMetadataInput();
    _layout = const BookLayoutInput();
    _simpleError = null;
    _titleController.clear();
    _authorController.clear();
    _draftGeneration++;
    _goToPage(0);
    if (mounted) setState(() {});
    await _session.clearSaved();
  }

  @override
  void dispose() {
    _incoming.setMethodCallHandler(null);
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
          themeMode: widget.themeMode,
          onThemeModeChanged: widget.onThemeModeChanged,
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
    return AnimatedBuilder(
      animation: _controller,
      child: _workspace(),
      builder: (context, child) => BookArrival(
        request: _controller.importRequest,
        origin: _arrivalOrigin,
        reading: widget.simpleMode && _controller.probing,
        ready:
            widget.simpleMode &&
            !_controller.probing &&
            _controller.probe != null,
        style: widget.themeStyle,
        child: child!,
      ),
    );
  }

  Widget _workspace() {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 10,
        toolbarHeight: 62,
        title: Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '净书阁',
                      style: Theme.of(context).textTheme.titleLarge
                          ?.copyWith(fontSize: 24, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ),
            ),
            Flexible(
              flex: 2,
              child: _AndroidModeSwitch(
                simple: widget.simpleMode,
                onChanged: widget.onSimpleModeChanged,
              ),
            ),
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: IconButton(
                  key: const ValueKey('settings-page'),
                  tooltip: '设置',
                  onPressed: _openSettingsPage,
                  iconSize: 27,
                  icon: const Icon(Icons.settings_outlined),
                ),
              ),
            ),
          ],
        ),
      ),
      body: AnimatedBuilder(
        animation: _listenable,
        builder: (context, _) {
          final media = MediaQuery.of(context);
          final simple = widget.simpleMode;
          final plan = planHomeLayout(
            size: media.size,
            safeInsets: media.padding,
            features: media.displayFeatures,
            hasBook: _controller.probe != null,
          );
          final showDock = !simple && plan.secondary == null;
          return Stack(
            fit: StackFit.expand,
            children: [
              _ModeFade(
                simple: simple,
                keepPickerStill:
                    _controller.probe == null &&
                    plan.secondary == null &&
                    _currentPage == 0,
                child: simple
                    ? _simpleBody(context, media)
                    : plan.secondary != null
                    ? _buildTwoPane(context, media, plan)
                    : KeyedSubtree(
                        key: const ValueKey('home-pager'),
                        child: NotificationListener<ScrollNotification>(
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
                              for (
                                var page = 0;
                                page < _dockTabs.length;
                                page++
                              )
                                _tabPage(context, media, plan, page),
                            ],
                          ),
                        ),
                      ),
              ),
              Positioned(
                left: 12,
                right: 12,
                bottom: media.padding.bottom + 10,
                child: IgnorePointer(
                  ignoring: !showDock,
                  child: ExcludeSemantics(
                    excluding: !showDock,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween<double>(end: showDock ? 1 : 0),
                      duration: media.disableAnimations
                          ? Duration.zero
                          : const Duration(milliseconds: 320),
                      curve: Curves.easeInOutCubic,
                      builder: (context, value, child) {
                        if (value == 0) return const SizedBox.shrink();
                        return Transform.translate(
                          offset: Offset(
                            0,
                            (1 - value) * (100 + media.padding.bottom),
                          ),
                          child: Opacity(opacity: value, child: child),
                        );
                      },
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
    final bottom = media.padding.bottom + 12;
    final left = _contentPane(plan.primary);
    final right = _contentPane(secondary);
    final gap = right.left - (left.left + left.width);
    return Row(
      key: const ValueKey('home-two-pane'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: left.left),
        SizedBox(
          width: left.width,
          child: ListView(
            padding: EdgeInsets.only(top: 10, bottom: bottom),
            children: _fileTab(context),
          ),
        ),
        SizedBox(width: gap),
        SizedBox(
          width: right.width,
          child: ListView(
            padding: EdgeInsets.only(top: 10, bottom: bottom),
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

  // Use the simple workspace's 640-wide frame minus its two 16px gutters.
  // Centre inside each safe pane, never across a fold or camera inset.
  HomePane _contentPane(HomePane pane) {
    const maxWidth = 640.0 - 2 * 16;
    if (pane.width <= maxWidth) return pane;
    return HomePane(
      left: pane.left + (pane.width - maxWidth) / 2,
      width: maxWidth,
    );
  }

  Widget _tabPage(
    BuildContext context,
    MediaQueryData media,
    HomeLayoutPlan plan,
    int page,
  ) {
    final book = _controller.probe;
    if (page == 0 && book == null) {
      return _emptyPicker(context, media);
    }
    final cards = switch (page) {
      0 => _fileTab(context),
      1 => _cleanupTab(context),
      2 => _bookTab(context),
      3 => _layoutTab(context),
      _ => _exportTab(context),
    };
    final pane = _contentPane(plan.primary);
    final rightPadding = (media.size.width - pane.left - pane.width).clamp(
      0.0,
      media.size.width,
    );
    return SingleChildScrollView(
      key: ValueKey<String>('workflow-scroll-$page'),
      padding: EdgeInsets.fromLTRB(
        pane.left,
        10,
        rightPadding,
        media.padding.bottom + 92,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _WorkflowPageHeader(
            title: _pageTitles[page],
            description: _pageDescriptions[page],
            bookSummary: book == null
                ? null
                : '${book.name} · ${book.volumeCount} 卷 · ${book.chapterCount} 章'
                      '${book.characterCount > 0 ? ' · ${formatWordCount(book.characterCount)}' : ''}',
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
            : '支持 TXT、EPUB 和 DOCX',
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
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _openOutlinePage,
              icon: const Icon(Icons.open_in_full_rounded, size: 18),
              label: const Text('查看完整目录'),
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
            : '默认保留原文',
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
    final hasSourceCover = _controller.probe?.hasSourceCover ?? false;
    return [
      WorkflowModule(
        key: const ValueKey('module-title-author'),
        icon: Icons.drive_file_rename_outline_rounded,
        title: '书名与作者',
        summary: title.isEmpty
            ? '书名用于导出和生成封面'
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
        summary: hasCover
            ? '导出时使用当前封面'
            : hasSourceCover
            ? '可替换原书封面'
            : '选择图片或使用模板',
        status: hasCover
            ? '已设置'
            : hasSourceCover
            ? '原书封面'
            : '未设置',
        statusColor: (hasCover || hasSourceCover)
            ? colors.primary
            : colors.onSurfaceVariant,
        children: [
          CoverEditorModule(
            controller: _cover,
            title: _titleController.text,
            author: _authorController.text,
            sourceCoverBytes: _controller.probe?.coverBytes ?? const <int>[],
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
        summary: '支持 EPUB、AZW3 和 KFX',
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

  Widget _simpleBody(BuildContext context, MediaQueryData media) {
    final book = _controller.probe;
    return book == null
        ? _emptyPicker(context, media)
        : _simpleWorkspace(context, media, book);
  }

  Widget _emptyPicker(BuildContext context, MediaQueryData media) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final busy = _controller.probing;
    final simple = widget.simpleMode;
    return CustomScrollView(
      key: ValueKey(simple ? 'simple-empty' : 'workflow-scroll-0'),
      slivers: [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            // Both modes leave room for the floating dock, even while it moves.
            padding: EdgeInsets.fromLTRB(
              20,
              72,
              20,
              media.padding.bottom + 104,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      key: ValueKey(
                        simple ? 'simple-pick-card' : 'module-manuscript',
                      ),
                      padding: const EdgeInsets.fromLTRB(22, 30, 22, 26),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color.alphaBlend(
                              colors.primary.withValues(alpha: .08),
                              colors.surface,
                            ),
                            colors.surfaceContainerLow,
                          ],
                        ),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: colors.outlineVariant.withValues(alpha: .8),
                        ),
                      ),
                      child: Column(
                        children: [
                          ThemePrint(widget.themeStyle, width: 180),
                          const SizedBox(height: 14),
                          Text(
                            simple ? '快速成书' : '精细整理',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            simple ? '自动分章清理，确认封面后导出' : '核对目录与删改，自定义排版',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 18),
                          _pickTarget(
                            FilledButton.icon(
                              key: ValueKey(
                                simple
                                    ? 'simple-pick-book'
                                    : 'detail-pick-book',
                              ),
                              onPressed: busy ? null : _pickAndAnalyze,
                              icon: busy
                                  ? const SizedBox.square(
                                      dimension: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : Icon(
                                      simple
                                          ? Icons.auto_awesome_rounded
                                          : Icons.fact_check_outlined,
                                    ),
                              label: Text(busy ? '正在读取…' : '选择书稿'),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            '支持 TXT、EPUB、DOCX · 只在本机处理',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          if (_controller.probeError != null) ...[
                            const SizedBox(height: 12),
                            Text(
                              _controller.probeError!,
                              textAlign: TextAlign.center,
                              style: TextStyle(color: colors.error),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextButton(
                      onPressed: () =>
                          widget.onSimpleModeChanged?.call(!simple),
                      child: Text(simple ? '切换到详细模式' : '切换到简单模式'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _simpleWorkspace(
    BuildContext context,
    MediaQueryData media,
    BookProbeResult book,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final meta = <String>[
      '${book.volumeCount} 卷',
      '${book.chapterCount} 章',
      if (book.characterCount > 0) formatWordCount(book.characterCount),
    ].join(' · ');
    final pinned =
        media.size.height - media.padding.bottom >= 560 &&
        View.of(context).viewInsets.bottom == 0 &&
        media.textScaler.scale(16) <= 24;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Column(
          children: [
            Expanded(
              child: ListView(
                key: const ValueKey('simple-workspace'),
                padding: EdgeInsets.fromLTRB(
                  16,
                  10,
                  16,
                  pinned ? 0 : media.padding.bottom + 20,
                ),
                children: [
                  _SimpleSection(
                    key: const ValueKey('simple-book-card'),
                    icon: Icons.menu_book_rounded,
                    title: '当前书稿',
                    trailing: _pickTarget(
                      TextButton(
                        onPressed: _controller.probing ? null : _pickAndAnalyze,
                        child: const Text('换一本'),
                      ),
                    ),
                    children: [
                      Text(
                        book.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        meta,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '导出时自动清理。逐条复核请切换到详细模式。',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  _SimpleSection(
                    key: const ValueKey('simple-info-card'),
                    icon: Icons.drive_file_rename_outline_rounded,
                    title: '作品信息',
                    children: [
                      TextField(
                        key: const ValueKey('simple-title-field'),
                        controller: _titleController,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: '书名',
                          helperText: '用作导出文件名',
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        key: const ValueKey('simple-author-field'),
                        controller: _authorController,
                        textInputAction: TextInputAction.done,
                        decoration: const InputDecoration(labelText: '作者（可选）'),
                      ),
                    ],
                  ),
                  _simpleCoverSection(context),
                  _simpleExportSection(context),
                  if (!pinned) _simpleSaveButton(),
                ],
              ),
            ),
            if (pinned)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  8,
                  16,
                  media.padding.bottom + 12,
                ),
                child: _simpleSaveButton(),
              ),
          ],
        ),
      ),
    );
  }

  Widget _simpleCoverSection(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final cover = _cover.cover;
    final sourceCover = _controller.probe?.coverBytes ?? const <int>[];
    final showSourceCover = cover == null && sourceCover.isNotEmpty;
    final busy = _cover.picking || _cover.generating;
    const previewWidth = 84.0;
    final preview = ClipRRect(
      key: const ValueKey('simple-cover-preview'),
      borderRadius: BorderRadius.circular(8),
      child: ColoredBox(
        color: colors.surfaceContainerHighest,
        child: cover != null || showSourceCover
            ? Image.memory(
                cover?.bytes ?? Uint8List.fromList(sourceCover),
                key: showSourceCover
                    ? const ValueKey('simple-source-cover')
                    : null,
                fit: BoxFit.contain,
                gaplessPlayback: true,
              )
            : Icon(Icons.book_outlined, color: colors.onSurfaceVariant),
      ),
    );
    final caption = SizedBox(
      width: previewWidth,
      height: 48,
      child: cover != null
          ? TextButton(
              onPressed: busy ? null : _cover.clear,
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              child: const Text('移除'),
            )
          : Center(child: Text('默认', style: theme.textTheme.labelMedium)),
    );
    Widget selector(
      String key,
      String label,
      String selected,
      Map<String, String> options,
      CoverTemplate Function(String) update,
    ) {
      return DropdownButtonFormField<String>(
        key: ValueKey(key),
        initialValue: selected,
        isExpanded: true,
        itemHeight: null,
        decoration: InputDecoration(labelText: label, isDense: true),
        items: [
          for (final entry in options.entries)
            DropdownMenuItem(value: entry.key, child: Text(entry.value)),
        ],
        onChanged: busy
            ? null
            : (value) {
                if (value != null) _cover.selectTemplate(update(value));
              },
      );
    }

    final options = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        selector(
          'simple-cover-style',
          '样式',
          _cover.template.styleKey,
          coverTemplateStyles,
          (v) => _cover.template.copyWith(styleKey: v),
        ),
        const SizedBox(height: 14),
        selector(
          'simple-cover-palette',
          '配色',
          _cover.template.paletteKey,
          coverTemplatePalettes,
          (v) => _cover.template.copyWith(paletteKey: v),
        ),
      ],
    );
    return _SimpleSection(
      key: const ValueKey('simple-cover-card'),
      icon: Icons.image_outlined,
      title: '封面',
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final font = MediaQuery.textScalerOf(context).scale(16);
            // Four-character style, input padding and arrow must fit beside the preview.
            final stacked = box.maxWidth < previewWidth + 12 + 80 + 4 * font;
            final buttonWidth = box.maxWidth >= 2 * (5 * font + 32) + 10
                ? (box.maxWidth - 10) / 2
                : box.maxWidth;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (stacked) ...[
                  Center(
                    child: SizedBox(
                      width: previewWidth,
                      height: 112,
                      child: preview,
                    ),
                  ),
                  Center(child: caption),
                  const SizedBox(height: 8),
                  options,
                  const SizedBox(height: 12),
                ] else ...[
                  // Only the two fields determine the preview frame height.
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: previewWidth,
                          child: Stack(
                            children: [Positioned.fill(child: preview)],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(child: options),
                      ],
                    ),
                  ),
                  Align(alignment: Alignment.centerLeft, child: caption),
                ],
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    SizedBox(
                      width: buttonWidth,
                      child: OutlinedButton(
                        key: const ValueKey('simple-cover-pick'),
                        onPressed: busy ? null : _cover.pick,
                        child: Text(_cover.picking ? '正在选择…' : '选择图片'),
                      ),
                    ),
                    SizedBox(
                      width: buttonWidth,
                      child: FilledButton.tonal(
                        key: const ValueKey('simple-cover-generate'),
                        onPressed: busy
                            ? null
                            : () => _cover.generateFromTemplate(
                                title: _titleController.text,
                                author: _authorController.text,
                              ),
                        child: Text(_cover.generating ? '正在绘制…' : '生成封面'),
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
        if (cover == null) ...[
          const SizedBox(height: 6),
          Text(
            showSourceCover ? '默认沿用原书封面，可选图或生成新封面。' : '未选封面时，导出将按当前模板生成。',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
        if (_cover.error != null) ...[
          const SizedBox(height: 6),
          Text(_cover.error!, style: TextStyle(color: colors.error)),
        ],
      ],
    );
  }

  Widget _simpleExportSection(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final busy = _controller.exporting;
    final message = _simpleError ?? _controller.exportMessage;
    final successful =
        _simpleError == null &&
        _controller.exportMessage != null &&
        _controller.exportMessage!.contains('已保存');
    return _SimpleSection(
      key: const ValueKey('simple-export-card'),
      icon: Icons.ios_share_rounded,
      title: '导出',
      children: [
        Text('目标阅读器', style: theme.textTheme.labelLarge),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final profile in ReaderProfile.values)
              ChoiceChip(
                label: Text(profile.label),
                selected: _layout.readerProfile == profile,
                showCheckmark: false,
                onSelected: busy
                    ? null
                    : (selected) {
                        if (selected) _selectReaderProfile(profile);
                      },
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          _layout.readerProfile.hint,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 10),
        Text('文件格式', style: theme.textTheme.labelLarge),
        const SizedBox(height: 6),
        SegmentedButton<String>(
          key: const ValueKey('simple-export-format'),
          segments: [
            for (final option in androidExportFormats)
              ButtonSegment<String>(
                value: option,
                label: Text(option.toUpperCase()),
              ),
          ],
          selected: {_format},
          showSelectedIcon: false,
          onSelectionChanged: busy
              ? null
              : (selection) => setState(() => _format = selection.first),
        ),
        const SizedBox(height: 8),
        Text(
          _format.toLowerCase() == 'kfx'
              ? 'KFX 为实验格式，建议在 Kindle 上检查显示效果。'
              : '点击保存后选择文件位置。',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        if (message != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: (successful ? colors.primary : colors.errorContainer)
                  .withValues(alpha: successful ? .09 : .5),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  successful
                      ? Icons.check_circle_outline_rounded
                      : Icons.info_outline_rounded,
                  size: 18,
                  color: successful ? colors.primary : colors.onErrorContainer,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    message,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: successful ? null : colors.onErrorContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _simpleSaveButton() {
    final busy = _controller.exporting;
    final label = _format.toUpperCase();
    return FilledButton.icon(
      key: const ValueKey('simple-export-button'),
      style: FilledButton.styleFrom(
        minimumSize: const Size(double.infinity, 52),
      ),
      onPressed: busy ? null : _simpleExport,
      icon: busy
          ? const SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.ios_share_outlined),
      label: Text(busy ? '正在生成 $label…' : '导出 $label 并保存'),
    );
  }
}

class _SimpleSection extends StatelessWidget {
  const _SimpleSection({
    super.key,
    required this.icon,
    required this.title,
    required this.children,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final List<Widget> children;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: colors.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: colors.outlineVariant.withValues(alpha: .8)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(icon, size: 19, color: colors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  ?trailing,
                ],
              ),
              const SizedBox(height: 8),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

class _AndroidModeSwitch extends StatefulWidget {
  const _AndroidModeSwitch({required this.simple, required this.onChanged});

  final bool simple;
  final ValueChanged<bool>? onChanged;

  @override
  State<_AndroidModeSwitch> createState() => _AndroidModeSwitchState();
}

class _AndroidModeSwitchState extends State<_AndroidModeSwitch>
    with SingleTickerProviderStateMixin {
  static const _spring = SpringDescription(
    mass: 1,
    stiffness: 460,
    damping: 32,
  );
  double get _target => widget.simple ? 0 : 1;
  late final _position = AnimationController.unbounded(
    vsync: this,
    value: _target,
  );
  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion && _position.isAnimating) _position.value = _target;
  }

  @override
  void didUpdateWidget(_AndroidModeSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.simple != widget.simple || widget.onChanged == null) {
      _settle();
    }
  }

  void _settle() {
    if (_reduceMotion || _position.value == _target) {
      _position.value = _target;
      return;
    }
    _position.animateWith(
      SpringSimulation(_spring, _position.value, _target, 0, snapToEnd: true),
    );
  }

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final change = widget.onChanged;
    final direction = Directionality.of(context) == TextDirection.rtl ? -1 : 1;
    return Center(
      child: SizedBox(
        width: 150,
        height: 48,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final step = constraints.maxWidth / 2;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              dragStartBehavior: DragStartBehavior.down,
              excludeFromSemantics: true,
              onHorizontalDragStart: change == null
                  ? null
                  : (_) => _position.stop(),
              onHorizontalDragUpdate: change == null
                  ? null
                  : (event) {
                      final delta = direction * event.delta.dx / step;
                      _position.value = (_position.value + delta).clamp(
                        0.0,
                        1.0,
                      );
                    },
              onHorizontalDragCancel: change == null ? null : _settle,
              onHorizontalDragEnd: change == null
                  ? null
                  : (event) {
                      final speed =
                          direction * event.velocity.pixelsPerSecond.dx;
                      final simple = speed.abs() > 350
                          ? speed < 0
                          : _position.value < .5;
                      if (simple != widget.simple) change(simple);
                      _settle();
                    },
              child: AnimatedBuilder(
                animation: _position,
                builder: (context, _) {
                  final progress = _position.value.clamp(-.035, 1.035);
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: DecoratedBox(
                          decoration: ShapeDecoration(
                            shape: const StadiumBorder(),
                            color: colors.surfaceContainerHighest,
                          ),
                        ),
                      ),
                      PositionedDirectional(
                        start: 3 + step * progress,
                        width: step - 6,
                        top: 6,
                        bottom: 6,
                        child: DecoratedBox(
                          key: const ValueKey('android-mode-thumb'),
                          decoration: ShapeDecoration(
                            shape: const StadiumBorder(),
                            color: colors.primary,
                          ),
                        ),
                      ),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final simple in [true, false])
                            Expanded(
                              child: _AndroidModeOption(
                                key: ValueKey(
                                  simple
                                      ? 'android-mode-simple'
                                      : 'android-mode-detailed',
                                ),
                                label: simple ? '简单' : '详细',
                                selected: simple == widget.simple,
                                highlighted: simple == (progress < .5),
                                onTap: change == null || widget.simple == simple
                                    ? null
                                    : () => change(simple),
                              ),
                            ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }
}

class _AndroidModeOption extends StatelessWidget {
  const _AndroidModeOption({
    super.key,
    required this.label,
    required this.selected,
    required this.highlighted,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool highlighted;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(99),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 9),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                style: theme.textTheme.labelLarge?.copyWith(
                  fontSize: 15,
                  color: highlighted
                      ? colors.onPrimary
                      : colors.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ModeFade extends StatefulWidget {
  const _ModeFade({
    required this.simple,
    required this.keepPickerStill,
    required this.child,
  });

  final bool simple;
  final bool keepPickerStill;
  final Widget child;

  @override
  State<_ModeFade> createState() => _ModeFadeState();
}

class _ModeFadeState extends State<_ModeFade>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 310),
    value: 1,
  );
  late final Animation<double> _curve = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );

  @override
  void didUpdateWidget(covariant _ModeFade oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.simple != widget.simple) {
      // The two empty pages share the same artwork and button geometry.
      // Let the dock move, without flashing the entire picker underneath it.
      if (oldWidget.keepPickerStill && widget.keepPickerStill) {
        _controller.value = 1;
      } else {
        _controller.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    final direction = widget.simple ? -1.0 : 1.0;
    return ClipRect(
      child: FadeTransition(
        opacity: Tween<double>(begin: .22, end: 1).animate(_curve),
        child: SlideTransition(
          position: Tween<Offset>(
            begin: Offset(direction * .12, 0),
            end: Offset.zero,
          ).animate(_curve),
          child: ScaleTransition(
            alignment: widget.simple
                ? Alignment.centerLeft
                : Alignment.centerRight,
            scale: Tween<double>(begin: .975, end: 1).animate(_curve),
            child: widget.child,
          ),
        ),
      ),
    );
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
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Semantics(
                header: true,
                child: Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                description,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
          if (bookSummary != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(Icons.menu_book_outlined, size: 16, color: colors.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Tooltip(
                    message: bookSummary!,
                    child: Text(
                      bookSummary!,
                      key: const ValueKey('workflow-book-summary'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
