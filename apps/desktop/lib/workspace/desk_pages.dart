import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'desk_chrome.dart';
import 'desk_theme.dart';
import 'desktop_data.dart';

class DeskHistoryView extends StatefulWidget {
  const DeskHistoryView({
    super.key,
    required this.store,
    required this.outputDirectory,
  });

  final DesktopStore? store;
  final String outputDirectory;

  @override
  State<DeskHistoryView> createState() => _DeskHistoryViewState();
}

class _DeskHistoryViewState extends State<DeskHistoryView> {
  List<Map<String, dynamic>> _entries = const <Map<String, dynamic>>[];
  bool _loading = true;
  int _loadRequest = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant DeskHistoryView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store) _load();
  }

  Future<void> _load() async {
    final request = ++_loadRequest;
    if (mounted) setState(() => _loading = true);
    final store = widget.store;
    List<Map<String, dynamic>> entries = const [];
    if (store != null) {
      try {
        entries = await store.history();
      } on Object {
        entries = const [];
      }
    }
    if (!mounted || request != _loadRequest) return;
    setState(() {
      _entries = entries;
      _loading = false;
    });
  }

  Future<void> _openLocation(String output) async {
    if (!Platform.isWindows) return;
    final file = File(output);
    if (file.existsSync()) {
      await Process.start('explorer.exe', <String>['/select,$output']);
    } else {
      final parent = file.parent;
      if (parent.existsSync()) {
        await Process.start('explorer.exe', <String>[parent.path]);
      }
    }
  }

  Future<void> _openFolder() async {
    if (!Platform.isWindows) return;
    try {
      await Directory(widget.outputDirectory).create(recursive: true);
      await Process.start('explorer.exe', <String>[widget.outputDirectory]);
    } on Object {
      // The history list itself remains usable.
    }
  }

  Future<void> _clear() async {
    final store = widget.store;
    if (store == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清除处理记录？'),
        content: const Text('仅清除本机记录，保留源文件和导出文件。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('清除记录'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await store.clearHistory();
      if (!mounted) return;
      await _load();
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('处理记录未能清空，请检查配置目录权限。')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '历史记录',
                    style: TextStyle(
                      fontFamily: DeskType.serif,
                      fontFamilyFallback: const ['SimSun'],
                      fontSize: DeskType.title,
                      fontWeight: FontWeight.w600,
                      color: palette.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '查看导出记录，打开文件或所在文件夹。',
                    style: TextStyle(
                      fontSize: DeskType.label,
                      color: palette.inkFaint,
                    ),
                  ),
                ],
              ),
            ),
            Wrap(
              spacing: 6,
              children: [
                OutlinedButton(onPressed: _load, child: const Text('刷新')),
                TextButton(
                  onPressed: _openFolder,
                  child: const Text('打开输出文件夹'),
                ),
                TextButton(
                  onPressed: _entries.isEmpty ? null : _clear,
                  child: const Text('清除记录'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 14),
        Expanded(
          child: DeskCard(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
            child: _loading
                ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                : _entries.isEmpty
                ? _empty(context)
                : ListView.separated(
                    itemCount: _entries.length,
                    separatorBuilder: (_, _) =>
                        Divider(height: 1, color: palette.lineSoft),
                    itemBuilder: (context, index) =>
                        _historyRow(context, _entries[index]),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _empty(BuildContext context) {
    final palette = context.palette;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '空',
            style: TextStyle(
              fontFamily: DeskType.kai,
              fontSize: 38,
              color: palette.inkFaint.withValues(alpha: .75),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '还没有转换记录',
            style: TextStyle(fontSize: DeskType.body, color: palette.inkFaint),
          ),
        ],
      ),
    );
  }

  Widget _historyRow(BuildContext context, Map<String, dynamic> entry) {
    final palette = context.palette;
    final output = entry['output']?.toString() ?? '';
    final leaf = output.split(RegExp(r'[/\\]')).last;
    final timestamp = DateTime.tryParse(entry['timestamp']?.toString() ?? '');
    final local = timestamp?.toLocal();
    final date = local == null
        ? ''
        : '${local.year}-${local.month.toString().padLeft(2, '0')}-'
              '${local.day.toString().padLeft(2, '0')} '
              '${local.hour.toString().padLeft(2, '0')}:'
              '${local.minute.toString().padLeft(2, '0')}';
    final format = (entry['format']?.toString() ?? '').toUpperCase();
    final volumes = entry['volumes'];
    final chapters = entry['chapters'];
    final applied = entry['applied'];
    final exists = output.isNotEmpty && File(output).existsSync();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 37,
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: palette.cinnabarWash,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(
                color: palette.cinnabar.withValues(alpha: .32),
              ),
            ),
            child: Text(
              '書',
              style: TextStyle(
                fontFamily: DeskType.serif,
                fontFamilyFallback: const ['SimSun'],
                fontSize: DeskType.title,
                color: palette.cinnabar,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        leaf.isEmpty ? '未命名文件' : leaf,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: DeskType.body,
                          fontWeight: FontWeight.w600,
                          color: palette.ink,
                        ),
                      ),
                    ),
                    if (format.isNotEmpty) _tag(context, format, accent: true),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  [
                    if (date.isNotEmpty) date,
                    if (volumes != null && chapters != null)
                      '$volumes 卷 $chapters 章',
                    if (applied is num) '已修订 $applied 行',
                  ].join('  ·  '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: DeskType.caption,
                    color: palette.inkFaint,
                  ),
                ),
                if (output.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    output,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: DeskType.caption,
                      color: exists ? palette.inkFaint : palette.warning,
                      fontFamily: DeskType.sans,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              TextButton(
                onPressed: output.isEmpty ? null : () => _openLocation(output),
                child: Text(exists ? '打开位置' : '打开文件夹'),
              ),
              if (!exists && output.isNotEmpty)
                Text(
                  '文件已移动',
                  style: TextStyle(
                    fontSize: DeskType.caption,
                    color: palette.warning,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _tag(BuildContext context, String text, {bool accent = false}) {
    final palette = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: accent ? palette.cinnabarWash : palette.paperDeep,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: DeskType.caption,
          fontWeight: FontWeight.w600,
          color: accent ? palette.cinnabar : palette.inkSoft,
        ),
      ),
    );
  }
}

