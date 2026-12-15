import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_desktop/src/rust/api.dart' as api;
import 'package:jingshuge_desktop/workspace/desk_theme.dart';
import 'package:jingshuge_desktop/workspace/review_flow.dart';
import 'package:material_ui/material_ui.dart';

class _Fake {
  int total = 3;
  bool cancel = false;
  bool collision = false;
  bool long = false;
  bool failReview = false;
  int saves = 0;
  String? destination;
  String? name;
  List<api.ReviewEdit> lastEdits = [];
  List<api.ReviewEdit> lastManualEdits = [];
  List<int> lastJoins = [];
  List<String> protected = [];
  final offsets = <int>[];
  Future<api.ReviewPage> load({
    required String path,
    required String fingerprint,
    required List<String> allowlist,
    required int offset,
  }) async {
    expect(fingerprint, 'fixed-hash');
    if (failReview) throw '书稿已变化';
    offsets.add(offset);
    protected = allowlist;
    final n = allowlist.isEmpty ? total : 0;
    return api.ReviewPage(
      total: n,
      offset: offset,
      rows: [
        for (var i = offset; i < n && i < offset + 128; i++)
          api.ReviewRow(
            line: 10 + i,
            reason: i == 0 ? '独立分隔线' : '段尾推广水印',
            deleteLine: i == 0,
            original: long ? '在远方等候。' * 200 : '原文第${i + 10}行',
            replacement: i == 0 ? '' : '保留的正文$i',
          ),
      ],
    );
  }

  Future<api.BodyLine> previewBodyLine({
    required String path,
    required String fingerprint,
    required List<String> allowlist,
    required int line,
  }) async {
    expect(path, r'C:\示例\合成.txt');
    expect(fingerprint, 'fixed-hash');
    if (line == 11) return api.BodyLine(original: '原稿正文11', next: '原稿正文12');
    return api.BodyLine(original: '原稿正文$line', next: '原稿正文${line + 1}');
  }

  Future<api.ExportReceipt> write({
    required String path,
    required String fingerprint,
    required String output,
    required String title,
    required List<String> allowlist,
    required List<api.ReviewEdit> edits,
    required List<api.ReviewEdit> manualEdits,
    required List<int> joins,
  }) async {
    if (collision) throw '目标文件已存在，请另选文件名。';
    expect(fingerprint, 'fixed-hash');
    expect(path, r'C:\示例\合成.txt');
    saves++;
    destination = output;
    lastEdits = edits;
    lastManualEdits = manualEdits;
    lastJoins = joins;
    name = title;
    return api.ExportReceipt(
      outputBytes: 432,
      applied: edits.length + manualEdits.length + joins.length,
      volumes: 2,
      chapters: 6,
      sourceHash: 'fixed-hash',
      outputHash: 'new',
    );
  }

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(1280, 720),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: DeskTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => unawaited(
                showDialog<void>(
                  context: context,
                  builder: (_) => ReviewFlow(
                    path: r'C:\示例\合成.txt',
                    fingerprint: 'fixed-hash',
                    load: load,
                    preview: previewBodyLine,
                    write: write,
                    pick: (name, ext) async => cancel ? null : '新稿.$ext',
                  ),
                ),
              ),
              child: const Text('复核'),
            ),
          ),
        ),
      ),
    );
    await tap(tester, '复核');
  }
}

