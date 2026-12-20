import 'package:material_ui/material_ui.dart';

import '../../app/app_theme.dart';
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

  @override
  State<AppSettingsPage> createState() => _AppSettingsPageState();
}

class _AppSettingsPageState extends State<AppSettingsPage> {
  late AppThemeStyle _selectedStyle = widget.themeStyle;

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
