import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_desktop/main.dart';
import 'package:jingshuge_desktop/workspace/book_inspection.dart';
import 'package:material_ui/material_ui.dart';

const _outline = BookOutline(
  volumeCount: 1,
  chapterCount: 2,
  loose: false,
  repeatedHeaders: 0,
  recoveredNumbers: 0,
  volumes: <OutlineVolume>[
    OutlineVolume(
      name: '第一卷',
      startLine: 2,
      chapterCount: 2,
      chapters: <OutlineChapter>[
        OutlineChapter(
          index: 0,
          title: '山雨初晴',
          number: 1,
          startLine: 4,
          endLineInclusive: 40,
          characterCount: 200,
        ),
        OutlineChapter(
          index: 1,
          title: '灯下归人',
          number: 2,
          startLine: 41,
          endLineInclusive: 80,
          characterCount: 200,
        ),
      ],
    ),
  ],
);

BookInspection _report({
  String encoding = 'UTF-8',
  int lineCount = 80,
  int characterCount = 400,
  int nulCharacterCount = 0,
  String? suggestedTitle,
}) => BookInspection(
  encoding: encoding,
  inputBytes: 1240,
  characterCount: characterCount,
  nulCharacterCount: nulCharacterCount,
  lineCount: lineCount,
  strictCandidateCount: 2,
  looseOnlyCandidateCount: 0,
  previewTruncated: false,
  candidates: const <HeadingCandidatePreview>[],
  fingerprint: 'preview',
  suggestedTitle: suggestedTitle,
  outline: _outline,
);

XFile _syntheticBook(String name) =>
    XFile(<String>['synthetic', name].join(Platform.pathSeparator));

