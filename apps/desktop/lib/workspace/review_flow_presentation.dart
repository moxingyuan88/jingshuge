part of 'review_flow.dart';

extension _FlowShell on ReviewFlowState {
  Widget _embeddedContent(BuildContext context) {
    if (_pendingNavigation != null) {
      return Center(
        child: DeskCard(
          padding: const EdgeInsets.all(24),
          child: _message('第 ${_current!.line} 行的手工修订尚未采纳。\n放弃修改会恢复这行上一次的选择。', [
            TextButton(
              onPressed: () => setState(() => _pendingNavigation = null),
              child: const Text('继续编辑'),
            ),
            OutlinedButton(
              onPressed: () => _resolveEdit(accept: false),
              child: const Text('放弃修改'),
            ),
            FilledButton(
              onPressed: () => _resolveEdit(accept: true),
              child: const Text('采纳并继续'),
            ),
          ]),
        ),
      );
    }
    if (_waitingExportConfirmation) {
      return const Center(child: Text('等待确认导出选项'));
    }
    if (_busy) return _statusCard(context);
    if (_error != null) {
      return Center(
        child: DeskCard(
          padding: const EdgeInsets.all(24),
          child: _message(_error!, [
            if (_page != null)
              TextButton(
                onPressed: () => setState(() => _error = null),
                child: const Text('返回'),
              ),
            if (_page == null)
              FilledButton(
                onPressed: () => _load(0),
                child: const Text('重新检查'),
              ),
          ]),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 880;
        final short = box.maxHeight < 520;
        if (widget.structureWorkspace) return _structureWorkspace(wide, short);
        return _tabContent(_tab, wide, short);
      },
    );
  }

  Widget _statusCard(BuildContext context) => Center(
    child: DeskCard(
      padding: const EdgeInsets.all(24),
      child: Semantics(
        liveRegion: true,
        label: _saving ? '正在导出' : '正在检查书稿',
        value: _stage,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DeskLoadingIndicator(
              title: _stopping
                  ? '正在停止当前任务'
                  : _saving
                  ? (_stage.isEmpty ? '正在导出书稿' : '正在$_stage')
                  : '正在准备书稿',
              detail: _stopping
                  ? '请稍候，等引擎完成安全收尾。'
                  : _saving
                  ? '请稍候，书稿只在本机处理。'
                  : '正在检查当前书稿。',
            ),
            const SizedBox(height: 12),
            if (_task != null) ...[
              TextButton(
                onPressed: _stopping ? null : _cancelExport,
                child: const Text('取消另存'),
              ),
            ] else
              Text(_saving ? '正在另存新文件…' : '正在本机检查书稿…'),
          ],
        ),
      ),
    ),
  );

  Widget _content(bool small) => ConstrainedBox(
    constraints: BoxConstraints(
      maxWidth: widget.embedded ? 1200 : 962,
      maxHeight: widget.embedded ? double.infinity : 626,
    ),
    child: Padding(
      padding: EdgeInsets.all(small ? 12 : 24),
      child: LayoutBuilder(
        builder: (context, box) {
          final short = box.maxHeight < 436;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '清理与导出',
                      style: TextStyle(
                        fontFamily: DeskType.serif,
                        fontFamilyFallback: const ['SimSun'],
                        fontSize: DeskType.title,
                        fontWeight: FontWeight.w600,
                        color: context.palette.ink,
                      ),
                    ),
                  ),
                  if (!small && !widget.embedded)
                    Expanded(
                      flex: 2,
                      child: Text(
                        _name,
                        textAlign: TextAlign.right,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  if (widget.embedded)
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () {
                              if (_tab == _Tab.save) {
                                showExport(false);
                              } else {
                                widget.onStepChanged!(1);
                              }
                            },
                      child: Text(_tab == _Tab.save ? '返回清理建议' : '返回目录'),
                    )
                  else
                    IconButton(
                      tooltip: '关闭复核',
                      onPressed: _busy ? null : _close,
                      icon: const Icon(Icons.close_rounded),
                    ),
                ],
              ),
              if ((box.maxHeight < 323 || box.maxWidth < 260) &&
                  !widget.embedded)
                const Expanded(child: Center(child: Text('请放大窗口或收起键盘。')))
              else if (_pendingNavigation != null)
                Expanded(
                  child: _message(
                    '第 ${_current!.line} 行的手工修订尚未采纳。\n放弃修改会恢复这行上一次的选择。',
                    [
                      TextButton(
                        onPressed: () =>
                            setState(() => _pendingNavigation = null),
                        child: const Text('继续编辑'),
                      ),
                      OutlinedButton(
                        onPressed: () => _resolveEdit(accept: false),
                        child: const Text('放弃修改'),
                      ),
                      FilledButton(
                        onPressed: () => _resolveEdit(accept: true),
                        child: const Text('采纳并继续'),
                      ),
                    ],
                  ),
                )
              else if (_confirmExit)
                Expanded(
                  child: _message(
                    _editing
                        ? '本次手工修订尚未采纳，关闭后将丢失修改和未导出的选择。'
                        : '本次选择未导出，关闭后将丢失。',
                    [
                      TextButton(
                        onPressed: () => setState(() => _confirmExit = false),
                        child: const Text('继续复核'),
                      ),
                      FilledButton(
                        onPressed: _close,
                        child: const Text('放弃并关闭'),
                      ),
                    ],
                  ),
                )
              else ...[
                if (!short) const SizedBox(height: 8),
                if (!widget.embedded)
                  Row(
                    children: [
                      _tabButton(_Tab.cleanup, '清理正文'),
                      _tabButton(_Tab.info, '书籍信息'),
                      _tabButton(_Tab.layout, '排版'),
                      _tabButton(_Tab.save, '导出'),
                    ],
                  ),
                Divider(height: 18, color: context.palette.line),
                Expanded(
                  child: _waitingExportConfirmation
                      ? const Center(child: Text('等待确认导出选项'))
                      : _busy
                      ? Semantics(
                          liveRegion: true,
                          label: _saving ? '正在导出' : '正在检查书稿',
                          value: _stage,
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const CircularProgressIndicator(strokeWidth: 2),
                                const SizedBox(height: 14),
                                if (_task != null) ...[
                                  Text(
                                    _stopping
                                        ? '正在停止，等待引擎确认…'
                                        : _stage.isEmpty
                                        ? '正在另存新文件…'
                                        : '正在$_stage…',
                                  ),
                                  TextButton(
                                    onPressed: _stopping ? null : _cancelExport,
                                    child: const Text('取消另存'),
                                  ),
                                ] else
                                  Text(_saving ? '正在另存新文件…' : '正在本机检查书稿…'),
                              ],
                            ),
                          ),
                        )
                      : _error != null
                      ? _message(_error!, [
                          if (_page != null)
                            TextButton(
                              onPressed: () => setState(() => _error = null),
                              child: const Text('返回'),
                            ),
                          if (_page == null)
                            FilledButton(
                              onPressed: () => _load(0),
                              child: const Text('重新检查'),
                            ),
                        ])
                      : _tabContent(_tab, box.maxWidth >= 715, short),
                ),
              ],
            ],
          );
        },
      ),
    ),
  );

  Widget _tabContent(_Tab tab, bool wide, bool short) => switch (tab) {
    _Tab.cleanup => _cleanupPage(wide, short),
    _Tab.info => _bookInfoPage(wide, short),
    _Tab.layout => _layoutPage(wide, short),
    _Tab.save => _exportPage(wide, short),
  };

  Widget _tabButton(_Tab tab, String text) => TextButton(
    onPressed: _busy || _page == null || _tab == tab
        ? null
        : () => _beforeLeaving(() => _switch(tab)),
    style: TextButton.styleFrom(
      disabledForegroundColor: context.palette.cinnabar,
      foregroundColor: context.palette.inkSoft,
      backgroundColor: _tab == tab ? context.palette.cinnabarWash : null,
      padding: const EdgeInsets.symmetric(horizontal: 11),
      minimumSize: const Size(60, 34),
    ),
    child: Text(text),
  );

  Widget _message(String text, List<Widget> actions) {
    final palette = context.palette;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Tooltip(
              message: text,
              child: Text(
                text,
                textAlign: TextAlign.center,
                maxLines: 8,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: DeskType.body,
                  height: 1.6,
                  color: palette.ink,
                  fontFamily: DeskType.sans,
                  fontFamilyFallback: DeskType.fallback,
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: actions,
          ),
        ],
      ),
    );
  }
}