class DeskAboutView extends StatelessWidget {
  const DeskAboutView({super.key});

  static const _repository = 'https://github.com/moxingyuan88/jingshuge';
  static const _gpl = 'https://www.gnu.org/licenses/gpl-3.0.html';

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DeskCard(
            padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
            child: Row(
              children: [
                const Image(
                  image: AssetImage('assets/app_icon.png'),
                  width: 62,
                  height: 62,
                  filterQuality: FilterQuality.high,
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '净书阁',
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'v$kAppVersion  ·  去芜存菁，净字成书',
                        style: TextStyle(color: palette.inkFaint),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '整理本地书稿，校对章节与清理建议，再保存为适合阅读的文件；附对 AI 友好的命令行工具。',
                        style: TextStyle(color: palette.inkSoft),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          DeskCard(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DeskSectionTitle('软件与许可', compact: true),
                const SizedBox(height: 10),
                _line(context, '版本', 'v$kAppVersion'),
                _line(
                  context,
                  '版权',
                  'Copyright (C) 2026 JingShuGe contributors',
                ),
                _line(
                  context,
                  '授权',
                  'GNU General Public License v3.0 或更高版本（GPL-3.0-or-later）',
                ),
                _line(context, '引擎', '桌面界面与命令行共用 Rust 引擎'),
                _link(context, '查看 GPL-3.0 许可', _gpl),
                _link(context, '项目仓库', _repository),
                _link(
                  context,
                  '版权与第三方声明（NOTICE）',
                  '$_repository/blob/main/NOTICE',
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 7),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => _openLicenses(context),
                      icon: const Icon(Icons.description_outlined, size: 15),
                      label: const Text('查看应用内开源许可'),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          DeskCard(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DeskSectionTitle('开源组件与致谢', compact: true),
                const SizedBox(height: 8),
                _credit(
                  context,
                  name: 'boko 0.6.0',
                  role: '电子书格式转换',
                  license: 'GPL-3.0-or-later',
                  url: 'https://github.com/zacharydenton/boko',
                ),
                _credit(
                  context,
                  name: 'calibre',
                  role: '电子书格式规范参考（未随包分发）',
                  license: 'GPL-3.0',
                  url: 'https://calibre-ebook.com/',
                ),
                _credit(
                  context,
                  name: 'kfxlib',
                  role: 'KFX 格式参考实现（未随包分发）',
                  license: '未随包分发',
                  url: 'https://www.mobileread.com/forums/showthread.php?t=291290',
                ),
                _credit(
                  context,
                  name: 'EPUBCheck',
                  role: '开发期校验工具（未随包分发）',
                  license: 'BSD-3-Clause',
                  url: 'https://github.com/w3c/epubcheck',
                ),
                _credit(
                  context,
                  name: '内置字体',
                  role: '宋体、黑体、楷体、仿宋、圆体',
                  license: 'SIL OFL 1.1',
                  url: 'https://openfontlicense.org/',
                ),
                const SizedBox(height: 6),
                Text(
                  'boko 的源码归档、许可证与依赖声明随应用分发，可在安装目录的 licenses/boko 中查看。字体 OFL 文本随应用分发并随嵌入字体写入电子书；Rust 依赖、补充许可与 VC++ 运行库说明见安装目录 licenses 文件夹；完整声明另见安装目录的 NOTICE、licenses/THIRD_PARTY_NOTICES.md 与 data/flutter_assets/NOTICES.Z。',
                  style: TextStyle(color: palette.inkFaint, height: 1.55),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          DeskCard(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DeskSectionTitle('使用说明', compact: true),
                const SizedBox(height: 8),
                _bullet(
                  context,
                  '支持导入 TXT、EPUB 和 DOCX，导出 EPUB、AZW3、KFX 或 UTF-8 TXT。',
                ),
                _bullet(context, '书稿在本机处理，不会上传。源稿保持不变，另存一份整理后的文件。'),
                _bullet(context, '格式和目录在不同阅读器上的显示可能略有差异。'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _line(BuildContext context, String label, String value) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 56,
            child: Text(
              label,
              style: TextStyle(
                fontSize: DeskType.label,
                color: palette.inkFaint,
              ),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: TextStyle(
                fontSize: DeskType.label,
                color: palette.inkSoft,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _link(BuildContext context, String label, String url) => Padding(
    padding: const EdgeInsets.only(bottom: 7),
    child: Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: () => _openLink(url),
        icon: const Icon(Icons.open_in_new_rounded, size: 15),
        label: Text(label),
      ),
    ),
  );

  Widget _credit(
    BuildContext context, {
    required String name,
    required String role,
    required String license,
    required String url,
  }) {
    final palette = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: palette.lineSoft)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 112,
            child: Text(
              name,
              style: TextStyle(fontWeight: FontWeight.w600, color: palette.ink),
            ),
          ),
          Expanded(
            child: Text(role, style: TextStyle(color: palette.inkSoft)),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 118,
            child: Text(license, style: TextStyle(color: palette.inkFaint)),
          ),
          TextButton(
            onPressed: () => _openLink(url),
            child: const Text('项目链接'),
          ),
        ],
      ),
    );
  }

  void _openLicenses(BuildContext context) {
    showLicensePage(
      context: context,
      applicationName: '净书阁',
      applicationVersion: 'v$kAppVersion',
      applicationLegalese:
          'Copyright (C) 2026 JingShuGe contributors · GPL-3.0-or-later',
    );
  }

  Future<bool> _openLink(String url) async {
    try {
      await Process.start('explorer.exe', [
        url,
      ], mode: ProcessStartMode.detached);
      return true;
    } on Object {
      // The bundled third-party links remain visible if Windows cannot open a browser.
      return false;
    }
  }

  Widget _bullet(BuildContext context, String text) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 6),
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
                fontSize: DeskType.label,
                height: 1.65,
                color: palette.inkSoft,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