void _setWindow(WidgetTester tester, {bool narrow = false}) {
  tester.view.physicalSize = narrow
      ? const Size(620, 960)
      : const Size(1440, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _chooseBook(WidgetTester tester) async {
  final choose = find.byKey(const ValueKey('welcome-pick-button'));
  await tester.ensureVisible(choose);
  await tester.tap(choose);
  await tester.pump();
}

void main() {
  _numberingTests();
  testWidgets('shows the loading state and bounded inspection statistics', (
    tester,
  ) async {
    _setWindow(tester);
    final result = Completer<BookInspection>();
    String? inspectedPath;
    await tester.pumpWidget(
      JingShuGeApp(
        engineConnected: true,
        bookPicker: () async => _syntheticBook('山雨.txt'),
        inspectionService: (path) {
          inspectedPath = path;
          return result.future;
        },
      ),
    );

    await _chooseBook(tester);
    expect(inspectedPath, _syntheticBook('山雨.txt').path);
    expect(find.text('正在本机检查书稿…'), findsOneWidget);
    expect(find.text('更换书稿'), findsOneWidget);

    result.complete(_report());
    await tester.pumpAndSettle();

    expect(find.text('UTF-8'), findsOneWidget);
    expect(find.text('80'), findsOneWidget);
    expect(find.text('400字'), findsOneWidget);
    expect(find.text('检查完成，可以进入章节分卷。'), findsOneWidget);
    expect(find.textContaining('空字符'), findsNothing);
    expect(
      find.byKey(const ValueKey('workflow-step-2')).hitTestable(),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  for (final narrow in <bool>[false, true]) {
    testWidgets(
      'warns about retained NUL characters at ${narrow ? 'narrow' : 'desktop'} width',
      (tester) async {
        _setWindow(tester, narrow: narrow);
        await tester.pumpWidget(
          JingShuGeApp(
            engineConnected: true,
            bookPicker: () async => _syntheticBook('合成空字符.txt'),
            inspectionService: (_) async => _report(nulCharacterCount: 512),
          ),
        );

        await _chooseBook(tester);
        await tester.pumpAndSettle();

        expect(
          find.text('发现 512 个空字符，已计入字符数。原文未改写，请核查编码或是否混入控制字符。'),
          findsOneWidget,
        );
        expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('shows a service error without claiming a parsed book', (
    tester,
  ) async {
    _setWindow(tester);
    await tester.pumpWidget(
      JingShuGeApp(
        engineConnected: true,
        bookPicker: () async => _syntheticBook('不可读.txt'),
        inspectionService: (_) async =>
            throw const BookInspectionException('书稿编码无法读取，请换一份 TXT。'),
      ),
    );

    await _chooseBook(tester);
    await tester.pumpAndSettle();

    expect(find.text('书稿编码无法读取，请换一份 TXT。'), findsOneWidget);
    expect(find.text('尚不能进入后续步骤。'), findsOneWidget);
    expect(find.text('检查完成，可以进入章节分卷。'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ignores a previous book result after choosing a new book', (
    tester,
  ) async {
    _setWindow(tester);
    final firstResult = Completer<BookInspection>();
    final secondResult = Completer<BookInspection>();
    var picked = 0;
    await tester.pumpWidget(
      JingShuGeApp(
        engineConnected: true,
        bookPicker: () async =>
            _syntheticBook(picked++ == 0 ? '旧稿.txt' : '新稿.txt'),
        inspectionService: (path) =>
            path.endsWith('旧稿.txt') ? firstResult.future : secondResult.future,
      ),
    );

    await _chooseBook(tester);
    await tester.pump(const Duration(milliseconds: 300));
    // Ink overlay blocks child taps while reading; a native OS file drop still
    // arrives through DropTarget, just like a real desktop drag-and-drop.
    tester.widget<DropTarget>(find.byType(DropTarget).first).onDragDone!(
      DropDoneDetails(
        files: [
          DropItemFile(
            <String>['synthetic', '新稿.txt'].join(Platform.pathSeparator),
            name: '新稿.txt',
          ),
        ],
        localPosition: const Offset(300, 300),
        globalPosition: const Offset(300, 300),
      ),
    );
    await tester.pump();

    secondResult.complete(_report(encoding: 'GB18030', lineCount: 160));
    await tester.pumpAndSettle();
    firstResult.complete(_report(suggestedTitle: '不应出现的旧稿'));
    await tester.pumpAndSettle();

    expect(find.text('GB18030'), findsOneWidget);
    expect(find.text('160'), findsOneWidget);
    expect(find.text('新稿.txt'), findsOneWidget);
    expect(find.text('旧稿.txt'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final extension in ['epub', 'DOCX']) {
    testWidgets('routes $extension to the service and enables the next step', (
      tester,
    ) async {
      _setWindow(tester);
      final file = _syntheticBook('别集.$extension');
      String? inspected;
      await tester.pumpWidget(
        JingShuGeApp(
          engineConnected: true,
          bookPicker: () async => file,
          inspectionService: (path) async {
            inspected = path;
            return _report();
          },
        ),
      );

      await _chooseBook(tester);
      await tester.pumpAndSettle();
      expect(inspected, file.path);
      expect(find.text(file.name), findsOneWidget);
      expect(find.text('检查完成，可以进入章节分卷。'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('workflow-step-2')).hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('keeps the selected file usable when the engine is offline', (
    tester,
  ) async {
    _setWindow(tester);
    await tester.pumpWidget(
      JingShuGeApp(bookPicker: () async => _syntheticBook('离线.txt')),
    );

    await _chooseBook(tester);
    await tester.pumpAndSettle();

    expect(find.text('Rust 引擎尚未连接，书稿解析暂不可用。'), findsOneWidget);
    expect(find.text('更换书稿'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps drag-to-replace available after a book is loaded', (
    tester,
  ) async {
    _setWindow(tester);
    final paths = <String>[];
    final choices = <XFile>[
      _syntheticBook('初稿.txt'),
      _syntheticBook('再换稿.epub'),
    ];
    var pickerCalls = 0;
    await tester.pumpWidget(
      JingShuGeApp(
        engineConnected: true,
        bookPicker: () async => choices[pickerCalls++],
        inspectionService: (path) async {
          paths.add(path);
          return _report();
        },
      ),
    );

    await _chooseBook(tester);
    await tester.pumpAndSettle();
    expect(paths, [choices.first.path]);
    expect(find.byType(DropTarget), findsOneWidget);
    expect(find.text('把新书稿拖到这里更换'), findsOneWidget);

    final target = tester.widget<DropTarget>(find.byType(DropTarget));
    target.onDragEntered?.call(
      DropEventDetails(localPosition: Offset.zero, globalPosition: Offset.zero),
    );
    await tester.pump();
    expect(find.text('松开即可更换这本书'), findsWidgets);
    expect(find.text('松开鼠标后载入新书稿；原有选择不会改写源稿。'), findsOneWidget);

    final replacement = DropItemFile(r'C:\synthetic\新稿.txt');
    target.onDragDone?.call(
      DropDoneDetails(
        files: <DropItem>[replacement],
        localPosition: Offset.zero,
        globalPosition: Offset.zero,
      ),
    );
    await tester.pumpAndSettle();

    expect(paths, [choices.first.path, replacement.path]);
    expect(find.text('新稿.txt'), findsOneWidget);
    expect(find.text('把新书稿拖到这里更换'), findsOneWidget);
    expect(find.text('松开即可更换这本书'), findsNothing);
    expect(pickerCalls, 1);

    await tester.tap(find.text('把新书稿拖到这里更换'));
    await tester.pumpAndSettle();
    expect(pickerCalls, 2);
    expect(paths, [choices.first.path, replacement.path, choices.last.path]);
    expect(find.text('再换稿.epub'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ignores completion after the workspace is disposed', (
    tester,
  ) async {
    _setWindow(tester);
    final result = Completer<BookInspection>();
    await tester.pumpWidget(
      JingShuGeApp(
        engineConnected: true,
        bookPicker: () async => _syntheticBook('待处理.txt'),
        inspectionService: (_) => result.future,
      ),
    );

    await _chooseBook(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    result.complete(_report());
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });
}

OutlineChapter _numbered(int number) => OutlineChapter(
  title: '第$number章',
  number: number,
  startLine: 1,
  endLineInclusive: 2,
);

void _numberingTests() {
  test('章号体检统计缺章号与重复章号', () {
    final outline = BookOutline(
      volumeCount: 2,
      chapterCount: 5,
      loose: false,
      repeatedHeaders: 0,
      recoveredNumbers: 0,
      volumes: <OutlineVolume>[
        OutlineVolume(
          name: '第一卷',
          startLine: 1,
          chapterCount: 3,
          chapters: <OutlineChapter>[_numbered(1), _numbered(2), _numbered(5)],
        ),
        OutlineVolume(
          name: '第二卷',
          startLine: 9,
          chapterCount: 2,
          chapters: <OutlineChapter>[_numbered(1), _numbered(1)],
        ),
      ],
    );
    final numbering = outline.numbering;
    expect(numbering.missing, 2, reason: '第 3、4 章缺失');
    expect(numbering.duplicates, 1, reason: '第二卷重复第 1 章');
    expect(numbering.isEmpty, isFalse);
  });

  test('没有编号的书不算异常', () {
    const outline = BookOutline(
      volumeCount: 1,
      chapterCount: 1,
      loose: false,
      repeatedHeaders: 0,
      recoveredNumbers: 0,
      volumes: <OutlineVolume>[
        OutlineVolume(
          name: '',
          startLine: 1,
          chapterCount: 1,
          chapters: <OutlineChapter>[
            OutlineChapter(
              title: '楔子',
              number: null,
              startLine: 1,
              endLineInclusive: 3,
            ),
          ],
        ),
      ],
    );
    expect(outline.numbering.isEmpty, isTrue);
  });
}
