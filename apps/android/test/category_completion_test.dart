import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:jingshuge_cover_art/review_category_badge.dart';
import 'package:jingshuge_android/core/engine/book_probe.dart';
import 'package:jingshuge_android/core/engine/engine_gateway.dart';
import 'package:jingshuge_android/features/home/home_controller.dart';
import 'package:jingshuge_android/features/home/manual_revision_controller.dart';
import 'package:jingshuge_android/features/home/widgets/cleanup_review_module.dart';

import 'support/fakes.dart';

const ad = CleanupSuggestion(
  line: 3,
  reason: '广告',
  original: '广告',
  replacement: '',
  deleteLine: true,
);
const url = CleanupSuggestion(
  line: 5,
  reason: '整行网址',
  original: '示例网址',
  replacement: '',
  deleteLine: true,
);
const other = CleanupSuggestion(
  line: 7,
  reason: '章节尾标记',
  original: '章尾',
  replacement: '',
  deleteLine: true,
);

class LaterPending extends FakeEngine {
  final Completer<void> next = Completer<void>();
  @override
  Future<ReviewSuggestionsPage> reviewBook(
    BookProbeResult book, {
    int offset = 0,
  }) async {
    if (offset > 0) await next.future;
    return ReviewSuggestionsPage(total: 2, rows: offset == 0 ? [ad] : [other]);
  }
}

class FailingLaterPage extends FakeEngine {
  bool fail = true;
  @override
  Future<ReviewSuggestionsPage> reviewBook(
    BookProbeResult book, {
    int offset = 0,
  }) async {
    if (offset > 0 && fail) throw StateError('later page unavailable');
    return ReviewSuggestionsPage(total: 2, rows: offset == 0 ? [ad] : [other]);
  }
}

void main() {
  testWidgets(
    'failed inventory stays unconfirmed and retry opens pending work',
    (tester) async {
      final engine = FailingLaterPage();
      final home = HomeController(platform: FakePlatform(), engine: engine)
        ..adoptProbe(engine.probeResult);
      final manual = ManualRevisionController(
        engine: engine,
        currentBook: () => home.probe,
      );
      addTearDown(home.dispose);
      addTearDown(manual.dispose);
      await home.loadReview();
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
      expect(find.text('已清理'), findsNothing);
      expect(find.text('未能检查全部清理建议，请重试。'), findsOneWidget);
      engine.fail = false;
      await tester.ensureVisible(find.textContaining('载入更多'));
      await tester.tap(find.textContaining('载入更多'));
      await tester.pumpAndSettle();
      expect(find.textContaining('原稿第 7 行'), findsOneWidget);
      expect(
        tester
            .widget<ReviewCategoryBadge>(
              find.byKey(const ValueKey('cleanup-status-其他')),
            )
            .label,
        '待确认 1',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'completed categories fold, pending opens, final decision folds and reopening preserves choices',
    (tester) async {
      final engine = FakeEngine(reviewRows: [ad, url, other]);
      final home = HomeController(platform: FakePlatform(), engine: engine)
        ..adoptProbe(engine.probeResult);
      final manual = ManualRevisionController(
        engine: engine,
        currentBook: () => home.probe,
      );
      addTearDown(home.dispose);
      addTearDown(manual.dispose);
      await home.loadReview();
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
      String status(String name) => tester
          .widget<ReviewCategoryBadge>(
            find.byKey(ValueKey('cleanup-status-$name')),
          )
          .label;
      expect(status('广告类'), '已清理');
      expect(status('章尾与网址'), '待确认 1');
      expect(find.textContaining('原稿第 5 行'), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const ValueKey('review-keep-original')),
      );
      await tester.tap(find.byKey(const ValueKey('review-keep-original')));
      await tester.pumpAndSettle();
      expect(status('章尾与网址'), '已确认');
      expect(find.textContaining('原稿第 7 行'), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const ValueKey('review-batch-category')),
      );
      await tester.tap(find.byKey(const ValueKey('review-batch-category')));
      await tester.pumpAndSettle();
      expect(status('其他'), '已清理');
      expect(
        find.byKey(const ValueKey('cleanup-completed-collapsed')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('review-current-card')), findsNothing);
      await tester.ensureVisible(
        find.byKey(const ValueKey('cleanup-undo-batch')),
      );
      await tester.tap(find.byKey(const ValueKey('cleanup-undo-batch')));
      await tester.pumpAndSettle();
      expect(status('其他'), '待确认 1');
      expect(find.textContaining('原稿第 7 行'), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const ValueKey('cleanup-category-广告类')),
      );
      await tester.tap(find.byKey(const ValueKey('cleanup-category-广告类')));
      await tester.pumpAndSettle();
      expect(find.textContaining('原稿第 3 行'), findsOneWidget);
      expect(home.acceptedLines, contains(3));
      expect(home.keptLines, {5});
    },
  );

  testWidgets('unloaded pages never produce a false finished badge', (
    tester,
  ) async {
    final engine = LaterPending();
    final home = HomeController(platform: FakePlatform(), engine: engine)
      ..adoptProbe(engine.probeResult);
    final manual = ManualRevisionController(
      engine: engine,
      currentBook: () => home.probe,
    );
    addTearDown(home.dispose);
    addTearDown(manual.dispose);
    await home.loadReview();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CleanupReviewModule(controller: home, manual: manual),
          ),
        ),
      ),
    );
    await tester.pump();
    final badge = tester.widget<ReviewCategoryBadge>(
      find.byKey(const ValueKey('cleanup-status-广告类')),
    );
    expect(badge.resolved, false);
    expect(badge.label, '核对中');
    engine.next.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('原稿第 7 行'), findsOneWidget);
    expect(
      tester
          .widget<ReviewCategoryBadge>(
            find.byKey(const ValueKey('cleanup-status-其他')),
          )
          .label,
      '待确认 1',
    );
  });
}
