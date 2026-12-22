part of 'desk_drawer.dart';

extension _DeskDrawerPresentation on _DeskSettingsDrawerState {
  Widget _general(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle(context, '输出'),
        _hint(context, '更改后自动保存。导出步骤仍可临时更换保存位置。'),
        DeskFieldLabel('默认输出目录'),
        TextField(
          key: const ValueKey('settings-output'),
          controller: _output,
          style: const TextStyle(fontSize: 12.5, fontFamily: DeskType.sans),
          decoration: const InputDecoration(hintText: '选择或粘贴文件夹路径'),
          onChanged: (value) =>
              _change(prefs.copyWith(outputDirectory: value.trim())),
          onSubmitted: (value) =>
              _change(prefs.copyWith(outputDirectory: value.trim())),
        ),
        const SizedBox(height: 7),
        Row(
          children: [
            OutlinedButton(
              onPressed: _pickDirectory,
              child: const Text('选择文件夹'),
            ),
            const SizedBox(width: 7),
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
        const SizedBox(height: 16),
        DeskFieldLabel('默认格式'),
        DeskSegmented<String>(
          value: prefs.defaultFormat,
          options: const [
            ('epub', 'EPUB'),
            ('azw3', 'AZW3'),
            ('kfx', 'KFX'),
            ('txt', 'UTF-8 TXT'),
          ],
          onChanged: (value) => _change(prefs.copyWith(defaultFormat: value)),
          compact: true,
        ),
        _hint(context, 'AZW3 与 KFX 由内置的 boko 组件生成，不需要另装 Kindle 工具。'),
        const SizedBox(height: 20),
        _sectionTitle(context, '外观'),
        const SizedBox(height: 4),
        DeskFieldLabel('主题'),
        DeskSegmented<DeskThemeMode>(
          value: prefs.themeMode,
          options: const [
            (DeskThemeMode.light, '浅色'),
            (DeskThemeMode.dark, '深色'),
            (DeskThemeMode.system, '自动'),
          ],
          onChanged: (value) => _change(prefs.copyWith(themeMode: value)),
          compact: true,
        ),
        _hint(context, '选「自动」会跟随系统深浅色；顶栏按钮可快速切换。'),
        const SizedBox(height: 13),
        DeskFieldLabel('界面主题'),
        DeskSegmented<DeskThemeStyle>(
          value: prefs.themeStyle,
          options: [
            for (final style in DeskThemeStyle.values) (style, style.label),
          ],
          onChanged: (value) => _change(prefs.copyWith(themeStyle: value)),
          compact: true,
          expand: true,
        ),
        _hint(
          context,
          '${prefs.themeStyle.label}：${prefs.themeStyle.description}。每套风格都提供明暗两版。',
        ),
        const SizedBox(height: 13),
        DeskFieldLabel('界面字体'),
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
                  style: const TextStyle(fontSize: 12.5),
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
        const SizedBox(height: 8),
        DeskFieldLabel('生成封面的默认版式'),
        _dropdown<String>(
          value: prefs.coverStyle,
          values: deskCoverStyles,
          onChanged: (value) => _change(prefs.copyWith(coverStyle: value)),
        ),
        const SizedBox(height: 11),
        DeskFieldLabel('默认配色'),
        _dropdown<String>(
          value: prefs.coverPalette,
          values: deskCoverPalettes,
          onChanged: (value) => _change(prefs.copyWith(coverPalette: value)),
        ),
        _hint(context, '第 4 步生成封面时使用这套，仍然可以临时更换。'),
        const SizedBox(height: 20),
        _sectionTitle(context, '书稿'),
        _hint(context, '每本只在本机处理，不联网，不改写源文件。'),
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
                  '引擎已连接时，自动检查与导入只在本机运行。',
                  style: TextStyle(
                    fontSize: 11.5,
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
        _hint(context, '这些默认值用于之后载入的书稿；已打开书稿请在排版步骤里临时调整。'),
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
        DeskNotice(
          'EPUB、AZW3 与 KFX 会按这里的字号、行高、边距、缩进与字体生成；TXT 不受排版影响。',
          kind: DeskNoticeKind.info,
        ),
        const SizedBox(height: 16),
        _sectionTitle(context, '目录'),
        _hint(context, '卷、章两级目录与电子书导航使用同一份书稿结构；不会强行改写原目录。'),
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
                  '分卷与章节请在「章节分卷」步骤中核对；目录页只额外提供一个可读的目录页，不增加或删改章节。',
                  style: TextStyle(
                    fontSize: 11.5,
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
        _hint(context, '每行一条整行原文。命中的原稿整行不会当作广告或水印清理；仍可在清理步骤逐条复核。'),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey('settings-words'),
          controller: _words,
          minLines: 7,
          maxLines: 12,
          style: const TextStyle(fontSize: 12.5, height: 1.5),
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
                style: TextStyle(fontSize: 11.5, color: palette.inkFaint),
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
          style: const TextStyle(fontSize: 12.5, height: 1.5),
          decoration: const InputDecoration(hintText: '每行一条，最多 500 条'),
        ),
        const SizedBox(height: 8),
        const DeskFieldLabel('整行白名单'),
        TextField(
          key: const ValueKey('settings-allow-lines'),
          controller: _allowLines,
          minLines: 3,
          maxLines: 5,
          style: const TextStyle(fontSize: 12.5, height: 1.5),
          decoration: const InputDecoration(hintText: '每行一条整行原文，最多 2000 条'),
        ),
        const SizedBox(height: 8),
        const DeskFieldLabel('自定义规则'),
        TextField(
          key: const ValueKey('settings-cleanup-rules'),
          controller: _cleanupRules,
          minLines: 4,
          maxLines: 7,
          style: const TextStyle(fontSize: 12.5, height: 1.5),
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
                style: TextStyle(fontSize: 11.5, color: palette.inkFaint),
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
              fontSize: 11.5,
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
        _hint(context, '清除只影响本机记录，不动已导出的书，也不动任何源文件。'),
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
              fontSize: 11.5,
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
              fontSize: 11.5,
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
            style: TextStyle(fontSize: 11.5, color: palette.inkFaint),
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
              style: const TextStyle(fontSize: 12.5),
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
              fontSize: 13,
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
        fontSize: 11.5,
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
                fontSize: 11.5,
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
