const deskCoverStyles = <String, String>{
  'horizon': '山河远照',
  'scroll': '立轴画卷',
  'bind': '线装题签',
  'jian': '素笺朱栏',
  'qinglv': '青绿山水',
  'gong': '朱墙鎏金',
  'shuimo': '水墨寒江',
  'bamboo': '月下风竹',
};

const deskCoverPalettes = <String, String>{
  'xuan': '宣纸',
  'silk': '绢金',
  'dai': '黛青',
  'zhu': '朱砂',
  'mo': '墨黑',
};

/// Keys persisted by earlier 2.0 previews map onto the 1.1.9 cover keys.
const _coverStyleAliases = <String, String>{
  'label': 'bind',
  'ruled': 'jian',
  'mountain': 'qinglv',
  'gold': 'gong',
  'ink': 'shuimo',
};

const _coverPaletteAliases = <String, String>{'jin': 'silk'};

String normalizeDeskCoverStyle(Object? value, {String fallback = 'scroll'}) {
  if (value is! String) return fallback;
  if (deskCoverStyles.containsKey(value)) return value;
  return _coverStyleAliases[value] ?? fallback;
}

String normalizeDeskCoverPalette(Object? value) {
  if (value is! String) return 'xuan';
  if (deskCoverPalettes.containsKey(value)) return value;
  return _coverPaletteAliases[value] ?? 'xuan';
}
