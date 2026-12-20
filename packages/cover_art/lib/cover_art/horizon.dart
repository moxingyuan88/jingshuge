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
  final dark = _lum(palette.base) < .5;
  final ink = dark ? palette.ink : '#23383c';
  final distant = dark ? palette.gold : '#789c99';
  final wash = dark ? palette.sub : '#b0c4ba';

  // A warm, fibrous paper ground leaves an open sky for the inscription.
  _paper(cx, palette, random, 0, 0, w, h, shade: .32, vig: _rgba(ink, .16));
  cx.drawRect(
    const Rect.fromLTWH(44, 44, w - 88, h - 88),
    Paint()
      ..color = _rgba(palette.gold, .52)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4,
  );

  // A restrained dawn disc sits behind the distant ridge, with a halo that
  // becomes a quiet focal point without competing with the title block.
  _blob(cx, 326, 650, 230, 190, palette.accent, dark ? .13 : .10);
  _sun(cx, 326, 650, 68, palette.accent);

  // Three broken, hand-cut ridgelines echo the angular mineral pigments of
  // the qinglv painting while fading each plane into the open sky.
  void ridge(
    List<Offset> anchors,
    double baseY,
    String color,
    double alpha, {
    bool goldEdge = false,
    double softness = 0,
  }) {
    final edge = <Offset>[anchors.first];
    void crag(Offset a, Offset b, int depth) {
      if (depth == 0) {
        edge.add(b);
        return;
      }
      final span = b.dx - a.dx;
      final mid = Offset(
        (a.dx + b.dx) / 2,
        (a.dy + b.dy) / 2 + (random.next() - .5) * span.abs() * .28,
      );
      crag(a, mid, depth - 1);
      crag(mid, b, depth - 1);
    }

    for (var i = 1; i < anchors.length; i++) {
      crag(anchors[i - 1], anchors[i], 3);
    }
    final top = edge.map((point) => point.dy).reduce(math.min);
    final shape = Path()..moveTo(edge.first.dx, edge.first.dy);
    for (final point in edge.skip(1)) {
      shape.lineTo(point.dx, point.dy);
    }
    shape
      ..lineTo(edge.last.dx, baseY)
      ..lineTo(edge.first.dx, baseY)
      ..close();
    final paint = Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, top),
        Offset(0, baseY),
        <Color>[
          _rgba(color, alpha),
          _rgba(wash, alpha * .76),
          _rgba(palette.base, .04),
        ],
        const <double>[0, .58, 1],
      );
    if (softness > 0) {
      paint.maskFilter = MaskFilter.blur(BlurStyle.normal, softness);
    }
    cx.drawPath(shape, paint);
    if (goldEdge) {
      final crest = Path()..moveTo(edge.first.dx, edge.first.dy);
      for (final point in edge.skip(1)) {
        crest.lineTo(point.dx, point.dy);
      }
      cx.drawPath(
        crest,
        Paint()
          ..color = _rgba(palette.gold, dark ? .52 : .62)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..strokeJoin = StrokeJoin.round,
      );
    }
    cx.save();
    cx.clipPath(shape);
    for (var i = 1; i < edge.length; i += 5) {
      final point = edge[i];
      final drift = (point.dx < 440 ? -1 : 1) * (18 + random.next() * 66);
      final len = math.max(18, (baseY - point.dy) * (.24 + random.next() * .5));
      final stroke = Path()
        ..moveTo(point.dx, point.dy + 2)
        ..cubicTo(
          point.dx + drift * .12,
          point.dy + len * .36,
          point.dx + drift * .78,
          point.dy + len * .62,
          point.dx + drift,
          point.dy + len,
        );
      cx.drawPath(
        stroke,
        Paint()
          ..color = _rgba(
            random.next() < .36 ? palette.label : color,
            alpha * (.13 + random.next() * .24),
          )
          ..style = PaintingStyle.stroke
          ..strokeWidth = .7 + random.next() * 1.9
          ..strokeCap = StrokeCap.round,
      );
    }
    cx.restore();
  }

  ridge(
    <Offset>[
      const Offset(-45, 708),
      const Offset(68, 638),
      const Offset(135, 668),
      const Offset(218, 577),
      const Offset(302, 656),
      const Offset(376, 611),
      const Offset(476, 733),
      const Offset(586, 671),
      const Offset(744, 764),
      const Offset(948, 628),
    ],
    862,
    distant,
    dark ? .34 : .28,
    goldEdge: dark,
    softness: 2.4,
  );
  ridge(
    <Offset>[
      const Offset(-38, 842),
      const Offset(55, 778),
      const Offset(147, 815),
      const Offset(227, 714),
      const Offset(299, 816),
      const Offset(394, 750),
      const Offset(476, 867),
      const Offset(566, 800),
      const Offset(662, 910),
      const Offset(790, 818),
      const Offset(938, 880),
    ],
    1018,
    ink,
    dark ? .48 : .43,
    goldEdge: true,
  );
  ridge(
    <Offset>[
      const Offset(-28, 979),
      const Offset(91, 901),
      const Offset(186, 943),
      const Offset(268, 850),
      const Offset(352, 954),
      const Offset(444, 888),
      const Offset(538, 1012),
      const Offset(644, 929),
      const Offset(765, 1038),
      const Offset(934, 936),
    ],
    1110,
    ink,
    dark ? .74 : .68,
    goldEdge: true,
  );
  // Light mist band softens the join between the ridges and water.
  _blob(cx, 420, 862, 410, 80, palette.label, dark ? .08 : .18);
  _water(
    cx,
    random,
    x0: 46,
    x1: w - 46,
    y0: 892,
    y1: 1172,
    color: ink,
    a: dark ? .16 : .13,
    n: 52,
  );
  _water(
    cx,
    random,
    x0: 170,
    x1: w - 78,
    y0: 954,
    y1: 1118,
    color: palette.gold,
    a: dark ? .13 : .10,
    n: 24,
  );

  // One tiny boat gives the panorama a human scale and a clear visual pause.
  _boat(cx, 294, 1020, 104, ink);
  _birds(cx, random, 454, 470, 3, ink, dark ? .40 : .30);

  _inscribe(
    cx,
    random,
    palette,
    _InscribeConfig(
      title: title,
      author: author,
      xRight: w - 172,
      yTop: 142,
      maxH: 430,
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
