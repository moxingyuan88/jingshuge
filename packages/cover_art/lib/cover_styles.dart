const defaultCoverStyle = 'bind';

// Keep persisted keys stable when replacing the illustrations.
const deskCoverStyles = <String, String>{
  'bind': '巷口烟火',
  'jian': '雨夜长街',
  'horizon': '花间比翼',
  'scroll': '荷塘佳人',
  'gong': '星海远航',
  'shuimo': '霓光矩阵',
  'qinglv': '青绿山水',
  'bamboo': '月下风竹',
};

const deskCoverPalettes = <String, String>{
  'xuan': '宣纸',
  'silk': '杏暖',
  'dai': '天青',
  'zhu': '桃夭',
  'mo': '藤雾',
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

String normalizeDeskCoverStyle(Object? value) {
  if (value is! String) return defaultCoverStyle;
  if (deskCoverStyles.containsKey(value)) return value;
  return _coverStyleAliases[value] ?? defaultCoverStyle;
}

String normalizeDeskCoverPalette(Object? value) {
  if (value is! String) return 'xuan';
  if (deskCoverPalettes.containsKey(value)) return value;
  return _coverPaletteAliases[value] ?? 'xuan';
}
