import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_desktop/workspace/desk_chrome.dart';
import 'package:jingshuge_desktop/workspace/desk_theme.dart';
import 'package:jingshuge_desktop/workspace/desk_workflow_chrome.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('step and action modules work standalone without DeskHome', (
    tester,
  ) async {
    final selected = <int>[];
    var backCalls = 0;
    var nextCalls = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: DeskTheme.light,
        home: Scaffold(
          body: Column(
            children: [
              DeskStepBar(
                step: 1,
                ready: true,
                labels: const ['甲', '乙', '丙'],
                numerals: const ['一', '二', '三'],
                keyPrefix: 'custom-step-',
                onSelect: selected.add,
              ),
              DeskActionBar(
                step: 1,
                stepCount: 3,
                canGoBack: true,
                onBack: () => backCalls++,
                nextLabel: '完成导出',
                onNext: () => nextCalls++,
                backLabel: '返回',
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final bars = tester.widgetList<DeskCard>(find.byType(DeskCard)).toList();
    expect(bars, hasLength(2));
    expect(bars.every((bar) => bar.radius == 12), isTrue);
    expect(bars.every((bar) => !bar.shadow), isTrue);
    expect(find.byKey(const ValueKey('custom-step-2')), findsOneWidget);
    expect(find.text('第 2 步 / 共 3 步'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('custom-step-3')));
    await tester.tap(find.text('返回'));
    await tester.tap(find.text('完成导出'));
    expect(selected, [2]);
    expect(backCalls, 1);
    expect(nextCalls, 1);
  });

  testWidgets(
    'step bar glides colors and connectors smoothly with fixed weight',
    (tester) async {
      final palette = DeskPalette.light;
      var step = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: DeskTheme.light,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => DeskStepBar(
                step: step,
                ready: true,
                labels: const ['甲', '乙', '丙'],
                numerals: const ['一', '二', '三'],
                keyPrefix: 'smooth-step-',
                onSelect: (value) => setState(() => step = value),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Color labelColor(String text) =>
          tester.widget<Text>(find.text(text)).style!.color!;
      double labelWeight(String text) => tester
          .widget<Text>(find.text(text))
          .style!
          .fontWeight!
          .value
          .toDouble();
      final endLabel = labelColor('丙');
      final endWeight = labelWeight('丙');
      expect(endLabel, palette.inkFaint);
      expect(endWeight, FontWeight.w500.value.toDouble());

      await tester.tap(find.byKey(const ValueKey('smooth-step-3')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));

      final midLabel = labelColor('丙');
      expect(midLabel, isNot(endLabel));
      expect(midLabel, isNot(palette.cinnabar));
      expect(labelWeight('丙'), FontWeight.w500.value.toDouble());

      await tester.pumpAndSettle();
      expect(labelColor('丙'), palette.cinnabar);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('slide bar slides bottom down and top up on tag change', (
    tester,
  ) async {
    Future<void> pumpBar({
      required bool visible,
      required Object tag,
      required DeskBarEdge edge,
      required String label,
    }) {
      return tester.pumpWidget(
        MaterialApp(
          theme: DeskTheme.light,
          home: Scaffold(
            body: Column(
              children: [
                if (edge == DeskBarEdge.top)
                  DeskSlideBar(
                    visible: visible,
                    transitionTag: tag,
                    edge: edge,
                    child: SizedBox(
                      height: 50,
                      child: Center(child: Text(label)),
                    ),
                  ),
                const Expanded(child: SizedBox()),
                if (edge == DeskBarEdge.bottom)
                  DeskSlideBar(
                    visible: visible,
                    transitionTag: tag,
                    edge: edge,
                    child: SizedBox(
                      height: 50,
                      child: Center(child: Text(label)),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    await pumpBar(
      visible: true,
      tag: false,
      edge: DeskBarEdge.bottom,
      label: '底栏',
    );
    await tester.pumpAndSettle();
    final bottomBefore = tester.getTopLeft(find.text('底栏')).dy;

    await pumpBar(
      visible: false,
      tag: true,
      edge: DeskBarEdge.bottom,
      label: '底栏',
    );
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.getTopLeft(find.text('底栏')).dy, greaterThan(bottomBefore));
    final bottomOpacity = tester.widget<Opacity>(
      find.ancestor(of: find.text('底栏'), matching: find.byType(Opacity)).first,
    );
    expect(bottomOpacity.opacity, inExclusiveRange(0.0, 1.0));
    await tester.pumpAndSettle();
    expect(find.text('底栏'), findsNothing);

    await pumpBar(
      visible: true,
      tag: false,
      edge: DeskBarEdge.top,
      label: '步骤条',
    );
    await tester.pumpAndSettle();
    final topBefore = tester.getTopLeft(find.text('步骤条')).dy;

    await pumpBar(
      visible: false,
      tag: true,
      edge: DeskBarEdge.top,
      label: '步骤条',
    );
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.getTopLeft(find.text('步骤条')).dy, lessThan(topBefore));
    await tester.pumpAndSettle();
    expect(find.text('步骤条'), findsNothing);

    await pumpBar(
      visible: true,
      tag: false,
      edge: DeskBarEdge.top,
      label: '顶栏模块',
    );
    await pumpBar(
      visible: false,
      tag: false,
      edge: DeskBarEdge.top,
      label: '顶栏模块',
    );
    await tester.pump();
    expect(find.text('顶栏模块'), findsNothing);
  });
}
