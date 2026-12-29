import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:jingshuge_cover_art/review_issue_navigation.dart';
import 'package:jingshuge_android/app/app_theme.dart';
import 'package:jingshuge_android/core/engine/book_probe.dart';
import 'package:jingshuge_android/features/home/home_controller.dart';
import 'package:jingshuge_android/features/home/manual_revision_controller.dart';
import 'package:jingshuge_android/features/home/widgets/cleanup_review_module.dart';

import 'support/fakes.dart';

void main() {
  for (final style in AppThemeStyle.values) {
    for (final brightness in Brightness.values) {
      testWidgets(
        'shared issue actions have theme feedback and disabled bounds $style $brightness',
        (tester) async {
          final theme = buildAppTheme(brightness, style: style);
          var taps = 0;
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 240,
                    child: MediaQuery(
                      data: const MediaQueryData(
                        textScaler: TextScaler.linear(1.25),
                      ),
                      child: ReviewIssueNavigation(
                        positionLabel: '1 / 2',
                        onPrevious: null,
                        onNext: () => taps++,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          final previous = tester.widget<OutlinedButton>(
            find.byKey(const ValueKey('review-issue-previous')),
          );
          final next = tester.widget<FilledButton>(
            find.byKey(const ValueKey('review-issue-next')),
          );
          expect(previous.onPressed, isNull);
          expect(next.style!.enableFeedback, true);
          expect(
            next.style!.textStyle!.resolve({})!.fontFamily,
            theme.textTheme.labelLarge!.fontFamily,
          );
          expect(
            next.style!.backgroundColor!.resolve({}),
            theme.colorScheme.primary,
          );
          expect(
            next.style!.foregroundColor!.resolve({}),
            theme.colorScheme.onPrimary,
          );
          expect(
            next.style!.overlayColor!.resolve({WidgetState.pressed}),
            theme.colorScheme.onPrimary.withValues(alpha: .20),
          );
          expect(next.style!.side!.resolve({WidgetState.focused})!.width, 2);
          await tester.tap(find.byKey(const ValueKey('review-issue-previous')));
          expect(taps, 0);
          await tester.tap(find.byKey(const ValueKey('review-issue-next')));
          await tester.pumpAndSettle();
          expect(taps, 1);
          expect(
            tester
                .getSize(find.byKey(const ValueKey('review-issue-next')))
                .height,
            greaterThanOrEqualTo(48),
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets(
    'mobile shared issue controls sit below decisions, navigate without deciding and stop at ends',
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
            original: '第一处问题',
            replacement: '',
            deleteLine: true,
          ),
          CleanupSuggestion(
            line: 99,
            reason: '章节尾标记',
            original: '第二处问题',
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
      expect(find.byType(ReviewIssueNavigation), findsOneWidget);
      expect(find.byKey(const ValueKey('cleanup-next-pending')), findsNothing);
      expect(find.byTooltip('下一条'), findsNothing);
      final next = find.byKey(const ValueKey('review-issue-next'));
      await tester.ensureVisible(next);
      expect(
        tester.getRect(next).top,
        greaterThan(
          tester.getRect(find.byKey(const ValueKey('review-edit-line'))).bottom,
        ),
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.byKey(const ValueKey('review-issue-previous')),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(find.textContaining('原稿第 99 行'), findsOneWidget);
      expect(find.text('2 / 2'), findsOneWidget);
      expect(tester.widget<FilledButton>(next).onPressed, isNull);
      expect(home.acceptedLines, isEmpty);
      expect(home.keptLines, isEmpty);
      await tester.ensureVisible(
        find.byKey(const ValueKey('review-issue-previous')),
      );
      await tester.tap(find.byKey(const ValueKey('review-issue-previous')));
      await tester.pumpAndSettle();
      expect(find.textContaining('原稿第 3 行'), findsOneWidget);
      expect(find.text('1 / 2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
