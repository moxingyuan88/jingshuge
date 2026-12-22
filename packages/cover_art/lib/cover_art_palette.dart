part of 'cover_art.dart';

class _CoverPalette {
  const _CoverPalette({
    required this.id,
    required this.base,
    required this.base2,
    required this.ink,
    required this.sub,
    required this.accent,
    required this.nightInk,
    this.grade,
    required this.label,
  });

  final String id;
  final String base;
  final String base2;
  final String ink;
  final String sub;
  final String accent;
  final String nightInk;
  final ColorFilter? grade;
  final String label;
}

const Map<String, _CoverPalette> _coverPalettes = <String, _CoverPalette>{
  'xuan': _CoverPalette(
    id: 'xuan',
    base: '#EFE6D3',
    base2: '#DFD3BA',
    ink: '#2A2420',
    sub: '#5F5448',
    accent: '#A8322A',
    nightInk: '#FFF2DF',
    label: '#F6F0E0',
  ),
  'silk': _CoverPalette(
    id: 'silk',
    base: '#FFF1D6',
    base2: '#FFD29E',
    ink: '#592C1B',
    sub: '#794629',
    accent: '#B84720',
    nightInk: '#FFE3A6',
    label: '#FFFAED',
    grade: ColorFilter.matrix([
      1.02,
      .06,
      .03,
      0,
      9,
      .05,
      .92,
      .01,
      0,
      1,
      .02,
      .04,
      .72,
      0,
      3,
      0,
      0,
      0,
      1,
      0,
    ]),
  ),
  'dai': _CoverPalette(
    id: 'dai',
    base: '#E3F6F6',
    base2: '#A5D6E0',
    ink: '#103D50',
    sub: '#305A68',
    accent: '#137D86',
    nightInk: '#BCF8FF',
    label: '#ECFFFF',
    grade: ColorFilter.matrix([
      .80,
      .02,
      .01,
      0,
      0,
      .06,
      .97,
      .01,
      0,
      7,
      .09,
      .10,
      .89,
      0,
      12,
      0,
      0,
      0,
      1,
      0,
    ]),
  ),
  'zhu': _CoverPalette(
    id: 'zhu',
    base: '#FFF0ED',
    base2: '#F5BFC6',
    ink: '#64233C',
    sub: '#824052',
    accent: '#BD3E61',
    nightInk: '#FFD0D8',
    label: '#FFF4F1',
    grade: ColorFilter.matrix([
      1,
      .05,
      .03,
      0,
      11,
      .04,
      .78,
      .02,
      0,
      1,
      .12,
      .05,
      .79,
      0,
      6,
      0,
      0,
      0,
      1,
      0,
    ]),
  ),
  'mo': _CoverPalette(
    id: 'mo',
    base: '#F2EDFF',
    base2: '#C9BFE7',
    ink: '#39285B',
    sub: '#57476F',
    accent: '#76519B',
    nightInk: '#E7D9FF',
    label: '#FBF7FF',
    grade: ColorFilter.matrix([
      .81,
      .02,
      .09,
      0,
      9,
      .05,
      .78,
      .04,
      0,
      0,
      .13,
      .10,
      .86,
      0,
      14,
      0,
      0,
      0,
      1,
      0,
    ]),
  ),
};

final Map<String, int> _rgbCache = <String, int>{};

int _rgbValue(String hex) {
  final cached = _rgbCache[hex];
  if (cached != null) return cached;
  var value = hex.replaceAll('#', '');
  if (value.length == 3) {
    value = value.split('').map((char) => '$char$char').join();
  }
  final result = int.parse(value, radix: 16) & 0xFFFFFF;
  _rgbCache[hex] = result;
  return result;
}

Color _hex(String hex) => Color(0xFF000000 | _rgbValue(hex));

Color _rgba(String hex, double alpha) =>
    _hex(hex).withValues(alpha: alpha.clamp(0.0, 1.0).toDouble());

double _lum(String hex) {
  final value = _rgbValue(hex);
  final r = (value >> 16) & 0xFF;
  final g = (value >> 8) & 0xFF;
  final b = value & 0xFF;
  return (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255;
}

int _imul(int a, int b) => (a * b) & 0xFFFFFFFF;

class _Rng {
  _Rng(int seed) : _a = seed & 0xFFFFFFFF;

  int _a;

  double next() {
    _a = (_a + 0x6D2B79F5) & 0xFFFFFFFF;
    var t = _a;
    t = _imul(t ^ (t >>> 15), (1 | t) & 0xFFFFFFFF);
    t = ((t + _imul(t ^ (t >>> 7), (61 | t) & 0xFFFFFFFF)) & 0xFFFFFFFF) ^ t;
    return ((t ^ (t >>> 14)) & 0xFFFFFFFF) / 4294967296.0;
  }
}

int _hashStr(String value) {
  var hash = 2166136261;
  for (final code in value.codeUnits) {
    hash ^= code;
    hash = _imul(hash, 16777619);
  }
  return hash & 0xFFFFFFFF;
}
