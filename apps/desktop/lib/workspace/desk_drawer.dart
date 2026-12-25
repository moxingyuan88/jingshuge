import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:jingshuge_cover_art/appearance_mode_picker.dart';
import 'package:jingshuge_cover_art/choice_controls.dart';
import 'package:jingshuge_cover_art/mode_switch_slider.dart';
import 'package:material_ui/material_ui.dart';

import 'desk_chrome.dart';
import 'desk_theme.dart';
import 'desktop_data.dart';
import 'update_check.dart';

part 'desk_drawer_presentation.dart';
part 'desk_drawer_widgets.dart';

const _interfaceFonts = <String, String>{
  '净书阁黑体': '黑体',
  '净书阁宋体': '宋体',
  '净书阁楷体': '楷体',
  '净书阁仿宋': '仿宋',
  '净书阁圆体': '圆体',
  'Microsoft YaHei UI': '微软雅黑',
  'SimSun': '系统宋体',
  'KaiTi': '系统楷体',
};

class DeskSettingsDrawer extends StatefulWidget {
  const DeskSettingsDrawer({
    super.key,
    required this.preferences,
    required this.onChanged,
    required this.onClose,
    required this.onAbout,
    this.store,
    this.checker,
    this.onOpenUrl,
    this.customCleanupValidator,
  });

  final DesktopPreferences preferences;
  final ValueChanged<DesktopPreferences> onChanged;
  final VoidCallback onClose;
  final VoidCallback onAbout;
  final DesktopStore? store;
  final UpdateChecker? checker;
  final Future<bool> Function(String url)? onOpenUrl;
  final Future<String?> Function(DesktopPreferences preferences)?
  customCleanupValidator;

  @override
  State<DeskSettingsDrawer> createState() => _DeskSettingsDrawerState();
}

class _DeskSettingsDrawerState extends State<DeskSettingsDrawer> {
  int _tab = 0;
  late final TextEditingController _output = TextEditingController(
    text: widget.preferences.effectiveOutputDirectory,
  );
  late final TextEditingController _words = TextEditingController(
    text: widget.preferences.protectedWords.join('\n'),
  );
  late final TextEditingController _adWords = TextEditingController(
    text: widget.preferences.customAdWords.join('\n'),
  );
  late final TextEditingController _allowLines = TextEditingController(
    text: widget.preferences.customAllowLines.join('\n'),
  );
  late final TextEditingController _cleanupRules = TextEditingController(
    text: widget.preferences.customRules.join('\n'),
  );
  bool _clearing = false;
  bool _checkingUpdate = false;
  bool _wordsDirty = false;
  bool _adWordsDirty = false;
  bool _allowLinesDirty = false;
  bool _cleanupRulesDirty = false;
  UpdateCheckResult? _updateResult;
  String _downloadStatus = '';
  String _downloadUrl = '';

  DesktopPreferences get prefs => widget.preferences;

  @override
  void initState() {
    super.initState();
    _words.addListener(() => _wordsDirty = true);
    _adWords.addListener(() => _adWordsDirty = true);
    _allowLines.addListener(() => _allowLinesDirty = true);
    _cleanupRules.addListener(() => _cleanupRulesDirty = true);
  }

  Future<void> _checkUpdate() async {
    if (_checkingUpdate) return;
    setState(() {
      _checkingUpdate = true;
      _updateResult = null;
      _downloadStatus = '';
      _downloadUrl = '';
    });
    final result = await (widget.checker ?? const UpdateChecker()).check();
    if (!mounted) return;
    _change(
      prefs.copyWith(
        lastUpdateCheckAt: DateTime.now().toUtc().toIso8601String(),
      ),
    );
    if (!mounted) return;
    setState(() {
      _checkingUpdate = false;
      _updateResult = result;
      _downloadUrl = result.state == UpdateCheckState.newer ? result.url : '';
    });
  }

  Future<void> _openDownload() async {
    if (_downloadUrl.isEmpty) return;
    final opened = widget.onOpenUrl != null
        ? await widget.onOpenUrl!(_downloadUrl)
        : await _openLink(_downloadUrl);
    if (!mounted) return;
    setState(() {
      _downloadStatus = opened ? '已在浏览器里打开下载页。' : '打不开浏览器，地址：$_downloadUrl';
    });
  }

