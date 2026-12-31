part of 'review_flow.dart';

extension _FlowExportPage on ReviewFlowState {
  String get _exportTitle {
    final value = _title.text.trim();
    return value.isEmpty ? _name : value;
  }

  String get _exportFormat => _format;

  Widget _exportPage(bool wide, bool short) {
    if (!_inventoryComplete &&
        !_inventoryAttempted &&
        !_inventoryLoading &&
        _page != null) {
      _inventoryAttempted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_loadCategoryInventory());
      });
    }
    if (_saved != null) {
      final actions = <Widget>[
        OutlinedButton(
          onPressed: () {
            setState(() => _saved = null);
            if (widget.embedded) widget.onStepChanged?.call(5);
          },
          child: const Text('另存一份'),
        ),
        if (widget.embedded)
          FilledButton(
            onPressed: () => _switch(_Tab.cleanup),
            child: const Text('返回清理'),
          )
        else
          FilledButton(onPressed: _close, child: const Text('完成')),
      ];
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: DeskCard(
            padding: const EdgeInsets.all(24),
            child: _message(_saved!, actions),
          ),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final fill = box.maxWidth >= 1040 && box.maxHeight >= 520;
        if (fill) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 5,
                child: _exportCoverCard(context, fillHeight: true),
              ),
              DeskGrid.columnGap,
              Expanded(
                flex: 4,
                child: _exportDetails(context, fillHeight: true),
              ),
            ],
          );
        }
        final cover = _exportCoverCard(context, fillHeight: false);
        final details = _exportDetails(context, fillHeight: false);
        return SingleChildScrollView(
          child: box.maxWidth >= 980
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 5, child: cover),
                    DeskGrid.columnGap,
                    Expanded(flex: 4, child: details),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [cover, DeskGrid.rowGap, details],
                ),
        );
      },
    );
  }

  Widget _exportCoverCard(BuildContext context, {required bool fillHeight}) {
    final palette = context.palette;
    final preview = _exportCoverPreview(context);
    final title = Text(
      _title.text.trim().isEmpty ? '未填写书名' : _title.text.trim(),
      textAlign: TextAlign.center,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontFamily: DeskType.serif,
        fontFamilyFallback: const ['SimSun'],
        fontSize: DeskType.body,
        color: palette.inkSoft,
      ),
    );
    const header = DeskSectionTitle('封面', note: '导出后显示在书架上', compact: true);
    if (!fillHeight) {
      return DeskCard(
        key: const ValueKey('export-cover-card'),
        padding: DeskGrid.panel,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            DeskGrid.titleGap,
            Center(child: SizedBox(width: 300, height: 400, child: preview)),
            const SizedBox(height: 9),
            title,
          ],
        ),
      );
    }
    return DeskCard(
      key: const ValueKey('export-cover-card'),
      padding: DeskGrid.panel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          DeskGrid.titleGap,
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 380,
                  maxHeight: 500,
                ),
                child: AspectRatio(aspectRatio: 3 / 4, child: preview),
              ),
            ),
          ),
          const SizedBox(height: 10),
          title,
        ],
      ),
    );
  }

  Widget _exportCoverPreview(BuildContext context) {
    final palette = context.palette;
    if (_coverPng.isEmpty) {
      return Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: palette.paperDeep.withValues(alpha: .5),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: palette.line),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '书',
              style: TextStyle(
                fontFamily: DeskType.serif,
                fontSize: 68,
                color: palette.inkFaint.withValues(alpha: .68),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '还没有封面',
              style: TextStyle(
                fontSize: DeskType.label,
                color: palette.inkFaint,
              ),
            ),
            const SizedBox(height: 6),
            TextButton(
              onPressed: () => _switch(_Tab.info),
              child: const Text('去第 4 步生成'),
            ),
          ],
        ),
      );
    }
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        boxShadow: [
          BoxShadow(
            color: palette.shadowStrong.withValues(alpha: .55),
            blurRadius: 22,
            offset: const Offset(5, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: Image.memory(
          _coverPng,
          key: const ValueKey('cover-preview'),
          fit: BoxFit.cover,
        ),
      ),
    );
  }

  Widget _exportDetails(BuildContext context, {required bool fillHeight}) {
    final palette = context.palette;
    final title = _exportTitle;
    final ext = _exportFormat;
    final fileName = '${_safeFileBase(title)}.$ext';
    final author = _author.text.trim();
    final translator = _translator.text.trim();
    final subjects = _subjects.text.trim();
    final lowerPath = widget.path.toLowerCase();
    final extracted = !lowerPath.endsWith('.txt');
    final keepsRich =
        lowerPath.endsWith('.epub') || lowerPath.endsWith('.docx');
    final profilePrefix = _readerProfile == ReaderProfile.generic
        ? ''
        : '${_readerProfile.label} · ';
    final layoutLine = _formatted
        ? '$profilePrefix$_fontLabel · $_fontSize% · 行高 ${(_lineHeight / 100).toStringAsFixed(2)}'
        : 'TXT 纯文本 · 不应用排版';
    final description = switch (_format) {
      'txt' =>
        keepsRich
            ? 'UTF-8 纯文本。图片标为 [插图]，表格单元格用制表符分隔。'
            : 'UTF-8 纯文本。未修改的行保留原始换行。',
      'epub' =>
        extracted
            ? (lowerPath.endsWith('.epub')
                  ? '默认沿用原封面和目录，保留支持的插图、脚注、内部链接和正文格式。'
                  : '生成目录和书目，保留支持的插图、表格、脚注和正文格式。封面需另设。')
            : '包含卷章目录、书目、封面和排版。',
      'azw3' ||
      'kfx' => keepsRich ? '包含正文、支持的插图、目录和书名。复杂版式以阅读器显示为准。' : '包含正文、目录、书名和封面。',
      _ => '',
    };
    final formatNote = switch (_format) {
      'txt' => 'TXT 不受书目、排版和字体影响。',
      'epub' => 'EPUB 3 可直接阅读或在本机转为其他格式。',
      'azw3' => '适用于 Kindle 设备和阅读应用。',
      'kfx' => '实验格式，适用于较新的 Kindle。封面和目录显示因设备而异。',
      _ => '',
    };
    final output = _outputDirectory.text.trim();
    final summarySection = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DeskSectionTitle('书目', compact: true),
        const SizedBox(height: 7),
        Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: DeskType.serif,
            fontFamilyFallback: const ['SimSun'],
            fontSize: DeskType.title,
            fontWeight: FontWeight.w600,
            color: palette.ink,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          [
            if (author.isNotEmpty) author else '作者未填写',
            if (translator.isNotEmpty) '译 $translator',
            if (widget.volumeCount != null && widget.chapterCount != null)
              '${widget.volumeCount} 卷 ${widget.chapterCount! + _splits.length} 章${_splits.isNotEmpty ? '（含人工切分 ${_splits.length} 处）' : ''}',
            if (widget.inspection != null &&
                widget.inspection!.characterCount > 0)
              formatWordCount(widget.inspection!.characterCount),
          ].join('  ·  '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: DeskType.caption, color: palette.inkSoft),
        ),
        const SizedBox(height: 7),
        _exportInfoLine(context, '文件名', fileName),
        _exportInfoLine(context, '排版', layoutLine),
        if (subjects.isNotEmpty) _exportInfoLine(context, '分类', subjects),
        const SizedBox(height: 6),
        Divider(height: 1, color: palette.lineSoft),
        const SizedBox(height: 6),
        Text(
          '自动清理 $_automatic 条 · 保留原文 ${_keptLines.length} 条 · 手工修订 ${_manual.length + _decisions.length} 项${_splits.isNotEmpty ? ' · 人工切分 ${_splits.length} 处' : ''}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: DeskType.caption,
            height: 1.45,
            color: palette.inkFaint,
          ),
        ),
      ],
    );
    final formatSection = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DeskSectionTitle('导出格式', compact: true),
        const SizedBox(height: 8),
        DeskSegmented<String>(
          value: _format,
          options: const [
            ('epub', 'EPUB 3'),
            ('azw3', 'AZW3'),
            ('kfx', 'KFX'),
            ('txt', 'UTF-8 TXT'),
          ],
          onChanged: _busy
              ? null
              : (value) => setState(() {
                  if (deskExportFormats.contains(value)) _format = value;
                }),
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
        const SizedBox(height: 5),
        Text(
          formatNote,
          style: TextStyle(fontSize: DeskType.caption, color: palette.inkFaint),
        ),
        if (_format == 'epub') ...[
          const SizedBox(height: 4),
          Tooltip(
            message: '保留原书 CSS 和 class，移除 @import 和外部链接。字号、行距和缩进仍按当前设置导出。',
            child: DeskCheck(
              value: _preserveSourceCss,
              label: '保留原书 CSS 样式',
              onChanged: (value) => setState(() => _preserveSourceCss = value),
            ),
          ),
        ],
      ],
    );
    final destinationSection = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DeskSectionTitle('保存到', compact: true),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey('export-directory'),
          controller: _outputDirectory,
          style: const TextStyle(
            fontSize: DeskType.caption,
            fontFamily: DeskType.sans,
          ),
          decoration: const InputDecoration(
            hintText: '选择输出文件夹',
            contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          ),
        ),
        const SizedBox(height: 7),
        Wrap(
          spacing: 7,
          runSpacing: 6,
          children: [
            OutlinedButton(
              onPressed: _pickOutputDirectory,
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 8,
                ),
              ),
              child: const Text('选择文件夹'),
            ),
            TextButton(
              onPressed: () => setState(
                () => _outputDirectory.text =
                    widget.preferences.effectiveOutputDirectory,
              ),
              child: const Text('恢复默认'),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Text(
          output.isEmpty ? '将导出：$fileName' : '将导出：$fileName（目标已存在时引擎会拒绝覆盖）',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: DeskType.caption,
            height: 1.5,
            color: palette.inkFaint,
          ),
        ),
        const SizedBox(height: 10),
        ExportPreflightCard(
          hasTitle: _title.text.trim().isNotEmpty,
          hasCover: _coverPng.isNotEmpty,
          pendingCleanup: _inventoryState.progress.pending,
          pendingLarge: _pendingLarge.length,
          complete: _inventoryComplete,
          busy: _busy,
          error: _inventoryError,
          onMetadata: () => _switch(_Tab.info),
          onCleanup: () {
            _switch(_Tab.cleanup);
            setState(() => _cleanTab = _CleanTab.review);
            if (_inventoryError != null) unawaited(_loadCategoryInventory());
          },
          onStructure:
              widget.onOpenStructureWorkspace ??
              () {
                _switch(_Tab.cleanup);
                setState(() => _cleanTab = _CleanTab.large);
              },
        ),
        if (!widget.embedded) ...[
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: _busy ? null : _save,
              icon: const Icon(Icons.save_alt_rounded, size: 17),
              label: const Text('开始导出'),
            ),
          ),
        ] else ...[
          const SizedBox(height: 7),
          Text(
            '确认后点击右下角「导出并完成」。',
            style: TextStyle(
              fontSize: DeskType.caption,
              color: palette.inkFaint,
            ),
          ),
        ],
      ],
    );
    if (!fillHeight) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DeskCard(
            key: const ValueKey('export-details-card'),
            padding: DeskGrid.panel,
            child: summarySection,
          ),
          DeskGrid.rowGap,
          DeskCard(padding: DeskGrid.panel, child: formatSection),
          DeskGrid.rowGap,
          DeskCard(padding: DeskGrid.panel, child: destinationSection),
        ],
      );
    }
    return DeskCard(
      key: const ValueKey('export-details-card'),
      padding: DeskGrid.panel,
      child: LayoutBuilder(
        builder: (context, box) {
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  summarySection,
                  Divider(height: 1, color: palette.lineSoft),
                  formatSection,
                  Divider(height: 1, color: palette.lineSoft),
                  destinationSection,
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _exportInfoLine(BuildContext context, String label, String value) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 46,
            child: Text(
              label,
              style: TextStyle(
                fontSize: DeskType.caption,
                color: palette.inkFaint,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: DeskType.caption,
                color: palette.inkSoft,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
