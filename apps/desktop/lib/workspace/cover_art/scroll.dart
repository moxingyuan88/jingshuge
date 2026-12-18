part of '../cover_art.dart';

void _drawScroll(
  Canvas cx,
  _CoverPalette palette,
  _Rng random,
  String title,
  String author,
  _CoverInfo info,
) {
  const w = _coverWidth;
  const h = _coverHeight;
  cx.drawRect(
    const Rect.fromLTWH(0, 0, w, h),
    Paint()..color = _hex(palette.mount),
  );
  _cloth(cx, random, 0, 0, w, h, 0.045);
  const rodH = 52.0;
  cx.drawRect(
    const Rect.fromLTWH(0, 0, w, rodH),
    Paint()..color = _rgba('#000000', 0.28),
  );
  cx.drawRect(
    const Rect.fromLTWH(0, rodH - 4, w, 3),
    Paint()..color = _rgba('#ffffff', 0.07),
  );
  cx.drawRect(
    const Rect.fromLTWH(0, h - rodH - 14, w, rodH + 14),
    Paint()..color = _rgba('#000000', 0.34),
  );
  cx.drawRect(
    const Rect.fromLTWH(0, h - rodH - 14, w, 3),
    Paint()..color = _rgba('#ffffff', 0.06),
  );
  final shaft = Paint()..color = _rgba(palette.gold, 0.55);
  cx.drawPath(_rrPath(26, h - rodH - 8, 54, rodH + 2, 8), shaft);
  cx.drawPath(_rrPath(w - 80, h - rodH - 8, 54, rodH + 2, 8), shaft);
  const px = 74.0;
  const py = rodH + 26;
  const pw = w - px * 2;
  const ph = h - py - rodH - 40;
  cx.drawRect(
    const Rect.fromLTWH(px - 14, py - 16, pw + 28, ph + 32),
    Paint()..color = _rgba('#ffffff', 0.06),
  );
  cx.drawRect(
    const Rect.fromLTWH(px - 14.5, py - 16.5, pw + 29, ph + 33),
    Paint()
      ..color = _rgba(palette.gold, 0.42)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5,
  );
  _paper(cx, palette, random, px, py, pw, ph);
  cx.save();
  cx.clipRect(const Rect.fromLTWH(px, py, pw, ph));
  _shan(
    cx,
    random,
    x0: px,
    x1: px + pw * 0.72,
    topY: py + ph * 0.16,
    amp: 70,
    n: 3,
    baseY: py + ph * 0.6,
    color: palette.ink,
    alpha: 0.07,
    alpha2: 0.01,
    soft: 3,
    taperR: 0.3,
  );
  final main = _shan(
    cx,
    random,
    x0: px - 30,
    x1: px + pw * 0.68,
    topY: py + ph * 0.13,
    amp: 262,
    n: 2,
    baseY: py + ph * 0.84,
    color: palette.ink,
    alpha: 0.42,
    alpha2: 0.08,
    soft: 1.4,
    peaks: const <_Peak>[
      _Peak(0.3, 1, 0.092, 1),
      _Peak(0.12, 0.6, 0.06, -1),
      _Peak(0.5, 0.74, 0.064, 1),
      _Peak(0.74, 0.42, 0.05, 1),
    ],
    cun: true,
    cunGap: 5,
    cunLen: 48,
    cunA: 0.22,
    dots: 60,
    dotA: 0.55,
    bodyFade: 0.62,
    taperR: 0.26,
  );
  final peak = main[(main.length * 0.3).floor()];
  final waterfall = Path()
    ..moveTo(peak.dx + 14, peak.dy + 70)
    ..quadraticBezierTo(
      peak.dx + 24,
      peak.dy + 170,
      peak.dx + 12,
      peak.dy + 270,
    )
    ..lineTo(peak.dx + 20, peak.dy + 270)
    ..quadraticBezierTo(peak.dx + 34, peak.dy + 170, peak.dx + 22, peak.dy + 70)
    ..close();
  cx.drawPath(waterfall, Paint()..color = _rgba(palette.base, 0.8));
  _blob(cx, px + pw * 0.34, py + ph * 0.82, pw * 0.7, 70, palette.base, 0.74);
  _blob(cx, px + pw * 0.62, py + ph * 0.74, pw * 0.36, 46, palette.base, 0.5);
  _rocks(
    cx,
    random,
    x0: px,
    x1: px + pw * 0.9,
    yBase: py + ph,
    h: 56,
    color: palette.ink,
    a: 0.34,
    n: 5,
  );
  for (final (tx, th, bare) in <(double, double, bool)>[
    (px + 60, 96, true),
    (px + 112, 78, false),
    (px + 168, 104, true),
    (px + 420, 84, false),
  ]) {
    _tree(
      cx,
      random,
      x: tx,
      yBase: py + ph - 14,
      h: th,
      color: palette.ink,
      a: 0.5,
      bare: bare,
    );
  }
  _blob(cx, px + pw * 0.5, py + ph * 0.97, pw * 0.7, 34, palette.base, 0.5);
  cx.restore();
  final dark = _lum(palette.base) < 0.5;
  _inscribe(
    cx,
    random,
    palette,
    _InscribeConfig(
      title: title,
      author: author,
      xRight: px + pw - 96,
      yTop: py + 76,
      maxH: ph * 0.56,
      maxFS: 118,
      minFS: 34,
      maxCols: 2,
      font: 'kai',
      authorFont: 'kai',
      color: dark ? _hex(palette.gold) : _hex(palette.ink),
      subColor: _hex(palette.sub),
      sealBg: _hex(palette.accent),
      sealFg: _hex(palette.label),
      shadow: dark ? _Shadow(_rgba('#000000', 0.35), 2, 2) : null,
    ),
    info,
  );
}
