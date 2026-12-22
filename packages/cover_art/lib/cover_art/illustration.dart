part of '../cover_art.dart';

const _illustrations = {
  'horizon': _Illustration('blossom', '净书阁楷体', 0xff632338, 160, 660),
  'scroll': _Illustration('lotus', '净书阁宋体', 0xff163e39, 105, 680),
  'bind': _Illustration('lane', '净书阁宋体', 0xff52291d, 122, 614),
  'jian': _Illustration('rain', '净书阁宋体', 0xfffff2dc, 185, 748),
  'gong': _Illustration('orbit', '净书阁黑体', 0xffffeacf, 145, 762),
  'shuimo': _Illustration('matrix', '净书阁黑体', 0xffacfff1, 162, 728),
};

class _Illustration {
  const _Illustration(
    this.name,
    this.family,
    this.ink,
    this.titleY,
    this.width,
  );

  final String name;
  final String family;
  final int ink;
  final double titleY;
  final double width;

  String get asset => 'packages/jingshuge_cover_art/assets/$name.webp';

  Future<ui.Image> load() async {
    final bytes = await rootBundle.load(asset);
    final codec = await ui.instantiateImageCodec(
      bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
    );
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  void paintLettering(
    Canvas canvas,
    _CoverPalette palette,
    String title,
    String author,
  ) {
    final night = name == 'rain' || name == 'orbit' || name == 'matrix';
    final tech = name == 'orbit' || name == 'matrix';
    final original = palette.id == 'xuan';
    final color = original
        ? Color(ink)
        : _hex(night ? palette.nightInk : palette.ink);
    if (!night) {
      final sky = original
          ? Color(switch (name) {
              'blossom' => 0xffffebdd,
              'lotus' => 0xffdfebcf,
              _ => 0xffffd891,
            })
          : _hex(palette.base);
      canvas.drawRect(
        const Rect.fromLTWH(0, 0, _coverWidth, _coverHeight),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset.zero,
            Offset(0, titleY + 310),
            [
              sky.withValues(alpha: original ? .45 : .78),
              sky.withValues(alpha: original ? .29 : .52),
              sky.withValues(alpha: 0),
            ],
            const [0, .44, 1],
          ),
      );
    }

    final x = name == 'lotus' ? 397.0 : 450.0;
    final titleStyle = TextStyle(
      fontFamily: family,
      fontFamilyFallback: const ['JingShuGeRound', 'SimSun'],
      fontSize: name == 'lotus' ? 106 : 122,
      height: 1.12,
      fontWeight: tech ? FontWeight.w800 : FontWeight.w600,
      letterSpacing: tech ? 19 : 10,
      color: color,
      decoration: TextDecoration.none,
    );
    final caption = TextPainter(
      text: TextSpan(text: title, style: titleStyle),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    )..layout();
    // Balance long titles across two lines before scaling to the clear sky.
    if (caption.width > width * 1.55) {
      caption.layout(maxWidth: caption.width * .56);
    }
    final scale = math.min(
      1.0,
      math.min(width / caption.width, 161 / caption.height),
    );
    canvas.save();
    canvas.translate(x, titleY);
    canvas.scale(scale);
    caption.paint(canvas, Offset(-caption.width / 2, -caption.height / 2));
    caption.dispose();
    canvas.restore();
    if (author.isEmpty) return;

    final y = titleY + (name == 'lotus' ? 104 : 121);
    final byline = _textPainter(author, 'song', 36, color);
    final bylineWidth = math.min(byline.width, width * .63);
    _paintCentered(canvas, byline, x, y, maxWidth: bylineWidth);
    byline.dispose();
    final accent = Paint()
      ..color = night ? color.withValues(alpha: .8) : _hex(palette.accent)
      ..strokeWidth = 2;
    for (final side in [-1, 1]) {
      final start = x + side * (bylineWidth / 2 + 24);
      canvas.drawLine(Offset(start, y), Offset(start + side * 62, y), accent);
      if (tech) {
        canvas.drawRect(
          Rect.fromCenter(center: Offset(start, y), width: 8, height: 8),
          accent,
        );
      } else {
        canvas.drawCircle(Offset(start, y), 4, accent);
      }
    }
  }
}
