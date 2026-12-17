import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'desk_chrome.dart';
import 'desk_theme.dart';
import 'desktop_data.dart';
import 'update_check.dart';

const _interfaceFonts = <String, String>{
  'Source Han Sans SC': '思源黑体',
  'Source Han Serif SC': '思源宋体',
  'LXGW WenKai': '霞鹜文楷',
  'Zhuque Fangsong': '朱雀仿宋',
  '975Maru SC': '975 圆体',
  'Microsoft YaHei UI': '微软雅黑',
  'SimSun': '宋体',
  'KaiTi': '楷体',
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
    if (!await _confirm('清除处理记录？', '只会删除本机处理记录，不动已导出的书和源文件。', '清除记录')) {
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
    if (!await _confirm('清空全部方案记忆？', '只会删除保存的复核方案，不动处理记录和已导出的书。', '清空方案')) {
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
                        fontSize: 19,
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
              padding: const EdgeInsets.fromLTRB(18, 13, 18, 2),
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: palette.paperDeep,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    for (var i = 0; i < tabs.length; i++)
                      Expanded(
                        child: _DrawerTab(
                          label: tabs[i],
                          selected: _tab == i,
                          onTap: () => setState(() => _tab = i),
                        ),
                      ),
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
                      fontSize: 12.5,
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
                        fontSize: 10,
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
        _hint(context, 'AZW3 与 KFX 由随包的 boko 组件生成，不需要另装 Kindle 工具。'),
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
        DeskFieldLabel('界面字体'),
        DropdownButtonFormField<String>(
          initialValue: _interfaceFonts.containsKey(prefs.fontFamily)
              ? prefs.fontFamily
              : 'Source Han Sans SC',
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

class _DrawerTab extends StatelessWidget {
  const _DrawerTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Material(
      color: selected ? palette.card : Colors.transparent,
      borderRadius: BorderRadius.circular(5),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 8),
          child: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? palette.cinnabar : palette.inkSoft,
              fontFamily: DeskType.sans,
              fontFamilyFallback: DeskType.fallback,
              decoration: TextDecoration.none,
            ),
          ),
        ),
      ),
    );
  }
}
