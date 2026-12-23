import 'package:material_ui/material_ui.dart';

import '../../app/app_theme.dart';
import '../../app/theme_print.dart';
import '../../core/update/update_check.dart';
import 'about_page.dart';
import 'widgets/status_card.dart';

/// Settings and diagnostics page opened from the Android app bar.
class AppSettingsPage extends StatefulWidget {
  const AppSettingsPage({
    super.key,
    required this.themeStyle,
    required this.onThemeStyleChanged,
    this.themeMode = ThemeMode.system,
    this.onThemeModeChanged,
    required this.engineReady,
    required this.engineMessage,
    required this.engineLibrary,
    required this.platformId,
    required this.storageMessage,
    required this.privateCopyMessage,
    required this.sessionRestoring,
    required this.sessionNotice,
    required this.sessionError,
    this.autoCheckUpdates = true,
    this.onAutoCheckUpdatesChanged,
    this.onUpdateChecked,
    this.updateChecker,
    this.openUrl,
  });

  final AppThemeStyle themeStyle;
  final ValueChanged<AppThemeStyle>? onThemeStyleChanged;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode>? onThemeModeChanged;
  final bool engineReady;
  final String engineMessage;
  final String engineLibrary;
  final String platformId;
  final String storageMessage;
  final String privateCopyMessage;
  final bool sessionRestoring;
  final String? sessionNotice;
  final String? sessionError;

  /// 启动时是否最多每七天自动检查一次更新。
  final bool autoCheckUpdates;
  final ValueChanged<bool>? onAutoCheckUpdatesChanged;

  /// 检查完成后通知宿主记录最近检查时间。
  final VoidCallback? onUpdateChecked;
  final UpdateChecker? updateChecker;
  final Future<bool> Function(String url)? openUrl;

  @override
  State<AppSettingsPage> createState() => _AppSettingsPageState();
}

class _AppSettingsPageState extends State<AppSettingsPage> {
  late AppThemeStyle _selectedStyle = widget.themeStyle;
  late ThemeMode _mode = widget.themeMode;
  late bool _weekly = widget.autoCheckUpdates;
  bool _checkingUpdate = false;
  UpdateCheckResult? _updateResult;
  String _downloadStatus = '';
  String _downloadUrl = '';

