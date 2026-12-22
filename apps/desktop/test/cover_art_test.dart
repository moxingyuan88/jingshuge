import 'dart:io';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_cover_art/cover_art.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const output = String.fromEnvironment('COVER_SHEETS');
  setUpAll(() async {
    for (final (family, file) in [
      ('宋体', 'songti.otf'),
      ('楷体', 'kaiti.ttf'),
      ('黑体', 'heiti.otf'),
    ]) {
      await (FontLoader(
        '净书阁$family',
      )..addFont(rootBundle.load('assets/fonts/$file'))).load();
    }
  });
  test('cover choices match the illustrated collection', () {
    expect(deskCoverStyles.values, [
      '巷口烟火',
      '雨夜长街',
      '花间比翼',
      '荷塘佳人',
      '星海远航',
      '霓光矩阵',
      '青绿山水',
      '月下风竹',
    ]);
    expect(deskCoverPalettes.values, ['宣纸', '杏暖', '天青', '桃夭', '藤雾']);
  });
  for (final style in deskCoverStyles.keys) {
    test('cover $style renders all five palettes at export size', () async {
      final variants = <Uint8List>[];
      for (final palette in deskCoverPalettes.keys) {
        final png = await renderCoverPng(
          title: deskCoverStyles[style]!,
          author: '陆小满',
          styleKey: style,
          paletteKey: palette,
        );
        final header = ByteData.sublistView(png);
        expect(header.getUint32(0), 0x89504e47);
        expect(header.getUint32(16), 900);
        expect(header.getUint32(20), 1200);
        for (final previous in variants) {
          expect(listEquals(png, previous), isFalse);
        }
        variants.add(png);
        if (output.isNotEmpty) {
          final file = File('$output/$style-$palette.png');
          await file.parent.create(recursive: true);
          await file.writeAsBytes(png);
        }
      }
    });
  }
}
