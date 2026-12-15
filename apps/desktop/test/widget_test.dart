import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_desktop/main.dart';

void main() {
  testWidgets('shows the single-book desktop workspace', (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const JingShuGeApp());

    expect(find.text('去芜存菁，净字成书'), findsOneWidget);
    expect(find.text('选择书籍文件'), findsOneWidget);
    expect(find.textContaining('单本处理'), findsOneWidget);
    expect(find.textContaining('TXT、EPUB、DOCX'), findsOneWidget);
    expect(find.text('Hello World!'), findsNothing);
  });

  testWidgets('keeps the import workspace usable at a narrow width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(620, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const JingShuGeApp());

    expect(find.text('选择书籍文件'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps file selection usable after a picker error', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var attempts = 0;
    await tester.pumpWidget(
      JingShuGeApp(
        bookPicker: () async {
          attempts++;
          throw Exception('synthetic internal picker detail');
        },
      ),
    );
    await tester.tap(find.text('选择书籍文件'));
    await tester.pumpAndSettle();
    expect(find.text('打开文件时遇到问题，请稍后重试。'), findsOneWidget);
    expect(
      find.textContaining('synthetic internal picker detail'),
      findsNothing,
    );
    await tester.tap(find.text('选择书籍文件'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(tester.takeException(), isNull);
  });
}
