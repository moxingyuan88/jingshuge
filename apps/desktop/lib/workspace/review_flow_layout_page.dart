part of 'review_flow.dart';

extension _FlowLayout on ReviewFlowState {
  String get _fontLabel => deskFontPresets[_fontKey]?.label ?? '系统宋体（不嵌入）';

  String? get _fontFamily => deskFontPresets[_fontKey]?.family;

  Widget _layoutPage(bool wide, bool short) {
    return LayoutBuilder(
      builder: (context, box) {
        final sideBySide = box.maxWidth >= 760;
        final preview = _layoutPreviewCard(context);
        final controls = _layoutControlsCard(context, scroll: sideBySide);
        if (!sideBySide) {
          return SingleChildScrollView(
            child: Column(
              children: [
                SizedBox(height: 360, child: preview),
                DeskGrid.rowGap,
                controls,
              ],
            ),
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(flex: 5, child: preview),
            DeskGrid.columnGap,
            Expanded(flex: 4, child: controls),
          ],
        );
      },
    );
  }

  Widget _layoutPreviewCard(BuildContext context) {
    final palette = context.palette;
    final family = _fontFamily ?? DeskType.serif;
    final chapterTitle = widget.inspection?.outline?.volumes
        .expand((volume) => volume.chapters)
        .firstOrNull
        ?.title;
    final paragraphs = _chapterPreview
        .split(_mergeLines ? RegExp(r'\n\s*\n+') : RegExp(r'\n'))
        .map(
          (text) => _mergeLines
              ? text
                    .replaceAllMapped(
                      RegExp(r'([A-Za-z0-9])\n(?=[A-Za-z0-9])'),
                      (match) => '${match[1]} ',
                    )
                    .replaceAll('\n', '')
                    .trim()
              : _readerLayout == 'preserve'
              ? text
              : text.trim(),
        )
        .where((text) => text.isNotEmpty)
        .take(28);
    final size = 15.5 * _fontSize / 100;
    final height = _lineHeight / 100;
    final indentUnits = _readerLayout == 'indent-css'
        ? 2
        : _readerLayout == 'standard'
        ? (_indent == 0 ? 2 : (_indent / 10).ceil())
        : 0;
    final indent = size * indentUnits;
    final bodyStyle = TextStyle(
      fontFamily: family,
      fontFamilyFallback: const ['净书阁宋体', 'SimSun'],
      fontSize: size,
      height: height,
      color: palette.ink,
      decoration: TextDecoration.none,
    );
    Widget paragraph(String text, {bool indentFirst = true}) => Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Text.rich(
        TextSpan(
          children: [
            if (indentFirst && indent > 0)
              WidgetSpan(
                alignment: PlaceholderAlignment.baseline,
                baseline: TextBaseline.alphabetic,
                child: SizedBox(width: indent),
              ),
            TextSpan(text: text),
          ],
        ),
        textAlign: _readerLayout == "preserve"
            ? TextAlign.start
            : TextAlign.justify,
        style: bodyStyle,
      ),
    );
    return DeskCard(
      padding: DeskGrid.panel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DeskSectionTitle(
            '本书预览',
            note: chapterTitle?.trim().isNotEmpty == true
                ? chapterTitle!.trim()
                : '第一章',
            compact: true,
            trailing: TextButton(
              onPressed: () => setState(() => _phonePreview = !_phonePreview),
              child: Text(_phonePreview ? '恢复宽屏' : '手机预览'),
            ),
          ),
          DeskGrid.titleGap,
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: _phonePreview ? 375 : double.infinity,
                ),
                child: SizedBox.expand(
                  child: Container(
                    decoration: BoxDecoration(
                      color: palette.cardRaised,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: palette.line),
                      boxShadow: [
                        BoxShadow(
                          color: palette.shadowSoft,
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(
                        18 + _margin * 1.4,
                        22,
                        18 + _margin * 1.4,
                        22,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            chapterTitle?.trim().isNotEmpty == true
                                ? chapterTitle!.trim()
                                : '第一章',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: family,
                              fontFamilyFallback: const ['净书阁宋体', 'SimSun'],
                              fontSize: size * 1.28,
                              height: 1.45,
                              fontWeight: FontWeight.w600,
                              color: palette.ink,
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (_chapterPreviewLoading)
                            const DeskLoadingIndicator(
                              title: '正在读取第一章',
                              detail: '只读取预览所需的少量正文。',
                            )
                          else if (_chapterPreview.isEmpty)
                            Text('本章暂无正文预览。', style: bodyStyle)
                          else
                            for (final text in paragraphs) paragraph(text),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 7),
          Text(
            _phonePreview ? '375 逻辑像素预览，实际效果取决于阅读器。' : '用第一章预览字体、行高、页边距和缩进。',
            style: TextStyle(
              fontSize: DeskType.caption,
              height: 1.5,
              color: palette.inkFaint,
            ),
          ),
        ],
      ),
    );
  }