  @override
  void didUpdateWidget(covariant AppSettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.autoCheckUpdates != widget.autoCheckUpdates) {
      _weekly = widget.autoCheckUpdates;
    }
    if (oldWidget.themeStyle != widget.themeStyle) {
      _selectedStyle = widget.themeStyle;
    }
    if (oldWidget.themeMode != widget.themeMode) {
      _mode = widget.themeMode;
    }
  }

  void _selectTheme(AppThemeStyle style) {
    setState(() => _selectedStyle = style);
    widget.onThemeStyleChanged?.call(style);
  }

  Future<void> _checkUpdate() async {
    if (_checkingUpdate) return;
    setState(() {
      _checkingUpdate = true;
      _updateResult = null;
      _downloadStatus = '';
      _downloadUrl = '';
    });
    final result = await (widget.updateChecker ?? const UpdateChecker())
        .check();
    widget.onUpdateChecked?.call();
    if (!mounted) return;
    setState(() {
      _checkingUpdate = false;
      _updateResult = result;
      _downloadUrl = result.state == UpdateCheckState.newer ? result.url : '';
    });
  }

  Future<void> _openDownload() async {
    if (_downloadUrl.isEmpty) return;
    final open = widget.openUrl;
    final opened = open == null ? false : await open(_downloadUrl);
    if (!mounted) return;
    setState(() {
      _downloadStatus = opened ? '已在浏览器里打开下载页。' : '打不开浏览器，地址：$_downloadUrl';
    });
  }

  String? get _updateStatusText {
    if (_checkingUpdate) return '正在检查…';
    final result = _updateResult;
    if (result == null) return null;
    switch (result.state) {
      case UpdateCheckState.unconfigured:
        return '更新地址还没填。';
      case UpdateCheckState.error:
        return '检查失败，稍后再试。';
      case UpdateCheckState.newer:
        return result.url.isEmpty
            ? '有新版本 v${result.latest}，还没配下载地址。'
            : '有新版本 v${result.latest}。';
      case UpdateCheckState.latest:
      case UpdateCheckState.older:
        final current = result.current.isNotEmpty ? ' v${result.current}' : '';
        return '已是最新版$current。';
    }
  }

  Future<void> _openAbout() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => AboutPage(onOpenUrl: widget.openUrl),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final sessionStatus = widget.sessionRestoring
        ? '恢复中'
        : (widget.sessionError == null ? '自动保存' : '需留意');
    final warning = !widget.engineReady || widget.sessionError != null;
    final dark = theme.brightness == Brightness.dark;
    final heading = theme.textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.bold,
    );
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 24),
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  children: [
                    Text('界面主题', style: heading),
                    if (_mode == ThemeMode.system)
                      Text(
                        '跟随系统 · ${dark ? '深色' : '浅色'}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                SegmentedButton<ThemeMode>(
                  showSelectedIcon: false,
                  selected: {_mode},
                  segments: const [
                    ButtonSegment(
                      value: ThemeMode.system,
                      label: Text('跟随系统', key: ValueKey('theme-mode-system')),
                    ),
                    ButtonSegment(
                      value: ThemeMode.light,
                      label: Text('浅色', key: ValueKey('theme-mode-light')),
                    ),
                    ButtonSegment(
                      value: ThemeMode.dark,
                      label: Text('深色', key: ValueKey('theme-mode-dark')),
                    ),
                  ],
                  onSelectionChanged: (values) {
                    final mode = values.single;
                    setState(() => _mode = mode);
                    widget.onThemeModeChanged?.call(mode);
                  },
                ),
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (context, box) {
                    final scaled = MediaQuery.textScalerOf(context).scale(14);
                    final columns = box.maxWidth >= 620 && scaled <= 16
                        ? 4
                        : box.maxWidth >= 270 && scaled <= 19
                        ? 2
                        : 1;
                    return Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (final style in AppThemeStyle.values)
                          SizedBox(
                            width:
                                (box.maxWidth - 12 * (columns - 1)) / columns,
                            child: _ThemeCover(
                              style: style,
                              selected: style == _selectedStyle,
                              onTap: () => _selectTheme(style),
                            ),
                          ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 22),
                Text('版本与更新', style: heading),
                const SizedBox(height: 10),
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SwitchListTile.adaptive(
                          key: const ValueKey('auto-check-updates'),
                          contentPadding: EdgeInsets.zero,
                          title: const Text('每周自动检查更新'),
                          subtitle: const Text('仅查询版本，不自动下载或安装'),
                          value: _weekly,
                          onChanged: (value) {
                            setState(() => _weekly = value);
                            widget.onAutoCheckUpdatesChanged?.call(value);
                          },
                        ),
                        const Divider(height: 18),
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              '当前版本 v$kAndroidAppVersion',
                              key: const ValueKey('update-hint'),
                              style: theme.textTheme.bodyMedium,
                            ),
                            OutlinedButton.icon(
                              key: const ValueKey('check-update'),
                              onPressed: _checkingUpdate ? null : _checkUpdate,
                              icon: _checkingUpdate
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.system_update_alt_rounded,
                                      size: 16,
                                    ),
                              label: Text(_checkingUpdate ? '检查中…' : '检查更新'),
                            ),
                            if (_updateResult?.state ==
                                    UpdateCheckState.newer &&
                                _downloadUrl.isNotEmpty)
                              TextButton.icon(
                                key: const ValueKey('update-download'),
                                onPressed: _openDownload,
                                icon: const Icon(
                                  Icons.download_rounded,
                                  size: 16,
                                ),
                                label: Text('去下载 v${_updateResult!.latest}'),
                              ),
                          ],
                        ),
                        if (_updateStatusText != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            _updateStatusText!,
                            key: const ValueKey('update-status'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color:
                                  _updateResult?.state == UpdateCheckState.newer
                                  ? colors.primary
                                  : colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                        if (_updateResult?.state == UpdateCheckState.newer &&
                            _updateResult!.notes.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          SelectableText(
                            _updateResult!.notes,
                            key: const ValueKey('update-notes'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                              height: 1.55,
                            ),
                          ),
                        ],
                        if (_downloadStatus.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            _downloadStatus,
                            key: const ValueKey('update-download-status'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                Card(
                  margin: EdgeInsets.zero,
                  child: Column(
                    children: [
                      ListTile(
                        key: const ValueKey('open-about'),
                        leading: Icon(
                          Icons.info_outline_rounded,
                          color: colors.primary,
                        ),
                        title: const Text('关于与致谢'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: _openAbout,
                      ),
                      const Divider(height: 1, indent: 16, endIndent: 16),
                      ExpansionTile(
                        key: const ValueKey('runtime-details'),
                        shape: const Border(),
                        collapsedShape: const Border(),
                        leading: Icon(
                          Icons.monitor_heart_outlined,
                          color: warning ? colors.error : colors.primary,
                        ),
                        title: const Text('运行状态'),
                        subtitle: warning
                            ? Text(
                                widget.engineReady ? '会话恢复异常' : '引擎未连接',
                                style: TextStyle(color: colors.error),
                              )
                            : null,
                        childrenPadding: const EdgeInsets.symmetric(
                          horizontal: 8,
                        ),
                        children: [
                          StatusCard(
                            icon: Icons.memory_outlined,
                            title: 'Rust 引擎',
                            status: widget.engineReady ? '已连接' : '未连接',
                            statusColor: widget.engineReady
                                ? colors.primary
                                : colors.error,
                            lines: [
                              widget.engineMessage,
                              '运行库：${widget.engineLibrary}',
                            ],
                          ),
                          StatusCard(
                            icon: Icons.folder_shared_outlined,
                            title: '应用数据目录',
                            status: widget.platformId,
                            statusColor: colors.primary,
                            lines: [
                              widget.storageMessage,
                              widget.privateCopyMessage,
                            ],
                          ),
                          StatusCard(
                            icon: Icons.history,
                            title: '会话恢复',
                            status: sessionStatus,
                            statusColor: widget.sessionError == null
                                ? colors.primary
                                : colors.error,
                            lines: [
                              widget.sessionNotice ?? '编辑进度会自动保存，重启应用后可继续。',
                              if (widget.sessionError != null)
                                widget.sessionError!,
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ThemeCover extends StatelessWidget {
  const _ThemeCover({
    required this.style,
    required this.selected,
    required this.onTap,
  });
  final AppThemeStyle style;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final ink = dark ? style.primaryDark : style.primaryLight;
    final paper = dark ? style.paperDark : style.paperLight;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: paper,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            width: selected ? 2 : 1,
            color: selected ? ink : ink.withValues(alpha: .21),
          ),
        ),
        child: InkWell(
          key: ValueKey('theme-style-${style.name}'),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(13, 10, 13, 9),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        style.label,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (selected)
                      Icon(Icons.check_circle_rounded, size: 19, color: ink),
                  ],
                ),
                Text(
                  style.description,
                  style: theme.textTheme.bodySmall?.copyWith(color: ink),
                ),
                const SizedBox(height: 4),
                Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: ThemePrint(style),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
