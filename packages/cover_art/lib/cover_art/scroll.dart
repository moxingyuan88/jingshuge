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
  final dark = _lum(palette.base) < .5;
  final ink = dark ? palette.ink : '#344343';
  final farInk = dark ? palette.gold : '#718b83';
  final mount = palette.mount;

  _paper(cx, palette, random, 0, 0, w, h, shade: .34);

  // The hanging scroll is built in layers: a quiet backing cloth, silk border,
  // paper painting and two weighted rollers with soft directional highlights.
  cx.drawRect(
    const Rect.fromLTWH(76, 102, 748, 996),
    Paint()
      ..shader = ui.Gradient.linear(
        const Offset(76, 0),
        const Offset(824, 0),
        <Color>[
          _rgba(mount, .88),
          _rgba(palette.cloth, .94),
          _rgba(mount, .86),
        ],
        const <double>[0, .5, 1],
      ),
  );
  _cloth(cx, random, 82, 112, 736, 976, .025);
  cx.drawRect(
    const Rect.fromLTWH(103, 145, 694, 892),
    Paint()..color = _rgba(palette.label, dark ? .94 : .84),
  );

  // Narrow gold rules make the silk mount feel finished without crowding it.
  for (final rect in <Rect>[
    const Rect.fromLTWH(92, 128, 716, 926),
    const Rect.fromLTWH(102, 138, 696, 906),
    const Rect.fromLTWH(120, 157, 660, 869),
  ]) {
    cx.drawRect(
      rect,
      Paint()
        ..color = _rgba(palette.gold, rect.width == 716 ? .68 : .28)
        ..style = PaintingStyle.stroke
        ..strokeWidth = rect.width == 716 ? 1.6 : .8,
    );
  }

  // Roller shadows and lacquered cylinders anchor the textile at both ends.
  cx.drawRRect(
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(83, 116, 734, 39),
      const Radius.circular(18),
    ),
    Paint()..color = _rgba('#000000', .25),
  );
  cx.drawRRect(
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(75, 100, 750, 40),
      const Radius.circular(20),
    ),
    Paint()
      ..shader = ui.Gradient.linear(
        const Offset(75, 100),
        const Offset(75, 140),
        <Color>[
          _rgba(palette.gold, .94),
          _rgba(palette.cloth, .98),
          _rgba(mount, .94),
        ],
        const <double>[0, .28, 1],
      ),
  );
  cx.drawRRect(
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(72, 1028, 756, 48),
      const Radius.circular(24),
    ),
    Paint()..color = _rgba('#000000', .28),
  );
  cx.drawRRect(
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(64, 1012, 772, 50),
      const Radius.circular(25),
    ),
    Paint()
      ..shader = ui.Gradient.linear(
        const Offset(64, 1012),
        const Offset(64, 1062),
        <Color>[
          _rgba(palette.gold, .92),
          _rgba(palette.cloth, .98),
          _rgba(mount, .98),
        ],
        const <double>[0, .24, 1],
      ),
  );
  for (final x in <double>[80, 820]) {
    cx.drawCircle(
      Offset(x, 1037),
      15,
      Paint()..color = _rgba(palette.gold, .8),
    );
    cx.drawCircle(Offset(x, 1037), 8, Paint()..color = _rgba(mount, .8));
  }

  // A tall, misty landscape rises from the lower left. Its broken ridges and
  // open upper-right sky leave a calm field for the book's vertical title.
  cx.save();
  cx.clipRect(const Rect.fromLTWH(123, 160, 654, 858));
  _blob(cx, 460, 640, 260, 170, palette.accent, dark ? .11 : .09);
  _sun(cx, 467, 566, 39, dark ? palette.gold : palette.accent);

  void ridge(
    List<Offset> anchors,
    double baseY,
    String blue,
    String green,
    double alpha,
  ) {
    final edge = <Offset>[anchors.first];
    void crag(Offset a, Offset b, int depth) {
      if (depth == 0) {
        edge.add(b);
        return;
      }
      final dx = b.dx - a.dx;
      final dy = b.dy - a.dy;
      final mid = Offset(
        (a.dx + b.dx) / 2,
        (a.dy + b.dy) / 2 + (random.next() - .5) * dx.abs() * .30,
      );
      crag(a, mid, depth - 1);
      crag(mid, b, depth - 1);
    }

    for (var i = 1; i < anchors.length; i++) {
      crag(anchors[i - 1], anchors[i], 3);
    }
    final shape = Path()..moveTo(edge.first.dx, edge.first.dy);
    for (final point in edge.skip(1)) {
      shape.lineTo(point.dx, point.dy);
    }
    shape
      ..lineTo(edge.last.dx, baseY)
      ..lineTo(edge.first.dx, baseY)
      ..close();
    final top = edge.map((point) => point.dy).reduce(math.min);
    cx.drawPath(
      shape,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, top),
          Offset(0, baseY),
          <Color>[
            _rgba(blue, alpha),
            _rgba(green, alpha * .88),
            _rgba(palette.label, .02),
          ],
          const <double>[0, .58, 1],
        ),
    );
    final crest = Path()..moveTo(edge.first.dx, edge.first.dy);
    for (final point in edge.skip(1)) {
      crest.lineTo(point.dx, point.dy);
    }
    cx.drawPath(
      crest,
      Paint()
        ..color = _rgba(palette.gold, dark ? .48 : .56)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..strokeJoin = StrokeJoin.round,
    );
    cx.save();
    cx.clipPath(shape);
    for (var i = 0; i < edge.length; i += 4) {
      final point = edge[i];
      final drift = (point.dx < 425 ? -1 : 1) * (12 + random.next() * 42);
      final len = math.max(
        20,
        (baseY - point.dy) * (.28 + random.next() * .38),
      );
      final stroke = Path()
        ..moveTo(point.dx, point.dy + 3)
        ..cubicTo(
          point.dx + drift * .15,
          point.dy + len * .34,
          point.dx + drift * .65,
          point.dy + len * .60,
          point.dx + drift,
          point.dy + len,
        );
      final strokeColor = random.next() < .42 ? palette.label : blue;
      cx.drawPath(
        stroke,
        Paint()
          ..color = _rgba(strokeColor, alpha * (.24 + random.next() * .32))
          ..style = PaintingStyle.stroke
          ..strokeWidth = .7 + random.next() * 2.2
          ..strokeCap = StrokeCap.round,
      );
      for (var dot = 0; dot < 5; dot++) {
        final dx = point.dx + (random.next() - .5) * 16;
        final dy =
            point.dy + 8 + random.next() * math.min(92, baseY - point.dy);
        cx.drawCircle(
          Offset(dx, dy),
          .8 + random.next() * 1.5,
          Paint()
            ..color = _rgba(
              dot.isEven ? blue : green,
              alpha * (.25 + random.next() * .34),
            ),
        );
      }
    }
    cx.restore();
  }

  ridge(
    <Offset>[
      const Offset(122, 615),
      const Offset(214, 545),
      const Offset(273, 584),
      const Offset(352, 490),
      const Offset(421, 602),
      const Offset(495, 548),
      const Offset(630, 660),
    ],
    815,
    '#477c88',
    '#81aa91',
    dark ? .48 : .35,
  );
  ridge(
    <Offset>[
      const Offset(122, 760),
      const Offset(203, 680),
      const Offset(274, 725),
      const Offset(354, 625),
      const Offset(420, 752),
      const Offset(501, 680),
      const Offset(642, 790),
    ],
    925,
    '#245e79',
    '#258777',
    dark ? .70 : .56,
  );
  ridge(
    <Offset>[
      const Offset(122, 885),
      const Offset(214, 812),
      const Offset(286, 866),
      const Offset(360, 775),
      const Offset(437, 874),
      const Offset(516, 826),
      const Offset(642, 902),
    ],
    1002,
    '#183e5a',
    '#176c62',
    dark ? .85 : .72,
  );
  _blob(cx, 494, 832, 310, 60, palette.label, dark ? .19 : .13);
  _water(
    cx,
    random,
    x0: 136,
    x1: 764,
    y0: 823,
    y1: 992,
    color: dark ? palette.ink : '#285f68',
    a: dark ? .19 : .14,
    n: 34,
  );
  // A fine bridge and tiny pavilion give the painting one deliberate story.
  final bridge = Path()
    ..moveTo(274, 825)
    ..quadraticBezierTo(426, 770, 576, 824);
  cx.drawPath(
    bridge,
    Paint()
      ..color = _rgba(ink, dark ? .64 : .52)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round,
  );
  cx.drawLine(
    const Offset(294, 833),
    const Offset(556, 833),
    Paint()
      ..color = _rgba(ink, dark ? .5 : .38)
      ..strokeWidth = 1.2,
  );
  cx.drawLine(
    const Offset(428, 793),
    const Offset(428, 823),
    Paint()
      ..color = _rgba(ink, dark ? .60 : .48)
      ..strokeWidth = 1.6,
  );
  final roof = Path()
    ..moveTo(400, 794)
    ..lineTo(428, 778)
    ..lineTo(456, 794)
    ..moveTo(405, 796)
    ..lineTo(451, 796);
  cx.drawPath(
    roof,
    Paint()
      ..color = _rgba(ink, dark ? .64 : .52)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round,
  );
  _birds(cx, random, 342, 446, 3, ink, dark ? .40 : .31);
  cx.restore();

  _inscribe(
    cx,
    random,
    palette,
    _InscribeConfig(
      title: title,
      author: author,
      xRight: 713,
      yTop: 218,
      maxH: 474,
      maxFS: 104,
      minFS: 30,
      maxCols: 2,
      font: 'kai',
      authorFont: 'kai',
      color: _hex(dark ? palette.labelInk : palette.ink),
      subColor: _hex(dark ? palette.labelInk : palette.sub),
      sealBg: _hex(palette.accent),
      sealFg: _hex(palette.label),
      shadow: dark ? const _Shadow(Color(0x55000000), 1.5, 1.5) : null,
    ),
    info,
  );
}
