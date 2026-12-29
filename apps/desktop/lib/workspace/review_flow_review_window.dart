part of 'review_flow.dart';

extension _FlowWindow on ReviewFlowState {
  List<Widget> _reviewWindowWidgets(
    bridge.ReviewPage page, {
    required bool compact,
  }) {
    final palette = context.palette;
    final start = _reviewWindowLoadedStart;
    if (start == null || _reviewWindowLines.isEmpty) return const [];
    final rowsByLine = <int, ({int index, bridge.ReviewRow row})>{
      for (final (index, item) in page.rows.indexed)
        item.line: (index: index, row: item),
    };
    final currentLine = _reviewFocusLine;
    final widgets = <Widget>[];
    for (var line = start; line < start + _reviewWindowLines.length; line++) {
      final raw = _reviewWindowLines[line] ?? '';
      final text = raw.trim();
      if (text.isEmpty) continue;
      final display = text.length > 300 ? '${text.substring(0, 300)}…' : text;
      final entry = rowsByLine[line];
      final item = entry?.row;
      final hit =
          item != null &&
          (_reviewCategory == '全部' || _categoryFor(item) == _reviewCategory);
      final clean = item != null && _willClean(item);
      final current = line == currentLine;
      final pending = item != null && _reviewDecision(item) == null;
      final Color? background = item == null
          ? null
          : pending
          ? palette.goldWash
          : clean
          ? (hit ? palette.cinnabarWash : palette.cinnabarFaint)
          : (hit ? palette.jadeWash : palette.jadeWash.withValues(alpha: .08));
      final borderColor = item == null
          ? Colors.transparent
          : (pending
                ? palette.gold
                : clean
                ? palette.cinnabar
                : palette.jade);
      final textColor = item == null
          ? palette.inkSoft
          : (hit ? palette.ink : palette.inkFaint);
      final side = current
          ? BorderSide(color: palette.inkSoft.withValues(alpha: .7), width: 1)
          : BorderSide.none;
      final sourceIndex = entry?.index;
      final content = Padding(
        padding: EdgeInsets.fromLTRB(
          compact ? 6 : 8,
          compact ? 2 : 3,
          compact ? 8 : 10,
          compact ? 2 : 3,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: compact ? 40 : 48,
                  child: Text(
                    '$line',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontFamily: 'Consolas',
                      fontSize: DeskType.caption,
                      height: 1.65,
                      color: palette.inkFaint,
                    ),
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: _reviewDiffText(
                    display,
                    item,
                    clean: clean,
                    compact: compact,
                    palette: palette,
                    fallbackColor: textColor,
                  ),
                ),
              ],
            ),
            if (hit && sourceIndex != null)
              Padding(
                padding: EdgeInsets.only(
                  left: (compact ? 40 : 48) + 7,
                  top: 1,
                  bottom: 1,
                ),
                child: Wrap(
                  spacing: 5,
                  runSpacing: 3,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _ReviewLineToggle(
                      key: ValueKey('review-line-toggle-$line'),
                      label: _reviewDecision(item) == null
                          ? '待确认'
                          : clean
                          ? '采纳清理'
                          : '保留原文',
                      clean: clean,
                      onTap: () => _toggleReviewLine(sourceIndex),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: palette.cardRaised.withValues(alpha: .8),
                        border: Border.all(color: palette.line),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 160),
                        child: Tooltip(
                          message: '命中规则：${item.reason}',
                          child: Text(
                            item.reason,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: DeskType.caption,
                              color: palette.inkFaint,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (_decisions.containsKey(line))
                      Text(
                        '已改写',
                        style: TextStyle(
                          fontSize: DeskType.caption,
                          fontWeight: FontWeight.w600,
                          color: palette.cinnabar,
                        ),
                      ),
                    if (_manual.containsKey(line))
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '已修订',
                            style: TextStyle(
                              fontSize: DeskType.caption,
                              fontWeight: FontWeight.w600,
                              color: palette.jade,
                            ),
                          ),
                          const SizedBox(width: 4),
                          TextButton(
                            key: ValueKey('review-undo-manual-$line'),
                            onPressed: () =>
                                setState(() => _manual.remove(line)),
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, 24),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              visualDensity: VisualDensity.compact,
                            ),
                            child: const Text(
                              '撤销修订',
                              style: TextStyle(fontSize: DeskType.caption),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            if (!hit)
              if (_manual.containsKey(line))
                Padding(
                  padding: EdgeInsets.only(left: (compact ? 40 : 48) + 7),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      key: ValueKey('review-undo-manual-$line'),
                      onPressed: () => setState(() => _manual.remove(line)),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 24),
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                      ),
                      child: const Text(
                        '已修订 · 撤销修订',
                        style: TextStyle(fontSize: DeskType.caption),
                      ),
                    ),
                  ),
                ),
          ],
        ),
      );
      final tile = Container(
        key: ValueKey('review-line-$line'),
        decoration: BoxDecoration(
          color: background,
          border: Border(
            left: BorderSide(color: borderColor, width: 3),
            top: side,
            right: side,
            bottom: side,
          ),
        ),
        child: hit && sourceIndex != null
            ? Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => _toggleReviewLine(sourceIndex),
                  child: Tooltip(
                    message: clean
                        ? '采用当前清理或修订结果；点一下改为保留原文'
                        : '保留原文；点一下重新采纳清理建议',
                    waitDuration: const Duration(milliseconds: 600),
                    child: content,
                  ),
                ),
              )
            : content,
      );
      widgets.add(
        current ? KeyedSubtree(key: _reviewFocusKey, child: tile) : tile,
      );
    }
    if (widgets.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            '这一屏没有正文。',
            style: TextStyle(fontSize: DeskType.label, color: palette.inkFaint),
          ),
        ),
      ];
    }
    return widgets;
  }

  Widget _reviewDiffText(
    String original,
    bridge.ReviewRow? item, {
    required bool clean,
    required bool compact,
    required DeskPalette palette,
    required Color fallbackColor,
  }) {
    final style = TextStyle(
      fontSize: compact ? DeskType.label : DeskType.body,
      height: 1.6,
      color: fallbackColor,
    );
    if (item == null) return Text(original, style: style);
    if (_reviewDecision(item) == null) {
      final diff = CleanupTextChange.between(
        item.original,
        item.deleteLine ? '' : item.replacement,
      );
      return ReviewHitText(
        prefix: diff.prefix,
        hit: diff.removed,
        suffix: diff.suffix,
        label: '规则命中 · 待确认，暂未采纳',
        compact: true,
      );
    }
    if (!clean) return Text(original, style: style);

    // Diff the complete original against the actual persisted decision.
    // Never compare a truncated snippet against a full replacement.
    original = item.original;
    final joining =
        _manual.containsKey(item.line) && _manual[item.line] == null;
    final replacement = joining
        ? '${item.original}${_reviewWindowLines[item.line + 1] ?? ''}'
        : _manual[item.line] ??
              _decisions[item.line] ??
              (item.deleteLine ? '' : item.replacement);
    if (replacement.isEmpty) {
      return Text.rich(
        TextSpan(
          text: original,
          style: style.copyWith(
            color: palette.inkSoft,
            backgroundColor: palette.cinnabarWash,
            decoration: TextDecoration.lineThrough,
            decorationColor: palette.cinnabar,
          ),
        ),
        key: const ValueKey('review-diff-deleted'),
      );
    }
    if (replacement == original) return Text(original, style: style);

    final change = CleanupTextChange.between(original, replacement);
    final parts = <InlineSpan>[
      TextSpan(text: change.prefix),
      if (change.removed.isNotEmpty)
        TextSpan(
          text: change.removed,
          style: style.copyWith(
            color: palette.inkSoft,
            backgroundColor: palette.cinnabarWash,
            decoration: TextDecoration.lineThrough,
            decorationColor: palette.cinnabar,
          ),
        ),
      if (change.inserted.isNotEmpty)
        TextSpan(
          text: change.inserted,
          style: style.copyWith(
            color: palette.jade,
            backgroundColor: palette.jadeWash,
            fontWeight: FontWeight.w600,
          ),
        ),
      TextSpan(text: change.suffix),
    ];
    return Text.rich(
      TextSpan(style: style, children: parts),
      key: const ValueKey('review-diff-replacement'),
    );
  }

  List<String> _processedParagraphs(int from, int to) {
    final rowsByLine = <int, bridge.ReviewRow>{
      for (final row in _page?.rows ?? const <bridge.ReviewRow>[])
        row.line: row,
    };
    final lines = _reviewWindowLines;
    final result = <String>[];
    var line = from;
    while (line <= to) {
      final raw = lines[line];
      if (raw == null) {
        line++;
        continue;
      }
      final trimmed = raw.trim();
      if (trimmed.isEmpty) {
        line++;
        continue;
      }
      if (_keptLines.contains(line) ||
          (rowsByLine[line] != null &&
              _reviewDecision(rowsByLine[line]!) == null)) {
        result.add(trimmed);
        line++;
        continue;
      }
      if (_splits.containsKey(line)) {
        final split = _splits[line]!;
        for (final part in split.replacement.split('\n')) {
          final value = part.trim();
          if (value.isNotEmpty) result.add(value);
        }
        line++;
        continue;
      }
      if (_manual.containsKey(line)) {
        final manual = _manual[line];
        if (manual == null) {
          final nextRaw = lines[line + 1] ?? '';
          final joined = '$raw$nextRaw'.trim();
          if (joined.isNotEmpty) result.add(joined);
          line += 2;
          continue;
        }
        for (final part in manual.split('\n')) {
          final value = part.trim();
          if (value.isNotEmpty) result.add(value);
        }
        line++;
        continue;
      }
      final row = rowsByLine[line];
      if (row == null) {
        result.add(trimmed);
        line++;
        continue;
      }
      final decision = _decisions[line];
      if (decision != null) {
        final value = decision.trim();
        if (value.isNotEmpty) result.add(value);
        line++;
        continue;
      }
      if (row.deleteLine) {
        line++;
        continue;
      }
      for (final part in row.replacement.split('\n')) {
        final value = part.trim();
        if (value.isNotEmpty) result.add(value);
      }
      line++;
    }
    return result;
  }

  List<_PreviewChapter> _previewChaptersForRange(int from, int to) {
    final outline = widget.inspection?.outline;
    final specs = <({String title, String volume, int bodyStart, int end})>[];
    if (outline != null) {
      for (final volume in outline.volumes) {
        for (final chapter in volume.chapters) {
          if (chapter.endLineInclusive < from || chapter.startLine > to) {
            continue;
          }
          final titleText = chapter.title.trim();
          final title = chapter.number != null
              ? '第 ${chapter.number} 章${titleText.isEmpty ? '' : ' · $titleText'}'
              : (titleText.isEmpty ? '（无标题）' : titleText);
          specs.add((
            title: title,
            volume: volume.name.trim(),
            bodyStart: chapter.startLine + 1,
            end: chapter.endLineInclusive,
          ));
        }
      }
    }
    if (specs.isEmpty) {
      specs.add((title: '本屏正文', volume: '', bodyStart: from, end: to));
    }
    return [
      for (final spec in specs)
        _PreviewChapter(
          title: spec.title,
          volume: spec.volume,
          paragraphs: _processedParagraphs(
            math.max(spec.bodyStart, from),
            math.min(spec.end, to),
          ),
        ),
    ];
  }

  Widget _categoryItemPanel(
    String category,
    List<bridge.ReviewRow> rows,
    int pageSize,
  ) {
    final palette = context.palette;
    final items = [
      for (final row in rows)
        if (_categoryFor(row) == category) row,
    ];
    if (items.isEmpty) return const SizedBox.shrink();
    final perPage = pageSize
        .clamp(1, ReviewFlowState._categoryItemPageSize)
        .toInt();
    final pageCount = (items.length / perPage).ceil();
    final page = _categoryItemPage.clamp(0, pageCount - 1).toInt();
    final start = page * perPage;
    final end = math.min(items.length, start + perPage);
    return Container(
      key: ValueKey('review-category-panel-$category'),
      margin: const EdgeInsets.only(bottom: 3),
      padding: const EdgeInsets.fromLTRB(3, 2, 3, 2),
      decoration: BoxDecoration(
        color: palette.cardRaised,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: palette.line),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final row in items.sublist(start, end))
            _ReviewCategoryItem(
              key: ValueKey('review-category-item-${row.line}'),
              line: row.line,
              reason: row.reason,
              selected: row.line == _current?.line,
              onTap: () => _goToCategoryRow(category, row),
            ),
          if (pageCount > 1)
            SizedBox(
              height: 18,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${start + 1}–$end/${items.length}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: DeskType.caption,
                        fontFamily: 'Consolas',
                        color: palette.inkFaint,
                      ),
                    ),
                  ),
                  _ReviewPagerButton(
                    key: ValueKey('review-category-page-prev-$category'),
                    tooltip: '上一页问题',
                    icon: Icons.chevron_left_rounded,
                    enabled: page > 0,
                    onTap: () => _setCategoryItemPage(category, page - 1),
                  ),
                  _ReviewPagerButton(
                    key: ValueKey('review-category-page-next-$category'),
                    tooltip: '下一页问题',
                    icon: Icons.chevron_right_rounded,
                    enabled: page + 1 < pageCount,
                    onTap: () => _setCategoryItemPage(category, page + 1),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
