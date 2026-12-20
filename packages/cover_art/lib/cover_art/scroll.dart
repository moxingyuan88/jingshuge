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
  _paper(cx, palette, random, 0, 0, w, h, shade: .46);
  final dark = _lum(palette.base) < .5;
  final ink = dark ? palette.ink : '#263c43';
  const x = 104.0;
  const y = 92.0;
  const pw = w - 208;
  const ph = h - 184;
  // A framed hanging painting replaces the old heavy scroll hardware.
  cx.drawRRect(
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(x - 12, y - 12, pw + 24, ph + 24),
      const Radius.circular(7),
    ),
    Paint()..color = _rgba(palette.mount, .34),
  );
  cx.drawRect(
    const Rect.fromLTWH(x, y, pw, ph),
    Paint()..color = _rgba(palette.label, .32),
  );
  cx.drawRect(
    const Rect.fromLTWH(x, y, pw, ph),
    Paint()
      ..color = _rgba(palette.gold, .72)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2,
  );
  cx.save();
  cx.clipRect(const Rect.fromLTWH(x, y, pw, ph));
  _mountain(
    cx,
    random,
    x0: x - 25,
    x1: x + pw + 25,
    topY: y + ph * .38,
    amp: 260,
    bottomY: y + ph * .77,
    color: ink,
    alpha: .42,
    alpha2: 0,
    n: 4,
  );
  _mountain(
    cx,
    random,
    x0: x - 25,
    x1: x + pw + 25,
    topY: y + ph * .48,
    amp: 210,
    bottomY: y + ph * .89,
    color: palette.accent,
    alpha: .26,
    alpha2: 0,
    n: 3,
  );
  _water(
    cx,
    random,
    x0: x + 22,
    x1: x + pw - 22,
    y0: y + ph * .72,
    y1: y + ph - 16,
    color: ink,
    a: .18,
    n: 38,
  );
  cx.restore();
  _inscribe(
    cx,
    random,
    palette,
    _InscribeConfig(
      title: title,
      author: author,
      xRight: x + pw - 72,
      yTop: y + 78,
      maxH: ph * .55,
      maxFS: 104,
      minFS: 30,
      maxCols: 2,
      font: 'kai',
      authorFont: 'kai',
      color: dark ? _hex(palette.gold) : _hex(palette.ink),
      subColor: _hex(palette.sub),
      sealBg: _hex(palette.accent),
      sealFg: _hex(palette.label),
    ),
    info,
  );
}