  Future<bool> _openLink(String url) async {
    try {
      await Process.start('explorer.exe', [
        url,
      ], mode: ProcessStartMode.detached);
      return true;
    } on Object {
      return false;
    }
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

  @override
  void didUpdateWidget(covariant DeskSettingsDrawer oldWidget) {
    super.didUpdateWidget(oldWidget);
    final output = widget.preferences.effectiveOutputDirectory;
    if (_output.text.trim() != output) {
      _output.text = output;
    }
    if (!_wordsDirty) {
      final words = widget.preferences.protectedWords.join('\n');
      if (_words.text.trim() != words.trim()) {
        _words.text = words;
      }
      _wordsDirty = false;
    }
    if (!_adWordsDirty) {
      final adWords = widget.preferences.customAdWords.join('\n');
      if (_adWords.text.trim() != adWords.trim()) {
        _adWords.text = adWords;
      }
      _adWordsDirty = false;
    }
    if (!_allowLinesDirty) {
      final allowLines = widget.preferences.customAllowLines.join('\n');
      if (_allowLines.text.trim() != allowLines.trim()) {
        _allowLines.text = allowLines;
      }
      _allowLinesDirty = false;
    }
    if (!_cleanupRulesDirty) {
      final rules = widget.preferences.customRules.join('\n');
      if (_cleanupRules.text.trim() != rules.trim()) {
        _cleanupRules.text = rules;
      }
      _cleanupRulesDirty = false;
    }
  }

  @override
  void dispose() {
    _output.dispose();
    _words.dispose();
    _adWords.dispose();
    _allowLines.dispose();
    _cleanupRules.dispose();
    super.dispose();
  }

  void _change(DesktopPreferences next) => widget.onChanged(next);

  void _notify(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _pickDirectory() async {
    String? selected;
    try {
      selected = await getDirectoryPath(
        initialDirectory: Directory(prefs.effectiveOutputDirectory).existsSync()
            ? prefs.effectiveOutputDirectory
            : null,
        confirmButtonText: '选择文件夹',
      );
    } on Exception {
      _notify('无法打开文件夹选择器，请直接输入路径。');
    }
    if (!mounted || selected == null) return;
    _output.text = selected;
    _change(prefs.copyWith(outputDirectory: selected));
  }

  Future<void> _openFolder() async {
    final directory = prefs.effectiveOutputDirectory;
    try {
      await Directory(directory).create(recursive: true);
      if (!Platform.isWindows) {
        await Process.start('xdg-open', <String>[directory]);
      } else {
        await Process.start('explorer.exe', <String>[directory]);
      }
    } on Object {
      _notify('无法打开输出文件夹，请检查路径。');
    }
  }

  Future<void> _copyPath(String path) async {
    await Clipboard.setData(ClipboardData(text: path));
    _notify('路径已复制。');
  }

  Future<bool> _confirm(String title, String message, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _clearHistory() async {
    final store = widget.store;
    if (store == null || _clearing) return;
    if (!await _confirm('清除处理记录？', '仅清除本机记录，保留源文件和导出文件。', '清除记录')) {
      return;
    }
    setState(() => _clearing = true);
    try {
      await store.clearHistory();
      _notify('处理记录已清空。');
    } on Exception {
      _notify('处理记录未能清空，请检查配置目录权限。');
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  Future<void> _clearPlans() async {
    final store = widget.store;
    if (store == null || _clearing) return;
    if (!await _confirm('清空全部方案记忆？', '仅删除复核方案，保留处理记录和导出文件。', '清空方案')) {
      return;
    }
    setState(() => _clearing = true);
    try {
      await store.clearPlans();
      _notify('方案记忆已清空。');
    } on Exception {
      _notify('方案记忆未能清空，请检查配置目录权限。');
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  void _saveWords() {
    final words = _words.text
        .split(RegExp(r'\r?\n'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (words.length > 5000) {
      _notify('保护词最多保存 5000 行。');
      return;
    }
    _change(prefs.copyWith(protectedWords: words));
    _wordsDirty = false;
    _notify('保护词已保存。');
  }

  List<String> _lines(TextEditingController controller) => controller.text
      .split(RegExp(r'\r?\n'))
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList(growable: false);

  String? _localCustomCleanupError(DesktopPreferences preferences) {
    for (var index = 0; index < preferences.customRules.length; index++) {
      final raw = preferences.customRules[index];
      final number = index + 1;
      final arrow = raw.indexOf('=>');
      if (arrow < 0) {
        return '自定义规则第 $number 条需使用“查找 => 替换”格式。';
      }
      final pattern = raw.substring(0, arrow).trim();
      final replacement = raw.substring(arrow + 2).trim();
      if (pattern.isEmpty) {
        return '自定义规则第 $number 条缺少查找内容。';
      }
      if (replacement.runes.length > 4096 ||
          replacement.contains(RegExp(r'[\r\n\x00]'))) {
        return '自定义规则第 $number 条替换文本不能含换行或空字符，且不超过 4096 个字符。';
      }
      if (pattern.startsWith('/')) {
        var escaped = false;
        int? close;
        final units = pattern.codeUnits;
        for (var i = 1; i < units.length; i++) {
          final code = units[i];
          if (escaped) {
            escaped = false;
            continue;
          }
          if (code == 0x5c) {
            escaped = true;
            continue;
          }
          if (code == 0x2f) close = i;
        }
        if (close == null) {
          return '自定义规则第 $number 条缺少结束斜杠“/”。';
        }
        final inner = pattern.substring(1, close);
        final flags = pattern.substring(close + 1);
        if (inner.isEmpty) {
          return '自定义规则第 $number 条缺少查找内容。';
        }
        if (inner.runes.length > 2000) {
          return '自定义规则第 $number 条查找内容不能超过 2000 个字符。';
        }
        var ci = false, multi = false, dot = false, unicode = true;
        for (final flag in flags.split('')) {
          switch (flag) {
            case 'g':
              break;
            case 'i':
              ci = true;
              break;
            case 'm':
              multi = true;
              break;
            case 's':
              dot = true;
              break;
            case 'x':
              break;
            case 'u':
              unicode = true;
              break;
            default:
              return '自定义规则第 $number 条包含不支持的正则标志“$flag”；支持 g、i、m、s、u、x。';
          }
        }
        final RegExp regex;
        try {
          regex = RegExp(
            inner,
            caseSensitive: !ci,
            multiLine: multi,
            dotAll: dot,
            unicode: unicode,
          );
        } on FormatException {
          return '自定义规则第 $number 条正则无效。';
        }
        if (regex.hasMatch('')) {
          return '自定义规则第 $number 条能匹配空文本，已拒绝；请加上必要的边界。';
        }
      } else if (pattern.runes.length > 2000) {
        return '自定义规则第 $number 条查找内容不能超过 2000 个字符。';
      }
    }
    return null;
  }

  Future<String?> _customCleanupError(DesktopPreferences preferences) async {
    final validator = widget.customCleanupValidator;
    if (validator != null) return validator(preferences);
    return _localCustomCleanupError(preferences);
  }

  Future<void> _saveCustomCleanup() async {
    final adWords = _lines(_adWords);
    if (adWords.any((word) => word.length < 2 || word.length > 30)) {
      _notify('自定义广告词需为 2–30 个字符。');
      return;
    }
    final uniqueWords = adWords.toSet().toList(growable: false);
    if (uniqueWords.length > 500) {
      _notify('自定义广告词最多保存 500 条。');
      return;
    }
    final allowLines = _lines(_allowLines);
    if (allowLines.any((line) => line.length > 200)) {
      _notify('整行白名单每条最多 200 个字符。');
      return;
    }
    final uniqueAllow = allowLines.toSet().toList(growable: false);
    if (uniqueAllow.length > 2000) {
      _notify('整行白名单最多保存 2000 条。');
      return;
    }
    final rules = _lines(_cleanupRules);
    if (rules.length > 200) {
      _notify('自定义规则最多保存 200 条。');
      return;
    }
    if (rules.any((rule) => rule.length > 4096)) {
      _notify('单条自定义规则最多 4096 个字符。');
      return;
    }
    if (rules.any((rule) => !rule.contains('=>'))) {
      _notify('自定义规则需使用“查找 => 替换”格式。');
      return;
    }
    final next = prefs.copyWith(
      customAdWords: uniqueWords,
      customAllowLines: uniqueAllow,
      customRules: rules,
    );
    final error = await _customCleanupError(next);
    if (!mounted) return;
    if (error != null && error.isNotEmpty) {
      _notify(error);
      return;
    }
    _adWordsDirty = false;
    _allowLinesDirty = false;
    _cleanupRulesDirty = false;
    _change(next);
    _notify('自定义清理已保存；重新打开书稿后生效。');
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final tabs = const ['常用', '排版与目录', '正文清理', '数据与更新'];
    return Material(
      color: palette.card,
      elevation: 0,
      child: Container(
        decoration: BoxDecoration(
          color: palette.card,
          border: Border(left: BorderSide(color: palette.line)),
          boxShadow: [
            BoxShadow(
              color: palette.shadowStrong,
              blurRadius: 36,
              offset: const Offset(-10, 0),
            ),
          ],
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 16, 14, 12),
              child: Row(
                children: [
                  Container(
                    width: 3,
                    height: 21,
                    decoration: BoxDecoration(
                      color: palette.cinnabar,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      '设置',
                      style: TextStyle(
                        fontFamily: DeskType.serif,
                        fontFamilyFallback: const ['SimSun'],
                        fontSize: DeskType.title,
                        fontWeight: FontWeight.w600,
                        color: palette.ink,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭设置',
                    onPressed: widget.onClose,
                    icon: const Icon(Icons.close_rounded, size: 19),
                    style: IconButton.styleFrom(
                      fixedSize: const Size(34, 34),
                      side: BorderSide.none,
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: palette.line),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 13, 18, 4),
              child: LayoutBuilder(
                builder: (context, constraints) => ModeSwitchSlider.tabs(
                  key: const ValueKey('settings-tab-slider'),
                  labels: tabs,
                  selectedIndex: _tab,
                  onSelected: (index) => setState(() => _tab = index),
                  width: constraints.maxWidth,
                  height: 40,
                  fontSize: 13,
                  trackVerticalInset: 2,
                  thumbVerticalInset: 4,
                  optionPadding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 2,
                  ),
                  trackColor: palette.paperDeep,
                  thumbColor: palette.cinnabar,
                  selectedTextColor: palette.onAccent,
                  unselectedTextColor: palette.inkSoft,
                  borderColor: palette.line,
                  fontFamily: DeskType.sans,
                  fontFamilyFallback: DeskType.fallback,
                  optionKeys: const [
                    ValueKey('settings-tab-0'),
                    ValueKey('settings-tab-1'),
                    ValueKey('settings-tab-2'),
                    ValueKey('settings-tab-3'),
                  ],
                ),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  switchInCurve: Curves.easeOut,
                  switchOutCurve: Curves.easeIn,
                  child: KeyedSubtree(
                    key: ValueKey<int>(_tab),
                    child: switch (_tab) {
                      0 => _general(context),
                      1 => _layout(context),
                      2 => _cleanup(context),
                      _ => _data(context),
                    },
                  ),
                ),
              ),
            ),
            Divider(height: 1, color: palette.line),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 14, 10),
              child: Row(
                children: [
                  Text(
                    '净书阁',
                    style: TextStyle(
                      fontFamily: DeskType.serif,
                      fontFamilyFallback: const ['SimSun'],
                      fontSize: DeskType.label,
                      color: palette.inkSoft,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: palette.line),
                    ),
                    child: Text(
                      'v$kAppVersion',
                      style: TextStyle(
                        fontSize: DeskType.caption,
                        color: palette.inkFaint,
                        fontFamily: DeskType.sans,
                      ),
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: widget.onAbout,
                    child: const Text('关于与致谢'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
