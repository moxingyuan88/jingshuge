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
  final dark = _lum(palette.base) < .5;
  final ink = palette.ink;
  final mist = dark ? palette.label : '#71858a';
  final moon = dark ? palette.label : '#f0e4c4';

  // Xuan paper and a quiet vertical light well keep the painting breathable.
  _paper(cx, palette, random, 0, 0, w, h, shade: .36);
  cx.drawRect(
    const Rect.fromLTWH(650, 74, 190, 690),
    Paint()
      ..shader = ui.Gradient.linear(
        const Offset(650, 0),
        const Offset(840, 0),
        <Color>[
          _rgba(palette.label, 0),
          _rgba(palette.label, dark ? .10 : .075),
          _rgba(palette.label, 0),
        ],
        const <double>[0, .52, 1],
      ),
  );

  // A small moon sits in the open air above the distant ridges.
  _sun(cx, 205, 300, 47, moon);
  _birds(cx, random, 298, 348, 3, ink, dark ? .46 : .30);

  // Distant washes: soft edges and low contrast suggest depth through mist.
  _shan(
    cx,
    random,
    x0: -80,
    x1: w + 60,
    topY: 260,
    amp: 118,
    n: 5,
    baseY: 570,
    color: mist,
    alpha: dark ? .14 : .11,
    alpha2: 0,
    soft: 7,
    taperR: .16,
    taperL: .12,
    bodyFade: .72,
  );
  _shan(
    cx,
    random,
    x0: 55,
    x1: w + 55,
    topY: 360,
    amp: 160,
    n: 4,
    baseY: 720,
    color: ink,
    alpha: dark ? .20 : .13,
    alpha2: 0,
    soft: 3.5,
    taperL: .18,
    taperR: .12,
    bodyFade: .82,
    cun: true,
    cunGap: 20,
    cunLen: 38,
    cunA: dark ? .10 : .07,
  );

  // A broad horizontal mist band separates the far hills from the river.
  _blob(cx, 500, 670, 430, 112, mist, dark ? .15 : .11);
  _water(
    cx,
    random,
    x0: 24,
    x1: w - 24,
    y0: 700,
    y1: 1035,
    color: ink,
    a: dark ? .14 : .10,
    n: 50,
  );
  for (var i = 0; i < 8; i++) {
    final y = 760 + i * 34.0 + random.next() * 9;
    final left = 100 + random.next() * 250;
    final right = 560 + random.next() * 260;
    final p = Path()
      ..moveTo(left, y)
      ..quadraticBezierTo((left + right) * .5, y - 4, right, y + 1);
    cx.drawPath(
      p,
      Paint()
        ..color = _rgba(ink, dark ? .11 : .075)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..strokeCap = StrokeCap.round,
    );
  }

  // The near bank is deliberately asymmetric, leaving a clear breathing space
  // around the inscription on the right.
  _shan(
    cx,
    random,
    x0: -70,
    x1: 612,
    topY: 520,
    amp: 248,
    n: 4,
    baseY: 1080,
    color: ink,
    alpha: dark ? .38 : .29,
    alpha2: 0,
    soft: 1,
    taperR: .18,
    cun: true,
    cunGap: 13,
    cunLen: 72,
    cunA: dark ? .18 : .13,
  );
  _shan(
    cx,
    random,
    x0: 520,
    x1: w + 65,
    topY: 590,
    amp: 205,
    n: 3,
    baseY: 1035,
    color: ink,
    alpha: dark ? .26 : .18,
    alpha2: 0,
    soft: 1.8,
    taperL: .28,
    bodyFade: .78,
    cun: true,
    cunGap: 16,
    cunLen: 56,
    cunA: dark ? .13 : .09,
  );

  // A lone boat gives the river a human scale and a calm focal point.
  _boat(cx, 488, 858, 78, ink);
  for (var i = 0; i < 3; i++) {
    final y = 878 + i * 13.0;
    cx.drawLine(
      Offset(440 - i * 10, y),
      Offset(538 + i * 20, y + 2),
      Paint()
        ..color = _rgba(ink, dark ? .20 : .13)
        ..strokeWidth = 1.1,
    );
  }

  // Close rocks and two trees anchor the lower left like a hand-painted seal.
  _rocks(
    cx,
    random,
    x0: -42,
    x1: 398,
    yBase: h * 1.03,
    h: 230,
    color: ink,
    a: dark ? .54 : .42,
    n: 4,
  );
  _rocks(
    cx,
    random,
    x0: 760,
    x1: w + 30,
    yBase: h * 1.03,
    h: 122,
    color: ink,
    a: dark ? .34 : .23,
    n: 3,
  );
  _tree(
    cx,
    random,
    x: 62,
    yBase: h * .99,
    h: 270,
    color: ink,
    a: dark ? .66 : .50,
    bare: true,
  );
  _tree(
    cx,
    random,
    x: 168,
    yBase: h * 1.01,
    h: 180,
    color: ink,
    a: dark ? .48 : .35,
    bare: false,
  );

  // Fine ink border and a quiet divider establish the scroll-like proportions.
  cx.drawRect(
    const Rect.fromLTWH(38, 38, w - 76, h - 76),
    Paint()
      ..color = _rgba(ink, dark ? .18 : .12)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2,
  );
  cx.drawLine(
    const Offset(650, 122),
    const Offset(650, 696),
    Paint()
      ..color = _rgba(palette.gold, dark ? .50 : .34)
      ..strokeWidth = 1.2,
  );

  _inscribe(
    cx,
    random,
    palette,
    _InscribeConfig(
      title: title,
      author: author,
      xRight: w - 126,
      yTop: 126,
      maxH: h * .48,
      maxFS: 116,
      minFS: 34,
      maxCols: 2,
      font: 'kai',
      authorFont: 'kai',
      color: _hex(ink),
      subColor: _hex(palette.sub),
      sealBg: _hex(palette.accent),
      sealFg: _hex(palette.label),
      shadow: const _Shadow(Color(0x33000000), 2, 2),
    ),
    info,
  );
}
