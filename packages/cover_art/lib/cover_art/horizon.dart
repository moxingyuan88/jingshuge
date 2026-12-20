part of '../cover_art.dart';

void _drawHorizon(
  Canvas cx,
  _CoverPalette palette,
  _Rng random,
  String title,
  String author,
  _CoverInfo info,
) {
  const w = _coverWidth;
  const h = _coverHeight;
  _paper(cx, palette, random, 0, 0, w, h, shade: .55);
  final dark = _lum(palette.base) < .5;
  final ink = dark ? palette.ink : '#263d42';
  final mist = dark ? palette.gold : '#6d9a98';
  // A quiet horizon built from three broad planes, with generous clear space.
  _sun(cx, 680, 700, 118, palette.accent);
  _mountain(
    cx,
    random,
    x0: -30,
    x1: w + 30,
    topY: 640,
    amp: 160,
    bottomY: 940,
    color: mist,
    alpha: .30,
    alpha2: 0,
    n: 5,
  );
  _mountain(
    cx,
    random,
    x0: -30,
    x1: w + 30,
    topY: 735,
    amp: 220,
    bottomY: 1060,
    color: ink,
    alpha: .54,
    alpha2: 0,
    n: 4,
  );
  _water(
    cx,
    random,
    x0: 50,
    x1: w - 50,
    y0: 930,
    y1: 1170,
    color: ink,
    a: .20,
    n: 42,
  );
  _boat(cx, 545, 1018, 112, ink);
  cx.drawRect(
    const Rect.fromLTWH(42, 42, w - 84, h - 84),
    Paint()
      ..color = _rgba(palette.gold, .72)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6,
  );
  _inscribe(
    cx,
    random,
    palette,
    _InscribeConfig(
      title: title,
      author: author,
      xRight: w - 176,
      yTop: 142,
      maxH: 450,
      maxFS: 112,
      minFS: 32,
      maxCols: 2,
      font: 'song',
      authorFont: 'kai',
      color: _hex(palette.ink),
      subColor: _hex(palette.sub),
      sealBg: _hex(palette.accent),
      sealFg: _hex(palette.label),
    ),
    info,
  );
}
