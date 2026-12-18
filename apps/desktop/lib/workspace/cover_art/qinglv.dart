part of '../cover_art.dart';

void _drawQinglv(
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
  final dark = _lum(palette.base) < 0.5;
  final gilt = dark ? '#f5d591' : '#ce9b54';
  _sun(cx, 313, 325, 74, dark ? '#e8ac65' : '#c95035');
  _birds(cx, random, 375, 414, 3, palette.ink, .65);
  cx.drawRect(
    const Rect.fromLTWH(0, 680, w, h - 680),
    Paint()
      ..shader = ui.Gradient.linear(
        const Offset(0, 680),
        const Offset(0, h),
        <Color>[_rgba('#70a595', 0), _rgba('#60a39b', dark ? .48 : .26)],
      ),
  );

  void ridge(
    List<List<double>> points,
    double foot,
    String blue,
    String green,
    double opacity,
  ) {
    final edge = <List<double>>[
      <double>[points[0][0], points[0][1]],
    ];
    void crag(List<double> left, List<double> right, int depth) {
      if (depth == 0) {
        edge.add(<double>[right[0], right[1]]);
        return;
      }
      final mid = <double>[
        (left[0] + right[0]) / 2,
        (left[1] + right[1]) / 2 +
            (random.next() - .5) * (right[0] - left[0]) * .39,
      ];
      crag(left, mid, depth - 1);
      crag(mid, right, depth - 1);
    }

    for (var index = 1; index < points.length; index++) {
      crag(points[index - 1], points[index], 4);
    }
    var top = points[0][1];
    for (final point in points) {
      if (point[1] < top) top = point[1];
    }
    final fill = Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, top),
        Offset(0, foot),
        <Color>[
          _hex(blue),
          _hex(green),
          _rgba(palette.base, foot > h ? .12 : .06),
        ],
        const <double>[0, .58, 1],
      );
    final crest = Path()..moveTo(edge[0][0], edge[0][1]);
    for (var i = 1; i < edge.length; i++) {
      crest.lineTo(edge[i][0], edge[i][1]);
    }
    final shape = Path.from(crest)
      ..lineTo(edge.last[0], foot)
      ..lineTo(edge[0][0], foot)
      ..close();
    cx.save();
    cx.drawPath(shape, fill);
    cx.drawPath(
      crest,
      Paint()
        ..color = _rgba(gilt, .84)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    cx.clipPath(shape);
    for (final point in edge) {
      final left = point[0];
      final height = point[1];
      final drift = (left < 435 ? -1 : 1) * (18 + random.next() * 115);
      final length = (foot - height) * (.2 + random.next() * .8);
      final strokePath = Path()
        ..moveTo(left, height)
        ..cubicTo(
          left + drift * .1,
          height + length * .45,
          left + drift * .8,
          height + length * .62,
          left + drift,
          height + length,
        );
      final lightStroke = random.next() < .38;
      final strokeColor = lightStroke
          ? _rgba('#081e34', random.next() * .18)
          : _rgba('#e1d088', random.next() * .19);
      cx.drawPath(
        strokePath,
        Paint()
          ..color = strokeColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = .6 + random.next() * 3,
      );
      for (var dot = 0; dot < 11; dot++) {
        final dotColor = dot % 3 != 0 ? '#062f3c' : '#f2ce86';
        final alpha = .24 + random.next() * .35;
        final dx = left + random.next() * 10;
        final dyBase = random.next();
        final dy = height + dyBase * dyBase * 105;
        final dw = random.next() * 3;
        final dh = random.next() * 2;
        cx.drawRect(
          Rect.fromLTWH(dx, dy, dw, dh),
          Paint()..color = _rgba(dotColor, alpha),
        );
      }
    }
    cx.restore();
  }

  ridge(
    <List<double>>[
      <double>[-15, 416],
      <double>[110, 315],
      <double>[168, 399],
      <double>[211, 380],
      <double>[302, 538],
      <double>[372, 482],
      <double>[486, 608],
      <double>[670, 742],
      <double>[920, 584],
    ],
    849,
    '#356e86',
    '#77a694',
    .43,
  );
  ridge(
    <List<double>>[
      <double>[-10, 522],
      <double>[82, 472],
      <double>[134, 547],
      <double>[197, 456],
      <double>[248, 502],
      <double>[275, 591],
      <double>[317, 551],
      <double>[375, 695],
      <double>[421, 657],
      <double>[478, 738],
      <double>[561, 785],
      <double>[753, 849],
    ],
    893,
    '#155585',
    '#258d80',
    .91,
  );
  ridge(
    <List<double>>[
      <double>[270, 925],
      <double>[546, 828],
      <double>[652, 774],
      <double>[697, 791],
      <double>[807, 700],
      <double>[839, 720],
      <double>[920, 643],
    ],
    948,
    '#204a71',
    '#2b897b',
    .77,
  );
  _water(
    cx,
    random,
    x0: 68,
    x1: 840,
    y0: 868,
    y1: 1194,
    color: dark ? gilt : '#265d6b',
    a: .32,
    n: 62,
  );
  _boat(cx, 493, 986, 113, dark ? palette.ink : '#243b40');
  ridge(
    <List<double>>[
      <double>[-12, 698],
      <double>[61, 770],
      <double>[120, 749],
      <double>[171, 863],
      <double>[246, 913],
      <double>[293, 1020],
      <double>[441, 1081],
    ],
    1110,
    '#123f60',
    '#126558',
    1,
  );
  ridge(
    <List<double>>[
      <double>[315, 1240],
      <double>[519, 1150],
      <double>[620, 1125],
      <double>[712, 1007],
      <double>[770, 1033],
      <double>[854, 898],
      <double>[919, 863],
    ],
    1410,
    '#153d56',
    '#0c5550',
    1,
  );
  ridge(
    <List<double>>[
      <double>[-20, 976],
      <double>[65, 1029],
      <double>[103, 1086],
      <double>[175, 1098],
      <double>[260, 1177],
      <double>[505, 1230],
    ],
    1340,
    '#163945',
    '#0b4543',
    1,
  );
  _inscribe(
    cx,
    random,
    palette,
    _InscribeConfig(
      title: title,
      author: author,
      xRight: 800,
      yTop: 100,
      maxH: 516,
      maxFS: 110,
      minFS: 30,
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
