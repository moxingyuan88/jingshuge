part of 'cover_art.dart';

void _seal(
  Canvas cx,
  _Rng random,
  double x,
  double y,
  double size,
  String ch,
  Color bg,
  Color fg,
  String fontKey,
) {
  final cw = (size * 1.3).ceilToDouble();
  final o = (cw - size) / 2;
  cx.save();
  cx.translate(x - o, y - o);
  cx.saveLayer(Rect.fromLTWH(0, 0, cw, cw), Paint());
  cx.drawPath(_rrPath(o, o, size, size, size * 0.09), Paint()..color = bg);
  cx.drawPath(
    _rrPath(
      o + size * 0.075,
      o + size * 0.075,
      size * 0.85,
      size * 0.85,
      size * 0.05,
    ),
    Paint()
      ..color = fg.withValues(alpha: 0.5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.4, size * 0.028),
  );
  final glyph = _textPainter(ch, fontKey, size * 0.6, fg);
  glyph.paint(
    cx,
    Offset(cw / 2 - glyph.width / 2, cw / 2 + size * 0.02 - glyph.height / 2),
  );
  glyph.dispose();
  final punch = Paint()
    ..color = const Color(0xFF000000)
    ..blendMode = BlendMode.dstOut;
  final particles = (size * 0.85).round();
  for (var i = 0; i < particles; i++) {
    final px = o + random.next() * size;
    final py = o + random.next() * size;
    final radius = 0.4 + random.next() * size * 0.03;
    cx.drawCircle(Offset(px, py), radius, punch);
  }
  cx.restore();
  cx.restore();
}

class _InscribeConfig {
  const _InscribeConfig({
    required this.title,
    required this.author,
    required this.xRight,
    required this.yTop,
    required this.maxH,
    required this.maxFS,
    required this.minFS,
    required this.color,
    required this.subColor,
    required this.sealBg,
    required this.sealFg,
    this.maxCols = 2,
    this.font = 'song',
    this.authorFont,
    this.shadow,
  });

  final String title;
  final String author;
  final double xRight;
  final double yTop;
  final double maxH;
  final int maxFS;
  final int minFS;
  final int maxCols;
  final String font;
  final String? authorFont;
  final Color color;
  final Color subColor;
  final Color sealBg;
  final Color sealFg;
  final _Shadow? shadow;
}

class _CoverInfo {
  double? blockLeft;
  double? blockBottom;
}

void _inscribe(
  Canvas cx,
  _Rng random,
  _CoverPalette palette,
  _InscribeConfig cfg,
  _CoverInfo info,
) {
  final fit = _fitV(
    cfg.title,
    cfg.font,
    cfg.maxH,
    cfg.maxFS,
    cfg.minFS,
    cfg.maxCols,
    1.16,
  );
  final fs = fit.fs;
  final colGap = fs * 1.28;
  final authorFont = cfg.authorFont ?? cfg.font;
  var x = cfg.xRight - fs / 2;
  var bottom = cfg.yTop;
  for (final column in fit.columns) {
    final height = _drawV(
      cx,
      column,
      x,
      cfg.yTop,
      fs.toDouble(),
      cfg.font,
      cfg.color,
      1.16,
      cfg.shadow,
    );
    bottom = math.max(bottom, cfg.yTop + height);
    x -= colGap;
  }
  final blockLeft = x + colGap - fs / 2;
  final gap = fs * 0.24;
  var sealX = math.min(cfg.xRight - fs * 0.9, blockLeft - gap);
  var sealY = bottom + fs * 0.32;
  var sealSize = math.max(54, math.min(96, (fs * 0.62).round())).toDouble();
  if (cfg.author.isNotEmpty) {
    final afs = math.max(18, math.min(fs * 0.44, 36.0).round()).toDouble();
    final authorLayout = _layoutV(cfg.author, afs, authorFont, cfg.maxH, 1.2);
    final authorHeight = authorLayout.total;
    final ax = blockLeft - afs * 0.95;
    final ay =
        cfg.yTop + math.max(0, (bottom - cfg.yTop - authorHeight) * 0.62);
    var lx = ax;
    for (final column in authorLayout.columns) {
      _drawV(
        cx,
        column,
        lx,
        ay,
        afs,
        authorFont,
        cfg.subColor,
        1.2,
        cfg.shadow,
      );
      lx -= afs * 1.3;
    }
    sealSize = math.max(54, math.min(96, (afs * 2.1).round())).toDouble();
    sealX = math.min(ax - sealSize / 2, blockLeft - sealSize - gap);
    sealY = ay + authorHeight + afs * 0.5;
  }
  sealX = math.max(24, sealX);
  sealY = math.max(24, math.min(sealY, _coverHeight - sealSize - 24));
  _seal(
    cx,
    random,
    sealX,
    sealY,
    sealSize,
    _sealChar(cfg.title),
    cfg.sealBg,
    cfg.sealFg,
    'song',
  );
  info
    ..blockLeft = blockLeft
    ..blockBottom = bottom;
}
