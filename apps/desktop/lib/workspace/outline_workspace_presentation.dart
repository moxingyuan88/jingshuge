part of 'outline_workspace.dart';

extension _OutlineWorkspacePresentation on _OutlineWorkspaceState {
  Widget _chapterCard(BuildContext context, {double? height}) {
    final visibleRows = _visibleRows();
    final card = DeskCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DeskSectionTitle(
            '章节结构',
            note:
                '共 ${outline.volumeCount} 卷 ${outline.chapterCount} 章 · 点击章节可定位',
            compact: true,
          ),
          const SizedBox(height: 8),
          _chapterHeader(context),
          Divider(height: 1, color: context.palette.line),
          Expanded(
            child: outline.volumes.isEmpty
                ? const Center(child: Text('本次没有可显示的卷章明细，请复核原稿。'))
                : ListView.builder(
                    key: const ValueKey('outline-chapters'),
                    controller: _chapterScroll,
                    itemCount: visibleRows.length,
                    itemBuilder: (context, row) {
                      final item = visibleRows[row];
                      return item.chapter == null
                          ? _outlineVolumeRow(context, item.value)
                          : _chapterRow(context, item.chapter!, indented: true);
                    },
                  ),
          ),
          const SizedBox(height: 6),
          DeskNotice(
            '点击卷名展开章节；点击章节可定位。目录最多预览 512 卷、合计 10,000 章。',
            kind: DeskNoticeKind.info,
          ),
        ],
      ),
    );
    return height == null ? card : SizedBox(height: height, child: card);
  }

  Widget _chapterHeader(BuildContext context) {
    final palette = context.palette;
    final style = TextStyle(
      fontSize: 11.5,
      fontWeight: FontWeight.w600,
      color: palette.inkSoft,
      fontFamily: DeskType.sans,
      fontFamilyFallback: DeskType.fallback,
      decoration: TextDecoration.none,
    );
    return Container(
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: palette.paperDeep.withValues(alpha: palette.isDark ? .55 : .7),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Row(
        children: [
          SizedBox(width: 38, child: Text('编号', style: style)),
          Expanded(child: Text('标题', style: style)),
          SizedBox(
            width: 56,
            child: Text('字数', textAlign: TextAlign.right, style: style),
          ),
        ],
      ),
    );
  }

  Widget _outlineVolumeRow(BuildContext context, _VolumeSlice volume) {
    final palette = context.palette;
    final key = volume.startIndex ?? -1;
    final expanded = _expandedVolumes.contains(key);
    return Material(
      color: palette.cinnabarWash.withValues(alpha: expanded ? .55 : .22),
      child: InkWell(
        onTap: () => _updateView(() {
          if (!_expandedVolumes.add(key)) _expandedVolumes.remove(key);
        }),
        child: Container(
          height: 42,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: palette.lineSoft)),
          ),
          child: Row(
            children: [
              Icon(
                expanded
                    ? Icons.expand_more_rounded
                    : Icons.chevron_right_rounded,
                size: 20,
                color: palette.cinnabar,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Tooltip(
                  message: volume.displayName(_volumes.length),
                  child: Text(
                    volume.displayName(_volumes.length),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: DeskType.serif,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: palette.ink,
                    ),
                  ),
                ),
              ),
              Text(
                '${volume.chapters.length} 章',
                style: TextStyle(fontSize: 11.5, color: palette.inkFaint),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chapterRow(
    BuildContext context,
    _FlatChapter flat, {
    bool indented = false,
  }) {
    final palette = context.palette;
    final selected = _selected == flat.index;
    final numberLabel = (flat.chapter.number ?? flat.ordinal + 1)
        .toString()
        .padLeft(3, '0');
    final textStyle = TextStyle(
      fontSize: 13.5,
      height: 1.25,
      color: palette.ink,
      fontFamily: DeskType.sans,
      fontFamilyFallback: DeskType.fallback,
      decoration: TextDecoration.none,
    );
    return Material(
      color: selected ? palette.cinnabarWash : Colors.transparent,
      child: InkWell(
        onTap: () => _updateView(() => _selected = flat.index),
        child: Container(
          height: _rowHeight(context),
          padding: EdgeInsets.only(left: indented ? 32 : 4, right: 4),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: palette.lineSoft, width: .75),
              left: selected
                  ? BorderSide(color: palette.cinnabar, width: 2.5)
                  : BorderSide.none,
            ),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 38,
                child: Text(
                  numberLabel,
                  style: textStyle.copyWith(
                    fontSize: 11,
                    color: palette.inkFaint,
                    fontFamily: DeskType.sans,
                  ),
                ),
              ),
              Expanded(
                child: Tooltip(
                  message:
                      '${_volumeNameByChapter[flat.index] ?? ''} · ${flat.title}',
                  child: Text(
                    flat.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textStyle,
                  ),
                ),
              ),
              SizedBox(
                width: 56,
                child: Text(
                  flat.characters > 0 ? _groupCount(flat.characters) : '—',
                  textAlign: TextAlign.right,
                  style: textStyle.copyWith(
                    fontSize: 11.5,
                    color: palette.inkSoft,
                    fontFamily: DeskType.sans,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _volumeCard(BuildContext context) {
    final palette = context.palette;
    return DeskCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DeskSectionTitle(
            '分卷',
            note: '${_volumes.length} 卷',
            compact: true,
            trailing: IconButton(
              tooltip: '重置分卷',
              icon: const Icon(Icons.restart_alt_rounded, size: 17),
              onPressed: _starts.isEmpty && _matches == null
                  ? null
                  : () {
                      _updateView(() {
                        _starts.clear();
                        _volumeSearch.clear();
                        _matches = null;
                        _query = '';
                        _rebuild();
                      });
                      _publish();
                    },
            ),
          ),
          if (_volumes.length == 1 && _starts.isEmpty) ...[
            const SizedBox(height: 6),
            Text(
              '只有一卷。想分卷：在下面搜章节名，点「设为卷首」。',
              style: TextStyle(
                fontSize: 11.5,
                height: 1.5,
                color: palette.inkFaint,
                fontFamily: DeskType.sans,
                fontFamilyFallback: DeskType.fallback,
                decoration: TextDecoration.none,
              ),
            ),
          ],
          const SizedBox(height: 7),
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: palette.line),
              color: palette.cardRaised.withValues(alpha: .4),
            ),
            child: Column(
              children: [
                Container(
                  height: 30,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    color: palette.paperDeep.withValues(
                      alpha: palette.isDark ? .55 : .75,
                    ),
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(5),
                    ),
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 26,
                        child: Text('序', style: _volumeHeaderStyle(palette)),
                      ),
                      Expanded(
                        child: Text('卷名', style: _volumeHeaderStyle(palette)),
                      ),
                      SizedBox(
                        width: 42,
                        child: Text(
                          '章数',
                          textAlign: TextAlign.right,
                          style: _volumeHeaderStyle(palette),
                        ),
                      ),
                      SizedBox(
                        width: 42,
                        child: Text(
                          '操作',
                          textAlign: TextAlign.right,
                          style: _volumeHeaderStyle(palette),
                        ),
                      ),
                    ],
                  ),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 236),
                  child: _volumes.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(18),
                          child: Text(
                            '暂无分卷信息。',
                            style: TextStyle(color: palette.inkFaint),
                          ),
                        )
                      : ListView.separated(
                          shrinkWrap: true,
                          primary: false,
                          itemCount: _volumes.length,
                          separatorBuilder: (_, _) =>
                              Divider(height: 1, color: palette.lineSoft),
                          itemBuilder: (context, index) =>
                              _volumeRow(context, _volumes[index]),
                        ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _volumeSearch,
            onSubmitted: (_) => _search(),
            style: const TextStyle(fontSize: 12.5),
            decoration: const InputDecoration(
              hintText: '搜章节，加卷首',
              isDense: true,
              contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _search,
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 9,
                    ),
                  ),
                  child: const Text('查找'),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: TextButton(
                  onPressed: _starts.isEmpty && _matches == null
                      ? null
                      : () {
                          _volumeSearch.clear();
                          _updateView(() {
                            _matches = null;
                            _query = '';
                            _starts.clear();
                            _rebuild();
                          });
                          _publish();
                        },
                  child: const Text('重置'),
                ),
              ),
            ],
          ),
          if (_query.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              _matches == null || _matches!.isEmpty
                  ? '没有找到匹配的章节。'
                  : _searchTruncated
                  ? '只显示前 150 条匹配，可输入更精确的标题。'
                  : '找到 ${_matches!.length} 条，点击「设为卷首」拆分新卷。',
              style: TextStyle(
                fontSize: 11.5,
                color: palette.inkFaint,
                fontFamily: DeskType.sans,
                fontFamilyFallback: DeskType.fallback,
                decoration: TextDecoration.none,
              ),
            ),
            if (_matches != null && _matches!.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(top: 6),
                constraints: const BoxConstraints(maxHeight: 150),
                decoration: BoxDecoration(
                  border: Border.all(color: palette.line),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: ListView.separated(
                  shrinkWrap: true,
                  primary: false,
                  itemCount: _matches!.length,
                  separatorBuilder: (_, _) =>
                      Divider(height: 1, color: palette.lineSoft),
                  itemBuilder: (context, index) {
                    final chapter = _matches![index];
                    return InkWell(
                      onTap: () => _goToChapter(chapter.index),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(9, 5, 6, 5),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                chapter.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: palette.ink,
                                  fontFamily: DeskType.sans,
                                  fontFamilyFallback: DeskType.fallback,
                                  decoration: TextDecoration.none,
                                ),
                              ),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 2,
                                ),
                                minimumSize: const Size(0, 26),
                                foregroundColor: palette.cinnabar,
                              ),
                              onPressed: () => _setVolumeStart(chapter),
                              child: const Text('设为卷首'),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
          const SizedBox(height: 8),
          Divider(height: 1, color: palette.lineSoft),
          const SizedBox(height: 7),
          Text(
            '分卷调整绑定当前书稿；导出时会按手动卷首重新拆分。',
            style: TextStyle(
              fontSize: 11,
              height: 1.45,
              color: palette.inkFaint,
              fontFamily: DeskType.sans,
              fontFamilyFallback: DeskType.fallback,
              decoration: TextDecoration.none,
            ),
          ),
        ],
      ),
    );
  }

  TextStyle _volumeHeaderStyle(DeskPalette palette) => TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w600,
    color: palette.inkSoft,
    fontFamily: DeskType.sans,
    fontFamilyFallback: DeskType.fallback,
    decoration: TextDecoration.none,
  );

  Widget _volumeRow(BuildContext context, _VolumeSlice volume) {
    final palette = context.palette;
    return InkWell(
      onTap: volume.startIndex == null ? null : () => _editVolume(volume),
      child: SizedBox(
        height: 42,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              SizedBox(
                width: 30,
                child: Text(
                  '${volume.order}',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: palette.inkFaint,
                    fontFamily: DeskType.sans,
                    fontFamilyFallback: DeskType.fallback,
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
              Expanded(
                child: Tooltip(
                  message: volume.displayName(_volumes.length),
                  child: Text(
                    volume.displayName(_volumes.length),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.2,
                      color: palette.ink,
                      fontWeight: volume.isManual
                          ? FontWeight.w600
                          : FontWeight.w400,
                      fontFamily: DeskType.serif,
                      fontFamilyFallback: const [
                        'SimSun',
                        'Microsoft YaHei UI',
                      ],
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: 42,
                child: Text(
                  '${volume.chapters.length}',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: palette.inkSoft,
                    fontFamily: DeskType.sans,
                    fontFamilyFallback: DeskType.fallback,
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
              SizedBox(
                width: 42,
                child: IconButton(
                  tooltip: '调整卷名',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 30,
                    height: 30,
                  ),
                  icon: Icon(
                    Icons.edit_outlined,
                    size: 14,
                    color: palette.inkFaint,
                  ),
                  onPressed: volume.startIndex == null
                      ? null
                      : () => _editVolume(volume),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
