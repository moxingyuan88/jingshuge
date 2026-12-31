/// Reader-specific typography presets shared by the desktop and Android apps.
///
/// Each preset is a complete snapshot of the layout controls it touches, not a
/// partial override: selecting a preset always writes the same values whether
/// the previous selection was another reader or a manual tweak. First-line
/// indent follows one rule: when the reader app already applies its own indent
/// we write none (`no-indent`); when the reader does not provide one by default
/// the preset supplies it in text (`standard` full-width spaces). Fonts are
/// never forced.
library;

/// Paragraph layout modes accepted by the shared engine `reader_layout` field.
const readerLayoutModes = <String>{
  'standard',
  'indent-css',
  'no-indent',
  'preserve',
};

/// A reader app whose layout recommendations JingShuGe can apply in one tap.
enum ReaderProfile {
  generic(
    id: 'generic',
    label: '通用',
    hint: '标准段落、逐行分段、无目录页，不加预设样式。',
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
    hint: '不写缩进、合并软换行、无目录页，首行缩进在微信读书里切换。',
    mergeLines: true,
    readerLayout: 'no-indent',
    tocPage: false,
    fontSizePercent: 100,
    lineHeightPercent: 180,
    pageMarginTenths: 0,
    firstLineIndentTenths: 20,
    css: 'body{margin:0;padding:0}',
  ),
  zhangyue(
    id: 'zhangyue',
    label: '掌阅',
    hint: '不写缩进与页边距、合并软换行、无目录页，交给掌阅排版。',
    mergeLines: true,
    readerLayout: 'no-indent',
    tocPage: false,
    fontSizePercent: 100,
    lineHeightPercent: 180,
    pageMarginTenths: 0,
    firstLineIndentTenths: 20,
    css: 'body{margin:0;padding:0}',
  ),
  qqreader(
    id: 'qqreader',
    label: 'QQ阅读',
    hint: '全角空格缩进两字符、合并软换行、无目录页，间距交给 QQ 阅读。',
    mergeLines: true,
    readerLayout: 'standard',
    tocPage: false,
    fontSizePercent: 100,
    lineHeightPercent: 180,
    pageMarginTenths: 0,
    firstLineIndentTenths: 20,
    css: 'body{margin:0;padding:0}',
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
  migu(
    id: 'migu',
    label: '咪咕阅读',
    hint: '不写缩进与页边距、合并软换行、无目录页，交给咪咕阅读排版。',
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
    hint: '不写缩进与页边距、合并软换行，段距与中文缩进交给 Readest。',
    mergeLines: true,
    readerLayout: 'no-indent',
    tocPage: false,
    fontSizePercent: 100,
    lineHeightPercent: 180,
    pageMarginTenths: 0,
    firstLineIndentTenths: 20,
    css: 'body{margin:0;padding:0}',
  ),
  kobo(
    id: 'kobo',
    label: 'Kobo',
    hint: '标准段落配全角空格缩进两字符、合并软换行、无目录页，间距交给 Kobo。',
    mergeLines: true,
    readerLayout: 'standard',
    tocPage: false,
    fontSizePercent: 100,
    lineHeightPercent: 180,
    pageMarginTenths: 0,
    firstLineIndentTenths: 20,
    css: 'body{font-size:inherit;line-height:inherit;margin:0;padding:0}',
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

  /// Vertical gap between preview paragraphs in em. Mirrors the engine's base
  /// `p` margin (`.2em`); presets leave paragraph spacing to the reader app.
  double get previewParagraphGapEm => .2;

  /// Short summary of the paragraph/merging/TOC choices currently in effect.
  String effectSummary({
    String? readerLayout,
    bool? mergeLines,
    bool? tocPage,
  }) {
    final layout = readerLayout ?? this.readerLayout;
    final merge = mergeLines ?? this.mergeLines;
    final toc = tocPage ?? this.tocPage;
    final indent = switch (layout) {
      'indent-css' => '书内 2em 缩进',
      'no-indent' => '不预写缩进',
      'standard' => '全角空格缩进',
      _ => '保留原稿缩进',
    };
    return '$indent · ${merge ? '合并软换行' : '逐行分段'} · ${toc ? '正文目录页' : '无目录页'}';
  }

  /// Whether current layout fields still equal this preset's snapshot.
  ///
  /// Metric arguments left null (for example Android's default-metrics switch)
  /// are skipped; the preset stylesheet is attached whenever [this] is selected.
  bool matchesSnapshot({
    required String readerLayout,
    required bool mergeLines,
    required bool tocPage,
    int? fontSizePercent,
    int? lineHeightPercent,
    int? pageMarginTenths,
    int? firstLineIndentTenths,
  }) {
    if (this.readerLayout != readerLayout ||
        this.mergeLines != mergeLines ||
        this.tocPage != tocPage) {
      return false;
    }
    if (fontSizePercent != null && fontSizePercent != this.fontSizePercent) {
      return false;
    }
    if (lineHeightPercent != null &&
        lineHeightPercent != this.lineHeightPercent) {
      return false;
    }
    if (pageMarginTenths != null && pageMarginTenths != this.pageMarginTenths) {
      return false;
    }
    if (firstLineIndentTenths != null &&
        firstLineIndentTenths != this.firstLineIndentTenths) {
      return false;
    }
    return true;
  }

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
