import 'package:material_ui/material_ui.dart';

import '../../app/app_theme.dart';
import '../../core/update/update_check.dart';
import 'about_page.dart';
import 'widgets/status_card.dart';

/// Settings and diagnostics page opened from the Android app bar.
class AppSettingsPage extends StatefulWidget {
  const AppSettingsPage({
    super.key,
    required this.themeStyle,
    required this.onThemeStyleChanged,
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
  bool _checkingUpdate = false;
  UpdateCheckResult? _updateResult;
  String _downloadStatus = '';
  String _downloadUrl = '';

  @override
  void didUpdateWidget(covariant AppSettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.themeStyle != widget.themeStyle) {
      _selectedStyle = widget.themeStyle;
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
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          Text('外观', style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: ListTile(
              leading: Icon(
                Icons.brightness_auto_outlined,
                color: colors.primary,
              ),
              title: const Text('系统明暗模式'),
              subtitle: Text(
                '跟随系统；当前${theme.brightness == Brightness.dark ? '深色' : '浅色'}',
              ),
            ),
          ),
          Card(
            margin: const EdgeInsets.only(bottom: 20),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('界面主题', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 3),
                  Text(
                    '主题名称与桌面一致；每套配色均有浅色和深色版本。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final style in AppThemeStyle.values)
                    ListTile(
                      key: ValueKey('theme-style-${style.name}'),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                      selected: style == _selectedStyle,
                      selectedTileColor: colors.secondaryContainer.withValues(
                        alpha: .5,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      leading: _ThemePalettePreview(style: style),
                      title: Text(style.label),
                      subtitle: Text(style.description),
                      trailing: style == _selectedStyle
                          ? Icon(Icons.check_rounded, color: colors.primary)
                          : null,
                      onTap: () => _selectTheme(style),
                    ),
                ],
              ),
            ),
          ),
          Text('版本与更新', style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          Card(
            margin: const EdgeInsets.only(bottom: 20),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '当前版本 v$kAndroidAppVersion。点击“检查更新”只查询版本号，不会自动下载或安装。',
                    key: const ValueKey('update-hint'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  SwitchListTile.adaptive(
                    key: const ValueKey('auto-check-updates'),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('每周自动检查更新'),
                    subtitle: const Text('启动时最多每七天查询一次版本信息。'),
                    value: widget.autoCheckUpdates,
                    onChanged: (value) =>
                        widget.onAutoCheckUpdatesChanged?.call(value),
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
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: _updateResult?.state == UpdateCheckState.newer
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
          Text('关于', style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          Card(
            margin: const EdgeInsets.only(bottom: 20),
            child: ListTile(
              key: const ValueKey('open-about'),
              leading: Icon(Icons.info_outline_rounded, color: colors.primary),
              title: const Text('关于与致谢'),
              subtitle: const Text('版本、开源许可、仓库链接与致谢'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: _openAbout,
            ),
          ),
          Text('运行状态', style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          StatusCard(
            icon: Icons.memory_outlined,
            title: 'Rust 引擎',
            status: widget.engineReady ? '已连接' : '未连接',
            statusColor: widget.engineReady ? colors.primary : colors.error,
            lines: [widget.engineMessage, '运行库：${widget.engineLibrary}'],
          ),
          StatusCard(
            icon: Icons.folder_shared_outlined,
            title: '应用数据目录',
            status: widget.platformId,
            statusColor: colors.primary,
            lines: [widget.storageMessage, widget.privateCopyMessage],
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
              if (widget.sessionError != null) widget.sessionError!,
            ],
          ),
        ],
      ),
    );
  }
}

class _ThemePalettePreview extends StatelessWidget {
  const _ThemePalettePreview({required this.style});

  final AppThemeStyle style;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '${style.label}浅深主题配色预览',
      child: SizedBox(
        width: 40,
        height: 28,
        child: Column(
          children: [
            Expanded(
              child: Row(
                children: [
                  Expanded(child: ColoredBox(color: style.primaryLight)),
                  Expanded(child: ColoredBox(color: style.secondaryLight)),
                ],
              ),
            ),
            const SizedBox(height: 2),
            Expanded(
              child: Row(
                children: [
                  Expanded(child: ColoredBox(color: style.primaryDark)),
                  Expanded(child: ColoredBox(color: style.secondaryDark)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
