import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_android/core/engine/cover_image.dart';
import 'package:jingshuge_android/core/engine/cover_template.dart';
import 'package:jingshuge_android/features/home/cover_controller.dart';

CoverImage _cover(String name) => CoverImage(
  name: name,
  bytes: Uint8List.fromList(const [137, 80, 78, 71]),
  width: 600,
  height: 800,
);

void main() {
  test('the first cover is the default city illustration', () {
    final controller = CoverController();
    addTearDown(controller.dispose);
    expect(controller.template.styleKey, coverTemplateStyles.keys.first);
    expect(coverTemplateStyles[controller.template.styleKey], '巷口烟火');
  });

  test('keeps the picked cover', () async {
    final controller = CoverController(picker: () async => _cover('封面.png'));
    addTearDown(controller.dispose);

    await controller.pick();

    expect(controller.cover?.name, '封面.png');
    expect(controller.error, isNull);
    expect(controller.picking, isFalse);
  });

  test('cancelled picker keeps the previous cover', () async {
    var calls = 0;
    final controller = CoverController(
      picker: () async => calls++ == 0 ? _cover('甲.png') : null,
    );
    addTearDown(controller.dispose);

    await controller.pick();
    await controller.pick();

    expect(controller.cover?.name, '甲.png');
  });

  test('cover failures become reader-facing messages', () async {
    final controller = CoverController(
      picker: () async => throw const CoverPickFailure('封面图片过大。'),
    );
    addTearDown(controller.dispose);

    await controller.pick();

    expect(controller.cover, isNull);
    expect(controller.error, '封面图片过大。');
  });

  test('clear drops the cover', () async {
    final controller = CoverController(picker: () async => _cover('乙.png'));
    addTearDown(controller.dispose);

    await controller.pick();
    controller.clear();

    expect(controller.cover, isNull);
  });

  test(
    'renders a template cover with the selected style and palette',
    () async {
      String? style;
      String? palette;
      final controller = CoverController(
        templateRenderer:
            ({
              required String title,
              required String author,
              required String styleKey,
              required String paletteKey,
            }) async {
              style = styleKey;
              palette = paletteKey;
              return Uint8List.fromList(const [137, 80, 78, 71]);
            },
      );
      addTearDown(controller.dispose);

      controller.selectTemplate(
        const CoverTemplate(styleKey: 'jian', paletteKey: 'zhu'),
      );
      await controller.generateFromTemplate(title: ' 样书 ', author: '测试作者');

      expect(style, 'jian');
      expect(palette, 'zhu');
      expect(controller.cover?.name, '样书-封面.png');
      expect(controller.cover?.width, 900);
      expect(controller.error, isNull);
    },
  );

  test(
    'all six illustrations generate offline through the Android controller',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final controller = CoverController();
      addTearDown(controller.dispose);
      for (final key in [
        'horizon',
        'scroll',
        'bind',
        'jian',
        'gong',
        'shuimo',
      ]) {
        controller.clear();
        controller.selectTemplate(
          CoverTemplate(styleKey: key, paletteKey: 'dai'),
        );
        await controller.generateFromTemplate(
          title: '当城市的最后一盏灯亮起时 2088',
          author: '',
        );
        expect(controller.error, isNull, reason: key);
        final header = ByteData.sublistView(controller.cover!.bytes);
        expect(header.getUint32(0), 0x89504e47);
        expect(header.getUint32(16), 900);
        expect(header.getUint32(20), 1200);
      }
    },
  );

  test('template generation needs a title', () async {
    final controller = CoverController(
      templateRenderer: ({
        required String title,
        required String author,
        required String styleKey,
        required String paletteKey,
      }) async => Uint8List(0),
    );
    addTearDown(controller.dispose);

    await controller.generateFromTemplate(title: '   ', author: '');

    expect(controller.cover, isNull);
    expect(controller.error, contains('请先填写书名'));
  });
}
