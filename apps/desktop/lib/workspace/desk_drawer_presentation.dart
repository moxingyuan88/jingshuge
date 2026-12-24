part of 'desk_drawer.dart';

extension _DeskDrawerPresentation on _DeskSettingsDrawerState {
  Widget _general(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle(context, '界面主题'),
        const SizedBox(height: 4),
        AppearanceModePicker(
          key: const ValueKey('settings-theme-mode'),
          value: switch (prefs.themeMode) {
            DeskThemeMode.light => ThemeMode.light,
            DeskThemeMode.dark => ThemeMode.dark,
            DeskThemeMode.system => ThemeMode.system,
          },
          onChanged: (value) {
            final mode = switch (value) {
              ThemeMode.light => DeskThemeMode.light,
              ThemeMode.dark => DeskThemeMode.dark,
              ThemeMode.system => DeskThemeMode.system,
            };
            if (mode != prefs.themeMode) {
              _change(prefs.copyWith(themeMode: mode));
            }
          },
          style: prefs.themeStyle.shared,
          previewHeight: 46,
          fontSize: DeskType.label,
          fontFamily: DeskType.sans,
          fontFamilyFallback: DeskType.fallback,
          optionKeys: const {
            ThemeMode.light: ValueKey('desk-theme-mode-light'),
            ThemeMode.dark: ValueKey('desk-theme-mode-dark'),
            ThemeMode.system: ValueKey('desk-theme-mode-system'),
          },
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            const gap = 10.0;
            final width = constraints.maxWidth;
            final twoColumns =
                width >=
                2 *
                        (58 +
                            MediaQuery.textScalerOf(context)
                                    .scale(DeskType.body) *
                                4) +
                    gap;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final style in DeskThemeStyle.values)
                  SizedBox(
                    width: twoColumns ? (width - gap) / 2 : width,
                    child: _ThemeCover(
                      style: style,
                      selected: style == prefs.themeStyle,
                      onTap: () => _change(prefs.copyWith(themeStyle: style)),
                    ),
                  ),
              ],
            );
          },
        ),
        Divider(height: 30, color: palette.line),
        _sectionTitle(context, '默认导出'),
        const SizedBox(height: 4),
        LayoutBuilder(
          builder: (context, constraints) {
            final labelSize = MediaQuery.textScalerOf(context)
                .scale(DeskType.label);
            final narrow = constraints.maxWidth < 104 + labelSize * 12;
            final shortLabel =
                !narrow && constraints.maxWidth < 104 + labelSize * 23;
            final options = [
              ('epub', 'EPUB'),
              ('azw3', 'AZW3'),
              ('kfx', 'KFX'),
              ('txt', shortLabel ? 'TXT' : 'UTF-8 TXT'),
            ];
            Widget formats(List<(String, String)> items) =>
                DeskSegmented<String>(
                  value: prefs.defaultFormat,
                  options: items,
                  onChanged: (value) =>
                      _change(prefs.copyWith(defaultFormat: value)),
                  compact: true,
                  expand: true,
                );
            if (!narrow) return formats(options);
            return Column(
              children: [
                formats(options.sublist(0, 2)),
                const SizedBox(height: 6),
                formats(options.sublist(2)),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        const DeskFieldLabel('默认输出目录'),
        TextField(
          key: const ValueKey('settings-output'),
          controller: _output,
          style: const TextStyle(
            fontSize: DeskType.label,
            fontFamily: DeskType.sans,
          ),
          decoration: const InputDecoration(hintText: '选择或粘贴文件夹路径'),
          onChanged: (value) =>
              _change(prefs.copyWith(outputDirectory: value.trim())),
          onSubmitted: (value) =>
              _change(prefs.copyWith(outputDirectory: value.trim())),
        ),
        const SizedBox(height: 7),
        Wrap(
          spacing: 7,
          runSpacing: 4,
          children: [
            OutlinedButton(
              onPressed: _pickDirectory,
              child: const Text('选择文件夹'),
            ),
            TextButton(
              onPressed: () {
                final fallback = defaultOutputDirectory();
                _output.text = fallback;
                _change(prefs.copyWith(outputDirectory: ''));
              },
              child: const Text('恢复默认'),
            ),
          ],
        ),
        Divider(height: 30, color: palette.line),
        _sectionTitle(context, '界面字体'),
        const SizedBox(height: 4),
        DropdownButtonFormField<String>(
          initialValue: _interfaceFonts.containsKey(prefs.fontFamily)
              ? prefs.fontFamily
              : DeskType.round,
          isExpanded: true,
          items: [
            for (final entry in _interfaceFonts.entries)
              DropdownMenuItem(
                value: entry.key,
                child: Text(
                  entry.value,
                  style: const TextStyle(fontSize: DeskType.label),
                ),
              ),
          ],
          onChanged: (value) {
            if (value != null) _change(prefs.copyWith(fontFamily: value));
          },
          decoration: const InputDecoration(
            contentPadding: EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          ),
        ),
        const SizedBox(height: 9),
        DeskLabeledSlider(
          label: '界面字号',
          valueLabel: '${(prefs.fontScale * 100).round()}%',
          value: prefs.fontScale * 100,
          min: 85,
          max: 130,
          divisions: 9,
          onChanged: (value) => _change(prefs.copyWith(fontScale: value / 100)),
        ),
        Divider(height: 30, color: palette.line),
        _sectionTitle(context, '默认封面'),
        const DeskFieldLabel('版式'),
        _dropdown<String>(
          value: prefs.coverStyle,
          values: deskCoverStyles,
          onChanged: (value) => _change(prefs.copyWith(coverStyle: value)),
        ),
        const SizedBox(height: 11),
        const DeskFieldLabel('配色'),
        _dropdown<String>(
          value: prefs.coverPalette,
          values: deskCoverPalettes,
          onChanged: (value) => _change(prefs.copyWith(coverPalette: value)),
        ),
        const SizedBox(height: 10),
        Container(
          margin: const EdgeInsets.only(top: 7),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: palette.paperDeep.withValues(
              alpha: palette.isDark ? .45 : .65,
            ),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            children: [
              Icon(Icons.shield_outlined, size: 16, color: palette.jade),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '书稿仅在本机处理，不会改写源文件。',
                  style: TextStyle(
                    fontSize: DeskType.caption,
                    color: palette.inkSoft,
                    height: 1.45,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _layout(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle(context, '新书默认值'),
        _hint(context, '仅对新载入的书稿生效。当前书稿可在排版时调整。'),
        DeskFieldLabel('默认字体'),
        _dropdown<String>(
          value: prefs.defaultFont,
          values: {
            for (final entry in deskFontPresets.entries)
              entry.key: entry.value.label,
          },
          onChanged: (value) => _change(prefs.copyWith(defaultFont: value)),
        ),
        const SizedBox(height: 15),
        DeskLabeledSlider(
          label: '字号',
          valueLabel: '${prefs.layoutFontSize}%',
          value: prefs.layoutFontSize.toDouble(),
          min: 60,
          max: 200,
          divisions: 28,
          onChanged: (value) =>
              _change(prefs.copyWith(layoutFontSize: value.round())),
        ),
        DeskLabeledSlider(
          label: '行高',
          valueLabel: (prefs.layoutLineHeight / 100).toStringAsFixed(2),
          value: prefs.layoutLineHeight.toDouble(),
          min: 100,
          max: 300,
          divisions: 40,
          onChanged: (value) =>
              _change(prefs.copyWith(layoutLineHeight: value.round())),
        ),
        DeskLabeledSlider(
          label: '左右边距',
          valueLabel: '${(prefs.layoutMargin / 10).toStringAsFixed(1)}em',
          value: prefs.layoutMargin.toDouble(),
          min: 1,
          max: 40,
          divisions: 40,
          onChanged: (value) =>
              _change(prefs.copyWith(layoutMargin: value.round())),
        ),
        DeskLabeledSlider(
          label: '首行缩进',
          valueLabel: '${(prefs.layoutIndent / 10).toStringAsFixed(1)}em',
          value: prefs.layoutIndent.toDouble(),
          min: 0,
          max: 40,
          divisions: 8,
          onChanged: (value) =>
              _change(prefs.copyWith(layoutIndent: value.round())),
        ),
        const SizedBox(height: 3),
        DeskCheck(
          value: prefs.tocPage,
          label: '默认加入正文目录页',
          note: '电子书',
          onChanged: (value) => _change(prefs.copyWith(tocPage: value)),
        ),
        const SizedBox(height: 8),
        DeskNotice('排版适用于 EPUB、AZW3 和 KFX，不影响 TXT。', kind: DeskNoticeKind.info),
        const SizedBox(height: 16),
        _sectionTitle(context, '目录'),
        Container(
          margin: const EdgeInsets.only(top: 7),
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            border: Border.all(color: palette.line),
            borderRadius: BorderRadius.circular(6),
            color: palette.cardRaised.withValues(alpha: .55),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.account_tree_outlined, size: 17, color: palette.jade),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  '目录页只展示卷章结构，不增删章节。要修改结构，请前往「章节分卷」。',
                  style: TextStyle(
                    fontSize: DeskType.caption,
                    height: 1.55,
                    color: palette.inkSoft,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _cleanup(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle(context, '保护词'),
        _hint(context, '每行粘贴一条完整原文，防止被当作广告或水印清理。'),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey('settings-words'),
          controller: _words,
          minLines: 7,
          maxLines: 12,
          style: const TextStyle(fontSize: DeskType.label, height: 1.5),
          decoration: const InputDecoration(
            hintText: '把被误删的那一行整行贴进来\n每行一条，最多 5000 行',
          ),
        ),
        const SizedBox(height: 9),
        Row(
          children: [
            FilledButton(
              onPressed: _saveWords,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
              ),
              child: const Text('保存词表'),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                '共 ${prefs.protectedWords.length} 条',
                style: TextStyle(
                  fontSize: DeskType.caption,
                  color: palette.inkFaint,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        _sectionTitle(context, '自定义清理'),
        _hint(
          context,
          '保存后对新打开的书稿生效。广告词每行一条（2–30 字），只在整行或行首水印形态下删除；白名单每行一条，去首尾空白精确匹配；规则每行一条：“查找 => 替换”或“/正则/标志 => 替换”，支持 g、i、m、s、u、x，可用 \$1 引用捕获，替换留空且整行清空时删除该行。',
        ),
        const SizedBox(height: 8),
        const DeskFieldLabel('自定义广告词'),
        TextField(
          key: const ValueKey('settings-ad-words'),
          controller: _adWords,
          minLines: 3,
          maxLines: 5,
          style: const TextStyle(fontSize: DeskType.label, height: 1.5),
          decoration: const InputDecoration(hintText: '每行一条，最多 500 条'),
        ),
        const SizedBox(height: 8),
        const DeskFieldLabel('整行白名单'),
        TextField(
          key: const ValueKey('settings-allow-lines'),
          controller: _allowLines,
          minLines: 3,
          maxLines: 5,
          style: const TextStyle(fontSize: DeskType.label, height: 1.5),
          decoration: const InputDecoration(hintText: '每行一条整行原文，最多 2000 条'),
        ),
        const SizedBox(height: 8),
        const DeskFieldLabel('自定义规则'),
        TextField(
          key: const ValueKey('settings-cleanup-rules'),
          controller: _cleanupRules,
          minLines: 4,
          maxLines: 7,
          style: const TextStyle(fontSize: DeskType.label, height: 1.5),
          decoration: const InputDecoration(
            hintText: '广告 => 推广\n/推广\\d+/ => 内容\$1\n/^本章未完.*\$/ =>',
          ),
        ),
        const SizedBox(height: 9),
        Row(
          children: [
            FilledButton(
              key: const ValueKey('settings-save-custom'),
              onPressed: _saveCustomCleanup,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
              ),
              child: const Text('保存自定义清理'),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                '广告词 ${prefs.customAdWords.length} · 白名单 ${prefs.customAllowLines.length} · 规则 ${prefs.customRules.length}',
                style: TextStyle(
                  fontSize: DeskType.caption,
                  color: palette.inkFaint,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        _sectionTitle(context, '清理方式'),
        _hint(context, '清理建议由 GUI 与 CLI 共用的 Rust 引擎生成，默认保守：任何修订都要在导出前由你确认。'),
        const SizedBox(height: 8),
        _tipRow(context, '分隔线、疑似广告、重复页眉与分页残片按原稿行号核对。'),
        _tipRow(context, '导出复查书稿指纹与卷章结构；会影响目录的改动会被阻止。'),
        _tipRow(context, '清理不会改写源文件，另存也拒绝覆盖已有目标。'),
      ],
    );
  }

  Widget _data(BuildContext context) {
    final palette = context.palette;
    final store = widget.store;
    final path = store?.directory.path ?? '当前会话仅保存在内存中';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle(context, '本机数据'),
        DeskFieldLabel('配置与方案的位置'),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
          decoration: BoxDecoration(
            color: palette.paperDeep.withValues(
              alpha: palette.isDark ? .45 : .65,
            ),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: palette.line),
          ),
          child: SelectableText(
            path,
            maxLines: 2,
            style: TextStyle(
              fontSize: DeskType.caption,
              height: 1.5,
              color: palette.inkSoft,
              fontFamily: DeskType.sans,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: [
            OutlinedButton(
              onPressed: _openFolder,
              child: const Text('打开输出文件夹'),
            ),
            TextButton(
              onPressed: store == null ? null : () => _copyPath(path),
              child: const Text('复制配置路径'),
            ),
          ],
        ),
        const SizedBox(height: 18),
        _sectionTitle(context, '记录与方案'),
        _hint(context, '仅清除本机记录，保留源文件和导出的书。'),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: store == null || _clearing ? null : _clearHistory,
                child: const Text('清除处理记录'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                onPressed: store == null || _clearing ? null : _clearPlans,
                child: const Text('清空方案记忆'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        _sectionTitle(context, '版本与更新'),
        _hint(context, '当前版本 v$kAppVersion。点击“检查更新”只查询版本号，不会自动下载或安装。'),
        Material(
          type: MaterialType.transparency,
          child: SwitchListTile.adaptive(
            key: const ValueKey('auto-check-updates'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('每周自动检查更新'),
            subtitle: const Text('启动时最多每七天查询一次版本信息。'),
            value: prefs.autoCheckUpdates,
            onChanged: (value) =>
                _change(prefs.copyWith(autoCheckUpdates: value)),
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              key: const ValueKey('check-update'),
              onPressed: _checkingUpdate ? null : _checkUpdate,
              icon: _checkingUpdate
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.system_update_alt_rounded, size: 16),
              label: Text(_checkingUpdate ? '检查中…' : '检查更新'),
            ),
            if (_updateResult?.state == UpdateCheckState.newer &&
                _downloadUrl.isNotEmpty)
              TextButton.icon(
                key: const ValueKey('update-download'),
                onPressed: _openDownload,
                icon: const Icon(Icons.download_rounded, size: 16),
                label: Text('去下载 v${_updateResult!.latest}'),
              ),
          ],
        ),
        if (_updateStatusText != null) ...[
          const SizedBox(height: 6),
          Text(
            _updateStatusText!,
            key: const ValueKey('update-status'),
            style: TextStyle(
              fontSize: DeskType.caption,
              color: _updateResult?.state == UpdateCheckState.newer
                  ? palette.cinnabar
                  : palette.inkFaint,
            ),
          ),
        ],
        if (_updateResult?.state == UpdateCheckState.newer &&
            _updateResult!.notes.isNotEmpty) ...[
          const SizedBox(height: 4),
          SelectableText(
            _updateResult!.notes,
            key: const ValueKey('update-notes'),
            style: TextStyle(
              fontSize: DeskType.caption,
              height: 1.55,
              color: palette.inkSoft,
            ),
          ),
        ],
        if (_downloadStatus.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            _downloadStatus,
            key: const ValueKey('update-download-status'),
            style: TextStyle(
              fontSize: DeskType.caption,
              color: palette.inkFaint,
            ),
          ),
        ],
      ],
    );
  }

  Widget _dropdown<T>({
    required T value,
    required Map<T, String> values,
    required ValueChanged<T> onChanged,
  }) {
    return DropdownButtonFormField<T>(
      initialValue: value,
      isExpanded: true,
      items: [
        for (final entry in values.entries)
          DropdownMenuItem(
            value: entry.key,
            child: Text(
              entry.value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: DeskType.label),
            ),
          ),
      ],
      onChanged: (next) {
        if (next != null) onChanged(next);
      },
      decoration: const InputDecoration(
        contentPadding: EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String text) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        children: [
          Container(
            width: 3,
            height: 13,
            decoration: BoxDecoration(
              color: palette.cinnabar,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 7),
          Text(
            text,
            style: TextStyle(
              fontSize: DeskType.body,
              fontWeight: FontWeight.w600,
              color: palette.ink,
              fontFamily: DeskType.sans,
              fontFamilyFallback: DeskType.fallback,
            ),
          ),
        ],
      ),
    );
  }

  Widget _hint(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 9),
    child: Text(
      text,
      style: TextStyle(
        fontSize: DeskType.caption,
        height: 1.55,
        color: context.palette.inkFaint,
        fontFamily: DeskType.sans,
        fontFamilyFallback: DeskType.fallback,
      ),
    ),
  );

  Widget _tipRow(BuildContext context, String text) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Container(
              width: 4,
              height: 4,
              decoration: BoxDecoration(
                color: palette.gold,
                shape: BoxShape.circle,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: DeskType.caption,
                height: 1.55,
                color: palette.inkSoft,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
