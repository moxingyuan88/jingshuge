part of 'cover_art.dart';

class _CoverPalette {
  const _CoverPalette({
    required this.id,
    required this.base,
    required this.base2,
    required this.ink,
    required this.sub,
    required this.accent,
    required this.gold,
    required this.mount,
    required this.cloth,
    required this.wall,
    required this.label,
    required this.labelInk,
  });

  final String id;
  final String base;
  final String base2;
  final String ink;
  final String sub;
  final String accent;
  final String gold;
  final String mount;
  final String cloth;
  final String wall;
  final String label;
  final String labelInk;
}

const Map<String, _CoverPalette> _coverPalettes = <String, _CoverPalette>{
  'xuan': _CoverPalette(
    id: 'xuan',
    base: '#EFE6D3',
    base2: '#DFD3BA',
    ink: '#2A2420',
    sub: '#5F5448',
    accent: '#A8322A',
    gold: '#B08A45',
    mount: '#4B4038',
    cloth: '#2E4A5A',
    wall: '#96322A',
    label: '#F6F0E0',
    labelInk: '#2A2420',
  ),
  'silk': _CoverPalette(
    id: 'silk',
    base: '#E7D4A8',
    base2: '#D6BE8A',
    ink: '#2B2118',
    sub: '#6A553B',
    accent: '#9C2B22',
    gold: '#A9792B',
    mount: '#5A4526',
    cloth: '#7A2E26',
    wall: '#8E2B22',
    label: '#F3E7C8',
    labelInk: '#2B2118',
  ),
  'dai': _CoverPalette(
    id: 'dai',
    base: '#2B4453',
    base2: '#1B2F3B',
    ink: '#EFE6D0',
    sub: '#C7BDA6',
    accent: '#C4473A',
    gold: '#DCBA72',
    mount: '#16252E',
    cloth: '#1B2E3A',
    wall: '#A63A2E',
    label: '#E9E1CC',
    labelInk: '#1E2A31',
  ),
  'zhu': _CoverPalette(
    id: 'zhu',
    base: '#8B2A21',
    base2: '#6B1C16',
    ink: '#F7E9CC',
    sub: '#EBCFA6',
    accent: '#E7C067',
    gold: '#E7C067',
    mount: '#4E1510',
    cloth: '#5C1B16',
    wall: '#8B2A21',
    label: '#F1E0BE',
    labelInk: '#6B1C16',
  ),
  'mo': _CoverPalette(
    id: 'mo',
    base: '#1E1B19',
    base2: '#121110',
    ink: '#EDE4CF',
    sub: '#B9AE9B',
    accent: '#B7402F',
    gold: '#C9A65C',
    mount: '#0F0E0D',
    cloth: '#191817',
    wall: '#7E261E',
    label: '#E8DFC8',
    labelInk: '#1E1B19',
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
