/// Reader-specific typography presets shared by the desktop and Android apps.
///
/// Each preset is a complete snapshot of the layout controls it touches, not a
/// partial override: selecting a preset always writes the same values whether
/// the previous selection was another reader or a manual tweak. Presets only
/// remove presentation that the reader app already controls (page margins,
/// paragraph spacing, first-line indent) and never force fonts.
library;

/// A reader app whose layout recommendations JingShuGe can apply in one tap.
enum ReaderProfile {
  generic(
    id: 'generic',
    label: '通用',
    hint: '标准段落、逐行分段、无目录页、默认间距，不加预设样式。',
    mergeLines: false,
    readerLayout: 'standard',
    tocPage: false,
    fontSizePercent: 100,
    lineHeightPercent: 180,
    pageMarginTenths: 11,
    firstLineIndentTenths: 20,
    css: '',
  ),
  wechat(
    id: 'wechat',
    label: '微信读书',
    hint: '书内缩进、合并软换行、无目录页，边距交给微信读书。',
    mergeLines: true,
    readerLayout: 'indent-css',
    tocPage: false,
    fontSizePercent: 100,
    lineHeightPercent: 180,
    pageMarginTenths: 0,
    firstLineIndentTenths: 20,
    css: 'body{margin:0;padding:0}\np{margin:0;text-align:justify}',
  ),
  duokan(
    id: 'duokan',
    label: '多看阅读',
    hint: '不写缩进与页边距、合并软换行、无目录页，交给多看设置。',
    mergeLines: true,
    readerLayout: 'no-indent',
    tocPage: false,
    fontSizePercent: 100,
    lineHeightPercent: 180,
    pageMarginTenths: 0,
    firstLineIndentTenths: 20,
    css: 'body{margin:0;padding:0}',
  ),
  readest(
    id: 'readest',
    label: 'Readest',
    hint: '不写缩进与页边距、合并软换行，段距交给 Readest。',
    mergeLines: true,
    readerLayout: 'no-indent',
    tocPage: false,
    fontSizePercent: 100,
    lineHeightPercent: 180,
    pageMarginTenths: 0,
    firstLineIndentTenths: 20,
    css: 'body{margin:0;padding:0}',
  );

  const ReaderProfile({
    required this.id,
    required this.label,
    required this.hint,
    required this.mergeLines,
    required this.readerLayout,
    required this.tocPage,
    required this.fontSizePercent,
    required this.lineHeightPercent,
    required this.pageMarginTenths,
    required this.firstLineIndentTenths,
    required this.css,
  });

  /// Stable identifier persisted in preferences, sessions and review plans.
  final String id;

  /// Reader-facing name shown in the layout controls.
  final String label;

  /// One-line explanation of what the preset does and why.
  final String hint;

  /// Recommended paragraph merging.
  final bool mergeLines;

  /// Recommended paragraph mode.
  final String readerLayout;

  /// Recommended table-of-contents page.
  final bool tocPage;

  /// Recommended body font size percent for the desktop sliders.
  final int fontSizePercent;

  /// Recommended line height percent for the desktop sliders.
  final int lineHeightPercent;

  /// Recommended margin in tenths of an em for the desktop sliders.
  final int pageMarginTenths;

  /// Recommended first-line indent in tenths of an em for the sliders.
  final int firstLineIndentTenths;

  /// Android default-metrics switch recommendation; presets hand sizing to
  /// the reader app instead of pinning values.
  bool get useDefaultMetrics => true;

  /// Stylesheet appended after the engine defaults.
  final String css;

  /// Resolves a persisted identifier, falling back to [generic].
  static ReaderProfile fromId(Object? value) {
    for (final profile in values) {
      if (profile.id == value) return profile;
    }
    return generic;
  }

  /// Combines this preset's stylesheet with the user's own CSS.
  ///
  /// The user's rules come last so they can always override the preset.
  String composeCss(String customCss) {
    final own = customCss.trim();
    if (css.isEmpty) return own;
    if (own.isEmpty) return css;
    return '$css\n$own';
  }
}
