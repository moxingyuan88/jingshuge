part of '../cover_art.dart';

void _drawShuimo(
  Canvas cx,
  _CoverPalette palette,
  _Rng random,
  String title,
  String author,
  _CoverInfo info,
) {
  const w = _coverWidth;
  const h = _coverHeight;
  _paper(cx, palette, random, 0, 0, w, h);
  const moon = '#e8ddbd';
  _sun(cx, 254, 356, 78, moon);
  _shan(
    cx,
    random,
    x0: -25,
    x1: w * 0.82,
    topY: 210,
    amp: 118,
    n: 4,
    baseY: 490,
    color: palette.ink,
    alpha: 0.12,
    alpha2: 0.025,
    soft: 3.2,
    taperR: 0.3,
  );
  _shan(
    cx,
    random,
    x0: w * 0.12,
    x1: w + 28,
    topY: 315,
    amp: 102,
    n: 3,
    baseY: 610,
    color: palette.ink,
    alpha: 0.2,
    alpha2: 0.035,
    soft: 1.8,
    taperL: 0.32,
  );
  _blob(cx, w * 0.52, 558, w * 0.72, 94, palette.base, 0.58);
  _birds(cx, random, 412, 402, 3, palette.ink, 0.52);
  _water(
    cx,
    random,
    x0: 24,
    x1: w - 24,
    y0: 582,
    y1: 878,
    color: palette.ink,
    a: 0.1,
    n: 13,
  );
  _boat(cx, 338, 766, 86, palette.ink);
  _rocks(
    cx,
    random,
    x0: -18,
    x1: 468,
    yBase: h * 1.02,
    h: 148,
    color: palette.ink,
    a: 0.34,
    n: 6,
  );
  for (final (tx, th, bare) in <(double, double, bool)>[
    (46, 192, true),
    (108, 142, false),
    (166, 174, true),
    (228, 112, false),
  ]) {
    _tree(
      cx,
      random,
      x: tx,
      yBase: h * 0.99,
      h: th,
      color: palette.ink,
      a: 0.5,
      bare: bare,
    );
  }
  _rocks(
    cx,
    random,
    x0: 664,
    x1: w + 18,
    yBase: h * 1.02,
    h: 92,
    color: palette.ink,
    a: 0.25,
    n: 4,
  );
  _inscribe(
    cx,
    random,
    palette,
    _InscribeConfig(
      title: title,
      author: author,
      xRight: w - 138,
      yTop: 126,
      maxH: h * .48,
      maxFS: 116,
      minFS: 34,
      maxCols: 2,
      font: 'kai',
      authorFont: 'kai',
      color: _hex(palette.ink),
      subColor: _hex(palette.sub),
      sealBg: _hex(palette.accent),
      sealFg: _hex(palette.label),
    ),
    info,
  );
}
