import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_android/core/engine/book_metadata.dart';
import 'package:jingshuge_android/core/engine/book_probe.dart';
import 'package:jingshuge_android/features/home/home_page.dart';

import 'support/fakes.dart';

final List<int> _validPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAEUlEQVR4nGNwaDjwH4QZYAwAVPQJ/Q4itk8AAAAASUVORK5CYII=',
);

Future<void> _pumpFrames(WidgetTester tester, [int milliseconds = 500]) async {
  for (var elapsed = 0; elapsed < milliseconds; elapsed += 16) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Future<void> _settleArrival(WidgetTester tester) async {
  for (var i = 0; i < 200; i++) {
    if (find.byKey(const ValueKey('book-arrival')).evaluate().isEmpty) break;
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.pumpAndSettle();
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  expect(finder.evaluate(), isNotEmpty, reason: '控件不存在: $finder');
  final target = finder.last;
  if (find
      .ancestor(of: target, matching: find.byType(Scrollable))
      .evaluate()
      .isNotEmpty) {
    await tester.ensureVisible(target);
    await _pumpFrames(tester, 150);
  }
  await tester.tap(target);
  await _pumpFrames(tester);
}

Future<void> _scrollAndTapText(WidgetTester tester, String label) async {
  for (var i = 0; i < 12 && find.text(label).evaluate().isEmpty; i++) {
    final scrollables = find.byType(Scrollable);
    if (scrollables.evaluate().isEmpty) break;
    await tester.drag(scrollables.last, const Offset(0, -240));
    await _pumpFrames(tester, 120);
  }
  await _tapVisible(tester, find.text(label));
}

String _editableText(WidgetTester tester, String fieldKey) {
  final editable = find.descendant(
    of: find.byKey(ValueKey(fieldKey)),
    matching: find.byType(EditableText),
  );
  expect(editable, findsWidgets, reason: '找不到输入框: $fieldKey');
  return tester.widget<EditableText>(editable.first).controller.text;
}

class _SwitchingEngine extends FakeEngine {
  _SwitchingEngine({required this.txtProbe, required this.epubProbe});

  final BookProbeResult txtProbe;
  final BookProbeResult epubProbe;

  @override
  Future<BookProbeResult> probeBook({
    required String name,
    required String path,
  }) async {
    final p = path.endsWith('.epub') ? epubProbe : txtProbe;
    return p.withPath(path);
  }
}

BookProbeResult _epubProbe() => BookProbeResult(
  name: '合成原书.epub',
  path: 'cache/original.epub',
  fingerprint: 'epub-probe-fp',
  sourceFormat: 'epub',
  encoding: 'EPUB',
  inputBytes: 4096,
  lineCount: 30,
  volumeCount: 1,
  chapterCount: 2,
  candidateCount: 2,
  volumes: const [],
  suggestedTitle: '原书题名',
  suggestedAuthor: '原作者',
  metadata: const BookMetadataInput(
    translator: '原译者',
    publisher: '原出版社',
    isbn: '9787115428028',
    language: 'zh-TW',
    subjects: <String>['原主题'],
    description: '原简介正文',
  ),
  coverBytes: _validPng,
);

void main() {
  testWidgets(
    'Android simple mode inherits EPUB cover and metadata on export',
    (tester) async {
      tester.view.physicalSize = const Size(480, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final engine = FakeEngine(probeResult: _epubProbe());
      await tester.pumpWidget(
        MaterialApp(
          home: HomePage(
            platform: FakePlatform(),
            engine: engine,
            simpleMode: true,
            onSimpleModeChanged: (_) {},
            pickBook: () async =>
                XFile('cache/original.epub', name: '合成原书.epub'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await _tapVisible(tester, find.byKey(const ValueKey('simple-pick-book')));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('book-arrival')), findsNothing);

      expect(find.byKey(const ValueKey('simple-source-cover')), findsOneWidget);
      expect(find.textContaining('默认沿用原书封面'), findsOneWidget);

      final simpleList = find.byKey(const ValueKey('simple-workspace'));
      for (var i = 0; i < 6; i++) {
        if (find
            .byKey(const ValueKey('simple-export-button'))
            .evaluate()
            .isNotEmpty) {
          break;
        }
        await tester.drag(simpleList, const Offset(0, -1400));
        await tester.pumpAndSettle();
      }
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('simple-export-button')),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await _pumpFrames(tester, 400);

      expect(engine.lastRequest, isNotNull);
      expect(
        engine.lastRequest!.options.coverPng,
        isNull,
        reason: '简单模式不得用模板封面顶掉原书封面',
      );
      expect(engine.lastRequest!.options.layout.mergeLines, isFalse);
      expect(engine.lastRequest!.options.metadata.translator, '原译者');
      expect(engine.lastRequest!.options.metadata.publisher, '原出版社');
      expect(engine.lastRequest!.options.metadata.isbn, '9787115428028');
      expect(engine.lastRequest!.options.metadata.language, 'zh-TW');
    },
  );

  testWidgets(
    'Android workbench prefills EPUB metadata, resets mergeLines for EPUB and allows override',
    (tester) async {
      tester.view.physicalSize = const Size(480, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final txtProbe = const BookProbeResult(
        name: '前一本.txt',
        path: 'cache/prev.txt',
        fingerprint: 'txt-fp',
        sourceFormat: 'txt',
        encoding: 'UTF-8',
        inputBytes: 100,
        lineCount: 20,
        volumeCount: 1,
        chapterCount: 1,
        candidateCount: 1,
        volumes: [],
      );
      final engine = _SwitchingEngine(
        txtProbe: txtProbe,
        epubProbe: _epubProbe(),
      );
      var pickCount = 0;
      Future<XFile?> pick() async {
        pickCount++;
        return pickCount == 1
            ? XFile('cache/prev.txt', name: '前一本.txt')
            : XFile('cache/original.epub', name: '合成原书.epub');
      }

      await tester.pumpWidget(
        MaterialApp(
          home: HomePage(
            platform: FakePlatform(),
            engine: engine,
            pickBook: pick,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await _scrollAndTapText(tester, '选择书稿');
      await _settleArrival(tester);
      await _pumpFrames(tester, 300);

      // 在 TXT 上手动开启跨段合并，验证换 EPUB 后默认恢复为 false。
      await _tapVisible(tester, find.byKey(const ValueKey('workflow-dock-3')));
      await _pumpFrames(tester, 400);
      final mergeSwitch = find.widgetWithText(SwitchListTile, '合并连续行成段');
      expect(mergeSwitch, findsOneWidget);
      await _tapVisible(tester, mergeSwitch);
      expect(tester.widget<SwitchListTile>(mergeSwitch).value, isTrue);

      // 换入 EPUB 原书。
      await _tapVisible(tester, find.byKey(const ValueKey('workflow-dock-0')));
      await _pumpFrames(tester, 300);
      await _scrollAndTapText(tester, '更换书稿');
      await _settleArrival(tester);
      await _pumpFrames(tester, 500);

      await _tapVisible(tester, find.byKey(const ValueKey('workflow-dock-2')));
      await _pumpFrames(tester, 400);

      // 展开书目信息模块（若尚未展开）。
      if (find
          .byKey(const ValueKey('metadata-translator-field'))
          .evaluate()
          .isEmpty) {
        await _scrollAndTapText(tester, '书目信息');
      }
      await _pumpFrames(tester, 200);

      expect(_editableText(tester, 'metadata-translator-field'), '原译者');
      expect(_editableText(tester, 'metadata-publisher-field'), '原出版社');
      expect(_editableText(tester, 'metadata-isbn-field'), '9787115428028');
      expect(_editableText(tester, 'metadata-language-field'), 'zh-TW');
      expect(_editableText(tester, 'metadata-subjects-field'), '原主题');
      expect(_editableText(tester, 'metadata-description-field'), '原简介正文');

      // 封面模块默认展示原书封面。
      final coverModule = find.byKey(const ValueKey('module-book-cover'));
      if (find.byKey(const ValueKey('source-cover-image')).evaluate().isEmpty &&
          coverModule.evaluate().isNotEmpty) {
        final header = find.descendant(
          of: coverModule,
          matching: find.text('封面'),
        );
        if (header.evaluate().isNotEmpty) {
          await _tapVisible(tester, header.first);
        }
      }
      await _pumpFrames(tester, 200);
      expect(find.byKey(const ValueKey('source-cover-image')), findsOneWidget);
      expect(find.textContaining('原书封面'), findsWidgets);

      // 排版页确认 mergeLines 已被恢复为 false。
      await _tapVisible(tester, find.byKey(const ValueKey('workflow-dock-3')));
      await _pumpFrames(tester, 400);
      expect(
        tester
            .widget<SwitchListTile>(
              find.widgetWithText(SwitchListTile, '合并连续行成段'),
            )
            .value,
        isFalse,
        reason: '导入 EPUB 后应默认关闭跨段合并（mergeLines=false）',
      );

      // 在导出前把译者改为用户指定值，验证用户自选字段优先。
      await _tapVisible(tester, find.byKey(const ValueKey('workflow-dock-2')));
      await _pumpFrames(tester, 400);
      if (find
          .byKey(const ValueKey('metadata-translator-field'))
          .evaluate()
          .isEmpty) {
        await _tapVisible(tester, find.text('书目信息'));
      }
      final translatorEditable = find.descendant(
        of: find.byKey(const ValueKey('metadata-translator-field')),
        matching: find.byType(EditableText),
      );
      await tester.ensureVisible(translatorEditable.first);
      await _pumpFrames(tester, 150);
      await tester.enterText(translatorEditable.first, '用户改的译者');
      await _pumpFrames(tester, 200);

      await _tapVisible(tester, find.byKey(const ValueKey('workflow-dock-4')));
      await _pumpFrames(tester, 400);
      await _scrollAndTapText(tester, '导出 EPUB 并打开应用');
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await _pumpFrames(tester, 500);

      expect(engine.lastRequest, isNotNull, reason: '导出应成功调用引擎');
      expect(
        engine.lastRequest!.options.coverPng,
        isNull,
        reason: '未自选封面时由引擎继承原书封面',
      );
      expect(
        engine.lastRequest!.options.metadata.translator,
        '用户改的译者',
        reason: '用户修改字段优先于继承',
      );
      expect(engine.lastRequest!.options.metadata.publisher, '原出版社');
      expect(engine.lastRequest!.options.metadata.isbn, '9787115428028');
      expect(engine.lastRequest!.options.metadata.language, 'zh-TW');
      expect(engine.lastRequest!.options.layout.mergeLines, isFalse);
    },
  );
}
