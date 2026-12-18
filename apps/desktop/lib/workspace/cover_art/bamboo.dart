part of '../cover_art.dart';

void _drawBamboo(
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
  final dark = _lum(palette.base) < .5;
  final ink = dark ? '#e5ecd8' : '#172f2a';
  final moon = dark ? '#f4d69e' : '#fffcf0';
  _blob(cx, 309, 357, 341, 341, moon, .18);
  cx.drawCircle(
    const Offset(309, 357),
    204,
    Paint()..color = _rgba(moon, dark ? .12 : .54),
  );

  void blade(
    double left,
    double top,
    double angle,
    double length,
    double density,
  ) {
    final width = length * (.055 + random.next() * .052);
    final bend = (random.next() - .34) * length * .42;
    cx.save();
    cx.translate(left, top);
    cx.rotate(angle);
    final path = Path()
      ..moveTo(0, 0)
      ..cubicTo(
        length * .27,
        -width * 1.45,
        length * .51,
        bend - width,
        length,
        bend,
      )
      ..cubicTo(length * .52, bend + width * .36, length * .29, width, 0, 0);
    cx.drawPath(
      path,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(length, bend),
          <Color>[
            _rgba(ink, density * .59),
            _rgba(ink, density),
            _rgba(ink, density * .67),
          ],
          const <double>[0, .36, 1],
        ),
    );
    cx.restore();
  }

  void spray(
    double left,
    double top,
    double reach,
    double rise,
    double size,
    double density,
  ) {
    final direction = reach > 0 ? 1.0 : -1.0;
    double atX(double fraction) => left + reach * fraction;
    double atY(double fraction) =>
        top + rise * fraction - 50 * fraction * (1 - fraction);
    cx.drawPath(
      Path()
        ..moveTo(left, top)
        ..quadraticBezierTo(
          left + reach / 2,
          top + rise / 2 - 25,
          atX(1),
          atY(1),
        ),
      Paint()
        ..color = _rgba(ink, density)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2 * size,
    );
    const joints = <List<double>>[
      <double>[.29, -.68],
      <double>[.52, .76],
      <double>[.79, -.38],
      <double>[1, .31],
    ];
    const spreads = <double>[-.56, -.08, .29, .83];
    for (final joint in joints) {
      final fraction = joint[0];
      final slope = joint[1];
      final baseX = atX(fraction);
      final baseY = atY(fraction);
      final twigX = baseX + direction * (24 + random.next() * 32) * size;
      final twigY = baseY + slope * (56 + random.next() * 36) * size;
      cx.drawLine(
        Offset(baseX, baseY),
        Offset(twigX, twigY),
        Paint()
          ..color = _rgba(ink, density)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.9 * size,
      );
      for (final spread in spreads) {
        final angle = slope + spread + random.next() * .24;
        final length = (70 + random.next() * 100) * size;
        final leafDensity = density * (.68 + random.next() * .32);
        blade(
          twigX,
          twigY,
          direction > 0 ? angle : math.pi - angle,
          length,
          leafDensity,
        );
      }
    }
  }

  void cane(List<List<double>> nodes, double weight, double density) {
    for (var index = 1; index < nodes.length; index++) {
      final startX = nodes[index - 1][0];
      final startY = nodes[index - 1][1];
      final endX = nodes[index][0];
      final endY = nodes[index][1];
      final width = weight * (1 - index / nodes.length * .57);
      final length = math
          .sqrt(math.pow(endX - startX, 2) + math.pow(endY - startY, 2))
          .toDouble();
      cx.save();
      cx.translate(startX, startY);
      cx.rotate(math.atan2(endY - startY, endX - startX));
      final body = Path()
        ..moveTo(3, -width)
        ..quadraticBezierTo(length / 2, -width * .62, length - 3, -width * .83)
        ..lineTo(length - 3, width * .83)
        ..quadraticBezierTo(length / 2, width * .58, 3, width)
        ..close();
      cx.drawPath(
        body,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, -width),
            Offset(0, width),
            <Color>[
              _rgba(ink, density * .95),
              _rgba(ink, density * .77),
              _rgba(ink, density * .48),
              _rgba(ink, density * .61),
              _rgba(ink, density),
            ],
            const <double>[0, .2, .65, .83, 1],
          ),
      );
      final node = Path()
        ..moveTo(length - 6, -width * 1.29)
        ..quadraticBezierTo(length + 3, 0, length - 5, width * 1.22);
      cx.drawPath(
        node,
        Paint()
          ..color = _rgba(ink, density)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4,
      );
      cx.restore();
    }
  }

  cane(
    <List<double>>[
      <double>[334, 1240],
      <double>[283, 966],
      <double>[213, 686],
      <double>[144, 389],
      <double>[86, 92],
      <double>[70, -30],
    ],
    13,
    .2,
  );
  spray(213, 686, 206, -196, .92, .17);
  spray(144, 389, 155, -107, .77, .21);
  cane(
    <List<double>>[
      <double>[-46, 1250],
      <double>[34, 944],
      <double>[106, 653],
      <double>[164, 377],
      <double>[213, 123],
      <double>[222, -48],
    ],
    23,
    .97,
  );
  cane(
    <List<double>>[
      <double>[90, 1250],
      <double>[162, 1034],
      <double>[223, 815],
      <double>[280, 618],
      <double>[314, 472],
    ],
    12,
    .58,
  );
  spray(213, 123, 163, 10, .82, .75);
  spray(164, 377, -155, -151, .98, .89);
  spray(106, 653, 156, -275, 1.14, .94);
  spray(314, 472, 97, -67, .67, .58);
  spray(280, 618, 136, 40, .85, .64);
  spray(223, 815, -184, -94, 1, .59);
  spray(34, 944, 364, -96, 1.22, .97);
  spray(162, 1034, 136, 45, .96, .52);
  spray(972, 1159, -275, -163, 1.04, .87);
  _inscribe(
    cx,
    random,
    palette,
    _InscribeConfig(
      title: title,
      author: author,
      xRight: 807,
      yTop: 116,
      maxH: 606,
      maxFS: 124,
      minFS: 32,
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
