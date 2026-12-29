part of 'review_flow.dart';

extension ReviewFlowExport on ReviewFlowState {
  Future<void> _save() async {
    if (_busy) return;
    final ext = _format;
    final title = _title.text.trim();
    if (_formatted && title.isEmpty) {
      setState(() => _error = '请填写书名。');
      return;
    }
    final directory = _outputDirectory.text.trim();
    if (directory.isEmpty) {
      setState(() => _error = '请选择输出文件夹。');
      return;
    }
    final pendingLarge = _pendingLarge;
    if (pendingLarge.isNotEmpty) {
      final proceed = await _confirmLargeBeforeExport(pendingLarge);
      if (!mounted || !proceed) return;
    }
    setState(() {
      _error = _saved = null;
      _saving = _busy = true;
    });
    if (widget.embedded) widget.onStepChanged?.call(5);
    final conflicts = _decisions.keys.toSet().intersection(_keptLines);
    if (conflicts.isNotEmpty) {
      setState(() {
        _error = '同一行不能同时恢复清理和保留原文。';
        _saving = _busy = false;
      });
      return;
    }
    String? completionNotice;
    String? completedOutput;
    try {
      await _confirmCleanupBeforeExport();
      final base = _safeFileBase(title.isEmpty ? _name : title);
      final separator = directory.endsWith(r'\') || directory.endsWith('/')
          ? ''
          : Platform.pathSeparator;
      final output = '$directory$separator$base.$ext';
      completedOutput = output;
      if (widget.write == null) {
        await Directory(directory).create(recursive: true);
      }
      var fontBytes = Uint8List(0);
      var fontName = '';
      var fontExtension = '';
      if (_formatted && _fontKey != 'none') {
        final preset = deskFontPresets[_fontKey]!;
        try {
          final data = await rootBundle.load(preset.asset!);
          fontBytes = data.buffer.asUint8List(
            data.offsetInBytes,
            data.lengthInBytes,
          );
        } on Object {
          throw '字体文件未能读取，请取消嵌入字体或选择其他字体后重试。';
        }
        fontName = preset.family ?? '';
        fontExtension = preset.extension ?? '';
      }
      final subjects = _subjects.text
          .split(RegExp(r'[,，;；\n]'))
          .map((subject) => subject.trim())
          .where((subject) => subject.isNotEmpty)
          .take(64)
          .toList(growable: false);
      final language = _language.text.trim().isEmpty
          ? (widget.inspection?.isEpubSource == true ? '' : 'zh-CN')
          : _language.text.trim();
      final metadata = bridge.BookMetadata(
        translator: _translator.text.trim(),
        publisher: _publisher.text.trim(),
        isbn: _isbn.text.trim(),
        language: language,
        subjects: subjects,
        description: _description.text.trim(),
      );
      final customCss = _readerProfile.composeCss(_customCss.text);
      if (utf8.encode(customCss).length > 65536) {
        throw '预设样式与自定义 CSS 合计超过 64 KiB，请精简后再导出。';
      }
      final layout = bridge.LayoutPlan(
        fontSizePercent: _fontSize,
        lineHeightPercent: _lineHeight,
        pageMarginTenths: _margin,
        firstLineIndentTenths: _indent,
        fontName: fontName,
        fontBytes: fontBytes,
        fontExtension: fontExtension,
        tocPage: _tocPage,
        customCss: customCss,
        readerLayout: _readerLayout,
        mergeLines: _mergeLines,
        refreshIdentifier: _refreshIdentifier,
        preserveSourceCss: _preserveSourceCss,
      );
      final write = widget.write ?? _runTask;
      final receipt = await write(
        path: widget.path,
        fingerprint: widget.fingerprint,
        output: output,
        title: title,
        allowlist: [..._protected, ..._customEntries],
        edits: [
          for (final e in _decisions.entries)
            bridge.ReviewEdit(line: e.key, replacement: e.value),
        ],
        manualEdits: [
          for (final e in _manual.entries)
            if (e.value != null)
              bridge.ReviewEdit(line: e.key, replacement: e.value!),
          for (final split in _splits.values)
            bridge.ReviewEdit(line: split.line, replacement: split.replacement),
        ],
        joins: [
          for (final e in _manual.entries)
            if (e.value == null) e.key,
        ],
        plan: DesktopExportPlan(
          keepLines: _keptLines.toList()..sort(),
          author: _formatted ? _author.text.trim() : '',
          coverPng: _formatted ? _coverPng : const [],
          volumeStarts: [
            if (_formatted)
              for (final i in _volumeStarts.keys.toList()..sort())
                (chapterIndex: i, name: _volumeStarts[i]!),
          ],
          metadata: metadata,
          layout: layout,
        ),
      );
      if (!mounted) return;
      var warning = '';
      try {
        await widget.store?.addHistory({
          'timestamp': DateTime.now().toUtc().toIso8601String(),
          'source': widget.path,
          'output': output,
          'fingerprint': widget.fingerprint,
          'format': ext,
          'volumes': receipt.volumes,
          'chapters': receipt.chapters,
          'applied': receipt.applied,
          'outputHash': receipt.outputHash,
        });
      } on Exception {
        warning = '\n处理记录未能保存。';
      }
      if (!mounted) return;
      setState(() {
        _saved =
            '已另存 · ${receipt.volumes} 卷 ${receipt.chapters} 章 · 已修订 ${receipt.applied} 行\n$output$warning';
      });
      if (widget.embedded) {
        completionNotice =
            '导出完成 · ${receipt.volumes} 卷 · ${receipt.chapters} 章';
      }
      if (widget.embedded) widget.onStepChanged?.call(5);
    } on Object catch (e) {
      if (mounted && engineFailure(e).code == 'output.exists') {
        _timer?.cancel();
        _task?.dispose();
        _task = null;
        setState(() => _busy = _saving = false);
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            icon: Icon(
              Icons.error_outline_rounded,
              size: 38,
              color: context.palette.warning,
            ),
            title: const Text('目标文件已存在'),
            content: const Text('为保护已有文件，本次没有导出。请更换书名或保存文件夹后重试。'),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('修改保存位置'),
              ),
            ],
          ),
        );
      } else if (mounted) {
        setState(() => _notice(e));
      }
    } finally {
      _timer?.cancel();
      _task?.dispose();
      _task = null;
      if (mounted) {
        setState(() => _busy = _saving = false);
        if (widget.embedded) widget.onStepChanged?.call(5);
      }
    }
    if (mounted && completionNotice != null) {
      widget.onExportComplete?.call(completionNotice);
      if (completedOutput != null) {
        widget.onExportLocation?.call(completedOutput);
      }
    }
  }

  Future<void> _savePlan() async {
    final store = widget.store;
    if (store == null) return;
    var input = '';
    final result = await showDialog<({String name, bool delete})>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('保存复核方案'),
          content: TextField(
            onChanged: (value) => input = value,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: '方案名称',
              helperText: '含修订文字、人工切分和所选封面，保存在本机。同名覆盖。',
              helperMaxLines: 3,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(context, (name: input.trim(), delete: false)),
              child: const Text('保存'),
            ),
          ],
        );
      },
    );
    final name = result?.name;
    if (name == null || name.isEmpty || !mounted) return;
    final plan = <String, Object?>{
      'version': 4,
      'name': name,
      'path': widget.path,
      'fingerprint': widget.fingerprint,
      'protectedWords': List<String>.of(_protected),
      'keepLines': _keptLines.toList(),
      'edits': _decisions.map((key, value) => MapEntry('$key', value)),
      'manual': _manual.map((key, value) => MapEntry('$key', value)),
      'splits': [
        for (final split in _splits.values)
          <String, Object?>{
            'line': split.line,
            'chapterIndex': split.chapterIndex,
            'heading': split.heading,
            'replacement': split.replacement,
            'firstUnits': split.firstUnits,
            'secondUnits': split.secondUnits,
          },
      ],
      'largeConfirmed': _largeConfirmed.toList()..sort(),
      'format': _format,
      'epub': _formatted,
      'title': _title.text,
      'author': _author.text,
      'metadata': <String, Object?>{
        'translator': _translator.text,
        'publisher': _publisher.text,
        'isbn': _isbn.text,
        'language': _language.text,
        'subjects': _subjects.text,
        'description': _description.text,
      },
      'layout': <String, Object?>{
        'fontKey': _fontKey,
        'fontSize': _fontSize,
        'lineHeight': _lineHeight,
        'margin': _margin,
        'indent': _indent,
        'tocPage': _tocPage,
        'customCss': _customCss.text,
        'readerProfile': _readerProfile.id,
        'readerLayout': _readerLayout,
        'mergeLines': _mergeLines,
        'preserveSourceCss': _preserveSourceCss,
        'refreshIdentifier': _refreshIdentifier,
      },
      'outputDirectory': _outputDirectory.text,
      'volumeStarts': _volumeStarts.map(
        (key, value) => MapEntry('$key', value),
      ),
      'coverPng': _sessionCoverPng(),
      'savedAt': DateTime.now().toUtc().toIso8601String(),
    };
    try {
      await store.savePlan(plan);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('已保存方案“$name”')));
      }
    } on Exception {
      if (mounted) setState(() => _error = '无法保存复核方案，请检查配置目录权限。');
    }
  }

  Future<void> _loadPlan() async {
    final store = widget.store;
    if (store == null) return;
    final plans = await store.plans();
    if (!mounted) return;
    if (plans.isEmpty) {
      setState(() => _error = '还没有保存的复核方案。');
      return;
    }
    final plan = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('载入复核方案'),
        children: [
          for (final plan in plans)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, plan),
              child: Row(
                children: [
                  Expanded(child: Text(plan['name']?.toString() ?? '未命名方案')),
                  IconButton(
                    tooltip: '删除方案',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => Navigator.pop(context, <String, dynamic>{
                      '__deleteName': plan['name'],
                    }),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    if (plan == null || !mounted) return;
    if (plan['__deleteName'] case final String name) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('删除复核方案？'),
          content: Text('“$name”将从本机删除。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('删除'),
            ),
          ],
        ),
      );
      if (confirmed == true) {
        try {
          await store.deletePlan(name);
        } on Exception {
          if (mounted) setState(() => _error = '无法删除复核方案，请检查配置目录权限。');
        }
      }
      return;
    }
    final bound =
        plan['path'] == widget.path &&
        plan['fingerprint'] == widget.fingerprint;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('应用复核方案？'),
        content: Text(
          bound
              ? '将替换当前保护词、修订、卷首、书目信息、排版、封面、保存目录和导出格式。'
              : '书稿路径或指纹不同。仅应用保护词和导出格式，重新检查将清除当前 $_count 项修订和保留选择。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('应用方案'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() => _busy = true);
    try {
      if (plan['version'] != 1 &&
          plan['version'] != 2 &&
          plan['version'] != 3 &&
          plan['version'] != 4) {
        throw const FormatException();
      }
      final words = List<String>.from(plan['protectedWords'] as List);
      final savedFormat = plan['format'];
      final format =
          savedFormat is String && deskExportFormats.contains(savedFormat)
          ? savedFormat
          : plan['epub'] == true
          ? 'epub'
          : 'txt';
      final title = bound ? plan['title'] as String : _title.text;
      final author = bound ? plan['author'] as String : _author.text;
      final kept = bound ? Set<int>.from(plan['keepLines'] as List) : <int>{};
      final metadata = bound && plan['metadata'] is Map
          ? plan['metadata'] as Map
          : null;
      final layout = bound && plan['layout'] is Map
          ? plan['layout'] as Map
          : null;
      String meta(String key, String fallback) =>
          metadata?[key] is String ? metadata![key] as String : fallback;
      int layoutInt(String key, int fallback, int min, int max) {
        final value = layout?[key];
        if (value is num && value >= min && value <= max) {
          return value.toInt();
        }
        return fallback;
      }

      final layoutFont = layout?['fontKey'];
      final savedOutput = plan['outputDirectory'];
      Map<int, T> indexed<T>(String field, {int minimum = 1}) {
        if (!bound) return {};
        return (plan[field] as Map).map((key, value) {
          final n = int.parse(key as String);
          if (n < minimum || n > 0xffffffff) throw const FormatException();
          return MapEntry(n, value as T);
        });
      }

      final starts = indexed<String>('volumeStarts', minimum: 0);
      final edits = indexed<String>('edits');
      final manual = indexed<String?>('manual');
      final cover = bound
          ? base64Decode(plan['coverPng'] as String? ?? '')
          : _coverPng;
      if (edits.values.any((v) => v.contains(RegExp(r'[\r\n\x00]'))) ||
          manual.values.whereType<String>().any((v) => !_validBodyEdit(v))) {
        throw const FormatException();
      }
      final occupied = <int>{};
      for (final n in [
        ...kept,
        ...edits.keys,
        ...manual.keys,
        for (final e in manual.entries)
          if (e.value == null) e.key + 1,
      ]) {
        if (n < 1 || n > 0xffffffff || !occupied.add(n)) {
          throw const FormatException();
        }
      }
      final splits = <int, _SplitEntry>{};
      if (bound && plan['splits'] != null) {
        final raw = plan['splits'];
        if (raw is! List) throw const FormatException();
        for (final item in raw) {
          if (item is! Map) throw const FormatException();
          final line = item['line'];
          final chapterIndex = item['chapterIndex'];
          final heading = item['heading'];
          final replacement = item['replacement'];
          final firstUnits = item['firstUnits'];
          final secondUnits = item['secondUnits'];
          if (line is! int ||
              chapterIndex is! int ||
              heading is! String ||
              replacement is! String ||
              line < 1 ||
              line > 0xffffffff ||
              chapterIndex < 0 ||
              heading.trim().isEmpty ||
              heading.contains(RegExp(r'[\r\n\x00]')) ||
              replacement.contains(RegExp(r'[\r\x00]')) ||
              !replacement.contains('\n') ||
              replacement.length > 256 * 1024 ||
              occupied.contains(line)) {
            throw const FormatException();
          }
          splits[line] = _SplitEntry(
            line: line,
            chapterIndex: chapterIndex,
            heading: heading.trim(),
            replacement: replacement,
            firstUnits: firstUnits is int && firstUnits >= 0 ? firstUnits : 0,
            secondUnits: secondUnits is int && secondUnits >= 0
                ? secondUnits
                : 0,
          );
          occupied.add(line);
        }
      }
      final confirmed = <int>{};
      if (bound && plan['largeConfirmed'] != null) {
        final raw = plan['largeConfirmed'];
        if (raw is! List) throw const FormatException();
        for (final item in raw) {
          if (item is! int || item < 0) throw const FormatException();
          confirmed.add(item);
        }
      }
      final page = await widget.load(
        path: widget.path,
        fingerprint: widget.fingerprint,
        allowlist: [...words, ..._customEntries],
        offset: 0,
      );
      if (!mounted) return;
      if (kept.length + edits.length > page.total) {
        throw const FormatException();
      }
      setState(() {
        _protected
          ..clear()
          ..addAll(words);
        _format = format;
        _title.text = title;
        _author.text = author;
        if (bound) {
          _translator.text = meta('translator', _translator.text);
          _publisher.text = meta('publisher', _publisher.text);
          _isbn.text = meta('isbn', _isbn.text);
          _language.text = meta('language', _language.text);
          _subjects.text = meta('subjects', _subjects.text);
          _description.text = meta('description', _description.text);
          _fontKey =
              layoutFont is String && deskFontPresets.containsKey(layoutFont)
              ? layoutFont
              : widget.preferences.defaultFont;
          _fontSize = layoutInt(
            'fontSize',
            widget.preferences.layoutFontSize,
            60,
            200,
          );
          _lineHeight = layoutInt(
            'lineHeight',
            widget.preferences.layoutLineHeight,
            100,
            300,
          );
          _margin = layoutInt('margin', widget.preferences.layoutMargin, 1, 40);
          _indent = layoutInt('indent', widget.preferences.layoutIndent, 0, 40);
          _tocPage = layout?['tocPage'] is bool
              ? layout!['tocPage'] as bool
              : widget.preferences.tocPage;
          final css = layout?['customCss'];
          _customCss.text = css is String && css.length <= 65536 ? css : '';
          _readerProfile = ReaderProfile.fromId(layout?['readerProfile']);
          final savedReaderLayout = layout?['readerLayout'];
          if (savedReaderLayout is String &&
              const [
                'standard',
                'no-indent',
                'preserve',
              ].contains(savedReaderLayout)) {
            _readerLayout = savedReaderLayout;
          }
          final savedMerge = layout?['mergeLines'];
          if (savedMerge is bool) _mergeLines = savedMerge;
          final savedPreserveCss = layout?['preserveSourceCss'];
          if (savedPreserveCss is bool) _preserveSourceCss = savedPreserveCss;
          final savedRefresh = layout?['refreshIdentifier'];
          if (savedRefresh is bool) _refreshIdentifier = savedRefresh;
          _layoutPreset = _matchingLayoutPreset();
          if (savedOutput is String && savedOutput.trim().isNotEmpty) {
            _outputDirectory.text = savedOutput.trim();
          }
        }
        if (bound) _volumeStarts = starts;
        _keptLines
          ..clear()
          ..addAll(kept);
        _decisions
          ..clear()
          ..addAll(edits);
        _manual
          ..clear()
          ..addAll(manual);
        _splits
          ..clear()
          ..addAll(splits);
        _largeConfirmed
          ..clear()
          ..addAll(confirmed);
        _coverPng = cover;
        _reviewCategory = _defaultCategory(page);
        _expandedReviewCategory = null;
        _categoryItemPage = 0;
        _invalidateCategoryInventory();
        _page = page;
        _select(0);
      });
      if (_tab == _Tab.cleanup && _cleanTab == _CleanTab.review) {
        final row = _current;
        if (row != null) _recenterReviewWindow(row.line);
      }
      if (bound) widget.onRestoreVolumes?.call(starts);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('已应用方案“${plan['name']}”')));
    } on Object catch (e) {
      if (mounted) {
        setState(() => _error = engineFailure(e, '复核方案不可用，已保留当前修订。').message);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bridge.ExportReceipt> _runTask({
    required String path,
    required String fingerprint,
    required String output,
    required String title,
    required List<String> allowlist,
    required List<bridge.ReviewEdit> edits,
    required List<bridge.ReviewEdit> manualEdits,
    required List<int> joins,
    DesktopExportPlan? plan,
  }) => _startTask().run(
    path: path,
    fingerprint: fingerprint,
    output: output,
    title: title,
    allowlist: allowlist,
    edits: edits,
    manualEdits: manualEdits,
    joins: joins,
    plan: bridge.DesktopPlan(
      keepLines: plan?.keepLines ?? const [],
      author: plan?.author ?? '',
      coverPng: Uint8List.fromList(plan?.coverPng ?? const []),
      volumeStarts: [
        for (final v
            in plan?.volumeStarts ??
                const <({int chapterIndex, String name})>[])
          bridge.VolumeStart(chapterIndex: v.chapterIndex, name: v.name),
      ],
      metadata:
          plan?.metadata ??
          const bridge.BookMetadata(
            translator: '',
            publisher: '',
            isbn: '',
            language: 'zh-CN',
            subjects: <String>[],
            description: '',
          ),
      layout:
          plan?.layout ??
          bridge.LayoutPlan(
            fontSizePercent: 0,
            lineHeightPercent: 0,
            pageMarginTenths: 0,
            firstLineIndentTenths: 0,
            fontName: '',
            fontBytes: Uint8List(0),
            fontExtension: '',
            tocPage: false,
            customCss: '',
            readerLayout: 'standard',
            mergeLines: false,
            refreshIdentifier: false,
            preserveSourceCss: false,
          ),
    ),
  );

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
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('无法打开文件夹选择器，请直接输入路径。')));
      }
    }
    final path = selected;
    if (!mounted || path == null) return;
    setState(() => _outputDirectory.text = path);
  }

  Future<void> _pickCover() async {
    final file = await openFile(
      acceptedTypeGroups: [
        XTypeGroup(
          label: '图片（PNG / JPEG / WebP）',
          extensions: ['png', 'jpg', 'jpeg', 'webp'],
        ),
      ],
    );
    if (file == null || !mounted) return;
    final length = await file.length();
    if (length > 16 * 1024 * 1024 || length < 12) {
      setState(() => _error = '请选择不超过 16 MiB 的有效 PNG、JPEG 或 WebP 图片。');
      return;
    }
    final bytes = await file.readAsBytes();
    if (bytes.length > 16 * 1024 * 1024 || bytes.length < 12) {
      setState(() => _error = '请选择不超过 16 MiB 的有效 PNG、JPEG 或 WebP 图片。');
      return;
    }
    final isPng =
        bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4e &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0d &&
        bytes[5] == 0x0a &&
        bytes[6] == 0x1a &&
        bytes[7] == 0x0a;
    final isJpeg =
        bytes.length >= 3 &&
        bytes[0] == 0xff &&
        bytes[1] == 0xd8 &&
        bytes[2] == 0xff;
    final isWebp =
        bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50;
    if ((!isPng && !isJpeg && !isWebp) ||
        (isPng && _pngDimensions(bytes) == null)) {
      setState(() => _error = '请选择不超过 16 MiB 的有效 PNG、JPEG 或 WebP 图片。');
      return;
    }
    var normalized = Uint8List(0);
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final image = frame.image;
      final width = image.width;
      final height = image.height;
      if (width <= 0 || height <= 0 || width * height > 64000000) {
        image.dispose();
        codec.dispose();
        throw const FormatException();
      }
      if (isPng) {
        normalized = bytes;
      } else {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        if (data == null) {
          image.dispose();
          codec.dispose();
          throw const FormatException();
        }
        final png = data.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
        if (png.length > 16 * 1024 * 1024 || _pngDimensions(png) == null) {
          image.dispose();
          codec.dispose();
          throw const FormatException();
        }
        normalized = png;
      }
      image.dispose();
      codec.dispose();
    } on Object {
      if (mounted) {
        setState(() => _error = '请选择有效且不超过 64 百万像素的 PNG、JPEG 或 WebP 图片。');
      }
      return;
    }
    if (!mounted) return;
    setState(() => _coverPng = normalized);
  }

  Future<void> _generateCover() async {
    try {
      final bytes = await renderCoverPng(
        title: _title.text.trim().isEmpty ? '无题' : _title.text.trim(),
        author: _author.text.trim(),
        styleKey: _coverStyle,
        paletteKey: _coverPalette,
      );
      if (mounted) setState(() => _coverPng = bytes);
    } on Object {
      if (mounted) {
        setState(() => _error = '封面生成未完成，请稍后重试。');
      }
    }
  }

  bridge.ExportTask _startTask() {
    final task = bridge.createExportTask();
    setState(() {
      _task = task;
      _stage = '';
      _stopping = false;
    });
    _timer = Timer.periodic(const Duration(milliseconds: 150), (_) {
      final stage = task.stage();
      if (stage != _stage) setState(() => _stage = stage);
    });
    return task;
  }

  void _cancelExport() {
    _task?.cancel();
    setState(() => _stopping = true);
  }

  void _close() {
    if (_busy) return;
    if (widget.embedded) {
      widget.onStepChanged!(0);
    } else if (_pendingNavigation != null) {
      setState(() => _pendingNavigation = null);
    } else if (!_confirmExit && unsaved) {
      setState(() => _confirmExit = true);
    } else {
      Navigator.of(context).pop();
    }
  }

  List<_SplitEntry> _splitsFor(int chapterIndex) {
    final found =
        _splits.values
            .where((split) => split.chapterIndex == chapterIndex)
            .toList()
          ..sort((a, b) => a.line.compareTo(b.line));
    return found;
  }

  bool _isLargeResolved(_LargeChapter chapter) =>
      _splitsFor(chapter.chapterIndex).isNotEmpty ||
      _largeConfirmed.contains(chapter.chapterIndex);

  List<_LargeChapter> get _pendingLarge => [
    for (final chapter in _large)
      if (!_isLargeResolved(chapter)) chapter,
  ];

  void _toggleLargeConfirmed(_LargeChapter chapter) {
    setState(() {
      if (!_largeConfirmed.remove(chapter.chapterIndex)) {
        _largeConfirmed.add(chapter.chapterIndex);
      }
    });
  }

  void _confirmAllLarge() {
    setState(() {
      _largeConfirmed.addAll(_large.map((chapter) => chapter.chapterIndex));
    });
  }

  Future<bool> _confirmLargeBeforeExport(List<_LargeChapter> pending) async {
    final keepCount = pending
        .where((chapter) => chapter.keepRecommended)
        .length;
    final splitCount = pending.length - keepCount;
    final breakdown = keepCount == 0
        ? '建议先复核切分方案。'
        : '其中 $keepCount 个建议确认保留'
              '${splitCount > 0 ? '，$splitCount 个建议切分' : ''}。';
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('仍有 ${pending.length} 个超大章节未确认'),
        content: Text('这些章节超过 2 万字。$breakdown\n可在「清理正文 → 超大章」逐章处理，或全部保留并导出。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop('cancel'),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop('go'),
            child: const Text('去处理'),
          ),
          FilledButton(
            key: const ValueKey('confirm-large-export'),
            onPressed: () => Navigator.of(context).pop('confirm'),
            child: const Text('全部确认保留并继续'),
          ),
        ],
      ),
    );
    if (!mounted) return false;
    if (choice == 'confirm') {
      setState(() {
        _largeConfirmed.addAll(pending.map((chapter) => chapter.chapterIndex));
        _error = null;
      });
      return true;
    }
    if (choice == 'go') {
      setState(() {
        _tab = _Tab.cleanup;
        _cleanTab = _CleanTab.large;
        _saved = _error = null;
      });
      if (widget.embedded) widget.onStepChanged?.call(2);
    }
    return false;
  }

  void _removeSplit(_SplitEntry split) {
    setState(() => _splits.remove(split.line));
  }

  Future<void> _openSplitDialog(_LargeChapter chapter) async {
    final result = await showDialog<List<_SplitEntry>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _SplitDialog(
        chapter: chapter,
        loadLines: (start, count) => widget.loadLargeLines(
          path: widget.path,
          fingerprint: widget.fingerprint,
          startLine: start,
          count: count,
        ),
        loadPlan: () => widget.loadSplitPlan(
          path: widget.path,
          fingerprint: widget.fingerprint,
          allowlist: [..._protected, ..._customEntries],
          chapterIndex: chapter.chapterIndex,
        ),
        preview: (line, heading) => widget.previewSplit(
          path: widget.path,
          fingerprint: widget.fingerprint,
          allowlist: [..._protected, ..._customEntries],
          chapterIndex: chapter.chapterIndex,
          line: line,
          heading: heading,
        ),
      ),
    );
    if (result == null || result.isEmpty || !mounted) return;
    int? conflict;
    for (final entry in result) {
      if (_manual.containsKey(entry.line) ||
          _manual.containsKey(entry.line - 1) ||
          _decisions.containsKey(entry.line) ||
          _keptLines.contains(entry.line) ||
          _splits.containsKey(entry.line)) {
        conflict = entry.line;
        break;
      }
    }
    if (conflict != null) {
      setState(() {
        _error = '第 $conflict 行已有修订、保留或切分；请先撤销对应的行操作再重试。';
      });
      return;
    }
    setState(() {
      for (final entry in result) {
        _splits[entry.line] = entry;
      }
      _largeConfirmed.remove(chapter.chapterIndex);
      _error = null;
    });
  }
}
