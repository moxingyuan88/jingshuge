part of 'review_flow.dart';

extension _FlowCleanup on ReviewFlowState {
  Widget _cleanupPage(bool wide, bool short) {
    final palette = context.palette;
    final count = _page?.total ?? 0;
    final note = switch (_cleanTab) {
      _CleanTab.review => '共 $count 项 · 先选左侧行，再逐条核对',
      _CleanTab.large =>
        '共 ${_large.length} 个超 2 万字章节 · 待确认 ${_pendingLarge.length} 个',
      _CleanTab.protect => '命中的整行不参与清理',
    };
    return DeskCard(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DeskSectionTitle(
            '清理正文',
            note: note,
            compact: true,
            trailing: Text(
              '自动清理 $_automatic 条',
              style: TextStyle(
                fontSize: DeskType.label,
                fontWeight: FontWeight.w600,
                color: palette.cinnabar,
                fontFamily: DeskType.sans,
                fontFamilyFallback: DeskType.fallback,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 5,
                children: [
                  _CleanSectionButton(
                    label: '清理建议',
                    selected: _cleanTab == _CleanTab.review,
                    onTap: _busy ? null : () => _switchClean(_CleanTab.review),
                  ),
                  _CleanSectionButton(
                    label: _pendingLarge.isEmpty ? '超大章' : '超大章',
                    key: const ValueKey('cleanup-large-section'),
                    badge: _pendingLarge.isEmpty ? null : _pendingLarge.length,
                    selected: _cleanTab == _CleanTab.large,
                    warning: _pendingLarge.isNotEmpty,
                    onTap: _busy ? null : () => _switchClean(_CleanTab.large),
                  ),
                  _CleanSectionButton(
                    label: '保护词',
                    selected: _cleanTab == _CleanTab.protect,
                    onTap: _busy ? null : () => _switchClean(_CleanTab.protect),
                  ),
                ],
              ),
              const Spacer(),
              if (widget.store != null) ...[
                TextButton(
                  key: const ValueKey('save-plan'),
                  onPressed: _busy || _page == null ? null : _savePlan,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                  ),
                  child: const Text('保存当前复核方案'),
                ),
                TextButton(
                  onPressed: _busy || _page == null ? null : _loadPlan,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                  ),
                  child: const Text('载入方案'),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Divider(height: 1, color: palette.line),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 7),
              child: switch (_cleanTab) {
                _CleanTab.review => _review(wide, short),
                _CleanTab.large => _largeChapters(wide, short),
                _CleanTab.protect => _words(),
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _largeChapters(bool wide, bool short) {
    if (_large.isEmpty) {
      return _message('当前目录没有超过 2 万字的章节。', const <Widget>[]);
    }
    final pending = _pendingLarge.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                '共 ${_large.length} 章超过 2 万字，待确认 $pending 章。',
                style: TextStyle(
                  fontSize: DeskType.label,
                  color: context.palette.inkSoft,
                  fontFamily: DeskType.sans,
                  fontFamilyFallback: DeskType.fallback,
                ),
              ),
            ),
            if (pending > 0) ...[
              const SizedBox(width: 8),
              OutlinedButton(
                key: const ValueKey('confirm-all-large'),
                onPressed: _busy ? null : _confirmAllLarge,
                child: const Text('全部确认保留'),
              ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        Text(
          '优先按标题切分，必要时按段落补充切点，不逐项拆分编号列表或方括号小节。可手动选行切分，也可保留原文。',
          style: TextStyle(
            fontSize: DeskType.label,
            color: context.palette.inkSoft,
            fontFamily: DeskType.sans,
            fontFamilyFallback: DeskType.fallback,
          ),
        ),
        const SizedBox(height: 4),
        Expanded(
          child: ListView.separated(
            itemCount: _large.length,
            separatorBuilder: (_, _) =>
                Divider(height: 1, color: context.palette.lineSoft),
            itemBuilder: (_, index) => _largeChapterRow(_large[index]),
          ),
        ),
      ],
    );
  }

  Widget _largeChapterRow(_LargeChapter chapter) {
    final palette = context.palette;
    final splits = _splitsFor(chapter.chapterIndex);
    final confirmed = _largeConfirmed.contains(chapter.chapterIndex);
    final status = splits.isNotEmpty
        ? '已人工切分 ${splits.length} 处'
        : confirmed
        ? '已确认保留'
        : '待确认';
    final statusColor = splits.isNotEmpty || confirmed
        ? palette.jade
        : palette.warning;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  '${chapter.position} · ${chapter.displayTitle}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: DeskType.body,
                    fontWeight: FontWeight.w600,
                    color: palette.ink,
                    fontFamily: DeskType.sans,
                    fontFamilyFallback: DeskType.fallback,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  status,
                  style: TextStyle(
                    fontSize: DeskType.caption,
                    fontWeight: FontWeight.w600,
                    color: statusColor,
                    fontFamily: DeskType.sans,
                    fontFamilyFallback: DeskType.fallback,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            '约 ${formatWordCount(chapter.units)} · 第 ${chapter.startLine}–${chapter.endLineInclusive} 行',
            style: TextStyle(
              fontSize: DeskType.label,
              color: palette.inkSoft,
              fontFamily: DeskType.sans,
              fontFamilyFallback: DeskType.fallback,
            ),
          ),
          if (chapter.modeLabel.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color:
                          (chapter.mode == 'suggest'
                                  ? palette.jade
                                  : palette.warning)
                              .withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      chapter.modeLabel,
                      style: TextStyle(
                        fontSize: DeskType.caption,
                        fontWeight: FontWeight.w600,
                        color: chapter.mode == 'suggest'
                            ? palette.jade
                            : palette.warning,
                        fontFamily: DeskType.sans,
                        fontFamilyFallback: DeskType.fallback,
                      ),
                    ),
                  ),
                  if (chapter.reason.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        chapter.reason,
                        style: TextStyle(
                          fontSize: DeskType.caption,
                          color: palette.inkSoft,
                          fontFamily: DeskType.sans,
                          fontFamilyFallback: DeskType.fallback,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          if (chapter.units > 80000)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '体量很大（超过 8 万字）：可能需要多次切分，或直接确认保留。',
                style: TextStyle(
                  fontSize: DeskType.caption,
                  color: palette.warning,
                  fontFamily: DeskType.sans,
                  fontFamilyFallback: DeskType.fallback,
                ),
              ),
            ),
          const SizedBox(height: 4),
          TextButton.icon(
            onPressed: _largeBodyLoading.contains(chapter.chapterIndex)
                ? null
                : () {
                    if (_largeBodyPreview.containsKey(chapter.chapterIndex)) {
                      setState(
                        () => _largeBodyPreview.remove(chapter.chapterIndex),
                      );
                    } else {
                      unawaited(_loadLargeChapterPreview(chapter));
                    }
                  },
            icon: Icon(
              _largeBodyPreview.containsKey(chapter.chapterIndex)
                  ? Icons.visibility_off_outlined
                  : Icons.article_outlined,
              size: 17,
            ),
            label: Text(
              _largeBodyLoading.contains(chapter.chapterIndex)
                  ? '正在读取正文…'
                  : _largeBodyPreview.containsKey(chapter.chapterIndex)
                  ? '收起正文预览'
                  : '展开正文预览',
            ),
          ),
          if (_largeBodyPreview.containsKey(chapter.chapterIndex))
            Container(
              height: 150,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: palette.cardRaised,
                border: Border.all(color: palette.line),
                borderRadius: BorderRadius.circular(6),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  _largeBodyPreview[chapter.chapterIndex]!,
                  style: TextStyle(
                    fontSize: DeskType.body,
                    height: 1.7,
                    color: palette.ink,
                  ),
                ),
              ),
            ),
          for (final split in splits)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '第 ${split.line} 行前插入「${split.heading}」${split.secondUnits > 0 ? ' · ${split.natural ? '自然边界' : '段落补齐'}，新章约 ${formatWordCount(split.secondUnits)}' : ''}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: DeskType.label,
                        color: palette.inkSoft,
                        fontFamily: DeskType.sans,
                        fontFamilyFallback: DeskType.fallback,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _busy ? null : () => _removeSplit(split),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(0, 30),
                    ),
                    child: const Text('移除切分'),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (splits.isEmpty && chapter.keepRecommended)
                FilledButton(
                  key: ValueKey('large-confirm-${chapter.chapterIndex}'),
                  onPressed: _busy
                      ? null
                      : () => _toggleLargeConfirmed(chapter),
                  child: Text(confirmed ? '撤销确认' : '确认保留原文'),
                ),
              if (splits.isEmpty && !chapter.keepRecommended)
                OutlinedButton(
                  key: ValueKey('large-split-${chapter.chapterIndex}'),
                  onPressed: _busy ? null : () => _openSplitDialog(chapter),
                  child: const Text('人工切分'),
                ),
              if (splits.isEmpty && chapter.keepRecommended) ...[
                const SizedBox(width: 6),
                OutlinedButton(
                  key: ValueKey('large-split-${chapter.chapterIndex}'),
                  onPressed: _busy ? null : () => _openSplitDialog(chapter),
                  child: Text(chapter.mode == 'keep' ? '仍要人工切分' : '查看切分方案'),
                ),
              ],
              if (splits.isEmpty && !chapter.keepRecommended) ...[
                const SizedBox(width: 6),
                TextButton(
                  key: ValueKey('large-confirm-${chapter.chapterIndex}'),
                  onPressed: _busy
                      ? null
                      : () => _toggleLargeConfirmed(chapter),
                  child: Text(confirmed ? '撤销确认' : '确认保留原文'),
                ),
              ],
              if (splits.isNotEmpty) ...[
                OutlinedButton(
                  key: ValueKey('large-split-${chapter.chapterIndex}'),
                  onPressed: _busy ? null : () => _openSplitDialog(chapter),
                  child: const Text('继续切分'),
                ),
              ],
              if (splits.isNotEmpty)
                Text(
                  '可继续切分；导出会按插入的新标题行重排目录。',
                  style: TextStyle(
                    fontSize: DeskType.caption,
                    color: palette.inkFaint,
                    fontFamily: DeskType.sans,
                    fontFamilyFallback: DeskType.fallback,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