Future<void> tap(WidgetTester tester, String text) async {
  await tester.tap(find.text(text).last);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

Future<void> icon(WidgetTester tester, String tip) async {
  await tester.tap(find.byTooltip(tip).last);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

void main() {
  final revision = find.byKey(const ValueKey('revision'));
  String currentText(WidgetTester tester) =>
      tester.widget<TextField>(revision).controller!.text;

  testWidgets('a short book name leaves the close button at the far right', (
    tester,
  ) async {
    await _Fake().open(tester);
    final name = find.text('合成');
    final close = find.widgetWithIcon(IconButton, Icons.close_rounded);
    final heading = find.text('清理与导出');
    expect(tester.widget<Text>(name).textAlign, TextAlign.right);
    expect(tester.getRect(name).right, closeTo(tester.getRect(close).left, 1));
    expect(
      tester.getRect(close).right,
      closeTo(tester.view.physicalSize.width - tester.getRect(heading).left, 1),
    );
  });

  testWidgets('exactly 128 suggestions fit in one group', (tester) async {
    final fake = _Fake()..total = 128;
    await fake.open(tester);
    expect(find.text('上一组'), findsNothing);
    expect(find.text('下一组'), findsNothing);
    expect(find.text('1 / 128'), findsOneWidget);
    await tap(tester, '采纳本组');
    await tap(tester, '确认采纳本组');
    expect(find.text('已采纳 128 / 128 条'), findsOneWidget);
    expect(fake.offsets, [0]);
  });

  for (final size in const [Size(360, 600), Size(620, 490), Size(1280, 720)]) {
    testWidgets(
      'groups and single steps cross 128 ↔ 129 without losing choices at $size',
      (tester) async {
        final fake = _Fake()..total = 129;
        await fake.open(tester, size: size);
        expect(find.text('第 1 / 2 组'), findsOneWidget);
        expect(
          tester
              .widget<TextButton>(find.widgetWithText(TextButton, '上一组'))
              .onPressed,
          isNull,
        );
        await tap(tester, '采纳修订');
        await tap(tester, '下一组');
        expect(find.text('129 / 129'), findsOneWidget);
        expect(find.text('第 2 / 2 组'), findsOneWidget);
        expect(
          tester
              .widget<TextButton>(find.widgetWithText(TextButton, '下一组'))
              .onPressed,
          isNull,
        );
        await tester.enterText(revision, '第二组已确认');
        await tap(tester, '采纳修订');
        await icon(tester, '上一条');
        expect(find.text('128 / 129'), findsOneWidget);
        expect(find.text('原文第137行'), findsOneWidget);
        await tester.enterText(revision, '第一组末条');
        await tap(tester, '采纳修订');
        await icon(tester, '下一条');
        expect(find.text('129 / 129'), findsOneWidget);
        expect(currentText(tester), '第二组已确认');
        expect(find.text('已采纳'), findsOneWidget);
        await tap(tester, '上一组');
        expect(find.text('1 / 129'), findsOneWidget);
        expect(find.text('已采纳'), findsOneWidget);
        expect(fake.offsets, [0, 128, 0, 128, 0]);
        await tap(tester, '导出');
        await tap(tester, '选择位置并导出');
        expect(
          {for (final edit in fake.lastEdits) edit.line: edit.replacement},
          {10: '', 137: '第一组末条', 138: '第二组已确认'},
        );
      },
    );
  }

  testWidgets(
    'a draft can be resumed, approved on navigation, or reset to the last approval',
    (tester) async {
      final fake = _Fake()..total = 257;
      await fake.open(tester, size: const Size(360, 600));
      await tester.enterText(revision, '未完成草稿');
      await tap(tester, '下一组');
      expect(fake.offsets, [0]);
      expect(find.textContaining('尚未采纳'), findsOneWidget);
      await tap(tester, '继续编辑');
      expect(currentText(tester), '未完成草稿');
      await tap(tester, '下一组');
      await tap(tester, '采纳并继续');
      expect(find.text('129 / 257'), findsOneWidget);
      await tap(tester, '下一组');
      expect(find.text('257 / 257'), findsOneWidget);
      await tap(tester, '上一组');
      await tap(tester, '上一组');
      expect(currentText(tester), '未完成草稿');
      await tester.enterText(revision, '不想保留的第二稿');
      await icon(tester, '下一条');
      await tap(tester, '放弃修改');
      expect(find.text('2 / 257'), findsOneWidget);
      await icon(tester, '上一条');
      expect(currentText(tester), '未完成草稿');
      await tap(tester, '导出');
      await tap(tester, '选择位置并导出');
      expect(fake.lastEdits, [
        const api.ReviewEdit(line: 10, replacement: '未完成草稿'),
      ]);
    },
  );

  testWidgets(
    'manual preview queues replacement and join with accepted suggestions',
    (tester) async {
      final fake = _Fake();
      await fake.open(tester);
      await tester.tap(find.text('原文第10行'));
      await tester.pumpAndSettle();
      await tap(tester, '采纳修订');
      await tap(tester, '正文');
      await tester.enterText(find.byKey(const ValueKey('body-line')), '11');
      await tap(tester, '预览原文');
      await tester.pumpAndSettle();
      expect(find.text('指纹核对后的原文'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('body-replacement')),
        '改好的正文11',
      );
      await tap(tester, '加入修订');
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('body-line')), '13');
      await tap(tester, '预览原文');
      await tester.pumpAndSettle();
      await tap(tester, '与下一行接句');
      await tester.pumpAndSettle();
      expect(find.textContaining('第 13–14 行接句'), findsOneWidget);
      await tap(tester, '导出');
      await tap(tester, '选择位置并导出');
      expect(fake.lastEdits.single.line, 10);
      expect(fake.lastManualEdits.single.replacement, '改好的正文11');
      expect(fake.lastJoins, [13]);
    },
  );

  testWidgets(
    'editing is protected on selection, paging, bulk approval, tabs and exit',
    (tester) async {
      final fake = _Fake()..total = 129;
      await fake.open(tester);
      await tester.enterText(revision, '保留手工改写');
      await tap(tester, '第 11 行    段尾推广水印');
      await tap(tester, '继续编辑');
      await icon(tester, '清理建议下一页');
      await tap(tester, '继续编辑');
      await icon(tester, '关闭复核');
      expect(find.textContaining('尚未采纳'), findsOneWidget);
      await tap(tester, '继续复核');
      await tap(tester, '白名单');
      await tap(tester, '继续编辑');
      await tap(tester, '导出');
      await tap(tester, '继续编辑');
      expect(currentText(tester), '保留手工改写');
      await tap(tester, '采纳本组');
      await tap(tester, '采纳并继续');
      await tap(tester, '确认采纳本组');
      await tap(tester, '导出');
      await tap(tester, '选择位置并导出');
      expect(fake.lastEdits, hasLength(128));
      expect(
        fake.lastEdits.first,
        const api.ReviewEdit(line: 10, replacement: '保留手工改写'),
      );
    },
  );

  testWidgets(
    'failed group retrieval preserves the previous group and accepted changes',
    (tester) async {
      final fake = _Fake()..total = 129;
      await fake.open(tester);
      await tap(tester, '采纳修订');
      fake.failReview = true;
      await tap(tester, '下一组');
      expect(find.text('书稿已变化'), findsOneWidget);
      await tap(tester, '返回');
      expect(find.text('1 / 129'), findsOneWidget);
      expect(find.text('已采纳'), findsOneWidget);
      fake.failReview = false;
      await tap(tester, '下一组');
      expect(find.text('129 / 129'), findsOneWidget);
      await tap(tester, '上一组');
      expect(find.text('已采纳'), findsOneWidget);
    },
  );

  testWidgets(
    'retain by default, edit a suggestion, and explicitly confirm each change',
    (tester) async {
      final fake = _Fake();
      await fake.open(tester);
      expect(find.text('原文第10行'), findsOneWidget);
      await tap(tester, '采纳修订');
      await icon(tester, '下一条');
      await tester.enterText(find.byKey(const ValueKey('revision')), '手工修订');
      await tap(tester, '采纳修订');
      await icon(tester, '上一条');
      await tap(tester, '保留原文');
      await tap(tester, '导出');
      await tester.enterText(find.byType(TextField), '山河');
      await tap(tester, '选择位置并导出');
      expect(fake.destination, '新稿.epub');
      expect(fake.name, '山河');
      expect(fake.lastEdits, [
        const api.ReviewEdit(line: 11, replacement: '手工修订'),
      ]);
      expect(find.textContaining('已另存'), findsOneWidget);
      await tap(tester, '完成');
      expect(find.byType(ReviewFlow), findsNothing);
    },
  );

  testWidgets(
    'protection rechecks the manuscript and prompts before discarding edits',
    (tester) async {
      final fake = _Fake();
      await fake.open(tester);
      await tap(tester, '采纳修订');
      await tap(tester, '白名单');
      await tester.enterText(find.byType(TextField), '原文');
      await tap(tester, '应用白名单');
      expect(fake.protected, isEmpty);
      await tap(tester, '确认重新检查');
      expect(fake.protected, ['原文']);
      expect(find.textContaining('未发现'), findsOneWidget);
      await tap(tester, '前往导出');
      await tap(tester, 'TXT 文本');
      await tap(tester, '选择位置并导出');
      expect(fake.destination, '新稿.txt');
      expect(fake.lastEdits, isEmpty);
    },
  );

  testWidgets(
    'cancelling a destination and a collision never report a completed save',
    (tester) async {
      final fake = _Fake()..cancel = true;
      await fake.open(tester);
      await tap(tester, '导出');
      await tap(tester, '选择位置并导出');
      expect(fake.saves, 0);
      fake
        ..cancel = false
        ..collision = true;
      await tap(tester, '选择位置并导出');
      expect(find.textContaining('目标文件已存在'), findsOneWidget);
      expect(fake.saves, 0);
      await tap(tester, '返回');
      fake.collision = false;
      await tap(tester, '选择位置并导出');
      expect(fake.lastEdits, isEmpty);
      expect(fake.saves, 1);
    },
  );

  testWidgets(
    'bulk approval requires confirmation and protects prior revisions',
    (tester) async {
      final fake = _Fake();
      await fake.open(tester);
      await tester.enterText(find.byKey(const ValueKey('revision')), '留下这一行');
      await tap(tester, '采纳修订');
      await tap(tester, '采纳本组');
      await tap(tester, '确认采纳本组');
      await tap(tester, '导出');
      await tap(tester, '选择位置并导出');
      expect(fake.lastEdits, hasLength(3));
      expect(fake.lastEdits.first.replacement, '留下这一行');
    },
  );

  testWidgets(
    'close warns about unsaved approvals and stale sources can retry',
    (tester) async {
      final fake = _Fake()..failReview = true;
      await fake.open(tester);
      expect(find.text('书稿已变化'), findsOneWidget);
      fake.failReview = false;
      await tap(tester, '重新检查');
      await tap(tester, '采纳修订');
      await icon(tester, '关闭复核');
      await tap(tester, '继续复核');
      await icon(tester, '关闭复核');
      await tap(tester, '放弃并关闭');
      expect(find.byType(ReviewFlow), findsNothing);
      expect(fake.saves, 0);
    },
  );

  for (final size in [
    const Size(360, 600),
    const Size(620, 490),
    const Size(1280, 720),
  ]) {
    testWidgets('fixed review, long lines, words and export fit $size', (
      tester,
    ) async {
      final fake = _Fake()
        ..long = true
        ..total = 130;
      await fake.open(tester, size: size);
      expect(find.byType(SingleChildScrollView), findsNothing);
      expect(find.byType(ListView), findsNothing);
      await icon(tester, '原文下页');
      await tester.drag(find.byType(ReviewFlow), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(find.text('1 / 130'), findsOneWidget);
      await icon(tester, '下一条');
      await tap(tester, '白名单');
      await tester.enterText(find.byType(TextField), '保留这行');
      await tap(tester, '添加');
      await tap(tester, '导出');
      await tap(tester, 'TXT 文本');
      await tap(tester, '选择位置并导出');
      expect(fake.lastEdits, isEmpty);
    });
  }
}
