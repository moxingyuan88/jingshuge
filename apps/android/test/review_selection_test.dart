import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:jingshuge_cover_art/choice_controls.dart';
import 'package:jingshuge_cover_art/review_hit_text.dart';
import 'package:jingshuge_android/core/engine/book_probe.dart';
import 'package:jingshuge_android/core/engine/export_options.dart';
import 'package:jingshuge_android/core/session/session_snapshot.dart';
import 'package:jingshuge_android/features/home/home_controller.dart';
import 'package:jingshuge_android/features/home/manual_revision_controller.dart';
import 'package:jingshuge_android/features/home/widgets/cleanup_review_module.dart';
import 'package:jingshuge_android/features/home/widgets/manual_revision_module.dart';

import 'support/fakes.dart';

void main() {
  testWidgets(
    'shared controls visibly select defaults; pending requires an explicit decision',
    (tester) async {
      final engine = FakeEngine(
        reviewRows: const [
          CleanupSuggestion(
            line: 3,
            reason: '推广水印',
            original: '广告',
            replacement: '',
            deleteLine: true,
          ),
          CleanupSuggestion(
            line: 7,
            reason: '独立分隔线',
            original: '---',
            replacement: '',
            deleteLine: true,
          ),
          CleanupSuggestion(
            line: 11,
            reason: '章节尾标记',
            original: '本章完',
            replacement: '',
            deleteLine: true,
          ),
        ],
      );
      final home = HomeController(platform: FakePlatform(), engine: engine)
        ..adoptProbe(engine.probeResult);
      final manual = ManualRevisionController(
        engine: engine,
        currentBook: () => home.probe,
      );
      addTearDown(home.dispose);
      addTearDown(manual.dispose);
      await home.loadReview();
      expect(home.acceptedLines, {3, 7});
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CleanupReviewModule(controller: home, manual: manual),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      bool selected(String key) =>
          tester.widget<ChoiceButton>(find.byKey(ValueKey(key))).selected;
      // The pending category opens first; completed defaults can be reopened.
      expect(selected('review-accept-cleanup'), false);
      await tester.tap(find.byKey(const ValueKey('cleanup-category-广告类')));
      await tester.pumpAndSettle();
      expect(selected('review-accept-cleanup'), true);
      expect(find.byType(ReviewHitText), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const ValueKey('cleanup-category-其他')),
      );
      await tester.tap(find.byKey(const ValueKey('cleanup-category-其他')));
      await tester.pumpAndSettle();
      expect(selected('review-accept-cleanup'), false);
      expect(selected('review-keep-original'), false);
      expect(find.text('待确认 · 尚未采纳'), findsOneWidget);
      expect(
        await home.exportEpub(const ExportOptions(title: '测试', author: '')),
        false,
      );
      expect(home.exportMessage, contains('待确认'));
      await tester.ensureVisible(
        find.byKey(const ValueKey('review-keep-original')),
      );
      await tester.tap(find.byKey(const ValueKey('review-keep-original')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('cleanup-completed-collapsed')),
        findsOneWidget,
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('cleanup-category-其他')),
      );
      await tester.tap(find.byKey(const ValueKey('cleanup-category-其他')));
      await tester.pumpAndSettle();
      expect(selected('review-keep-original'), true);
      expect(
        await tester.runAsync(
          () => home.exportEpub(const ExportOptions(title: '测试', author: '')),
        ),
        true,
      );
      expect(engine.lastRequest!.keptLines, [11]);
    },
  );

  test(
    'new session keeps pending distinct from explicitly kept lines',
    () async {
      const snapshot = SessionSnapshot(
        fingerprint: 'x',
        fileName: 'x.txt',
        sourceName: 'x.txt',
        title: '',
        author: '',
        accepted: {3},
        kept: {7},
      );
      final restored = SessionSnapshot.decode(snapshot.encode());
      expect(restored.kept, {7});
      final engine = FakeEngine(
        reviewRows: const [
          CleanupSuggestion(
            line: 3,
            reason: '推广水印',
            original: '广告',
            replacement: '',
            deleteLine: true,
          ),
          CleanupSuggestion(
            line: 7,
            reason: '章节尾标记',
            original: '本章完',
            replacement: '',
            deleteLine: true,
          ),
          CleanupSuggestion(
            line: 11,
            reason: '章节尾标记',
            original: '本章完',
            replacement: '',
            deleteLine: true,
          ),
        ],
      );
      final home = HomeController(platform: FakePlatform(), engine: engine);
      addTearDown(home.dispose);
      home.adoptProbe(
        engine.probeResult,
        accepted: restored.accepted,
        kept: restored.kept,
      );
      await home.loadReview();
      expect(home.pendingConfirmations([]), 1);
      expect(home.keptLines, {7});
    },
  );

  testWidgets(
    'manual revision selects a paragraph, updates it, and protects unsaved drafts',
    (tester) async {
      final engine = FakeEngine();
      final home = HomeController(platform: FakePlatform(), engine: engine)
        ..adoptProbe(engine.probeResult);
      final manual = ManualRevisionController(
        engine: engine,
        currentBook: () => home.probe,
      );
      addTearDown(home.dispose);
      addTearDown(manual.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ManualRevisionModule(controller: manual, home: home),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('选取正文段落'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('body-picker-line-3')));
      await tester.pumpAndSettle();
      expect(manual.loadedLine, 3);
      final editor = find.byKey(const ValueKey('manual-inline-replacement'));
      await tester.enterText(editor, '第一版正文');
      await tester.ensureVisible(find.text('保存改行'));
      await tester.tap(find.text('保存改行'));
      await tester.pumpAndSettle();
      expect(manual.revisionFor(3)!.replacement, '第一版正文');
      await tester.enterText(editor, '第二版正文');
      await tester.ensureVisible(find.text('更新修订'));
      await tester.tap(find.text('更新修订'));
      await tester.pumpAndSettle();
      expect(manual.count, 1);
      expect(manual.revisionFor(3)!.replacement, '第二版正文');
      await tester.enterText(editor, '未保存草稿');
      await tester.ensureVisible(find.text('选取正文段落'));
      await tester.tap(find.text('选取正文段落'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('body-picker-line-4')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('body-picker-line-4')));
      await tester.pumpAndSettle();
      expect(find.text('当前修订尚未保存'), findsOneWidget);
      await tester.tap(find.text('继续编辑'));
      await tester.pumpAndSettle();
      expect(manual.loadedLine, 3);
      expect(tester.widget<TextField>(editor).controller!.text, '未保存草稿');
    },
  );
}
