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
  _paper(cx, palette, random, 0, 0, w, h);
  final dark = _lum(palette.base) < 0.5;
  final pine = dark ? palette.ink : '#204b50';
  final mist = dark ? palette.gold : '#49777a';
  _sun(cx, 652, 770, 93, palette.accent);
  _birds(cx, random, 275, 685, 4, palette.ink, 0.8);
  void ridge(
    double top,
    double height,
    double bottom,
    String color,
    double alpha,
    int peaks,
  ) {
    _mountain(
      cx,
      random,
      x0: -18,
      x1: w + 18,
      topY: top,
      amp: height,
      bottomY: bottom,
      color: color,
      alpha: alpha,
      alpha2: 0,
      n: peaks,
    );
  }

  ridge(668, 210, 995, mist, 0.36, 6);
  ridge(726, 225, 1048, pine, 0.56, 4);
  ridge(802, 218, 1108, pine, 0.76, 3);
  _water(
    cx,
    random,
    x0: 0,
    x1: w,
    y0: 984,
    y1: 1190,
    color: pine,
    a: 0.25,
    n: 95,
  );
  _boat(cx, 528, 1050, 114, pine);
  cx.drawRect(
    const Rect.fromLTWH(31, 31, w - 62, h - 62),
    Paint()
      ..color = _rgba(palette.gold, 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2,
  );
  final chars = title.runes.map(String.fromCharCode).toList();
  final count = math.min(4, (chars.length / 7).ceil());
  final width = (chars.length / count).ceil();
  final size = math
      .min(184, math.min(740 / width, 380 / (count * 1.18)))
      .floorToDouble();
  final step = math.max(size, 12) * 1.18;
  final start = 306 - (count - 1) * step / 2;
  for (var index = 0; index < count; index++) {
    final from = (index * chars.length / count).round();
    final to = ((index + 1) * chars.length / count).round();
    final row = chars.sublist(from, to).join().trim();
    _drawTextCentered(
      cx,
      row,
      w / 2,
      start + index * step,
      'song',
      math.max(12, size),
      _hex(palette.ink),
      weight: FontWeight.w600,
      maxWidth: 752,
    );
  }
  const center = w / 2;
  final baseline = 330 + count * step / 2;
  const stamp = 48.0;
  final authorText = author.isNotEmpty ? '$author 著' : '';
  final authorWidth = math.min(550.0, _measureWidth(authorText, 'kai', 43));
  final left =
      center - (authorWidth + (authorText.isNotEmpty ? 18 : 0) + stamp) / 2;
  if (authorText.isNotEmpty) {
    _drawTextCentered(
      cx,
      authorText,
      left + authorWidth / 2,
      baseline,
      'kai',
      43,
      _hex(palette.sub),
      maxWidth: 550,
    );
  }
  final xSeal = w - left - stamp;
  _seal(
    cx,
    random,
    xSeal,
    baseline - stamp / 2,
    stamp,
    _sealChar(title),
    _hex(palette.accent),
    _hex(palette.base),
    'kai',
  );
  final lines = Path()
    ..moveTo(left - 106, baseline)
    ..lineTo(left - 26, baseline)
    ..moveTo(w - left + 26, baseline)
    ..lineTo(w - left + 106, baseline);
  cx.drawPath(
    lines,
    Paint()
      ..color = _rgba(palette.gold, 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2,
  );
  info.blockLeft = left;
}
