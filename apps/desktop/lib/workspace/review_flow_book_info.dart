part of 'review_flow.dart';

extension _FlowBookInfo on ReviewFlowState {
  Widget _metaField({
    required String label,
    required TextEditingController controller,
    String? hint,
    String? note,
    Key? fieldKey,
    int maxLines = 1,
    bool expand = false,
    ValueChanged<String>? onChanged,
  }) {
    final field = TextField(
      key: fieldKey,
      controller: controller,
      maxLines: expand ? null : maxLines,
      expands: expand,
      textAlignVertical: expand ? TextAlignVertical.top : null,
      onChanged: onChanged,
      style: const TextStyle(fontSize: 13),
      decoration: InputDecoration(
        hintText: hint,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 11,
          vertical: 10,
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DeskFieldLabel(label, note: note),
        if (expand) Expanded(child: field) else field,
      ],
    );
  }

  Widget _bookInfoPage(bool wide, bool short) {
    return LayoutBuilder(
      builder: (context, box) {
        final fill = box.maxWidth >= 1040 && box.maxHeight >= 480;
        if (fill) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 7,
                child: _bookInfoCard(context, fillHeight: true),
              ),
              const SizedBox(width: 12),
              Expanded(flex: 5, child: _coverCard(context, fillHeight: true)),
            ],
          );
        }
        final info = _bookInfoCard(context, fillHeight: false);
        final cover = _coverCard(context, fillHeight: false);
        return SingleChildScrollView(
          child: box.maxWidth >= 980
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 7, child: info),
                    const SizedBox(width: 12),
                    Expanded(flex: 5, child: cover),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [info, const SizedBox(height: 10), cover],
                ),
        );
      },
    );
  }

  Widget _bookInfoCard(BuildContext context, {required bool fillHeight}) {
    const header = DeskSectionTitle(
      '书目信息',
      note: '书名会用作出文件名，其他可以不填',
      compact: true,
    );
    if (!fillHeight) {
      return DeskCard(
        key: const ValueKey('book-info-card'),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            const SizedBox(height: 11),
            _bookInfoForm(fill: false),
          ],
        ),
      );
    }
    return DeskCard(
      key: const ValueKey('book-info-card'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          const SizedBox(height: 11),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                if (box.maxHeight >= 320) {
                  return _bookInfoForm(fill: true);
                }
                return SingleChildScrollView(child: _bookInfoForm(fill: false));
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _bookInfoForm({required bool fill}) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final tight = constraints.maxWidth < 520;
        final fillRows = fill && !tight;
        Widget row(
          List<Widget> children,
          List<int> flex, {
          bool stretch = false,
        }) {
          if (tight) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) const SizedBox(height: 10),
                  children[i],
                ],
              ],
            );
          }
          return Row(
            crossAxisAlignment: stretch
                ? CrossAxisAlignment.stretch
                : CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(flex: flex[i], child: children[i]),
              ],
            ],
          );
        }

        final titleField = _metaField(
          label: '书名',
          controller: _title,
          fieldKey: const ValueKey('epub-title'),
          hint: '留空则取文件名',
          note: '电子书必填',
          onChanged: (_) => setState(() {}),
        );
        final authorField = _metaField(
          label: '作者',
          controller: _author,
          fieldKey: const ValueKey('epub-author'),
          hint: '可留空',
          onChanged: (_) => setState(() {}),
        );
        final translatorField = _metaField(
          label: '译者',
          controller: _translator,
          fieldKey: const ValueKey('book-translator'),
          hint: '可留空',
        );
        final publisherField = _metaField(
          label: '出版社',
          controller: _publisher,
          fieldKey: const ValueKey('book-publisher'),
          hint: '可留空',
        );
        final isbnField = _metaField(
          label: 'ISBN',
          controller: _isbn,
          fieldKey: const ValueKey('book-isbn'),
          hint: '可留空，写入电子书元数据',
        );
        final languageField = _metaField(
          label: '语言',
          controller: _language,
          fieldKey: const ValueKey('book-language'),
          hint: 'zh-CN',
        );
        final subjectsField = _metaField(
          label: '分类（逗号分隔）',
          controller: _subjects,
          fieldKey: const ValueKey('book-subjects'),
          hint: '例如：古典文学, 章回小说',
        );
        final descriptionField = _metaField(
          label: '简介',
          controller: _description,
          fieldKey: const ValueKey('book-description'),
          hint: '可留空；会显示在阅读器的书籍详情里',
          maxLines: 3,
          expand: fillRows,
        );
        if (fillRows) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              row([titleField, authorField], [2, 1]),
              const SizedBox(height: 10),
              row([translatorField, publisherField], [1, 1]),
              const SizedBox(height: 10),
              row([isbnField, languageField], [1, 1]),
              const SizedBox(height: 12),
              Expanded(
                child: row(
                  [subjectsField, descriptionField],
                  [1, 2],
                  stretch: true,
                ),
              ),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            row([titleField, authorField], [2, 1]),
            const SizedBox(height: 10),
            row([translatorField, publisherField], [1, 1]),
            const SizedBox(height: 10),
            row([isbnField, languageField], [1, 1]),
            const SizedBox(height: 10),
            row([subjectsField, descriptionField], [1, 2]),
          ],
        );
      },
    );
  }

  Widget _coverCard(BuildContext context, {required bool fillHeight}) {
    final palette = context.palette;
    final actions = Wrap(
      spacing: 7,
      runSpacing: 7,
      children: [
        OutlinedButton(
          onPressed: _pickCover,
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          ),
          child: Text(_coverPng.isEmpty ? '选择图片' : '更换图片'),
        ),
        if (_coverPng.isNotEmpty)
          TextButton(
            key: const ValueKey('remove-cover'),
            onPressed: () => setState(() => _coverPng = Uint8List(0)),
            child: const Text('移除'),
          ),
      ],
    );
    final description = Text(
      '点击样式卡片即可预览，选择图片也可以直接作为导出封面。',
      style: TextStyle(fontSize: 11.5, height: 1.55, color: palette.inkFaint),
    );
    final count = _coverPng.isNotEmpty
        ? Text(
            '当前封面 ${(_coverPng.length / 1024).ceil()} KiB',
            style: TextStyle(fontSize: 11.5, color: palette.inkSoft),
          )
        : null;
    final styleGroup = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '封面样式',
          style: TextStyle(
            fontSize: 12,
            color: palette.inkSoft,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 5),
        _coverStyleGrid(context),
        const SizedBox(height: 8),
        Text(
          '配色',
          style: TextStyle(
            fontSize: 12,
            color: palette.inkSoft,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 5),
        _choiceGrid(
          values: deskCoverPalettes,
          selected: _coverPalette,
          onTap: (value) => setState(() => _coverPalette = value),
        ),
      ],
    );
    final generateGroup = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          onPressed: _generateCover,
          icon: const Icon(Icons.auto_awesome_rounded, size: 16),
          label: const Text('生成并使用此封面'),
        ),
        const SizedBox(height: 5),
        Text(
          '生成结果会立即替换左侧封面，并同步用于导出。',
          style: TextStyle(fontSize: 11.5, color: palette.inkFaint),
        ),
      ],
    );
    const header = DeskSectionTitle('封面', note: '导出后显示在书架上', compact: true);
    if (!fillHeight) {
      return DeskCard(
        key: const ValueKey('cover-edit-card'),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _coverPreview(context, width: 132, height: 176),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      actions,
                      const SizedBox(height: 7),
                      description,
                      if (count != null) ...[const SizedBox(height: 5), count],
                      const SizedBox(height: 8),
                      styleGroup,
                      const SizedBox(height: 8),
                      generateGroup,
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }
    return DeskCard(
      key: const ValueKey('cover-edit-card'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          const SizedBox(height: 10),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                final previewWidth = (box.maxWidth - 25 - 250).clamp(
                  132.0,
                  162.0,
                );
                final previewHeight = previewWidth * 4 / 3;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: previewWidth,
                      child: Center(
                        child: _coverPreview(
                          context,
                          width: previewWidth,
                          height: previewHeight,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Container(width: 1, color: palette.lineSoft),
                    const SizedBox(width: 12),
                    Expanded(
                      child: SingleChildScrollView(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(minHeight: box.maxHeight),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  actions,
                                  const SizedBox(height: 7),
                                  description,
                                  if (count != null) ...[
                                    const SizedBox(height: 5),
                                    count,
                                  ],
                                ],
                              ),
                              styleGroup,
                              Divider(height: 1, color: palette.lineSoft),
                              generateGroup,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _coverPreview(
    BuildContext context, {
    required double width,
    required double height,
  }) {
    final palette = context.palette;
    if (_coverPng.isEmpty) {
      return Container(
        width: width,
        height: height,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(5)),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: CoverPreview(
            title: _title.text,
            author: _author.text,
            styleKey: _coverStyle,
            paletteKey: _coverPalette,
            width: width,
            height: height,
          ),
        ),
      );
    }
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        boxShadow: [
          BoxShadow(
            color: palette.shadowStrong.withValues(alpha: .45),
            blurRadius: 12,
            offset: const Offset(3, 5),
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

  Widget _coverStyleGrid(BuildContext context) {
    final palette = context.palette;
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth < 310 ? 2 : 4;
        final gap = 6.0;
        final tileWidth =
            (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final entry in deskCoverStyles.entries)
              SizedBox(
                width: tileWidth,
                child: InkWell(
                  key: ValueKey('cover-style-${entry.key}'),
                  borderRadius: BorderRadius.circular(5),
                  onTap: () => setState(() => _coverStyle = entry.key),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(4, 4, 4, 5),
                    decoration: BoxDecoration(
                      color: entry.key == _coverStyle
                          ? palette.cinnabarWash
                          : palette.cardSoft,
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(
                        color: entry.key == _coverStyle
                            ? palette.cinnabar
                            : palette.line,
                        width: entry.key == _coverStyle ? 1.4 : 1,
                      ),
                    ),
                    child: Column(
                      children: [
                        CoverPreview(
                          title: _title.text,
                          author: _author.text,
                          styleKey: entry.key,
                          paletteKey: _coverPalette,
                          width: tileWidth - 8,
                          height: (tileWidth - 8) * 4 / 3,
                          shadow: false,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          entry.value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            color: entry.key == _coverStyle
                                ? palette.cinnabar
                                : palette.inkSoft,
                            fontWeight: entry.key == _coverStyle
                                ? FontWeight.w600
                                : FontWeight.normal,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _choiceGrid({
    required Map<String, String> values,
    required String selected,
    required ValueChanged<String> onTap,
  }) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = constraints.maxWidth < 250 ? 2 : 3;
      final width = (constraints.maxWidth - 4 * (columns - 1)) / columns;
      return Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          for (final entry in values.entries)
            SizedBox(
              width: width,
              child: _MiniChoice(
                label: entry.value,
                selected: entry.key == selected,
                onTap: () => onTap(entry.key),
              ),
            ),
        ],
      );
    },
  );
}
