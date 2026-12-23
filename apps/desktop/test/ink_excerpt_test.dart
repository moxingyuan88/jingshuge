import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_cover_art/ink_excerpt.dart';

void main() {
  test('only consecutive whole clauses survive; at most three', () {
    expect(
      inkExcerpt('第一章 雾起\n版权归属作者。\n风吹过小桥，灯影落江面。远山渐隐，白帆入梦。'),
      '风吹过小桥\n灯影落江面\n远山渐隐',
    );
    expect(inkExcerpt('夜色如墨，呀，云开月明。潮声渐远。'), '云开月明\n潮声渐远');
    expect(inkExcerpt('月下飞花。\n潮声渐远。'), '月下飞花');
    expect(inkExcerpt('“江上月色正好。”'), '江上月色正好');
    expect(inkExcerpt('山高，岸远。今朝归来时漫天花雨未停。过客123人。'), isNull);
  });

  test('ignore front matter, markup and incomplete samples', () {
    expect(
      inkExcerpt('作者：合成样例。\n第一百章。\n欢迎关注公众号。\n<p>云开月明。</p>\n没有句末标点'),
      isNull,
    );
    expect(inkExcerpt(''), isNull);
  });

  late Directory temp;
  late File file;
  group('read selected TXT', () {
    setUp(() async {
      temp = await Directory.systemTemp.createTemp('ink-test-');
      file = File('${temp.path}${Platform.pathSeparator}sample.txt');
    });
    tearDown(() async {
      await temp.delete(recursive: true);
    });

    test(
      'UTF-8 sample can end inside a character and never reaches later text',
      () async {
        await file.writeAsBytes(utf8.encode('云开月明。${'风' * 6000}\n海上风平，渔舟晚归。'));
        expect(await readInkExcerpt(file.path), '云开月明');
      },
    );

    test('both UTF-16 BOMs', () async {
      const source = '\uFEFF光落长街，灯火如星。';
      for (final endian in [Endian.big, Endian.little]) {
        final data = ByteData(source.length * 2);
        for (var i = 0; i < source.length; i++) {
          data.setUint16(i * 2, source.codeUnitAt(i), endian);
        }
        await file.writeAsBytes(data.buffer.asUint8List());
        expect(await readInkExcerpt(file.path), '光落长街\n灯火如星');
      }
    });

    test(
      'missing or undecodable files and external paths are ignored',
      () async {
        expect(await readInkExcerpt(file.path), isNull);
        await file.writeAsBytes([0xff, 0xee, 0xdd]);
        expect(await readInkExcerpt(file.path), isNull);
        expect(
          await readInkExcerpt('https://example.invalid/book.txt'),
          isNull,
        );
      },
    );
  });
}
