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
  String? _success;
  String? _output;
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
    _success = null;
    _output = null;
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
      _success = null;
      _output = null;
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
      setState(() {
        _success =
            '已导出 · ${receipt.volumes} 卷 ${receipt.chapters} 章 · 已清理 ${receipt.applied} 行';
        _output = output;
      });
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

  Future<void> _revealOutput() async {
    final output = _output;
    if (output == null || !Platform.isWindows) return;
    try {
      final file = File(output);
      if (file.existsSync()) {
        await Process.start('explorer.exe', ['/select,$output']);
      } else if (file.parent.existsSync()) {
        await Process.start('explorer.exe', [file.parent.path]);
      }
    } on Object {
      if (mounted) setState(() => _error = '无法打开导出位置，请在文件管理器中查找。');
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
                                active ? '松开，把书稿交给净书阁' : '把书稿放进来，剩下的交给净书阁',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontFamily: DeskType.serif,
                                  fontFamilyFallback: const ['SimSun'],
                                  fontSize: tight ? 21 : 26,
                                  height: 1.35,
                                  fontWeight: FontWeight.w600,
                                  color: palette.ink,
                                ),
                              ),
                              SizedBox(height: tight ? 5 : 8),
                              Text(
                                widget.choosing
                                    ? '正在打开文件选择器…'
                                    : '拖到这里，或点击选择文件 · 只在本机处理',
                                style: TextStyle(
                                  fontSize: 12,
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
                                '自动清理 · 自动分卷 · 默认导出 EPUB',
                                style: TextStyle(
                                  fontSize: 11.5,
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
            style: TextStyle(fontSize: 12, color: context.palette.inkFaint),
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
    if (_success != null) return _successView(context);
    final summary = _summaryCard(context, book, result);
    final info = _infoCard(context);
    final cover = _coverCard(context);
    final export = _exportCard(context, result);
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 940;
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            box.maxWidth < 620 ? 12 : 20,
            14,
            box.maxWidth < 620 ? 12 : 20,
            20,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1080),
              child: wide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 3,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              summary,
                              const SizedBox(height: 10),
                              info,
                              const SizedBox(height: 10),
                              export,
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(flex: 2, child: cover),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        summary,
                        const SizedBox(height: 10),
                        info,
                        const SizedBox(height: 10),
                        cover,
                        const SizedBox(height: 10),
                        export,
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
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: palette.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '已载入 · 导出时会按净书阁规则自动清理正文',
                      style: TextStyle(fontSize: 11, color: palette.inkFaint),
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
          LayoutBuilder(
            builder: (context, box) {
              final width = (box.maxWidth - 14) / 3 - .01;
              return Wrap(
                spacing: 7,
                runSpacing: 7,
                children: [
                  SizedBox(
                    width: width,
                    child: _BookStatTile(
                      label: '卷数',
                      value: '${outline?.volumeCount ?? 0}',
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: _BookStatTile(
                      label: '章节数',
                      value: '${outline?.chapterCount ?? 0}',
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: _BookStatTile(
                      label: '字数',
                      value: formatWordCount(result.characterCount),
                    ),
                  ),
                ],
              );
            },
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
    final palette = context.palette;
    return DeskCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const DeskSectionTitle('作品信息', note: '书名会作为导出文件名', compact: true),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, box) {
              final titleField = _simpleField(
                label: '作品名',
                controller: _title,
                hint: '导出的书名',
              );
              final authorField = _simpleField(
                label: '作者',
                controller: _author,
                hint: '可留空',
              );
              if (box.maxWidth < 520) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    titleField,
                    const SizedBox(height: 10),
                    authorField,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 2, child: titleField),
                  const SizedBox(width: 10),
                  Expanded(flex: 1, child: authorField),
                ],
              );
            },
          ),
          const SizedBox(height: 9),
          Text(
            '导出格式、保存位置与封面在下方设置；需要逐条复核、调整排版时再切换到详细工作流。',
            style: TextStyle(
              fontSize: 11,
              height: 1.5,
              color: palette.inkFaint,
            ),
          ),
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
          style: const TextStyle(fontSize: 13),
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

  Widget _coverCard(BuildContext context) {
    final palette = context.palette;
    final title = _title.text.trim().isEmpty ? '无题' : _title.text.trim();
    final sourceCover =
        widget.state.inspection?.sourceCoverBytes ?? const <int>[];
    final showSourceCover =
        _coverPng.isEmpty && !_useTemplateCover && sourceCover.isNotEmpty;
    final preview = _coverPng.isNotEmpty
        ? Image.memory(_coverPng, fit: BoxFit.cover)
        : showSourceCover
        ? Image.memory(
            Uint8List.fromList(sourceCover),
            fit: BoxFit.cover,
            gaplessPlayback: true,
          )
        : CoverPreview(
            title: title,
            author: _author.text,
            styleKey: _coverStyle,
            paletteKey: _coverPalette,
          );
    return DeskCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DeskSectionTitle(
            '封面',
            note: _coverPng.isNotEmpty
                ? '已使用自选图片'
                : showSourceCover
                ? '沿用原书封面'
                : '选择样板，导出时生成',
            compact: true,
          ),
          const SizedBox(height: 10),
          Center(
            child: SizedBox(
              width: 162,
              height: 216,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: preview,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 7,
            runSpacing: 6,
            children: [
              OutlinedButton(
                onPressed: _choosingCover ? null : _pickCoverImage,
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 8,
                  ),
                ),
                child: Text(
                  _choosingCover
                      ? '正在读取…'
                      : _coverPng.isEmpty
                      ? '选择图片'
                      : '更换图片',
                ),
              ),
              if (_coverPng.isNotEmpty)
                TextButton(
                  onPressed: () => setState(() {
                    _coverPng = Uint8List(0);
                    _useTemplateCover = true;
                  }),
                  child: const Text('用样板'),
                ),
              if (sourceCover.isNotEmpty &&
                  (_coverPng.isNotEmpty || _useTemplateCover))
                TextButton(
                  onPressed: () => setState(() {
                    _coverPng = Uint8List(0);
                    _useTemplateCover = false;
                  }),
                  child: const Text('恢复原书封面'),
                ),
            ],
          ),
          const SizedBox(height: 9),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final entry in deskCoverStyles.entries)
                _SimpleChoice(
                  label: entry.value,
                  selected: entry.key == _coverStyle,
                  onTap: () => setState(() {
                    _coverStyle = entry.key;
                    _coverPng = Uint8List(0);
                    _useTemplateCover = true;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final entry in deskCoverPalettes.entries)
                _SimpleChoice(
                  label: entry.value,
                  selected: entry.key == _coverPalette,
                  dense: true,
                  onTap: () => setState(() {
                    _coverPalette = entry.key;
                    _coverPng = Uint8List(0);
                    _useTemplateCover = true;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            showSourceCover
                ? '默认沿用原书封面；点选样式、配色或「用样板」可改用模板封面。'
                : '封面会用当前书名与作者绘制；也可以选择自己的图片。',
            style: TextStyle(
              fontSize: 10.5,
              height: 1.5,
              color: palette.inkFaint,
            ),
          ),
        ],
      ),
    );
  }

  Widget _exportCard(BuildContext context, BookInspection result) {
    final palette = context.palette;
    final title = _title.text.trim().isEmpty ? '未命名' : _title.text.trim();
    final fileName = '${safeExportFileBase(title)}.$_format';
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
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const DeskSectionTitle('导出', note: '默认 EPUB', compact: true),
          const SizedBox(height: 9),
          DeskFieldLabel('目标阅读器'),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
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
            ],
          ),
          const SizedBox(height: 4),
          Text(
            widget.preferences.readerProfile.hint,
            style: TextStyle(
              fontSize: 11,
              height: 1.5,
              color: palette.inkFaint,
            ),
          ),
          const SizedBox(height: 10),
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
              fontSize: 11.5,
              height: 1.5,
              color: palette.inkSoft,
            ),
          ),
          const SizedBox(height: 10),
          DeskFieldLabel('保存到'),
          TextField(
            controller: _outputDirectory,
            style: const TextStyle(fontSize: 11.5, fontFamily: DeskType.sans),
            decoration: const InputDecoration(
              hintText: '选择输出文件夹',
              isDense: true,
              contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            ),
          ),
          const SizedBox(height: 7),
          Wrap(
            spacing: 7,
            runSpacing: 6,
            children: [
              OutlinedButton(
                onPressed: _busy ? null : _pickOutputDirectory,
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 8,
                  ),
                ),
                child: const Text('选择文件夹'),
              ),
              TextButton(
                onPressed: _busy
                    ? null
                    : () {
                        final next =
                            widget.preferences.effectiveOutputDirectory;
                        setState(() => _outputDirectory.text = next);
                      },
                child: const Text('恢复默认'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '将导出：$fileName（同名文件不会被覆盖）',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              height: 1.5,
              color: palette.inkFaint,
            ),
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
              style: TextStyle(fontSize: 11.5, color: palette.inkSoft),
            ),
          ],
          const SizedBox(height: 12),
          SizedBox(
            height: 42,
            child: FilledButton.icon(
              onPressed: _busy ? null : _export,
              icon: const Icon(Icons.ios_share_rounded, size: 18),
              label: Text(_busy ? '正在导出…' : '导出 ${ext.toUpperCase()}'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _successView(BuildContext context) {
    final palette = context.palette;
    final output = _output;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: DeskCard(
            padding: const EdgeInsets.fromLTRB(26, 24, 26, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(Icons.check_circle_rounded, size: 46, color: palette.jade),
                const SizedBox(height: 10),
                Text(
                  _success!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: DeskType.serif,
                    fontFamilyFallback: const ['SimSun'],
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    color: palette.ink,
                  ),
                ),
                if (output != null) ...[
                  const SizedBox(height: 8),
                  SelectableText(
                    output,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11.5, color: palette.inkFaint),
                  ),
                ],
                const SizedBox(height: 16),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (Platform.isWindows)
                      FilledButton.tonal(
                        onPressed: _revealOutput,
                        child: const Text('打开位置'),
                      ),
                    OutlinedButton(
                      onPressed: () {
                        setState(() {
                          _success = null;
                          _output = null;
                        });
                        widget.onHome();
                      },
                      child: const Text('回到首页'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SimpleChoice extends StatelessWidget {
  const _SimpleChoice({
    required this.label,
    required this.selected,
    required this.onTap,
    this.dense = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Material(
      color: selected ? palette.cinnabarWash : palette.cardSoft,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: dense ? 8 : 9,
            vertical: dense ? 4 : 5,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? palette.cinnabar : palette.line,
              width: selected ? 1.2 : 1,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: dense ? 10.5 : 11,
              height: 1.2,
              color: selected ? palette.cinnabar : palette.inkSoft,
              fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
            ),
          ),
        ),
      ),
    );
  }
}
