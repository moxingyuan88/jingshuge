import 'package:jingshuge_cover_art/reader_preview_body.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:jingshuge_cover_art/review_issue_navigation.dart';

import 'package:flutter/services.dart' show LogicalKeyboardKey, TextInputAction;
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_cover_art/workflow_module.dart';
import 'package:jingshuge_desktop/src/rust/api.dart' as api;
import 'package:jingshuge_desktop/workspace/book_inspection.dart';
import 'package:jingshuge_desktop/workspace/desk_theme.dart';
import 'package:jingshuge_desktop/workspace/desktop_data.dart';
import 'package:jingshuge_desktop/workspace/review_flow.dart';
import 'package:material_ui/material_ui.dart';
import 'package:jingshuge_cover_art/choice_controls.dart';
import 'package:jingshuge_cover_art/review_hit_text.dart';
import 'package:jingshuge_cleanup_review/cleanup_review.dart';
import 'package:jingshuge_cover_art/review_category_badge.dart';

String _destination(String base, String ext) =>
    '${r'C:\示例'}${Platform.pathSeparator}$base.$ext';

const _previewInspection = BookInspection(
  encoding: 'UTF-8',
  inputBytes: 6000,
  characterCount: 2400,
  lineCount: 150,
  strictCandidateCount: 2,
  looseOnlyCandidateCount: 0,
  previewTruncated: false,
  candidates: <HeadingCandidatePreview>[],
  fingerprint: 'preview',
  outline: BookOutline(
    volumeCount: 1,
    chapterCount: 2,
    loose: false,
    repeatedHeaders: 0,
    recoveredNumbers: 0,
    volumes: <OutlineVolume>[
      OutlineVolume(
        name: '第一卷　合成',
        startLine: 1,
        chapterCount: 2,
        chapters: <OutlineChapter>[
          OutlineChapter(
            index: 0,
            title: '山雨',
            number: 1,
            startLine: 8,
            endLineInclusive: 110,
            characterCount: 100,
          ),
          OutlineChapter(
            index: 1,
            title: '灯下',
            number: 2,
            startLine: 111,
            endLineInclusive: 150,
            characterCount: 40,
          ),
        ],
      ),
    ],
  ),
);

class _PlanStore extends DesktopStore {
  _PlanStore() : super(Directory.systemTemp);
  final entries = <Map<String, dynamic>>[];
  @override
  Future<List<Map<String, dynamic>>> plans() async => entries;
  @override
  Future<void> savePlan(Map<String, Object?> plan) async => entries.add(plan);
  @override
  Future<void> deletePlan(String name) async =>
      entries.removeWhere((p) => p['name'] == name);
  @override
  Future<void> addHistory(Map<String, Object?> entry) async {}
}

class _Fake {
  DesktopExportPlan? lastPlan;
  int total = 3;
  bool collision = false;
  bool long = false;
  bool failReview = false;
  bool failLaterPage = false;
  int saves = 0;
  String? destination;
  String? name;
  List<api.ReviewEdit> lastEdits = [];
  List<api.ReviewEdit> lastManualEdits = [];
  List<int> lastJoins = [];
  List<String> protected = [];
  List<String> lastAllowlist = [];
  final offsets = <int>[];
  final windowStarts = <int>[];
  final windowRequests = <int>[];
  final overrides = <int, String>{};
  final reasonOverrides = <int, String>{};
  final categoryOverrides = <int, String>{};
  int windowTotal = 300;
  bool failWindow = false;
  Future<api.BodyRange> loadLines({
    required String path,
    required String fingerprint,
    required int startLine,
    required int count,
  }) async {
    expect(path, r'C:\示例\合成.txt');
    expect(fingerprint, 'fixed-hash');
    windowStarts.add(startLine);
    windowRequests.add(count);
    if (failWindow) throw '正文暂时无法读取';
    if (startLine < 1 || startLine > windowTotal) throw '行号超出范围';
    final end = startLine + count - 1 > windowTotal
        ? windowTotal
        : startLine + count - 1;
    return api.BodyRange(
      startLine: startLine,
      lines: [
        for (var line = startLine; line <= end; line++)
          if (overrides.containsKey(line))
            overrides[line]!
          else if (line >= 10 && line < 10 + total)
            long ? '在远方等候。' * 200 : '原文第$line行'
          else
            '正文第$line行',
      ],
    );
  }

