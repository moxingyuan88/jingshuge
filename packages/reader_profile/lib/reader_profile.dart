/// Reader-specific typography presets shared by the desktop and Android apps.
///
/// Every value is a recommendation that is copied into the normal layout
/// controls, so the user can keep adjusting afterwards. EPUB readers differ a
/// lot: some rewrite the book into their own format and only respect structure,
/// others merge the book stylesheet with their own. The CSS below therefore
/// only removes what the reader app already controls (page margins, paragraph
/// spacing, first-line indent) and never forces fonts or sizes.
library;

/// A reader app whose layout recommendations JingShuGe can apply in one tap.
enum ReaderProfile {
  generic(id: 'generic', label: '通用', hint: '不做任何预设调整，排版保持当前设置。'),
  wechat(
    id: 'wechat',
    label: '微信读书',
    hint: '微信读书会重排正文并丢掉行首空白：合并软换行、改用书内首行缩进、不生成目录页，段间距与页边距交给 App 控制。',
    mergeLines: true,
    readerLayout: 'indent-css',
    tocPage: false,
    css: 'body{margin:0;padding:0}\np{margin:0;text-align:justify}',
  ),
  duokan(
    id: 'duokan',
    label: '多看阅读',
    hint: '多看阅读会接管首行缩进：书内不写缩进，避免与「多看」的缩进设置叠加。',
    mergeLines: true,
    readerLayout: 'standard',
    tocPage: false,
    css: 'body{margin:0;padding:0}\np{text-indent:0}',
  ),
  readest(
    id: 'readest',
    label: 'Readest',
    hint: 'Readest 默认尊重书内样式：去掉页边距与首行缩进，正文边距由阅读器对称控制。',
    mergeLines: true,
    readerLayout: 'standard',
    tocPage: false,
    css: 'body{margin:0;padding:0}\np{text-indent:0}',
  );

  const ReaderProfile({
    required this.id,
    required this.label,
    required this.hint,
    this.mergeLines,
    this.readerLayout,
    this.tocPage,
    this.css = '',
  });

  /// Stable identifier persisted in preferences, sessions and review plans.
  final String id;

  /// Reader-facing name shown in the layout controls.
  final String label;

  /// One-line explanation of what the preset does and why.
  final String hint;

  /// Recommended paragraph merging; null means "leave the current value".
  final bool? mergeLines;

  /// Recommended paragraph mode; null means "leave the current value".
  final String? readerLayout;

  /// Recommended table-of-contents page; null means "leave the current value".
  final bool? tocPage;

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
