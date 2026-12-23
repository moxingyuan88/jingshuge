part of 'desk_home.dart';

/// One-click workspace: put a manuscript in, fill in the title, export.
///
/// Body cleanup is delegated to the engine's default desktop selection, so the
/// reader never has to review suggestions in this mode.
class SimpleModeWorkspace extends StatefulWidget {
  const SimpleModeWorkspace({
    super.key,
    required this.book,
    required this.state,
    required this.dragging,
    required this.choosing,
    required this.preferences,
    required this.store,
    required this.onChoose,
    required this.onSwitchToDetailed,
    required this.onHome,
    required this.onDraftChanged,
    required this.onPreferencesChanged,
    required this.onExported,
    this.write,
    this.initialTitle,
    this.initialAuthor,
    this.initialFormat,
  });

  final XFile? book;
  final BookInspectionState state;
  final bool dragging;
  final bool choosing;
  final DesktopPreferences preferences;
  final DesktopStore? store;
  final BookWriter? write;
  final String? initialTitle;
  final String? initialAuthor;
  final String? initialFormat;
  final VoidCallback onChoose;
  final VoidCallback onSwitchToDetailed;
  final VoidCallback onHome;
  final void Function(String title, String author, String format)
  onDraftChanged;
  final ValueChanged<DesktopPreferences>? onPreferencesChanged;
  final void Function(String message, String output) onExported;

  @override
  State<SimpleModeWorkspace> createState() => _SimpleModeWorkspaceState();
}