  Future<api.ReviewPage> load({
    required String path,
    required String fingerprint,
    required List<String> allowlist,
    required int offset,
  }) async {
    expect(fingerprint, 'fixed-hash');
    if (failReview) throw '书稿已变化';
    if (failLaterPage && offset > 0) throw '后页暂时无法读取';
    offsets.add(offset);
    protected = allowlist;
    final n = allowlist.isEmpty ? total : 0;
    return api.ReviewPage(
      total: n,
      offset: offset,
      rows: [
        for (var i = offset; i < n && i < offset + 128; i++)
          api.ReviewRow(
            categoryCode: categoryOverrides[10 + i] ?? '',
            categoryLabel: '',
            line: 10 + i,
            reason: reasonOverrides[10 + i] ?? (i == 0 ? '独立分隔线' : '段尾推广水印'),
            deleteLine: i == 0,
            original:
                overrides[10 + i] ?? (long ? '在远方等候。' * 200 : '原文第${i + 10}行'),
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
    DesktopExportPlan? plan,
  }) async {
    lastPlan = plan;
    if (collision) {
      throw const api.EngineError(code: 'output.exists', message: '请换一个文件名。');
    }
    expect(fingerprint, 'fixed-hash');
    expect(path, r'C:\示例\合成.txt');
    saves++;
    destination = output;
    lastEdits = edits;
    lastManualEdits = manualEdits;
    lastJoins = joins;
    lastAllowlist = allowlist;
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
    DesktopStore? store,
    ValueChanged<Map<int, String>>? restore,
    DesktopPreferences? preferences,
    BookInspection? inspection,
    bool revealCompleted = true,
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
                    store: store,
                    onRestoreVolumes: restore,
                    path: r'C:\示例\合成.txt',
                    fingerprint: 'fixed-hash',
                    inspection: inspection,
                    initialTitle: '新稿',
                    preferences:
                        preferences ??
                        const DesktopPreferences(outputDirectory: r'C:\示例'),
                    load: load,
                    preview: previewBodyLine,
                    loadLargeLines: loadLines,
                    write: write,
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
    if (revealCompleted) await revealFirstCategory(tester);
  }

  Future<void> openEmbedded(
    WidgetTester tester, {
    Size size = const Size(940, 640),
    BookInspection? inspection,
    int initialTabIndex = 0,
    bool revealCompleted = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: DeskTheme.light,
        home: Scaffold(
          body: Column(
            children: [
              // 模拟真实桌面顶部栏、步骤条与底部操作栏，验证嵌入复核页
              // 在最小窗口 940x640 下落入短视口（compact）布局仍不溢出。
              const SizedBox(height: 60),
              const SizedBox(height: 46),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 8),
                  child: ReviewFlow(
                    path: r'C:\示例\合成.txt',
                    fingerprint: 'fixed-hash',
                    inspection: inspection,
                    initialTitle: '新稿',
                    preferences: const DesktopPreferences(
                      outputDirectory: r'C:\示例',
                    ),
                    initialTabIndex: initialTabIndex,
                    onStepChanged: (_) {},
                    load: load,
                    preview: previewBodyLine,
                    loadLargeLines: loadLines,
                    write: write,
                  ),
                ),
              ),
              const SizedBox(height: 58),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    if (revealCompleted) await revealFirstCategory(tester);
  }

  Future<void> revealFirstCategory(WidgetTester tester) async {
    final name = CleanupReviewCategory.forReason(
      reasonOverrides[10] ?? '独立分隔线',
    );
    final category = find.byKey(ValueKey('review-category-$name'));
    if (category.evaluate().isNotEmpty) {
      await tester.ensureVisible(category);
      await tester.tap(category);
      await tester.pumpAndSettle();
    }
  }
}

Future<void> tap(WidgetTester tester, String text) async {
  await tester.pump();
  final finder = find.text(text, findRichText: true).last;
  if (find
      .ancestor(of: finder, matching: find.byType(Scrollable))
      .evaluate()
      .isNotEmpty) {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
  }
  await tester.tap(finder);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

Future<void> icon(WidgetTester tester, String tip) async {
  await tester.tap(find.byTooltip(tip).last);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

Future<void> showRevision(WidgetTester tester) async {
  if (find.byKey(const ValueKey('revision')).evaluate().isEmpty) {
    await tester.tap(find.byKey(const ValueKey('review-toggle-inline-editor')));
    await tester.pumpAndSettle();
  }
}

Future<void> enterRevision(WidgetTester tester, String text) async {
  await showRevision(tester);
  await tester.enterText(find.byKey(const ValueKey('revision')), text);
}

Future<void> wheelSource(WidgetTester tester, int direction) async {
  final scroll = find.byKey(const ValueKey('review-window-scroll'));
  final controller = tester.widget<SingleChildScrollView>(scroll).controller!;
  controller.jumpTo(
    direction > 0
        ? controller.position.maxScrollExtent
        : controller.position.minScrollExtent,
  );
  await tester.pump();
  await tester.sendEventToBinding(
    PointerScrollEvent(
      position: tester.getCenter(scroll),
      scrollDelta: Offset(0, direction * 100.0),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final size in [const Size(1280, 720), const Size(940, 640)]) {
    testWidgets('every structured review category is reachable at $size', (
      tester,
    ) async {
      const codes = [
        'advertising',
        'separator',
        'website',
        'repeated_watermark',
        'chapter_end',
        'anomaly',
        'custom',
        'future_rule',
      ];
      final fake = _Fake()..total = codes.length;
      for (var i = 0; i < codes.length; i++) {
        fake.categoryOverrides[10 + i] = codes[i];
        fake.reasonOverrides[10 + i] = '合成规则说明';
      }
      await fake.openEmbedded(tester, size: size, revealCompleted: false);
      for (var i = 0; i < codes.length; i++) {
        final name = CleanupReviewCategory.forReason(
          '合成规则说明',
          categoryCode: codes[i],
        );
        final category = find.byKey(ValueKey('review-category-$name'));
        expect(
          category,
          findsOneWidget,
          reason: 'Missing category ${codes[i]}',
        );
        await tester.ensureVisible(category);
        await tester.tap(category);
        await tester.pumpAndSettle();
        expect(find.textContaining('第 ${10 + i} 行 ·'), findsWidgets);
        expect(tester.takeException(), isNull);
      }
    });
  }
  for (final keep in [true, false]) {
    testWidgets(
      'entity anomaly category preserves export decisions, keep=$keep',
      (tester) async {
        final fake = _Fake();
        final encoded = List.filled(8, '&#x7A7A;&#x6C14;').join();
        fake.categoryOverrides[10] = 'anomaly';
        fake.reasonOverrides[10] = '疑似符号乱码段';
        fake.overrides[10] = encoded;
        await fake.open(
          tester,
          inspection: _previewInspection,
          revealCompleted: false,
        );
        final category = find.byKey(const ValueKey('review-category-乱码与异常字符'));
        expect(category, findsOneWidget);
        await tester.ensureVisible(category);
        await tester.tap(category);
        await tester.pumpAndSettle();
        await tap(tester, keep ? '保留原文' : '采纳清理');
        await tap(tester, '导出');
        await tap(tester, '开始导出');
        expect(fake.saves, 1);
        expect(
          fake.lastEdits.any(
            (edit) => edit.line == 10 && edit.replacement.isEmpty,
          ),
          false,
        );
        expect(fake.lastPlan!.keepLines.contains(10), keep);
      },
    );
  }
  testWidgets(
    'reader preview retains sentence boundaries when switching presets',
    (tester) async {
      final fake = _Fake();
      fake.overrides.addAll({
        9: '　　首段已经结束。',
        10: '第二段也已结束！',
        11: '段内软换',
        12: '行仍在同一段。',
        13: '',
      });
      await fake.open(
        tester,
        inspection: _previewInspection,
        revealCompleted: false,
      );
      await tap(tester, '排版');
      for (final name in ['微信读书', '多看阅读', 'Readest']) {
        await tap(tester, name);
        final preview = tester.widget<ReaderPreviewBody>(
          find.byType(ReaderPreviewBody),
        );
        expect(preview.paragraphs.take(3).toList(), [
          '首段已经结束。',
          '第二段也已结束！',
          '段内软换行仍在同一段。',
        ]);
        expect(preview.indentEm, name == '微信读书' ? 2 : 0);
      }
      await tap(tester, '通用');
      final generic = tester.widget<ReaderPreviewBody>(
        find.byType(ReaderPreviewBody),
      );
      expect(generic.paragraphs.take(4).toList(), [
        '首段已经结束。',
        '第二段也已结束！',
        '段内软换',
        '行仍在同一段。',
      ]);
    },
  );
  for (final keep in [true, false]) {
    testWidgets(
      'preflight resolves pending items across all pages, keep=$keep',
      (tester) async {
        final fake = _Fake()..total = 260;
        for (var line = 10; line < 270; line++) {
          fake.reasonOverrides[line] = '章节尾标记';
        }
        await fake.open(tester, revealCompleted: false);
        await tap(tester, '导出');
        expect(find.byKey(const ValueKey('export-preflight')), findsOneWidget);
        await tap(tester, '开始导出');
        expect(find.text('导出前确认'), findsOneWidget);
        expect(find.textContaining('清理建议未确认 260 条'), findsWidgets);
        expect(fake.saves, 0);
        await tester.tap(
          find.byKey(ValueKey(keep ? 'preflight-keep' : 'preflight-clean')),
        );
        await tester.pumpAndSettle();
        expect(fake.saves, 0);
        await tester.tap(find.byKey(const ValueKey('preflight-confirm')));
        await tester.pumpAndSettle();
        expect(fake.saves, 1);
        expect(fake.offsets, containsAll([0, 128, 256]));
        expect(fake.lastPlan!.keepLines.length, keep ? 260 : 0);
        expect(fake.lastEdits.length, keep ? 0 : 260);
      },
    );
  }
  testWidgets('preflight cancellation and incomplete pages never export', (
    tester,
  ) async {
    final fake = _Fake()
      ..total = 260
      ..failLaterPage = true;
    fake.reasonOverrides[10] = '乱码与异常字符';
    await fake.open(tester, revealCompleted: false);
    await tap(tester, '导出');
    await tap(tester, '开始导出');
    expect(fake.saves, 0);
    expect(find.text('导出前确认'), findsNothing);
  });
  testWidgets('embedded workbench steps select their matching review page', (
    tester,
  ) async {
    final fake = _Fake();
    final key = GlobalKey<ReviewFlowState>();
    final visited = <int>[];
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: DeskTheme.light,
        home: Scaffold(
          body: ReviewFlow(
            key: key,
            path: r'C:\示例\合成.txt',
            fingerprint: 'fixed-hash',
            initialTitle: '新稿',
            preferences: const DesktopPreferences(outputDirectory: r'C:\示例'),
            initialTabIndex: 1,
            onStepChanged: visited.add,
            load: fake.load,
            preview: fake.previewBodyLine,
            write: fake.write,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('书目信息'), findsOneWidget);

    key.currentState!.selectWorkflowStep(4);
    await tester.pumpAndSettle();
    expect(find.text('本书预览'), findsOneWidget);
    expect(visited.last, 4);

    key.currentState!.selectWorkflowStep(5);
    await tester.pumpAndSettle();
    expect(find.text('导出格式'), findsOneWidget);
    expect(visited.last, 5);

    key.currentState!.selectWorkflowStep(3);
    await tester.pumpAndSettle();
    expect(find.text('书目信息'), findsOneWidget);
    expect(visited.last, 3);

    key.currentState!.selectWorkflowStep(2);
    await tester.pumpAndSettle();
    expect(find.text('清理正文'), findsOneWidget);
    expect(visited.last, 2);
    await tap(tester, '保护词');
    expect(find.text('还没有保护词'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final mismatch in [null, 'path', 'fingerprint']) {
    testWidgets('review plan round trip with mismatch $mismatch', (
      tester,
    ) async {
      final store = _PlanStore();
      final fake = _Fake();
      Map<int, String>? volumes;
      await fake.open(
        tester,
        store: store,
        restore: (v) => volumes = v,
        size: const Size(1280, 960),
      );
      await tap(tester, '保留原文');
      await tap(tester, '保存当前复核方案');
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        '本机方案',
      );
      await tap(tester, '保存');
      final plan = store.entries.single;
      expect(plan['keepLines'], [10]);
      plan['volumeStarts'] = {'1': '秋'};
      plan['manual'] = {'15': '甲\n乙', '16': '', '17': null};
      plan['format'] = 'txt';
      plan['epub'] = false;
      if (mismatch == 'path') {
        plan['version'] = 2;
        plan.remove('format');
      }
      if (mismatch != null) {
        plan[mismatch] = 'different';
        plan['protectedWords'] = ['保护'];
      }
      await tap(tester, '载入方案');
      await tap(tester, '本机方案');
      await tap(tester, '应用方案');
      expect(volumes, mismatch == null ? {1: '秋'} : null);
      await tap(tester, '载入方案');
      await icon(tester, '删除方案');
      await tap(tester, '删除');
      expect(store.entries, isEmpty);
      await tap(tester, '导出');
      await tap(tester, '开始导出');
      expect(fake.destination, _destination('新稿', 'txt'));
      expect(fake.protected, mismatch == null ? [] : ['保护']);
      expect(fake.lastPlan!.keepLines, mismatch == null ? [10] : []);
      expect(fake.lastJoins, mismatch == null ? [17] : []);
      expect(
        fake.lastManualEdits.map((e) => e.replacement),
        mismatch == null ? ['甲\n乙', ''] : [],
      );
    });
  }

  final revision = find.byKey(const ValueKey('revision'));
  String currentText(WidgetTester tester) =>
      tester.widget<TextField>(revision).controller!.text;
  bool choiceSelected(WidgetTester tester, String key) {
    final dynamic choice = tester.widget(find.byKey(ValueKey(key)));
    return choice.selected as bool;
  }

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

  for (final size in const [Size(940, 640), Size(1280, 720)]) {
    testWidgets('single-group arrows respect editor focus at $size', (
      tester,
    ) async {
      await _Fake().open(tester, size: size);
      await tap(tester, '广告类');
      expect(find.text('2 / 3'), findsOneWidget);
      final next = find.byKey(const ValueKey('review-issue-next'));
      Focus.of(
        tester.element(find.descendant(of: next, matching: find.byType(Icon))),
      ).requestFocus();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.text('3 / 3'), findsOneWidget);
      await enterRevision(tester, '中文草稿');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(find.text('3 / 3'), findsOneWidget);
      expect(
        tester.widget<TextField>(revision).controller!.selection.baseOffset,
        3,
      );
    });
  }

  testWidgets('exactly 128 suggestions fit in one group', (tester) async {
    final fake = _Fake()..total = 128;
    await fake.open(tester);
    expect(find.text('上一组'), findsNothing);
    expect(find.text('下一组'), findsNothing);
    expect(find.text('1 / 128'), findsOneWidget);
    expect(find.text('默认采纳 128 条'), findsOneWidget);
    expect(fake.offsets, [0]);
  });

  for (final size in const [Size(940, 640), Size(1180, 860), Size(1280, 720)]) {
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
        await tap(tester, '保留原文');
        await tap(tester, '下一组');
        expect(find.text('129 / 129'), findsOneWidget);
        expect(find.text('第 2 / 2 组'), findsOneWidget);
        expect(
          tester
              .widget<TextButton>(find.widgetWithText(TextButton, '下一组'))
              .onPressed,
          isNull,
        );
        await enterRevision(tester, '第二组已确认');
        await tap(tester, '保存修订');
        await icon(tester, '上一个问题');
        expect(find.text('128 / 129'), findsOneWidget);
        expect(find.byKey(const ValueKey('review-line-137')), findsOneWidget);
        await enterRevision(tester, '第一组末条');
        await tap(tester, '保存修订');
        await icon(tester, '下一个问题');
        expect(find.text('129 / 129'), findsOneWidget);
        expect(currentText(tester), '第二组已确认');
        expect(find.text('已自定义修订'), findsOneWidget);
        await tap(tester, '上一组');
        expect(find.text('1 / 129'), findsOneWidget);
        expect(currentText(tester), '原文第10行');
        expect(fake.offsets, [0, 128, 128, 0, 128, 0]);
        await tap(tester, '导出');
        await tap(tester, '开始导出');
        expect(
          {for (final edit in fake.lastEdits) edit.line: edit.replacement},
          {137: '第一组末条', 138: '第二组已确认'},
        );
        expect(fake.lastPlan!.keepLines, [10]);
      },
    );
  }

  testWidgets(
    'a draft can be resumed, approved on navigation, or reset to the last approval',
    (tester) async {
      final fake = _Fake()..total = 257;
      await fake.open(tester, size: const Size(940, 640));
      await enterRevision(tester, '未完成草稿');
      await tap(tester, '下一组');
      expect(fake.offsets, [
        0,
        128,
        256,
      ]); // Includes the read-only category inventory.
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
      await enterRevision(tester, '不想保留的第二稿');
      await tap(tester, '广告类');
      await tap(tester, '放弃修改');
      expect(find.text('2 / 257'), findsOneWidget);
      await tap(tester, '分隔线');
      expect(currentText(tester), '未完成草稿');
      await tap(tester, '导出');
      await tap(tester, '开始导出');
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
      await tap(tester, '按行号修订');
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
      await tap(tester, '按行号修订');
      await tester.enterText(find.byKey(const ValueKey('body-line')), '13');
      await tap(tester, '预览原文');
      await tester.pumpAndSettle();
      await tap(tester, '与下一行接句');
      await tester.pumpAndSettle();
      await tap(tester, '导出');
      await tap(tester, '开始导出');
      expect(fake.lastEdits, isEmpty);
      expect(fake.lastManualEdits.single.replacement, '改好的正文11');
      expect(fake.lastJoins, [13]);
    },
  );

  testWidgets(
    'manual join diff matches the processed text rather than the deletion suggestion',
    (tester) async {
      final fake = _Fake();
      await fake.open(tester, size: const Size(1280, 860));
      await tap(tester, '按行号修订');
      await tester.enterText(find.byKey(const ValueKey('body-line')), '10');
      await tap(tester, '预览原文');
      await tap(tester, '与下一行接句');
      final row = find.byKey(const ValueKey('review-line-10'));
      expect(
        find.descendant(
          of: row,
          matching: find.byKey(const ValueKey('review-diff-deleted')),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: row,
          matching: find.text('原文第10行原文第11行', findRichText: true),
        ),
        findsOneWidget,
      );
      await tap(tester, '导出');
      await tap(tester, '开始导出');
      expect(fake.lastJoins, [10]);
    },
  );

  testWidgets(
    'other-category suggestions are unselected, marked, and block export across pages',
    (tester) async {
      final fake = _Fake()
        ..total = 129
        ..reasonOverrides[138] = '章节尾标记';
      await fake.open(tester);
      expect(
        tester
            .widget<ChoiceButton>(
              find.byKey(const ValueKey('review-apply-revision')),
            )
            .selected,
        isTrue,
      );
      await tap(tester, '导出');
      await tap(tester, '开始导出');
      expect(fake.saves, 0);
      expect(find.text('导出前确认'), findsOneWidget);
      await tap(tester, '去复核清理');
      await tap(tester, '下一组');
      expect(find.byType(ReviewHitText), findsOneWidget);
      expect(
        tester
            .widget<ChoiceButton>(
              find.byKey(const ValueKey('review-apply-revision')),
            )
            .selected,
        isFalse,
      );
      expect(
        tester
            .widget<ChoiceButton>(
              find.byKey(const ValueKey('review-keep-original')),
            )
            .selected,
        isFalse,
      );
      await tap(tester, '保留原文');
      expect(
        find.byKey(const ValueKey('review-completed-collapsed')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('review-category-其他')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ChoiceButton>(
              find.byKey(const ValueKey('review-keep-original')),
            )
            .selected,
        isTrue,
      );
      await tap(tester, '导出');
      await tap(tester, '开始导出');
      expect(fake.saves, 1);
      expect(fake.lastPlan!.keepLines, [138]);
    },
  );

  testWidgets(
    'category buttons carry completion and pending work opens across page boundaries',
    (tester) async {
      final fake = _Fake()
        ..total = 129
        ..reasonOverrides[138] = '章节尾标记';
      await fake.open(tester, revealCompleted: false);
      String status(String name) => tester
          .widget<ReviewCategoryBadge>(
            find.byKey(ValueKey('review-status-$name')),
          )
          .label;
      expect(status('广告类'), '已清理');
      expect(status('其他'), '待确认 1');
      expect(find.text('129 / 129'), findsOneWidget);
      await tap(tester, '保留原文');
      expect(status('其他'), '已确认');
      expect(
        find.byKey(const ValueKey('review-completed-collapsed')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('revision')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('review-category-其他')));
      await tester.pumpAndSettle();
      expect(find.text('已保留原文'), findsOneWidget);
      await tap(tester, '导出');
      await tap(tester, '开始导出');
      expect(fake.lastPlan!.keepLines, [138]);
    },
  );

  testWidgets(
    'incomplete category inventory retries without false completion',
    (tester) async {
      final fake = _Fake()
        ..total = 129
        ..failLaterPage = true
        ..reasonOverrides[138] = '章节尾标记';
      await fake.open(tester, revealCompleted: false);
      expect(find.text('已清理'), findsNothing);
      expect(find.text('核对中'), findsNWidgets(2));
      expect(find.text('类别状态尚未完整核对，请重试。'), findsOneWidget);
      fake.failLaterPage = false;
      await tap(tester, '类别状态尚未完整核对，请重试。');
      expect(find.text('129 / 129'), findsOneWidget);
      expect(find.text('待确认 1'), findsOneWidget);
      await tap(tester, '保留原文');
      expect(
        find.byKey(const ValueKey('review-completed-collapsed')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('review-undo-decision')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('review-completed-collapsed')),
        findsNothing,
      );
      expect(find.text('待确认 1'), findsOneWidget);
      expect(find.text('129 / 129'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'shared issue navigation skips unrelated groups and never changes decisions',
    (tester) async {
      final fake = _Fake()
        ..total = 287
        ..reasonOverrides[10] = '章节尾标记'
        ..reasonOverrides[296] = '章节尾标记';
      await fake.open(tester, revealCompleted: false);
      expect(find.byType(ReviewIssueNavigation), findsOneWidget);
      expect(find.byKey(const ValueKey('review-window-next')), findsNothing);
      expect(find.byTooltip('下一条'), findsNothing);
      expect(find.text('1 / 287'), findsOneWidget);
      await enterRevision(tester, '草稿须保护');
      await icon(tester, '下一个问题');
      expect(find.textContaining('尚未采纳'), findsOneWidget);
      await tap(tester, '继续编辑');
      expect(currentText(tester), '草稿须保护');
      await icon(tester, '下一个问题');
      await tap(tester, '放弃修改');
      expect(find.text('287 / 287'), findsOneWidget);
      expect(find.text('待确认 2'), findsOneWidget);
      expect(fake.offsets.last, 256);
      await icon(tester, '上一个问题');
      expect(find.text('1 / 287'), findsOneWidget);
      expect(find.text('待确认 2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('all automatic categories start folded and can be reopened', (
    tester,
  ) async {
    await _Fake().open(tester, revealCompleted: false);
    expect(
      find.byKey(const ValueKey('review-completed-collapsed')),
      findsOneWidget,
    );
    expect(find.text('已清理'), findsNWidgets(2));
    await tester.tap(find.byKey(const ValueKey('review-category-分隔线')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('revision')), findsNothing);
    expect(
      find.byKey(const ValueKey('review-toggle-inline-editor')),
      findsOneWidget,
    );
  });

  testWidgets('manual edit dialog accepts multiple lines', (tester) async {
    final fake = _Fake();
    await fake.open(tester);
    await tap(tester, '按行号修订');
    await tester.enterText(find.byKey(const ValueKey('body-line')), '11');
    await tap(tester, '预览原文');
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('body-replacement')),
      '甲段\n乙段\n',
    );
    await tap(tester, '加入修订');
    await tester.pumpAndSettle();
    await tap(tester, '导出');
    await tap(tester, '开始导出');
    expect(fake.lastManualEdits.single.replacement, '甲段\n乙段');
  });

  testWidgets(
    'manual revisions can be undone and do not conflict with accept',
    (tester) async {
      final fake = _Fake();
      await fake.open(tester);
      Future<void> addManual() async {
        await tap(tester, '按行号修订');
        await tester.enterText(find.byKey(const ValueKey('body-line')), '10');
        await tap(tester, '预览原文');
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('body-replacement')),
          '手工修订10',
        );
        await tap(tester, '加入修订');
        await tester.pumpAndSettle();
      }

      await addManual();
      expect(find.byKey(const ValueKey('review-undo-manual-10')), findsWidgets);
      await tester.ensureVisible(
        find.byKey(const ValueKey('review-undo-manual-10')).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('review-undo-manual-10')).first,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('review-undo-manual-10')), findsNothing);

      await addManual();
      await enterRevision(tester, '改写10');
      await tester.pump();
      await tap(tester, '保存修订');
      await tap(tester, '导出');
      await tap(tester, '开始导出');
      expect(fake.lastEdits.single.line, 10);
      expect(fake.lastEdits.single.replacement, '改写10');
      expect(fake.lastManualEdits.where((edit) => edit.line == 10), isEmpty);
      expect(fake.lastJoins, isEmpty);
    },
  );

  testWidgets('a keep choice clears a manual revision on the same line', (
    tester,
  ) async {
    final fake = _Fake();
    await fake.open(tester);
    await tap(tester, '按行号修订');
    await tester.enterText(find.byKey(const ValueKey('body-line')), '10');
    await tap(tester, '预览原文');
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('body-replacement')),
      '手工修订10',
    );
    await tap(tester, '加入修订');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('review-keep-original')));
    await tester.pumpAndSettle();
    await tap(tester, '导出');
    await tap(tester, '开始导出');
    expect(fake.lastPlan!.keepLines, contains(10));
    expect(fake.lastManualEdits.where((edit) => edit.line == 10), isEmpty);
    expect(fake.lastJoins, isEmpty);
  });

  testWidgets('editing is protected on selection, paging, tabs and exit', (
    tester,
  ) async {
    final fake = _Fake()..total = 129;
    await fake.open(tester);
    await enterRevision(tester, '保留手工改写');
    await tap(tester, '广告类');
    expect(find.textContaining('尚未采纳'), findsOneWidget);
    await tap(tester, '继续编辑');
    await wheelSource(tester, 1);
    expect(find.textContaining('尚未采纳'), findsNothing);
    expect(currentText(tester), '保留手工改写');
    expect(fake.windowStarts.last, 206);
    await tester.enterText(find.byKey(const ValueKey('review-go')), '120');
    await tester.tap(find.byKey(const ValueKey('review-go-button')));
    await tester.pumpAndSettle();
    expect(find.textContaining('尚未采纳'), findsOneWidget);
    await tap(tester, '继续编辑');
    await icon(tester, '关闭复核');
    expect(find.textContaining('尚未采纳'), findsOneWidget);
    await tap(tester, '继续复核');
    await tap(tester, '保护词');
    await tap(tester, '继续编辑');
    await tap(tester, '导出');
    await tap(tester, '继续编辑');
    expect(currentText(tester), '保留手工改写');
    await tap(tester, '导出');
    await tap(tester, '采纳并继续');
    await tap(tester, '开始导出');
    expect(fake.lastEdits, hasLength(1));
    expect(
      fake.lastEdits.first,
      const api.ReviewEdit(line: 10, replacement: '保留手工改写'),
    );
  });

  testWidgets(
    'failed group retrieval preserves the previous group and accepted changes',
    (tester) async {
      final fake = _Fake()..total = 129;
      await fake.open(tester);
      await tap(tester, '保留原文');
      fake.failReview = true;
      await tap(tester, '下一组');
      expect(find.text('书稿已变化'), findsOneWidget);
      await tap(tester, '返回');
      expect(find.text('1 / 129'), findsOneWidget);
      expect(find.text('已保留原文'), findsOneWidget);
      fake.failReview = false;
      await tap(tester, '下一组');
      expect(find.text('129 / 129'), findsOneWidget);
      await tap(tester, '上一组');
      expect(find.text('已保留原文'), findsOneWidget);
    },
  );

  testWidgets(
    'automatic cleanup supports custom edits and explicit exceptions',
    (tester) async {
      final fake = _Fake();
      await fake.open(tester);
      expect(find.text('原文第10行'), findsOneWidget);
      expect(find.text('默认采纳建议'), findsOneWidget);
      await tap(tester, '保留原文');
      await tap(tester, '广告类');
      expect(find.text('2 / 3'), findsOneWidget);
      await enterRevision(tester, '手工修订');
      await tap(tester, '保存修订');
      await tap(tester, '书籍信息');
      await tester.enterText(find.byKey(const ValueKey('epub-title')), '山河');
      await tester.enterText(find.byKey(const ValueKey('epub-author')), '佚名');
      await tap(tester, '导出');
      await tap(tester, '开始导出');
      expect(fake.destination, _destination('山河', 'epub'));
      expect(fake.name, '山河');
      expect(fake.lastPlan!.author, '佚名');
      expect(fake.lastPlan!.keepLines, [10]);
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
      await enterRevision(tester, '未采纳改写');
      await tap(tester, '保存修订');
      await tap(tester, '保护词');
      await tester.enterText(find.byType(TextField), '原文');
      await tap(tester, '应用保护词');
      expect(fake.protected, isEmpty);
      await tap(tester, '确认重新检查');
      expect(fake.protected, ['原文']);
      expect(find.textContaining('未发现'), findsOneWidget);
      await tap(tester, '前往导出');
      await tap(tester, 'UTF-8 TXT');
      await tap(tester, '开始导出');
      expect(fake.destination, _destination('新稿', 'txt'));
      expect(fake.lastPlan!.keepLines, isEmpty);
      expect(fake.lastEdits, isEmpty);
    },
  );

  testWidgets('book info and typography reach the shared export plan', (
    tester,
  ) async {
    final fake = _Fake();
    await fake.open(
      tester,
      size: const Size(1180, 900),
      preferences: const DesktopPreferences(
        outputDirectory: r'C:\示例',
        defaultFont: 'kai',
        layoutFontSize: 115,
        layoutLineHeight: 200,
        layoutMargin: 16,
        layoutIndent: 25,
        tocPage: true,
      ),
    );
    await tap(tester, '书籍信息');
    await tester.enterText(find.byKey(const ValueKey('epub-title')), '山海');
    await tester.enterText(find.byKey(const ValueKey('epub-author')), '佚名');
    await tester.enterText(find.byKey(const ValueKey('book-translator')), '译者');
    await tester.enterText(find.byKey(const ValueKey('book-publisher')), '出版社');
    await tester.enterText(
      find.byKey(const ValueKey('book-isbn')),
      '9780306406157',
    );
    await tester.enterText(
      find.byKey(const ValueKey('book-subjects')),
      '古典文学, 章回',
    );
    await tester.enterText(
      find.byKey(const ValueKey('book-description')),
      '一段合成简介。',
    );
    await tap(tester, '排版');
    expect(find.text('115%'), findsWidgets);
    await tap(tester, '导出');
    await tap(tester, '开始导出');
    final plan = fake.lastPlan!;
    expect(fake.destination, _destination('山海', 'epub'));
    expect(fake.name, '山海');
    expect(plan.author, '佚名');
    expect(plan.metadata!.translator, '译者');
    expect(plan.metadata!.publisher, '出版社');
    expect(plan.metadata!.isbn, '9780306406157');
    expect(plan.metadata!.language, 'zh-CN');
    expect(plan.metadata!.subjects, ['古典文学', '章回']);
    expect(plan.metadata!.description, '一段合成简介。');
    expect(plan.layout!.fontSizePercent, 115);
    expect(plan.layout!.lineHeightPercent, 200);
    expect(plan.layout!.pageMarginTenths, 16);
    expect(plan.layout!.firstLineIndentTenths, 25);
    expect(plan.layout!.tocPage, isTrue);
    expect(plan.layout!.fontName, '净书阁楷体');
    expect(plan.layout!.fontExtension, 'ttf');
    expect(plan.layout!.fontBytes.length, greaterThan(1000000));
    expect(plan.layout!.readerLayout, 'standard');
    expect(plan.layout!.mergeLines, isFalse);
    expect(plan.layout!.refreshIdentifier, isFalse);
  });

  testWidgets('reader presets apply recommendations and append their CSS', (
    tester,
  ) async {
    final fake = _Fake();
    await fake.open(tester, size: const Size(1180, 900));
    await tap(tester, '排版');
    expect(find.textContaining('标准段落、逐行分段'), findsOneWidget);
    await tap(tester, '微信读书');
    expect(find.textContaining('边距交给微信读书'), findsOneWidget);
    await tap(tester, '导出');
    await tap(tester, '开始导出');
    final layout = fake.lastPlan!.layout!;
    expect(layout.mergeLines, isTrue);
    expect(layout.tocPage, isFalse);
    expect(layout.readerLayout, 'indent-css');
    expect(layout.customCss, contains('body{margin:0;padding:0}'));
    expect(layout.customCss, contains('p{margin:0;text-align:justify}'));

    // Going back to 通用 must not leave 微信读书's switches or CSS behind.
    await tap(tester, '排版');
    await tap(tester, '通用');
    await tap(tester, '导出');
    await tap(tester, '开始导出');
    final genericLayout = fake.lastPlan!.layout!;
    expect(genericLayout.mergeLines, isFalse);
    expect(genericLayout.tocPage, isFalse);
    expect(genericLayout.readerLayout, 'standard');
    expect(genericLayout.customCss, isNot(contains('margin:0')));
    expect(genericLayout.customCss, isNot(contains('text-indent')));
  });

  testWidgets('preserve source CSS switch defaults off', (tester) async {
    final fakeOff = _Fake();
    await fakeOff.open(tester, size: const Size(1180, 900));
    await tap(tester, '导出');
    await tap(tester, '开始导出');
    expect(fakeOff.lastPlan!.layout!.preserveSourceCss, isFalse);
  });

  testWidgets('preserve source CSS switch passes through to export plan', (
    tester,
  ) async {
    final fakeOn = _Fake();
    await fakeOn.open(tester, size: const Size(1180, 900));
    await tap(tester, '导出');
    await tap(tester, '保留原书 CSS 样式');
    await tap(tester, '开始导出');
    expect(fakeOn.lastPlan!.layout!.preserveSourceCss, isTrue);
  });

  testWidgets('AZW3 and KFX formats reach the writer', (tester) async {
    final fake = _Fake();
    await fake.open(tester, size: const Size(1180, 900));
    await tap(tester, '书籍信息');
    await tester.enterText(find.byKey(const ValueKey('epub-title')), '山河');
    await tap(tester, '导出');
    await tap(tester, 'AZW3');
    expect(find.textContaining('适用于 Kindle 设备和阅读应用'), findsOneWidget);
    await tap(tester, '开始导出');
    expect(fake.destination, _destination('山河', 'azw3'));
    expect(fake.lastPlan!.layout, isNotNull);
    expect(fake.saves, 1);
    await tap(tester, '另存一份');
    await tap(tester, 'KFX');
    expect(find.textContaining('封面和目录显示因设备而异'), findsOneWidget);
    await tap(tester, '开始导出');
    expect(fake.destination, _destination('山河', 'kfx'));
    expect(fake.lastPlan!.author, isEmpty);
    expect(fake.saves, 2);
  });

  testWidgets('a collision never reports a completed save', (tester) async {
    final fake = _Fake()..collision = true;
    await fake.open(tester);
    await tap(tester, '导出');
    await tap(tester, '开始导出');
    expect(find.text('目标文件已存在'), findsOneWidget);
    await tap(tester, '修改保存位置');
    expect(find.text('目标文件已存在'), findsNothing);
    expect(fake.saves, 0);
    fake.collision = false;
    await tap(tester, '开始导出');
    expect(fake.lastEdits, isEmpty);
    expect(fake.saves, 1);
  });

  testWidgets(
    'restoring automatic cleanup clears the exception without an override',
    (tester) async {
      final fake = _Fake();
      await fake.open(tester);
      await enterRevision(tester, '留下这一行');
      await tap(tester, '保留原文');
      await tap(tester, '采纳清理');
      expect(currentText(tester), '');
      await tap(tester, '导出');
      await tap(tester, '开始导出');
      expect(fake.lastPlan!.keepLines, isEmpty);
      expect(fake.lastEdits, hasLength(0));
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
      await tester.tap(find.byKey(const ValueKey('review-category-广告类')));
      await tester.pumpAndSettle();
      await tap(tester, '保留原文');
      await icon(tester, '关闭复核');
      await tap(tester, '继续复核');
      await icon(tester, '关闭复核');
      await tap(tester, '放弃并关闭');
      expect(find.byType(ReviewFlow), findsNothing);
      expect(fake.saves, 0);
    },
  );

  testWidgets('custom cleanup settings ride the allowlist channel', (
    tester,
  ) async {
    final fake = _Fake();
    await fake.open(
      tester,
      preferences: const DesktopPreferences(
        outputDirectory: r'C:\示例',
        customAdWords: ['广告词'],
        customAllowLines: ['整行白名单'],
        customRules: ['广告 => 推广'],
      ),
    );
    expect(
      fake.protected,
      containsAll(['\u001fad:广告词', '\u001fallow:整行白名单', '\u001frule:广告 => 推广']),
    );
    await tap(tester, '导出');
    await tap(tester, '开始导出');
    expect(fake.saves, 1);
    expect(
      fake.lastAllowlist,
      containsAll(['\u001fad:广告词', '\u001fallow:整行白名单', '\u001frule:广告 => 推广']),
    );
  });

  testWidgets(
    'three-pane review switches categories, pages 200 lines and jumps',
    (tester) async {
      final fake = _Fake();
      await fake.open(tester, size: const Size(940, 640));
      expect(find.text('问题分类'), findsOneWidget);
      expect(find.byKey(const ValueKey('review-category-分隔线')), findsOneWidget);
      expect(find.byKey(const ValueKey('review-category-广告类')), findsOneWidget);
      expect(fake.windowStarts, [6]);
      expect(fake.windowRequests, [200]);
      expect(find.text('原文 6–205 · 本屏 1 处 · 定位 10'), findsOneWidget);
      expect(find.text('采纳清理 1 · 保留原文 0'), findsOneWidget);
      await wheelSource(tester, -1);
      expect(fake.windowStarts.last, 1);
      expect(fake.windowRequests.last, 5);
      await wheelSource(tester, 1);
      expect(fake.windowStarts.last, 6);
      expect(find.text('1 / 3'), findsOneWidget);

      await wheelSource(tester, 1);
      await tester.pumpAndSettle();
      expect(fake.windowStarts.last, 206);
      expect(find.text('原文 206–300 · 本屏 0 处'), findsOneWidget);
      await wheelSource(tester, -1);
      await tester.pumpAndSettle();
      expect(fake.windowStarts.last, 6);

      await tap(tester, '广告类');
      expect(find.text('2 / 3'), findsOneWidget);
      expect(fake.windowStarts.last, 7);
      expect(find.textContaining('定位 11'), findsOneWidget);
      await icon(tester, '下一个问题');
      expect(find.text('3 / 3'), findsOneWidget);
      expect(fake.windowStarts.last, 8);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('review-issue-next')),
            )
            .onPressed,
        isNull,
      );
      await icon(tester, '下一个问题');
      expect(find.text('3 / 3'), findsOneWidget);
      await icon(tester, '上一个问题');
      expect(find.text('2 / 3'), findsOneWidget);
      expect(fake.windowStarts.last, 7);
      expect(
        tester
            .widget<OutlinedButton>(
              find.byKey(const ValueKey('review-issue-previous')),
            )
            .onPressed,
        isNull,
      );

      await tester.enterText(find.byKey(const ValueKey('review-go')), '120');
      await tester.tap(find.byKey(const ValueKey('review-go-button')));
      await tester.pumpAndSettle();
      expect(fake.windowStarts.last, 120);
      expect(find.text('原文 120–300 · 本屏 0 处'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('review-go')), '152');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pumpAndSettle();
      expect(fake.windowStarts.last, 152);
      expect(find.text('原文 152–300 · 本屏 0 处'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'book and category batches cover all pages, preserve manual choices, and undo',
    (tester) async {
      final fake = _Fake()..total = 260;
      for (var line = 10; line <= 269; line++) {
        fake.reasonOverrides[line] = line == 269 ? '自定义规则' : '章节尾标记';
      }
      fake.categoryOverrides[269] = 'custom';
      await fake.open(
        tester,
        revealCompleted: false,
        size: const Size(1280, 860),
      );
      expect(find.byKey(const ValueKey('revision')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('review-category-其他')));
      await tester.pumpAndSettle();
      final panel = find.byKey(const ValueKey('review-category-panel-其他'));
      if (panel.evaluate().isEmpty) {
        await tester.tap(
          find.byKey(const ValueKey('review-category-toggle-其他')),
        );
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(const ValueKey('review-category-item-10')));
      await tester.pumpAndSettle();
      expect(find.text('1 / 260'), findsOneWidget);
      await tap(tester, '保留原文');
      await icon(tester, '下一个问题');
      await enterRevision(tester, '人工改写保留');
      await tap(tester, '保存修订');
      await tester.tap(find.byKey(const ValueKey('review-batch-category')));
      await tester.pumpAndSettle();
      expect(find.text('260 / 260'), findsOneWidget);
      expect(find.text('待确认 1'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('review-batch-book')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('review-completed-collapsed')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('review-undo-decision')));
      await tester.pumpAndSettle();
      expect(find.text('待确认 1'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('review-batch-book')));
      await tester.pumpAndSettle();
      await tap(tester, '导出');
      await tap(tester, '开始导出');
      expect(fake.lastPlan!.keepLines, [10]);
      expect(
        fake.lastEdits.firstWhere((edit) => edit.line == 11).replacement,
        '人工改写保留',
      );
      expect(fake.lastEdits.any((edit) => edit.line == 269), isTrue);
      expect(fake.lastEdits.length, 259);
    },
  );

  testWidgets('default website and anomaly categories are resolved', (
    tester,
  ) async {
    final fake = _Fake()..total = 2;
    fake.categoryOverrides[10] = 'website';
    fake.categoryOverrides[11] = 'anomaly';
    fake.reasonOverrides[10] = '整行网址';
    fake.reasonOverrides[11] = '疑似符号乱码段';
    await fake.open(tester, revealCompleted: false);
    await tester.pumpAndSettle();
    expect(find.text('已清理'), findsNWidgets(2));
    expect(find.text('待确认 0'), findsNothing);
    await tap(tester, '导出');
    await tap(tester, '开始导出');
    expect(fake.saves, 1);
    expect(fake.lastPlan!.keepLines, isEmpty);
  });

  testWidgets(
    'inline field is opt-in and hiding an unsaved draft is protected',
    (tester) async {
      await _Fake().open(tester);
      expect(find.byKey(const ValueKey('revision')), findsNothing);
      await enterRevision(tester, '草稿不能丢');
      await tap(tester, '收起编辑');
      expect(find.textContaining('尚未采纳'), findsOneWidget);
      await tap(tester, '继续编辑');
      expect(currentText(tester), '草稿不能丢');
      await tap(tester, '收起编辑');
      await tap(tester, '放弃修改');
      expect(find.byKey(const ValueKey('revision')), findsNothing);
      expect(find.text('编辑本条'), findsOneWidget);
    },
  );

  testWidgets(
    'chapter batch covers all pages while preserving explicit keep and undo',
    (tester) async {
      final fake = _Fake()..total = 129;
      await fake.open(
        tester,
        size: const Size(1280, 860),
        inspection: _previewInspection,
      );
      await tap(tester, '下一组');
      await tap(tester, '保留原文');
      expect(fake.offsets, contains(128));
      await tester.tap(find.byKey(const ValueKey('review-chapter-accept')));
      await tester.pumpAndSettle();
      expect(fake.offsets, contains(128));
      expect(find.text('已保留原文'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('review-undo-decision')));
      await tester.pumpAndSettle();
      expect(find.text('已保留原文'), findsOneWidget);
      await tap(tester, '导出');
      await tap(tester, '开始导出');
      expect(fake.lastPlan!.keepLines, [138]);
    },
  );

  testWidgets(
    'window skips blank lines and diffs complete original text with rules',
    (tester) async {
      final fake = _Fake()
        ..long = true
        ..overrides[13] = ''
        ..overrides[14] = '普通正文14';
      await fake.open(tester, size: const Size(940, 640));
      expect(find.byKey(const ValueKey('review-line-12')), findsOneWidget);
      expect(find.byKey(const ValueKey('review-line-13')), findsNothing);
      expect(find.byKey(const ValueKey('review-line-14')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('review-line-14')),
          matching: find.text('14'),
        ),
        findsOneWidget,
      );
      final original = '在远方等候。' * 200;
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('review-line-10')),
          matching: find.text(original, findRichText: true),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('review-line-10')),
          matching: find.text('独立分隔线'),
        ),
        findsOneWidget,
      );
      expect(find.byTooltip('命中规则：独立分隔线'), findsOneWidget);
      expect(find.byKey(const ValueKey('review-diff-deleted')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'category controls keep and clear every row in the active class only',
    (tester) async {
      final fake = _Fake()..total = 4;
      await fake.open(tester, size: const Size(940, 640));
      await tester.tap(find.byKey(const ValueKey('review-class-keep')));
      await tester.pumpAndSettle();
      expect(find.text('采纳清理 0 · 保留原文 1'), findsOneWidget);
      expect(find.text('已保留原文'), findsOneWidget);
      expect(choiceSelected(tester, 'review-class-keep'), isTrue);
      expect(
        find.byKey(const ValueKey('review-undo-decision')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('review-undo-decision')));
      await tester.pumpAndSettle();
      expect(find.text('采纳清理 1 · 保留原文 0'), findsOneWidget);
      expect(choiceSelected(tester, 'review-class-keep'), isFalse);

      await tap(tester, '广告类');
      await tester.tap(find.byKey(const ValueKey('review-class-keep')));
      await tester.pumpAndSettle();
      expect(find.text('采纳清理 0 · 保留原文 3'), findsOneWidget);
      expect(choiceSelected(tester, 'review-class-keep'), isTrue);

      await tester.ensureVisible(
        find.byKey(const ValueKey('review-line-toggle-12')),
      );

      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('review-line-toggle-12')));
      await tester.pumpAndSettle();
      expect(find.text('采纳清理 1 · 保留原文 2'), findsOneWidget);
      expect(choiceSelected(tester, 'review-class-clear'), isFalse);
      expect(choiceSelected(tester, 'review-class-keep'), isFalse);

      await tester.ensureVisible(
        find.byKey(const ValueKey('review-line-toggle-12')),
      );

      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('review-line-toggle-12')));
      await tester.pumpAndSettle();
      expect(find.text('采纳清理 0 · 保留原文 3'), findsOneWidget);
      expect(choiceSelected(tester, 'review-class-keep'), isTrue);

      await tester.tap(find.byKey(const ValueKey('review-class-clear')));
      await tester.pumpAndSettle();
      expect(find.text('采纳清理 3 · 保留原文 0'), findsOneWidget);
      expect(choiceSelected(tester, 'review-class-clear'), isTrue);
      expect(choiceSelected(tester, 'review-class-keep'), isFalse);
      await tap(tester, '分隔线');
      expect(find.text('采纳清理 1 · 保留原文 0'), findsOneWidget);
      await tap(tester, '导出');
      await tap(tester, '开始导出');
      expect(fake.lastPlan!.keepLines, isEmpty);
      expect(fake.lastEdits, isEmpty);
    },
  );

  testWidgets(
    'class clear discards per-row overrides while single-row keep survives export',
    (tester) async {
      final fake = _Fake()..total = 4;
      await fake.open(tester);
      await tap(tester, '广告类');
      await enterRevision(tester, '自定义替换');
      await tap(tester, '保存修订');
      expect(find.text('已自定义修订'), findsOneWidget);
      expect(currentText(tester), '自定义替换');

      await tester.tap(find.byKey(const ValueKey('review-class-clear')));
      await tester.pumpAndSettle();
      final keepLine13 = find.byKey(const ValueKey('review-line-toggle-13'));
      await tester.ensureVisible(keepLine13);
      await tester.tap(keepLine13);
      await tester.pumpAndSettle();
      expect(find.text('采纳清理 2 · 保留原文 1'), findsOneWidget);
      await tap(tester, '导出');
      await tap(tester, '开始导出');
      expect(fake.lastEdits, isEmpty);
      expect(fake.lastPlan!.keepLines, [13]);
    },
  );

  testWidgets(
    'processed preview follows outline, edits, keeps and illustrations',
    (tester) async {
      final fake = _Fake()..overrides[20] = '\uE1007\uE101';
      await fake.open(
        tester,
        size: const Size(1280, 860),
        inspection: _previewInspection,
      );
      expect(find.text('处理后 · 2 章'), findsOneWidget);
      final output = find.byKey(const ValueKey('review-output-scroll'));
      expect(
        find.descendant(of: output, matching: find.text('第 1 章 · 山雨')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: output, matching: find.text('第 2 章 · 灯下')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: output, matching: find.text('第一卷　合成')),
        findsNWidgets(2),
      );
      expect(
        find.descendant(of: output, matching: find.text('保留的正文1')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: output, matching: find.text('原文第10行')),
        findsNothing,
      );
      expect(
        find.descendant(of: output, matching: find.text('正文第8行')),
        findsNothing,
      );
      expect(
        find.descendant(of: output, matching: find.text('〔插图〕')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: output, matching: find.text('正文第69行')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: output, matching: find.text('正文第70行')),
        findsNothing,
      );
      expect(find.textContaining('这一章还有'), findsOneWidget);
      expect(find.textContaining('未加载分组暂按原文显示'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const ValueKey('review-line-toggle-10')),
      );

      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('review-line-toggle-10')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: output, matching: find.text('原文第10行')),
        findsOneWidget,
      );

      await tap(tester, '广告类');
      await enterRevision(tester, '定制后的正文');
      await tap(tester, '保存修订');
      expect(find.text('采纳清理 2 · 保留原文 0'), findsOneWidget);
      expect(
        find.descendant(of: output, matching: find.text('定制后的正文')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: output, matching: find.text('保留的正文1')),
        findsNothing,
      );
      await tap(tester, '导出');
      await tap(tester, '开始导出');
      expect(fake.lastPlan!.keepLines, [10]);
      expect(fake.lastEdits, [
        const api.ReviewEdit(line: 11, replacement: '定制后的正文'),
      ]);
    },
  );

  testWidgets('window read failure stays local and can be retried', (
    tester,
  ) async {
    final fake = _Fake()..failWindow = true;
    await fake.open(tester, size: const Size(940, 640));
    expect(find.text('正文暂时无法读取'), findsOneWidget);
    expect(find.text('重新读取'), findsOneWidget);
    expect(find.text('请重新读取正文后预览。'), findsOneWidget);
    expect(find.text('清理正文'), findsWidgets);
    expect(find.text('原文第10行'), findsNothing);
    fake.failWindow = false;
    await tap(tester, '重新读取');
    expect(find.text('原文第10行'), findsOneWidget);
    expect(fake.windowStarts, [6, 6]);
    expect(find.text('采纳清理 1 · 保留原文 0'), findsOneWidget);
  });

  testWidgets(
    'category mapping separates site URLs from promotion and watermark rows',
    (tester) async {
      final fake = _Fake()..total = 4;
      fake.reasonOverrides[11] = '整行网址';
      fake.reasonOverrides[12] = '段尾推广水印';
      fake.reasonOverrides[13] = '同书重复水印';
      await fake.open(tester, size: const Size(940, 640));
      expect(find.byKey(const ValueKey('review-category-分隔线')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('review-category-章尾与网址')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('review-category-广告类')), findsOneWidget);
      expect(find.byKey(const ValueKey('review-category-其他')), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('review-category-广告类')),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );
      await tap(tester, '章尾与网址');
      expect(find.text('2 / 4'), findsOneWidget);
      expect(find.textContaining('定位 11'), findsOneWidget);
      await tap(tester, '广告类');
      expect(find.text('3 / 4'), findsOneWidget);
      expect(find.textContaining('定位 12'), findsOneWidget);
    },
  );

  testWidgets(
    'category expansion is collapsed by default and jumps to issue items',
    (tester) async {
      final fake = _Fake()..total = 3;
      await fake.open(tester, size: const Size(940, 640));
      final toggle = find.byKey(const ValueKey('review-category-toggle-广告类'));
      expect(toggle, findsOneWidget);
      expect(
        find.byKey(const ValueKey('review-category-panel-广告类')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('review-category-item-12')),
        findsNothing,
      );

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('review-category-panel-广告类')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('review-category-item-11')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('review-category-item-12')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('review-category-item-13')),
        findsNothing,
      );

      await tester.tap(find.byKey(const ValueKey('review-category-item-12')));
      await tester.pumpAndSettle();
      expect(find.text('3 / 3'), findsOneWidget);
      expect(fake.windowStarts.last, 8);
      expect(find.textContaining('定位 12'), findsOneWidget);

      await enterRevision(tester, '未采纳草稿');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('review-category-item-11')));
      await tester.pumpAndSettle();
      expect(find.textContaining('尚未采纳'), findsOneWidget);
      await tap(tester, '继续编辑');
      expect(find.text('3 / 3'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('review-category-item-11')));
      await tester.pumpAndSettle();
      await tap(tester, '放弃修改');
      expect(find.text('2 / 3'), findsOneWidget);
      expect(fake.windowStarts.last, 7);

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('review-category-panel-广告类')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final size in [const Size(940, 640), const Size(1180, 860)]) {
    testWidgets(
      'five category hits across groups all expand and navigate at $size',
      (tester) async {
        final fake = _Fake()..total = 287;
        const lines = [10, 138, 139, 266, 296];
        for (final line in lines) {
          fake.reasonOverrides[line] = '多余话术排行';
        }
        await fake.openEmbedded(tester, size: size, revealCompleted: false);
        for (final line in lines) {
          expect(
            find.byKey(ValueKey('review-category-item-$line')),
            findsOneWidget,
          );
        }
        expect(find.text('待确认 5'), findsOneWidget);
        await tester.ensureVisible(
          find.byKey(const ValueKey('review-category-item-296')),
        );
        await tester.tap(
          find.byKey(const ValueKey('review-category-item-296')),
        );
        await tester.pumpAndSettle();
        expect(find.text('287 / 287'), findsOneWidget);
        for (final line in lines) {
          expect(
            find.byKey(ValueKey('review-category-item-$line')),
            findsOneWidget,
          );
        }
        await enterRevision(tester, '跨组草稿');
        await tester.ensureVisible(
          find.byKey(const ValueKey('review-category-item-10')),
        );
        await tester.tap(find.byKey(const ValueKey('review-category-item-10')));
        await tester.pumpAndSettle();
        expect(find.textContaining('尚未采纳'), findsOneWidget);
        await tap(tester, '继续编辑');
        expect(currentText(tester), '跨组草稿');
        await tester.tap(find.byKey(const ValueKey('review-category-item-10')));
        await tester.pumpAndSettle();
        await tap(tester, '放弃修改');
        expect(find.text('1 / 287'), findsOneWidget);
        expect(find.text('待确认 5'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('expanded category items fill the panel and page when needed', (
    tester,
  ) async {
    final fake = _Fake()..total = 60;
    await fake.openEmbedded(tester, size: const Size(940, 640));
    final toggle = find.byKey(const ValueKey('review-category-toggle-广告类'));
    await tester.tap(toggle);
    await tester.pumpAndSettle();

    int visibleItems() => tester
        .widgetList(
          find.byWidgetPredicate(
            (widget) =>
                widget.key is ValueKey<String> &&
                (widget.key! as ValueKey<String>).value.startsWith(
                  'review-category-item-',
                ),
          ),
        )
        .length;

    final firstPage = visibleItems();
    expect(firstPage, greaterThanOrEqualTo(4));
    expect(
      find.byKey(const ValueKey('review-category-item-11')),
      findsOneWidget,
    );
    expect(find.textContaining('/59'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('review-category-page-next-广告类')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('review-category-item-11')), findsNothing);
    expect(visibleItems(), firstPage);

    final pageTwoLine = 11 + firstPage;
    expect(
      find.byKey(ValueKey('review-category-item-$pageTwoLine')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(ValueKey('review-category-item-$pageTwoLine')));
    await tester.pumpAndSettle();
    expect(find.text('${pageTwoLine - 9} / 60'), findsOneWidget);
    expect(fake.windowStarts.last, pageTwoLine - 4);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'expanded category items use the taller workspace instead of stopping at eight',
    (tester) async {
      final fake = _Fake()..total = 60;
      await fake.openEmbedded(tester, size: const Size(1180, 860));
      await tester.tap(
        find.byKey(const ValueKey('review-category-toggle-广告类')),
      );
      await tester.pumpAndSettle();
      final visible = tester
          .widgetList(
            find.byWidgetPredicate(
              (widget) =>
                  widget.key is ValueKey<String> &&
                  (widget.key! as ValueKey<String>).value.startsWith(
                    'review-category-item-',
                  ),
            ),
          )
          .length;
      expect(visible, greaterThan(8));
      expect(tester.takeException(), isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'embedded cleanup fits the minimum window and protects row-click drafts',
    (tester) async {
      final fake = _Fake()
        ..total = 4
        ..windowTotal = 150;
      await fake.openEmbedded(
        tester,
        size: const Size(940, 640),
        inspection: _previewInspection,
      );
      expect(find.text('问题分类'), findsOneWidget);
      expect(find.text('处理后 · 2 章'), findsOneWidget);
      expect(find.text('原文第10行'), findsOneWidget);
      await tap(tester, '广告类');
      expect(find.text('2 / 4'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const ValueKey('review-line-toggle-13')),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('review-line-toggle-13')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('review-line-toggle-13')));
      await tester.pumpAndSettle();
      expect(find.text('采纳清理 2 · 保留原文 1'), findsOneWidget);
      expect(find.text('已保留原文'), findsOneWidget);
      expect(find.text('4 / 4'), findsOneWidget);
      await showRevision(tester);
      expect(currentText(tester), '原文第13行');

      await enterRevision(tester, '未采纳草稿');
      await tester.pump();
      await tester.ensureVisible(
        find.byKey(const ValueKey('review-line-toggle-11')),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('review-line-toggle-11')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('review-line-toggle-11')));
      await tester.pumpAndSettle();
      expect(find.textContaining('尚未采纳'), findsOneWidget);
      await tap(tester, '继续编辑');
      expect(find.text('4 / 4'), findsOneWidget);
      expect(currentText(tester), '未采纳草稿');

      await tester.ensureVisible(
        find.byKey(const ValueKey('review-line-toggle-12')),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('review-line-toggle-12')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('review-line-toggle-12')));
      await tester.pumpAndSettle();
      expect(find.textContaining('尚未采纳'), findsOneWidget);
      await tap(tester, '放弃修改');
      expect(find.text('采纳清理 1 · 保留原文 2'), findsOneWidget);
      expect(find.text('3 / 4'), findsOneWidget);
      expect(currentText(tester), '原文第12行');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('embedded cleanup degrades without overflow in a narrow host', (
    tester,
  ) async {
    final fake = _Fake()
      ..total = 4
      ..windowTotal = 150;
    await fake.openEmbedded(
      tester,
      size: const Size(680, 600),
      inspection: _previewInspection,
    );
    expect(find.text('问题分类'), findsOneWidget);
    expect(find.text('处理后 · 2 章'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('review-category-toggle-广告类')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('review-category-panel-广告类')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('review-category-item-11')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('review-category-toggle-广告类')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tap(tester, '广告类');
    expect(find.text('2 / 4'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('review-line-12')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('review-line-12')));
    await tester.pumpAndSettle();
    expect(find.text('采纳清理 2 · 保留原文 1'), findsOneWidget);
    expect(find.text('已保留原文'), findsOneWidget);
    await enterRevision(tester, '窄窗修订');
    await tester.pump();
    await tap(tester, '保存修订');
    expect(find.text('已自定义修订'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('book info and export fill equal-height columns in the host', (
    tester,
  ) async {
    final fake = _Fake();
    tester.view.physicalSize = const Size(1180, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Future<void> pumpTab(int tab) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: DeskTheme.light,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 1144,
                height: 700,
                child: ReviewFlow(
                  key: ValueKey('layout-$tab'),
                  path: r'C:\示例\合成.txt',
                  fingerprint: 'fixed-hash',
                  inspection: _previewInspection,
                  initialTitle: '新稿',
                  preferences: const DesktopPreferences(
                    outputDirectory: r'C:\示例',
                  ),
                  initialTabIndex: tab,
                  onStepChanged: (_) {},
                  load: fake.load,
                  preview: fake.previewBodyLine,
                  write: fake.write,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pumpTab(1);
    final info = tester.getSize(find.byKey(const ValueKey('book-info-card')));
    final cover = tester.getSize(find.byKey(const ValueKey('cover-edit-card')));
    expect(
      tester
          .widget<WorkflowModule>(find.byKey(const ValueKey('book-info-card')))
          .title,
      '书目信息',
    );
    expect(
      tester
          .widget<WorkflowModule>(find.byKey(const ValueKey('cover-edit-card')))
          .title,
      '封面',
    );
    expect(info.height, closeTo(700, 0.1));
    expect(cover.height, closeTo(info.height, 0.1));
    await tester.enterText(
      find.byKey(const ValueKey('book-description')),
      '合成简介',
    );
    await tester.pump();
    expect(tester.takeException(), isNull);

    await pumpTab(3);
    final exportCover = tester.getSize(
      find.byKey(const ValueKey('export-cover-card')),
    );
    final exportDetails = tester.getSize(
      find.byKey(const ValueKey('export-details-card')),
    );
    expect(exportCover.height, closeTo(700, 0.1));
    expect(exportDetails.height, closeTo(exportCover.height, 0.1));
    await tap(tester, 'UTF-8 TXT');
    expect(find.textContaining('TXT 不受书目、排版和字体影响'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final size in [const Size(1180, 860), const Size(1280, 720)]) {
    testWidgets(
      'cover styles and layout controls fit without inner scrolling at $size',
      (tester) async {
        final fake = _Fake();
        double scrollExtent(String key) {
          final scrollable = find.descendant(
            of: find.byKey(ValueKey(key)),
            matching: find.byType(Scrollable),
          );
          return tester
              .state<ScrollableState>(scrollable)
              .position
              .maxScrollExtent;
        }

        await fake.openEmbedded(
          tester,
          size: size,
          inspection: _previewInspection,
          initialTabIndex: 1,
        );
        expect(
          find.byKey(const ValueKey('cover-settings-scroll')),
          findsOneWidget,
        );
        expect(scrollExtent('cover-settings-scroll'), 0);
        expect(
          tester
              .getSize(find.byKey(const ValueKey('cover-style-horizon')))
              .width,
          greaterThan(40),
        );
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await fake.openEmbedded(
          tester,
          size: size,
          inspection: _previewInspection,
          initialTabIndex: 2,
        );
        expect(
          find.byKey(const ValueKey('layout-controls-scroll')),
          findsOneWidget,
        );
        expect(scrollExtent('layout-controls-scroll'), 0);
        expect(find.text('排版预设'), findsOneWidget);
        expect(find.text('正文目录页'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('book info and layout stay usable in the minimum window', (
    tester,
  ) async {
    final fake = _Fake();
    await fake.openEmbedded(
      tester,
      size: const Size(940, 640),
      inspection: _previewInspection,
      initialTabIndex: 1,
    );
    expect(find.byKey(const ValueKey('cover-edit-card')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await fake.openEmbedded(
      tester,
      size: const Size(940, 640),
      inspection: _previewInspection,
      initialTabIndex: 2,
    );
    expect(find.text('排版预设'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final size in [
    const Size(940, 640),
    const Size(1180, 860),
    const Size(1280, 720),
  ]) {
    testWidgets('fixed review, long lines, words and export fit $size', (
      tester,
    ) async {
      final fake = _Fake()
        ..long = true
        ..total = 130;
      await fake.open(tester, size: size);
      expect(find.byType(ListView), findsNothing);
      for (final scroll in tester.widgetList<SingleChildScrollView>(
        find.byType(SingleChildScrollView),
      )) {
        expect(
          scroll.key,
          anyOf(
            const ValueKey('review-window-scroll'),
            const ValueKey('review-output-scroll'),
          ),
        );
      }
      await wheelSource(tester, 1);
      await tester.pumpAndSettle();
      expect(fake.windowStarts, contains(206));
      await tester.drag(find.byType(ReviewFlow), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(find.text('1 / 130'), findsOneWidget);
      await icon(tester, '下一个问题');
      await tap(tester, '保护词');
      await tester.enterText(find.byType(TextField), '保留这行');
      await tap(tester, '添加');
      await tap(tester, '导出');
      await tap(tester, 'UTF-8 TXT');
      await tap(tester, '开始导出');
      expect(fake.lastEdits, isEmpty);
    });
  }
}
