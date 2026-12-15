import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_desktop/main.dart';
import 'package:jingshuge_desktop/workspace/book_inspection.dart';
import 'package:jingshuge_desktop/workspace/book_inspection_panel.dart';

const _firstReport = BookInspection(
  encoding: 'UTF-8',
  inputBytes: 1240,
  characterCount: 400,
  lineCount: 80,
  strictCandidateCount: 12,
  looseOnlyCandidateCount: 3,
  previewTruncated: true,
  candidates: <HeadingCandidatePreview>[
    HeadingCandidatePreview(
      lineNumber: 4,
      title: '山雨初晴',
      number: 1,
      kindLabel: '编号标题',
      ruleLabel: '中文章节单位',
      isStrict: true,
    ),
    HeadingCandidatePreview(
      lineNumber: 40,
      title: '灯下归人',
      number: 2,
      kindLabel: '编号标题',
      ruleLabel: '中文数字加分隔符',
      isStrict: false,
    ),
  ],
);

const _secondReport = BookInspection(
  encoding: 'GB18030',
  inputBytes: 2048,
  characterCount: 800,
  lineCount: 160,
  strictCandidateCount: 20,
  looseOnlyCandidateCount: 0,
  previewTruncated: false,
  candidates: <HeadingCandidatePreview>[
    HeadingCandidatePreview(
      lineNumber: 6,
      title: '松风入墨',
      number: 1,
      kindLabel: '编号标题',
      ruleLabel: '中文章节单位',
      isStrict: true,
    ),
  ],
);

const _nulReport = BookInspection(
  encoding: 'UTF-8',
  inputBytes: 1752,
  characterCount: 912,
  nulCharacterCount: 512,
  lineCount: 80,
  strictCandidateCount: 0,
  looseOnlyCandidateCount: 0,
  previewTruncated: false,
  candidates: <HeadingCandidatePreview>[],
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
  final choose = find.text('选择书籍文件');
  await tester.ensureVisible(choose);
  await tester.tap(choose);
  await tester.pump();
}

Future<void> _showInspection(WidgetTester tester) async {
  await tester.ensureVisible(find.byType(BookInspectionPanel).last);
  await tester.pump();
}

void main() {
  testWidgets('shows real candidate statistics and a bounded preview', (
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
    expect(find.text('正在本机检查书稿，可随时更换文件。'), findsOneWidget);
    expect(find.text('更换书稿'), findsOneWidget);

    result.complete(_firstReport);
    await tester.pumpAndSettle();
    await _showInspection(tester);

    expect(find.text('UTF-8'), findsOneWidget);
    expect(find.text('400'), findsOneWidget);
    expect(find.text('80'), findsOneWidget);
    expect(find.text('严格候选'), findsOneWidget);
    expect(find.text('宽松补充候选'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(BookInspectionPanel),
        matching: find.text('3'),
      ),
      findsOneWidget,
    );
    expect(find.text('预览前 2 条候选'), findsOneWidget);
    expect(find.text('第 4 行'), findsOneWidget);
    expect(find.text('山雨初晴'), findsOneWidget);
    expect(find.textContaining('数量不能代表实际章节数'), findsOneWidget);
    expect(_firstReport.nulCharacterCount, 0);
    expect(find.textContaining('空字符'), findsNothing);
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
            inspectionService: (_) async => _nulReport,
          ),
        );

        await _chooseBook(tester);
        await tester.pumpAndSettle();
        await _showInspection(tester);

        expect(
          find.text('发现 512 个空字符，已计入字符数。原文未改写，请核查编码或是否混入控制字符。'),
          findsOneWidget,
        );
        expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
        expect(find.text('912'), findsOneWidget);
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
    await _showInspection(tester);

    expect(find.text('书稿编码无法读取，请换一份 TXT。'), findsOneWidget);
    expect(find.text('检测未完成'), findsOneWidget);
    expect(find.text('候选检测完成'), findsNothing);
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
    await tester.ensureVisible(find.text('更换书稿'));
    await tester.tap(find.text('更换书稿'));
    await tester.pump();

    secondResult.complete(_secondReport);
    await tester.pumpAndSettle();
    firstResult.complete(_firstReport);
    await tester.pumpAndSettle();
    await _showInspection(tester);

    expect(find.text('松风入墨'), findsOneWidget);
    expect(find.text('山雨初晴'), findsNothing);
    expect(find.text('GB18030'), findsOneWidget);
    expect(find.text('新稿.txt'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps candidate diagnostics usable in a narrow window', (
    tester,
  ) async {
    _setWindow(tester, narrow: true);
    await tester.pumpWidget(
      JingShuGeApp(
        engineConnected: true,
        bookPicker: () async => _syntheticBook('窄窗.txt'),
        inspectionService: (_) async => _firstReport,
      ),
    );

    await _chooseBook(tester);
    await tester.pumpAndSettle();
    await _showInspection(tester);

    expect(find.text('山雨初晴'), findsOneWidget);
    expect(find.text('宽松补充候选'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final extension in ['epub', 'DOCX']) {
    testWidgets('routes $extension to the service and enables review', (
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
            return _firstReport;
          },
        ),
      );

      await _chooseBook(tester);
      await tester.pumpAndSettle();
      expect(inspected, file.path);
      expect(find.text(file.name), findsOneWidget);
      expect(find.text('山雨初晴'), findsOneWidget);
      expect(find.text('清理与导出').hitTestable(), findsOneWidget);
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
    await _showInspection(tester);

    expect(find.text('Rust 引擎尚未连接，书稿解析暂不可用。'), findsOneWidget);
    expect(find.text('更换书稿'), findsOneWidget);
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
    result.complete(_firstReport);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });
}
