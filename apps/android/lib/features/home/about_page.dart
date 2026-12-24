import 'package:material_ui/material_ui.dart';

import '../../core/update/update_check.dart';

/// “关于与致谢”页，从设置进入。只列出 Android 端实际使用的组件与仓库链接。
class AboutPage extends StatefulWidget {
  const AboutPage({super.key, this.onOpenUrl});

  final Future<bool> Function(String url)? onOpenUrl;

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  static const _repository = 'https://github.com/moxingyuan88/jingshuge';
  static const _gpl = 'https://www.gnu.org/licenses/gpl-3.0.html';
  static const _credits = <_Credit>[
    _Credit(
      name: 'Flutter / Dart SDK',
      role: '界面框架与运行时',
      license: 'BSD-3-Clause',
      url: 'https://flutter.dev/',
    ),
    _Credit(
      name: 'material_ui / cupertino_ui',
      role: 'Flutter 官方 Material 与 Cupertino 组件库',
      license: 'BSD-3-Clause',
      url: 'https://github.com/flutter/packages',
    ),
    _Credit(
      name: 'flutter_rust_bridge',
      role: 'Rust 引擎桥接',
      license: 'MIT',
      url: 'https://github.com/fzyzcjy/flutter_rust_bridge',
    ),
    _Credit(
      name: 'file_selector',
      role: '系统文件选择',
      license: 'BSD-3-Clause',
      url: 'https://pub.dev/packages/file_selector',
    ),
    _Credit(
      name: 'path_provider',
      role: '应用私有目录',
      license: 'BSD-3-Clause',
      url: 'https://pub.dev/packages/path_provider',
    ),
    _Credit(
      name: 'boko 0.6.0',
      role: 'EPUB → AZW3 / KFX 转换，编入共享引擎',
      license: 'GPL-3.0-or-later',
      url: 'https://github.com/zacharydenton/boko',
    ),
    _Credit(
      name: 'Rust 引擎依赖',
      role: '共享引擎 jingshuge_engine 的 Cargo 依赖',
      license: 'MIT / Apache-2.0 / BSD-3-Clause / MPL-2.0 等',
      url: '$_repository/blob/main/NOTICE',
    ),
    _Credit(
      name: '液态玻璃底栏',
      role:
          '弹簧与形变参数参考开源实现 react-native-liquid-tabs 与 liquid_glass_easy（未包含其代码）',
      license: '参考实现',
      url: '',
    ),
  ];