class _SimpleModeWorkspaceState extends State<SimpleModeWorkspace> {
  late final TextEditingController _title;
  late final TextEditingController _author;
  late final TextEditingController _outputDirectory;
  late String _format;
  late String _coverStyle;
  late String _coverPalette;
  Uint8List _coverPng = Uint8List(0);
  bool _useTemplateCover = false;
  String? _initializedPath;
  bool _busy = false;
  bool _choosingCover = false;
  String _stage = '';
  String? _error;
  bridge.ExportTask? _task;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _title = TextEditingController();
    _author = TextEditingController();
    _outputDirectory = TextEditingController(
      text: widget.preferences.effectiveOutputDirectory,
    );
    _format = normalizeDeskFormat(widget.preferences.defaultFormat);
    _coverStyle = normalizeDeskCoverStyle(widget.preferences.coverStyle);
    _coverPalette = normalizeDeskCoverPalette(widget.preferences.coverPalette);
    _title.addListener(_notifyDraft);
    _author.addListener(_notifyDraft);
    _syncBook(force: true);
  }

  @override
  void didUpdateWidget(covariant SimpleModeWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.book?.path != widget.book?.path) {
      _initializedPath = null;
      _syncBook(force: true);
    } else {
      _syncBook();
    }
    final previousDefault = oldWidget.preferences.effectiveOutputDirectory;
    final nextDefault = widget.preferences.effectiveOutputDirectory;
    if (previousDefault != nextDefault &&
        _outputDirectory.text.trim() == previousDefault) {
      _outputDirectory.text = nextDefault;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _task?.dispose();
    _title.removeListener(_notifyDraft);
    _author.removeListener(_notifyDraft);
    _title.dispose();
    _author.dispose();
    _outputDirectory.dispose();
    super.dispose();
  }

  void _notifyDraft() {
    widget.onDraftChanged(_title.text, _author.text, _format);
  }

  void _syncBook({bool force = false}) {
    final book = widget.book;
    final result = widget.state.inspection;
    if (book == null || result == null) return;
    final path = '${book.path}|${result.fingerprint}';
    if (!force && _initializedPath == path) return;
    _initializedPath = path;
    final stem = book.name.replaceFirst(RegExp(r'\.[^.]+$'), '');
    final seedTitle = widget.initialTitle?.trim();
    final seedAuthor = widget.initialAuthor?.trim();
    final suggested = result.suggestedTitle?.trim();
    _title.text = seedTitle != null && seedTitle.isNotEmpty
        ? seedTitle
        : suggested != null && suggested.isNotEmpty
        ? suggested
        : stem;
    _author.text = seedAuthor != null && seedAuthor.isNotEmpty
        ? seedAuthor
        : result.suggestedAuthor?.trim() ?? '';
    _format = normalizeDeskFormat(
      widget.initialFormat ?? widget.preferences.defaultFormat,
    );
    _outputDirectory.text = widget.preferences.effectiveOutputDirectory;
    _coverPng = Uint8List(0);
    _useTemplateCover = false;
    _coverStyle = normalizeDeskCoverStyle(widget.preferences.coverStyle);
    _coverPalette = normalizeDeskCoverPalette(widget.preferences.coverPalette);
    _error = null;
  }

  Future<void> _pickOutputDirectory() async {
    String? selected;
    try {
      selected = await getDirectoryPath(
        initialDirectory: Directory(_outputDirectory.text.trim()).existsSync()
            ? _outputDirectory.text.trim()
            : null,
        confirmButtonText: '选择文件夹',
      );
    } on Exception {
      if (mounted) setState(() => _error = '无法打开文件夹选择器，请直接输入路径。');
    }
    final path = selected;
    if (!mounted || path == null) return;
    setState(() => _outputDirectory.text = path);
    widget.onPreferencesChanged?.call(
      widget.preferences.copyWith(outputDirectory: path),
    );
  }

  Future<void> _pickCoverImage() async {
    if (_choosingCover) return;
    setState(() => _choosingCover = true);
    try {
      final file = await openFile(
        acceptedTypeGroups: [
          XTypeGroup(
            label: '图片（PNG / JPEG / WebP）',
            extensions: ['png', 'jpg', 'jpeg', 'webp'],
          ),
        ],
      );
      if (file == null || !mounted) return;
      final bytes = await file.readAsBytes();
      if (bytes.length < 12 || bytes.length > 16 * 1024 * 1024) {
        throw const FormatException();
      }
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final image = frame.image;
      try {
        if (image.width <= 0 || image.height <= 0) {
          throw const FormatException();
        }
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        if (data == null) throw const FormatException();
        final png = data.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
        if (png.length > 16 * 1024 * 1024) throw const FormatException();
        if (mounted) setState(() => _coverPng = png);
      } finally {
        image.dispose();
        codec.dispose();
      }
    } on Object {
      if (mounted) {
        setState(() => _error = '请选择有效且不超过 16 MiB 的 PNG、JPEG 或 WebP 图片。');
      }
    } finally {
      if (mounted) setState(() => _choosingCover = false);
    }
  }

  Future<void> _export() async {
    final book = widget.book;
    final result = widget.state.inspection;
    if (book == null || result == null || _busy) return;
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = '请填写书名。');
      return;
    }
    final directory = _outputDirectory.text.trim();
    if (directory.isEmpty) {
      setState(() => _error = '请选择输出文件夹。');
      return;
    }
    final prefs = widget.preferences;
    final ext = _format;
    final volumeStarts = <({int chapterIndex, String name})>[];
    var chapterIndex = 0;
    for (final volume in result.outline?.volumes ?? const <OutlineVolume>[]) {
      final name = volume.name.trim();
      if (name.isNotEmpty) {
        volumeStarts.add((chapterIndex: chapterIndex, name: name));
      }
      chapterIndex += volume.chapterCount;
    }
    final separator = directory.endsWith(r'\') || directory.endsWith('/')
        ? ''
        : Platform.pathSeparator;
    final output = '$directory$separator${safeExportFileBase(title)}.$ext';
    setState(() {
      _busy = true;
      _error = null;
      _stage = '准备导出';
    });
    try {
      var fontBytes = Uint8List(0);
      var fontName = '';
      var fontExtension = '';
      if (ext != 'txt' && prefs.defaultFont != 'none') {
        final preset = deskFontPresets[prefs.defaultFont]!;
        try {
          final data = await rootBundle.load(preset.asset!);
          fontBytes = data.buffer.asUint8List(
            data.offsetInBytes,
            data.lengthInBytes,
          );
        } on Object {
          throw '字体文件未能读取，请在设置中更换字体或关闭字体嵌入。';
        }
        fontName = preset.family ?? '';
        fontExtension = preset.extension ?? '';
      }
      final inheritSourceCover =
          _coverPng.isEmpty &&
          !_useTemplateCover &&
          result.sourceCoverBytes.isNotEmpty;
      var cover = _coverPng;
      if (cover.isEmpty && !inheritSourceCover && ext != 'txt') {
        cover = await renderCoverPng(
          title: title,
          author: _author.text.trim(),
          styleKey: _coverStyle,
          paletteKey: _coverPalette,
        );
      }
      final profile = prefs.readerProfile;
      final layout = bridge.LayoutPlan(
        fontSizePercent: prefs.layoutFontSize,
        lineHeightPercent: prefs.layoutLineHeight,
        pageMarginTenths: prefs.layoutMargin,
        firstLineIndentTenths: prefs.layoutIndent,
        fontName: fontName,
        fontBytes: fontBytes,
        fontExtension: fontExtension,
        tocPage: profile.tocPage ?? prefs.tocPage,
        customCss: profile.composeCss(prefs.customCss),
        readerLayout: profile.readerLayout ?? 'standard',
        mergeLines: result.isEpubSource ? false : (profile.mergeLines ?? false),
        refreshIdentifier: false,
        preserveSourceCss: false,
      );
      final isNonTxtSource = result.sourceFormat.toLowerCase() != 'txt';
      final plan = DesktopExportPlan(
        author: _author.text.trim(),
        coverPng: cover,
        volumeStarts: volumeStarts,
        metadata: bridge.BookMetadata(
          translator: '',
          publisher: '',
          isbn: '',
          language: isNonTxtSource
              ? (result.suggestedLanguage.isNotEmpty
                    ? result.suggestedLanguage
                    : '')
              : 'zh-CN',
          subjects: const <String>[],
          description: '',
        ),
        layout: layout,
      );
      final allowlist = prefs.allowlistWithCustom(prefs.protectedWords);
      final write = widget.write;
      bridge.ExportReceipt receipt;
      if (write != null) {
        receipt = await write(
          path: book.path,
          fingerprint: result.fingerprint,
          output: output,
          title: title,
          allowlist: allowlist,
          edits: const <bridge.ReviewEdit>[],
          manualEdits: const <bridge.ReviewEdit>[],
          joins: const <int>[],
          plan: plan,
        );
      } else {
        final task = bridge.createExportTask();
        _task = task;
        _timer = Timer.periodic(const Duration(milliseconds: 150), (_) {
          final stage = _task?.stage() ?? '';
          if (mounted && stage != _stage) setState(() => _stage = stage);
        });
        receipt = await task.run(
          path: book.path,
          fingerprint: result.fingerprint,
          output: output,
          title: title,
          allowlist: allowlist,
          edits: const <bridge.ReviewEdit>[],
          manualEdits: const <bridge.ReviewEdit>[],
          joins: const <int>[],
          plan: bridge.DesktopPlan(
            keepLines: const <int>[],
            author: plan.author,
            coverPng: Uint8List.fromList(plan.coverPng),
            volumeStarts: [
              for (final start in plan.volumeStarts)
                bridge.VolumeStart(
                  chapterIndex: start.chapterIndex,
                  name: start.name,
                ),
            ],
            metadata: plan.metadata!,
            layout: plan.layout!,
          ),
        );
      }
      if (!mounted) return;
      try {
        await widget.store?.addHistory({
          'timestamp': DateTime.now().toUtc().toIso8601String(),
          'source': book.path,
          'output': output,
          'fingerprint': result.fingerprint,
          'format': ext,
          'volumes': receipt.volumes,
          'chapters': receipt.chapters,
          'applied': receipt.applied,
          'outputHash': receipt.outputHash,
        });
      } on Exception {
        // History is a convenience; a failed record must not hide the export.
      }
      if (!mounted) return;
      widget.onHome();
      widget.onExported(
        '导出完成 · ${receipt.volumes} 卷 · ${receipt.chapters} 章',
        output,
      );
    } on Object catch (error) {
      if (mounted) {
        setState(() => _error = engineFailure(error, '导出未完成，请稍后重试。').message);
      }
    } finally {
      _timer?.cancel();
      _timer = null;
      _task?.dispose();
      _task = null;
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final book = widget.book;
    final Widget stage;
    if (book == null) {
      stage = _dropView(context);
    } else if (widget.state.status == BookInspectionStatus.loading) {
      stage = _loadingView(context, book);
    } else if (widget.state.inspection == null) {
      stage = _failureView(context, book);
    } else {
      stage = _readyView(context, book, widget.state.inspection!);
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 260),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      child: KeyedSubtree(
        key: ValueKey(
          book == null ? 'simple-empty' : '${widget.state.status}-${book.path}',
        ),
        child: stage,
      ),
    );
  }

  Widget _dropView(BuildContext context) {
    final palette = context.palette;
    final active = widget.dragging;
    return LayoutBuilder(
      builder: (context, box) {
        final tight = box.maxHeight < 430;
        final margin = MediaQuery.sizeOf(context).width < 620 ? 12.0 : 18.0;
        // AnimatedSwitcher lays out with a loose Stack, so pin the drop card's
        // width explicitly to match the detailed welcome panel's width.
        final dropWidth = math.min(1200.0, box.maxWidth - margin * 2);
        return Padding(
          padding: EdgeInsets.fromLTRB(margin, 10, margin, 8),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: dropWidth,
                maxWidth: dropWidth,
              ),
              child: Semantics(
                button: true,
                label: '选择书稿文件，支持 TXT、EPUB 和 DOCX',
                child: MouseRegion(
                  cursor: widget.choosing
                      ? SystemMouseCursors.progress
                      : SystemMouseCursors.click,
                  child: Material(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: widget.choosing ? null : widget.onChoose,
                      child: CustomPaint(
                        foregroundPainter: _DashedBorderPainter(
                          color: active
                              ? palette.cinnabar
                              : palette.inkFaint.withValues(alpha: .55),
                          radius: 12,
                          dashed: true,
                        ),
                        child: Container(
                          constraints: BoxConstraints(
                            minHeight: tight ? 0 : box.maxHeight - 18,
                          ),
                          padding: EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: tight ? 20 : 30,
                          ),
                          decoration: BoxDecoration(
                            color: active
                                ? palette.cinnabar.withValues(alpha: .055)
                                : palette.card.withValues(
                                    alpha: palette.isDark ? .12 : .2,
                                  ),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                active ? '放' : '卷',
                                style: TextStyle(
                                  fontFamily: DeskType.kai,
                                  fontFamilyFallback: const ['KaiTi'],
                                  fontSize: tight ? 40 : 56,
                                  height: 1.1,
                                  fontWeight: FontWeight.w600,
                                  color: palette.cinnabar,
                                ),
                              ),
                              SizedBox(height: tight ? 4 : 10),
                              Text(
                                active ? '松开导入' : '拖入书稿或点击选择',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontFamily: DeskType.serif,
                                  fontFamilyFallback: const ['SimSun'],
                                  fontSize: DeskType.title,
                                  height: 1.35,
                                  fontWeight: FontWeight.w600,
                                  color: palette.ink,
                                ),
                              ),
                              SizedBox(height: tight ? 5 : 8),
                              Text(
                                widget.choosing ? '正在打开文件选择器…' : '仅在本机处理',
                                style: TextStyle(
                                  fontSize: DeskType.label,
                                  color: palette.inkFaint,
                                ),
                              ),
                              SizedBox(height: tight ? 10 : 16),
                              Wrap(
                                alignment: WrapAlignment.center,
                                spacing: 9,
                                runSpacing: 8,
                                children: const [
                                  _FormatChip(
                                    letter: 'T',
                                    name: 'TXT',
                                    note: '自动认编码',
                                  ),
                                  _FormatChip(
                                    letter: 'E',
                                    name: 'EPUB',
                                    note: '提取文字',
                                  ),
                                  _FormatChip(
                                    letter: 'D',
                                    name: 'DOCX',
                                    note: '提取文字',
                                  ),
                                ],
                              ),
                              SizedBox(height: tight ? 8 : 14),
                              Text(
                                '自动清理 · 自动分卷',
                                style: TextStyle(
                                  fontSize: DeskType.caption,
                                  letterSpacing: .4,
                                  color: palette.inkSoft,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _loadingView(BuildContext context, XFile book) => Center(
    child: DeskCard(
      padding: const EdgeInsets.fromLTRB(26, 24, 26, 26),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const DeskLoadingIndicator(title: '正在整理书稿', detail: '读取目录，按规则准备清理。'),
          const SizedBox(height: 10),
          Text(
            book.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: DeskType.label,
              color: context.palette.inkFaint,
            ),
          ),
        ],
      ),
    ),
  );

  Widget _failureView(BuildContext context, XFile book) {
    final state = widget.state;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: DeskCard(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DeskSectionTitle('暂时无法整理这本书', compact: true),
              const SizedBox(height: 12),
              DeskNotice(
                state.message ?? '未能读取书稿详情，请重新选择文件。',
                kind: DeskNoticeKind.error,
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton(
                    onPressed: widget.choosing ? null : widget.onChoose,
                    child: const Text('重新选择书稿'),
                  ),
                  TextButton(
                    onPressed: widget.onSwitchToDetailed,
                    child: const Text('切换到详细工作流'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _readyView(BuildContext context, XFile book, BookInspection result) {
    final summary = _summaryCard(context, book, result);
    final info = _infoCard(context);
    final settings = _exportSettings(context);
    final save = _saveCard(context);
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 900;
        final cover = _coverCard(context, wide: wide);
        const gap = SizedBox(height: 12);
        return SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: box.maxWidth < 620 ? 12 : 20,
            vertical: 14,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 1160,
                minHeight: (box.maxHeight - 28).clamp(0, 900),
              ),
              child: wide
                  ? IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            flex: 11,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                summary,
                                gap,
                                info,
                                gap,
                                Expanded(child: settings),
                              ],
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            flex: 10,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(child: cover),
                                gap,
                                save,
                              ],
                            ),
                          ),
                        ],
                      ),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        summary,
                        gap,
                        info,
                        gap,
                        settings,
                        gap,
                        cover,
                        gap,
                        save,
                      ],
                    ),
            ),
          ),
        );
      },
    );
  }

  Widget _summaryCard(BuildContext context, XFile book, BookInspection result) {
    final palette = context.palette;
    final outline = result.outline;
    return DeskCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const DeskSeal(size: 34, glyph: '卷'),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      book.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: DeskType.serif,
                        fontFamilyFallback: const ['SimSun'],
                        fontSize: DeskType.section,
                        fontWeight: FontWeight.w600,
                        color: palette.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '导出时自动清理正文',
                      style: TextStyle(
                        fontSize: DeskType.caption,
                        color: palette.inkFaint,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: widget.choosing ? null : widget.onChoose,
                child: const Text('换一本书'),
              ),
            ],
          ),
          const SizedBox(height: 11),
          Row(
            children: [
              Expanded(
                child: _BookStatTile(
                  label: '卷数',
                  value: '${outline?.volumeCount ?? 0}',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _BookStatTile(
                  label: '章节数',
                  value: '${outline?.chapterCount ?? 0}',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _BookStatTile(
                  label: '字数',
                  value: formatWordCount(result.characterCount),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: widget.onSwitchToDetailed,
              icon: const Icon(Icons.tune_rounded, size: 16),
              label: const Text('切换到详细工作流'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoCard(BuildContext context) {
    return DeskCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const DeskSectionTitle('作品信息', note: '书名会作为导出文件名', compact: true),
          const SizedBox(height: 10),
          _simpleField(label: '作品名', controller: _title, hint: '导出的书名'),
          const SizedBox(height: 10),
          _simpleField(label: '作者', controller: _author, hint: '可留空'),
        ],
      ),
    );
  }

  Widget _simpleField({
    required String label,
    required TextEditingController controller,
    String? hint,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DeskFieldLabel(label),
        TextField(
          controller: controller,
          style: const TextStyle(fontSize: DeskType.body),
          decoration: InputDecoration(
            hintText: hint,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 11,
              vertical: 10,
            ),
          ),
        ),
      ],
    );
  }

  void _useTemplate({String? style, String? palette}) {
    setState(() {
      _coverStyle = style ?? _coverStyle;
      _coverPalette = palette ?? _coverPalette;
      _coverPng = Uint8List(0);
      _useTemplateCover = true;
    });
  }

  Widget _coverCard(BuildContext context, {required bool wide}) {
    final sourceCover =
        widget.state.inspection?.sourceCoverBytes ?? const <int>[];
    final showSourceCover =
        _coverPng.isEmpty && !_useTemplateCover && sourceCover.isNotEmpty;
    final template = _coverPng.isEmpty && !showSourceCover;
    final preview = Center(
      child: AspectRatio(
        aspectRatio: 3 / 4,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(4),
            boxShadow: [
              BoxShadow(
                color: context.palette.shadowSoft,
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: template
                ? ListenableBuilder(
                    listenable: Listenable.merge([_title, _author]),
                    builder: (context, _) => CoverPreview(
                      title: _title.text.trim().isEmpty
                          ? '无题'
                          : _title.text.trim(),
                      author: _author.text.trim(),
                      styleKey: _coverStyle,
                      paletteKey: _coverPalette,
                      shadow: false,
                    ),
                  )
                : Image.memory(
                    showSourceCover
                        ? Uint8List.fromList(sourceCover)
                        : _coverPng,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                  ),
          ),
        ),
      ),
    );
    final styles = deskCoverStyles.entries.toList();
    return DeskCard(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DeskSectionTitle(
            '封面',
            note: showSourceCover
                ? '沿用原书封面'
                : template
                ? '根据书名和作者生成'
                : '已使用自选图片',
            compact: true,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_coverPng.isNotEmpty)
                  TextButton(
                    onPressed: () => _useTemplate(),
                    child: const Text('用样板'),
                  ),
                if (sourceCover.isNotEmpty && !showSourceCover)
                  TextButton(
                    onPressed: () => setState(() {
                      _coverPng = Uint8List(0);
                      _useTemplateCover = false;
                    }),
                    child: const Text('恢复原书封面'),
                  ),
                OutlinedButton.icon(
                  onPressed: _choosingCover ? null : _pickCoverImage,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                  ),
                  icon: const Icon(Icons.image_outlined, size: 16),
                  label: Text(
                    _choosingCover
                        ? '正在读取…'
                        : _coverPng.isEmpty
                        ? '选择图片'
                        : '更换图片',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (wide)
            Expanded(child: SizedBox(height: 248, child: preview))
          else
            SizedBox(height: 320, child: preview),
          const SizedBox(height: 16),
          for (var start = 0; start < styles.length; start += 4) ...[
            _choiceRow([
              for (final entry in styles.skip(start).take(4))
                _SimpleChoice(
                  label: entry.value,
                  selected: template && entry.key == _coverStyle,
                  onTap: () => _useTemplate(style: entry.key),
                ),
            ]),
            const SizedBox(height: 6),
          ],
          _choiceRow([
            for (final entry in deskCoverPalettes.entries)
              _SimpleChoice(
                label: entry.value,
                selected: template && entry.key == _coverPalette,
                swatch: _coverSwatches[entry.key],
                onTap: () => _useTemplate(palette: entry.key),
              ),
          ]),
        ],
      ),
    );
  }

  static const _coverSwatches = {
    'xuan': Color(0xFFEFE6D3),
    'silk': Color(0xFFFFD29E),
    'dai': Color(0xFFA5D6E0),
    'zhu': Color(0xFFF4B8C2),
    'mo': Color(0xFFCABDE7),
  };

  Widget _choiceRow(List<Widget> choices) => Row(
    spacing: 6,
    children: [for (final choice in choices) Expanded(child: choice)],
  );

  Widget _exportSettings(BuildContext context) {
    final palette = context.palette;
    final ext = _format;
    final description = switch (ext) {
      'txt' => '按 UTF-8 编码另存纯文本，保留原始换行。',
      'epub' => '生成 EPUB 3，包含卷章导航、书目信息、封面和排版。',
      'azw3' => '生成适合 Kindle 设备的 AZW3 文件。',
      'kfx' => '生成适合较新 Kindle 设备的 KFX 文件。',
      _ => '',
    };
    return DeskCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const DeskSectionTitle('导出设置', compact: true),
          const Flexible(child: SizedBox(height: 18)),
          const DeskFieldLabel('目标阅读器'),
          _choiceRow([
            for (final profile in ReaderProfile.values)
              _SimpleChoice(
                label: profile.label,
                selected: widget.preferences.readerProfile == profile,
                onTap: () {
                  if (_busy) return;
                  widget.onPreferencesChanged?.call(
                    widget.preferences.copyWith(readerProfile: profile),
                  );
                },
              ),
          ]),
          const SizedBox(height: 7),
          Text(
            widget.preferences.readerProfile.hint,
            style: TextStyle(
              fontSize: DeskType.caption,
              height: 1.5,
              color: palette.inkFaint,
            ),
          ),
          const Flexible(child: SizedBox(height: 20)),
          const DeskFieldLabel('导出格式'),
          DeskSegmented<String>(
            value: _format,
            options: const [
              ('epub', 'EPUB 3'),
              ('azw3', 'AZW3'),
              ('kfx', 'KFX'),
              ('txt', 'TXT'),
            ],
            onChanged: _busy
                ? null
                : (value) {
                    if (!deskExportFormats.contains(value)) return;
                    setState(() => _format = value);
                    _notifyDraft();
                  },
            compact: true,
            expand: true,
          ),
          const SizedBox(height: 7),
          Text(
            description,
            style: TextStyle(
              fontSize: DeskType.caption,
              height: 1.5,
              color: palette.inkSoft,
            ),
          ),
        ],
      ),
    );
  }

  Widget _saveCard(BuildContext context) {
    final palette = context.palette;
    return DeskCard(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DeskSectionTitle(
            '保存到',
            compact: true,
            trailing: TextButton(
              onPressed: _busy
                  ? null
                  : () => _outputDirectory.text =
                        widget.preferences.effectiveOutputDirectory,
              style: TextButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('恢复默认'),
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _outputDirectory,
            style: context.text.bodyLarge,
            decoration: const InputDecoration(
              hintText: '选择输出文件夹',
              prefixIcon: Icon(Icons.folder_open_rounded, size: 18),
              contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            ),
          ),
          const SizedBox(height: 7),
          ValueListenableBuilder(
            valueListenable: _title,
            builder: (context, value, _) {
              final title = value.text.trim();
              final fileName =
                  '${safeExportFileBase(title.isEmpty ? '未命名' : title)}.$_format';
              return Tooltip(
                message: fileName,
                child: Text(
                  '将导出：$fileName（同名文件不会被覆盖）',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.bodySmall,
                ),
              );
            },
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            DeskNotice(_error!, kind: DeskNoticeKind.error),
          ],
          if (_busy) ...[
            const SizedBox(height: 12),
            LinearProgressIndicator(
              minHeight: 3,
              backgroundColor: palette.lineSoft,
              color: palette.cinnabar,
            ),
            const SizedBox(height: 6),
            Text(
              _stage.isEmpty ? '正在导出…' : _stage,
              style: TextStyle(
                fontSize: DeskType.caption,
                color: palette.inkSoft,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              OutlinedButton(
                onPressed: _busy ? null : _pickOutputDirectory,
                child: const Text('选择文件夹'),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _busy ? null : _export,
                  icon: const Icon(Icons.ios_share_rounded, size: 18),
                  label: Text(_busy ? '正在导出…' : '导出 ${_format.toUpperCase()}'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SimpleChoice extends StatelessWidget {
  const _SimpleChoice({
    required this.label,
    required this.selected,
    required this.onTap,
    this.swatch,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color? swatch;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final shape = BorderRadius.circular(6);
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? palette.cinnabarWash : palette.cardRaised,
        borderRadius: shape,
        child: InkWell(
          borderRadius: shape,
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
            decoration: BoxDecoration(
              borderRadius: shape,
              border: Border.all(
                color: selected ? palette.cinnabar : palette.line,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (swatch != null) ...[
                  DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: swatch,
                      border: Border.all(color: palette.line),
                    ),
                    child: const SizedBox.square(dimension: 11),
                  ),
                  const SizedBox(width: 5),
                ],
                Flexible(
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: DeskType.label,
                      height: 1.2,
                      color: selected ? palette.cinnabar : palette.inkSoft,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
