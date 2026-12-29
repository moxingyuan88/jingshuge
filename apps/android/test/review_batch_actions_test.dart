import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:jingshuge_cover_art/review_batch_actions.dart';
import 'package:jingshuge_android/core/engine/book_probe.dart';
import 'package:jingshuge_android/features/home/home_controller.dart';
import 'package:jingshuge_android/features/home/manual_revision_controller.dart';
import 'package:jingshuge_android/features/home/widgets/cleanup_review_module.dart';

import 'support/fakes.dart';

void main() {
  testWidgets(
    'mobile batch controls sit below decisions and book scope preserves overrides',
    (tester) async {
      tester.view.physicalSize = const Size(320, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final engine = FakeEngine(
        reviewRows: const [
          CleanupSuggestion(
            line: 3,
            reason: '章节尾标记',
            original: '甲',
            replacement: '',
            deleteLine: true,
          ),
          CleanupSuggestion(
            line: 7,
            reason: '章节尾标记',
            original: '乙',
            replacement: '',
            deleteLine: true,
          ),
          CleanupSuggestion(
            line: 9,
            reason: '章节尾标记',
            original: '丙',
            replacement: '',
            deleteLine: true,
          ),
          CleanupSuggestion(
            line: 11,
            reason: '自定义规则',
            categoryCode: 'custom',
            original: '丁',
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
      await home.loadCompleteReview();
      home.setSuggestionAccepted(3, false);
      manual.saveReplacementAt(7, '手工修订');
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
      await tester.ensureVisible(
        find.byKey(const ValueKey('cleanup-category-其他')),
      );
      await tester.tap(find.byKey(const ValueKey('cleanup-category-其他')));
      await tester.pumpAndSettle();
      expect(find.byType(ReviewBatchActions), findsOneWidget);
      expect(find.byKey(const ValueKey('review-accept-visible')), findsNothing);
      final batch = find.byKey(const ValueKey('review-batch-category'));
      await tester.ensureVisible(batch);
      expect(
        tester.getRect(batch).top,
        greaterThan(
          tester.getRect(find.byKey(const ValueKey('review-edit-line'))).bottom,
        ),
      );
      await tester.tap(batch);
      await tester.pumpAndSettle();
      expect(home.acceptedLines, {9});
      expect(home.keptLines, {3});
      expect(manual.revisionFor(7)!.replacement, '手工修订');
      await tester.ensureVisible(
        find.byKey(const ValueKey('review-batch-book')),
      );
      await tester.tap(find.byKey(const ValueKey('review-batch-book')));
      await tester.pumpAndSettle();
      expect(home.acceptedLines, {9, 11});
      expect(home.keptLines, {3});
      expect(
        find.byKey(const ValueKey('cleanup-completed-collapsed')),
        findsOneWidget,
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('cleanup-undo-batch')),
      );
      await tester.tap(find.byKey(const ValueKey('cleanup-undo-batch')));
      await tester.pumpAndSettle();
      expect(home.acceptedLines, {9});
      expect(manual.revisionFor(7)!.replacement, '手工修订');
      expect(tester.takeException(), isNull);
    },
  );
}