  Future<void> _openLink(String url) async {
    if (url.isEmpty) return;
    final opened = await widget.onOpenUrl?.call(url) ?? false;
    if (!mounted || opened) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('打不开浏览器，地址：$url')));
  }

  void _openLicenses() {
    showLicensePage(
      context: context,
      applicationName: '净书阁',
      applicationVersion: 'v$kAndroidAppVersion',
      applicationLegalese:
          'Copyright (C) 2026 JingShuGe contributors · GPL-3.0-or-later',
    );
  }

  /// 离线查看随 APK 打包的许可与声明文档（不依赖网络）。
  Future<void> _openDocument(String title, String assetPath) async {
    try {
      final text = await DefaultAssetBundle.of(context).loadString(assetPath);
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => _LicenseDocumentPage(title: title, text: text),
        ),
      );
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('读取内置许可文档失败。')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      key: const ValueKey('about-page'),
      appBar: AppBar(title: const Text('关于与致谢')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
              child: Row(
                children: [
                  Container(
                    width: 62,
                    height: 62,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: colors.primary,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      '書',
                      style: TextStyle(
                        fontSize: 34,
                        height: 1,
                        fontWeight: FontWeight.w600,
                        color: colors.onPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '净书阁',
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'v$kAndroidAppVersion · 去芜存菁，净字成书',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '整理本地书稿，校对章节与清理建议，再保存为适合阅读的文件；附对 AI 友好的命令行工具。',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          _sectionCard(
            theme,
            title: '软件与许可',
            children: [
              _InfoLine(label: '版本', value: 'v$kAndroidAppVersion'),
              const _InfoLine(
                label: '版权',
                value: 'Copyright (C) 2026 JingShuGe contributors',
              ),
              const _InfoLine(
                label: '授权',
                value:
                    'GNU General Public License v3.0 或更高版本（GPL-3.0-or-later）',
              ),
              const _InfoLine(label: '引擎', value: 'Android 界面与桌面端共用 Rust 引擎'),
              const _InfoLine(label: '包名', value: 'com.jingshuge.app'),
              _LinkButton(
                key: const ValueKey('about-link-gpl'),
                label: '查看 GPL-3.0 许可（在线）',
                onTap: () => _openLink(_gpl),
              ),
              _LinkButton(
                key: const ValueKey('about-offline-license'),
                label: '内置许可全文（GPL-3.0）',
                icon: Icons.description_outlined,
                onTap: () => _openDocument(
                  'GNU General Public License v3.0',
                  'assets/licenses/LICENSE',
                ),
              ),
              _LinkButton(
                key: const ValueKey('about-offline-notice'),
                label: '内置版权与第三方声明（NOTICE）',
                icon: Icons.description_outlined,
                onTap: () =>
                    _openDocument('版权与第三方声明', 'assets/licenses/NOTICE'),
              ),
              _LinkButton(
                key: const ValueKey('about-offline-third-party'),
                label: '内置第三方组件声明',
                icon: Icons.description_outlined,
                onTap: () => _openDocument(
                  '第三方组件声明',
                  'assets/licenses/THIRD_PARTY_NOTICES.md',
                ),
              ),
              _LinkButton(
                key: const ValueKey('about-offline-android-notices'),
                label: 'Android 端组件清单',
                icon: Icons.description_outlined,
                onTap: () => _openDocument(
                  'Android 端组件与许可',
                  'assets/licenses/ANDROID_NOTICES.md',
                ),
              ),
              _LinkButton(
                key: const ValueKey('about-link-repository'),
                label: '项目仓库',
                onTap: () => _openLink(_repository),
              ),
              _LinkButton(
                key: const ValueKey('about-link-notice'),
                label: '版权与第三方声明（NOTICE）',
                onTap: () => _openLink('$_repository/blob/main/NOTICE'),
              ),
              _LinkButton(
                key: const ValueKey('about-link-privacy'),
                label: '隐私说明',
                onTap: () => _openLink(
                  '$_repository/blob/main/apps/android/docs/PRIVACY.md',
                ),
              ),
              _LinkButton(
                key: const ValueKey('about-link-issues'),
                label: '问题反馈',
                onTap: () => _openLink('$_repository/issues'),
              ),
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('about-open-licenses'),
                  onPressed: _openLicenses,
                  icon: const Icon(Icons.description_outlined, size: 16),
                  label: const Text('查看应用内开源许可'),
                ),
              ),
            ],
          ),
          _sectionCard(
            theme,
            title: '开源组件与致谢',
            children: [
              for (final credit in _credits)
                _CreditTile(credit: credit, onOpen: _openLink),
              const SizedBox(height: 8),
              Text(
                '以上组件的完整许可文本可在“查看应用内开源许可”中查看。Android 端内置圆体与楷体（用于界面与题字，不嵌入导出书籍），不含桌面端其余三款内置字体与 VC++ 运行库；boko 0.6.0 与桌面端共用同一份引擎代码，其许可与源码归档见仓库 third_party/boko。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  height: 1.55,
                ),
              ),
            ],
          ),
          _sectionCard(
            theme,
            title: '使用说明',
            children: [
              for (final bullet in const <String>[
                '支持导入 TXT、EPUB 和 DOCX，导出 EPUB、AZW3 或 KFX。',
                '书稿在本机处理，不会上传；源稿保持不变，另存一份整理后的文件。',
                '格式和目录在不同阅读器上的显示可能略有差异。',
                '“检查更新”只查询版本号，不会自动下载或安装。',
              ])
                _Bullet(text: bullet),
            ],
          ),
        ],
      ),
    );
  }

  Widget _sectionCard(
    ThemeData theme, {
    required String title,
    required List<Widget> children,
  }) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _Credit {
  const _Credit({
    required this.name,
    required this.role,
    required this.license,
    required this.url,
  });

  final String name;
  final String role;
  final String license;
  final String url;
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 48,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LinkButton extends StatelessWidget {
  const _LinkButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon = Icons.open_in_new_rounded,
  });

  final String label;
  final VoidCallback onTap;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: onTap,
          icon: Icon(icon, size: 15),
          label: Text(label),
        ),
      ),
    );
  }
}

/// 显示随 APK 内置的纯文本许可/声明文档。
class _LicenseDocumentPage extends StatelessWidget {
  const _LicenseDocumentPage({required this.title, required this.text});

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      key: const ValueKey('license-document-page'),
      appBar: AppBar(title: Text(title)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        child: SelectableText(
          text,
          style: theme.textTheme.bodySmall?.copyWith(height: 1.55),
        ),
      ),
    );
  }
}

class _CreditTile extends StatelessWidget {
  const _CreditTile({required this.credit, required this.onOpen});

  final _Credit credit;
  final Future<void> Function(String url) onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  credit.name,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (credit.url.isNotEmpty)
                TextButton(
                  key: ValueKey('credit-link-${credit.name}'),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: const Size(0, 30),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => onOpen(credit.url),
                  child: const Text('项目链接'),
                ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            credit.role,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '许可：${credit.license}',
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Container(
              width: 4,
              height: 4,
              decoration: BoxDecoration(
                color: colors.primary,
                shape: BoxShape.circle,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                height: 1.6,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