  Widget _layoutControlsCard(BuildContext context, {required bool scroll}) {
    return DeskCard(
      padding: DeskGrid.panel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const DeskSectionTitle('正文', note: '临时调整，不写回设置', compact: true),
          DeskGrid.titleGap,
          if (scroll)
            Expanded(
              child: SingleChildScrollView(
                key: const ValueKey('layout-controls-scroll'),
                padding: const EdgeInsets.only(right: 2),
                child: _layoutControls(context),
              ),
            )
          else
            _layoutControls(context),
        ],
      ),
    );
  }

  Widget _layoutControls(BuildContext context) {
    final palette = context.palette;
    final labelStyle = TextStyle(
      fontSize: DeskType.label,
      color: palette.inkSoft,
      fontWeight: FontWeight.w600,
    );

    Widget heading(String text, {String? value}) => Row(
      children: [
        Text(text, style: labelStyle),
        if (value != null) ...[
          const Spacer(),
          Flexible(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: DeskType.caption,
                color: palette.cinnabar,
              ),
            ),
          ),
        ],
      ],
    );

    Widget inlineHeading(String text, Widget control) => Row(
      children: [
        SizedBox(width: 72, child: Text(text, style: labelStyle)),
        Expanded(child: control),
      ],
    );

    Widget paired(Widget control, Widget check) => Row(
      children: [
        Expanded(flex: 5, child: control),
        const SizedBox(width: 14),
        Expanded(flex: 3, child: check),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heading('目标阅读器'),
        const SizedBox(height: 6),
        DeskSegmented<ReaderProfile>(
          value: _readerProfile,
          options: [
            for (final profile in ReaderProfile.values)
              (profile, profile.label),
          ],
          compact: true,
          expand: true,
          allowReselect: true,
          onChanged: _selectReaderProfile,
        ),
        const SizedBox(height: 5),
        Text(
          _readerProfile.hint,
          style: TextStyle(
            fontSize: DeskType.caption,
            height: 1.45,
            color: palette.inkFaint,
          ),
        ),
        const SizedBox(height: 8),
        inlineHeading(
          '排版预设',
          DeskSegmented<String>(
            value: _layoutPreset,
            options: const [
              ('标准', '标准'),
              ('舒朗', '舒朗'),
              ('紧凑', '紧凑'),
              ('自定义', '自定义'),
            ],
            compact: true,
            expand: true,
            onChanged: (value) {
              final preset = _layoutPresets[value];
              setState(() {
                _layoutPreset = value;
                if (preset != null) {
                  _fontSize = preset.fontSize;
                  _lineHeight = preset.lineHeight;
                  _margin = preset.margin;
                  _indent = preset.indent;
                }
              });
            },
          ),
        ),
        const SizedBox(height: 6),
        inlineHeading(
          '段落样式',
          DeskSegmented<String>(
            value: _readerLayout,
            options: const [
              ('standard', '标准段落'),
              ('indent-css', '书内缩进'),
              ('no-indent', '不缩进'),
              ('preserve', '保留原样'),
            ],
            compact: true,
            expand: true,
            onChanged: (value) => setState(() => _readerLayout = value),
          ),
        ),
        const SizedBox(height: 8),
        heading('字体', value: _fontLabel),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (context, constraints) {
            const gap = 5.0;
            final width = (constraints.maxWidth - gap * 5) / 6;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final entry in deskFontPresets.entries)
                  SizedBox(
                    width: width,
                    child: _MiniChoice(
                      label: entry.key == 'none' ? '不嵌入' : entry.value.label,
                      selected: entry.key == _fontKey,
                      dense: true,
                      onTap: () => setState(() => _fontKey = entry.key),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 8),
        paired(
          DeskLabeledSlider(
            label: '字号',
            valueLabel: '$_fontSize%',
            value: _fontSize.toDouble(),
            min: 60,
            max: 200,
            divisions: 28,
            onChanged: (value) => setState(() {
              _fontSize = value.round();
              _layoutPreset = '自定义';
            }),
          ),
          Tooltip(
            message: '在正文前添加可跳转到各章的目录页。',
            child: DeskCheck(
              value: _tocPage,
              label: '正文目录页',
              onChanged: (value) => setState(() => _tocPage = value),
            ),
          ),
        ),
        paired(
          DeskLabeledSlider(
            label: '行高',
            valueLabel: (_lineHeight / 100).toStringAsFixed(2),
            value: _lineHeight.toDouble(),
            min: 100,
            max: 300,
            divisions: 40,
            onChanged: (value) => setState(() {
              _lineHeight = value.round();
              _layoutPreset = '自定义';
            }),
          ),
          Tooltip(
            message: '合并段内断行，保留空行分段。',
            child: DeskCheck(
              value: _mergeLines,
              label: '合并软换行',
              onChanged: (value) => setState(() => _mergeLines = value),
            ),
          ),
        ),
        paired(
          DeskLabeledSlider(
            label: '左右边距',
            valueLabel: '${(_margin / 10).toStringAsFixed(1)}em',
            value: _margin.toDouble(),
            min: 0,
            max: 40,
            divisions: 40,
            onChanged: (value) => setState(() {
              _margin = value.round();
              _layoutPreset = '自定义';
            }),
          ),
          Tooltip(
            message: '生成新标识，避免阅读器沿用缓存的排版或封面。',
            child: DeskCheck(
              value: _refreshIdentifier,
              label: '刷新书籍标识',
              onChanged: (value) => setState(() => _refreshIdentifier = value),
            ),
          ),
        ),
        paired(
          DeskLabeledSlider(
            label: '首行缩进',
            valueLabel: '${(_indent / 10).toStringAsFixed(1)}em',
            value: _indent.toDouble(),
            min: 0,
            max: 40,
            divisions: 8,
            onChanged: (value) => setState(() {
              _indent = value.round();
              _layoutPreset = '自定义';
            }),
          ),
          Text(
            '点预设可恢复推荐值。',
            style: TextStyle(
              fontSize: DeskType.caption,
              height: 1.4,
              color: palette.inkFaint,
            ),
          ),
        ),
        const SizedBox(height: 6),
        InkWell(
          onTap: () => setState(() => _customCssOpen = !_customCssOpen),
          borderRadius: BorderRadius.circular(5),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
            decoration: BoxDecoration(
              color: palette.cardSoft,
              border: Border.all(color: palette.line),
              borderRadius: BorderRadius.circular(5),
            ),
            child: Row(
              children: [
                Text(
                  '自定义 CSS',
                  style: TextStyle(
                    fontSize: DeskType.label,
                    color: palette.inkSoft,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                AnimatedExpandChevron(
                  expanded: _customCssOpen,
                  size: 20,
                  color: palette.cinnabar,
                ),
              ],
            ),
          ),
        ),
        SmoothExpandable(
          expanded: _customCssOpen,
          child: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _customCss,
                  minLines: 3,
                  maxLines: 5,
                  style: const TextStyle(
                    fontSize: DeskType.label,
                    fontFamily: DeskType.sans,
                    height: 1.45,
                  ),
                  decoration: const InputDecoration(
                    hintText: '留空则不追加，例如：p { color: #333; }',
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  '自定义 CSS 追加在预设样式后，合计最多 64 KiB。',
                  style: TextStyle(
                    fontSize: DeskType.caption,
                    color: palette.inkFaint,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 5),
        Text(
          '字体只在选中时嵌入 EPUB，TXT 不受排版影响。',
          style: TextStyle(
            fontSize: DeskType.caption,
            height: 1.35,
            color: palette.inkFaint,
          ),
        ),
      ],
    );
  }

  void _selectReaderProfile(ReaderProfile profile) {
    setState(() {
      _readerProfile = profile;
      _mergeLines = profile.mergeLines;
      _readerLayout = profile.readerLayout;
      _tocPage = profile.tocPage;
      _fontSize = profile.fontSizePercent;
      _lineHeight = profile.lineHeightPercent;
      _margin = profile.pageMarginTenths;
      _indent = profile.firstLineIndentTenths;
      _layoutPreset = _matchingLayoutPreset();
    });
    widget.onPreferencesChanged?.call(
      widget.preferences.copyWith(readerProfile: profile),
    );
  }
}
