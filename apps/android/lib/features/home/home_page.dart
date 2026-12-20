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
import 'widgets/book_metadata_card.dart';
import 'widgets/cover_card.dart';
import 'widgets/epub_export_card.dart';
import 'widgets/layout_card.dart';
import 'widgets/manual_revision_card.dart';
import 'widgets/outline_card.dart';
import 'widgets/probe_card.dart';
import 'widgets/review_card.dart';
import 'widgets/status_card.dart';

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
    if (mounted) setState(() {});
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
    super.dispose();
  }

  Future<void> _openThemeSettings(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final scheme = theme.colorScheme;
        return SafeArea(
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('界面主题', style: theme.textTheme.titleLarge),
                  const SizedBox(height: 4),
                  Text(
                    '明暗跟随系统；主题名称与桌面端一致。更多细节后续再精修。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final style in AppThemeStyle.values)
                    ListTile(
                      key: ValueKey('theme-style-${style.name}'),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                      title: Text(style.label),
                      subtitle: Text(style.description),
                      trailing: style == widget.themeStyle
                          ? Icon(Icons.check_rounded, color: scheme.primary)
                          : null,
                      onTap: () {
                        widget.onThemeStyleChanged?.call(style);
                        Navigator.pop(sheetContext);
                      },
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('净书阁'),
        actions: [
          IconButton(
            key: const ValueKey('theme-settings'),
            tooltip: '界面主题',
            onPressed: () => _openThemeSettings(context),
            icon: const Icon(Icons.palette_outlined),
          ),
        ],
      ),
      body: AnimatedBuilder(
        animation: _listenable,
        builder: (context, _) {
          final plan = planHomeLayout(
            size: media.size,
            safeInsets: media.padding,
            features: media.displayFeatures,
            hasBook: _controller.probe != null,
          );
          final bottom = media.padding.bottom + 24;
          final secondary = plan.secondary;
          if (secondary == null) {
            return ListView(
              key: const ValueKey('home-single'),
              padding: EdgeInsets.fromLTRB(
                plan.primary.left,
                12,
                media.size.width - plan.primary.left - plan.primary.width,
                bottom,
              ),
              children: [..._leftCards(context), ..._rightCards(context)],
            );
          }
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
        },
      ),
    );
  }

  List<Widget> _leftCards(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final book = _controller.probe;
    return [
      const HomeHeader(),
      StatusCard(
        icon: Icons.memory_outlined,
        title: 'Rust 引擎',
        status: _controller.engineReady ? '已连接' : '未连接',
        statusColor: _controller.engineReady ? colors.primary : colors.error,
        lines: [_controller.engineMessage, '运行库：${_controller.engineLibrary}'],
      ),
      StatusCard(
        icon: Icons.folder_shared_outlined,
        title: '应用数据目录',
        status: _controller.platformId,
        statusColor: colors.primary,
        lines: [_controller.storageMessage, _controller.privateCopyMessage],
      ),
      StatusCard(
        icon: Icons.history,
        title: '会话恢复',
        status: _session.restoring
            ? '恢复中'
            : (_session.saveError == null ? '自动保存' : '需留意'),
        statusColor: _session.saveError == null ? colors.primary : colors.error,
        lines: [
          _session.notice ?? '编辑进度会自动保存，重启应用后可继续。',
          if (_session.saveError != null) _session.saveError!,
        ],
      ),
      ProbeCard(
        busy: _controller.probing,
        onPick: _pickAndAnalyze,
        result: book,
        error: _controller.probeError,
      ),
      if (book != null) OutlineCard(book: book),
    ];
  }

  List<Widget> _rightCards(BuildContext context) {
    final book = _controller.probe;
    if (book == null) return const [];
    return [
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
      ManualRevisionCard(controller: _manual),
      LayoutCard(
        key: ValueKey('layout-$_draftGeneration'),
        initial: _layout,
        onChanged: (layout) {
          _layout = layout;
          _scheduleSave();
        },
      ),
      CoverCard(
        controller: _cover,
        onGenerateTemplate: () => _cover.generateFromTemplate(
          title: _titleController.text,
          author: _authorController.text,
        ),
      ),
      BookMetadataCard(
        key: ValueKey('metadata-$_draftGeneration'),
        initial: _metadata,
        onChanged: (metadata) {
          _metadata = metadata;
          _scheduleSave();
        },
      ),
      EpubExportCard(
        titleController: _titleController,
        authorController: _authorController,
        busy: _controller.exporting,
        status: _controller.exportMessage,
        onExport: _export,
      ),
    ];
  }
}
