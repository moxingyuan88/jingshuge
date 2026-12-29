import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_cover_art/review_category_badge.dart';
import 'package:material_ui/material_ui.dart';
import 'package:jingshuge_cover_art/review_hit_text.dart';
import 'package:jingshuge_cover_art/choice_controls.dart';
import 'package:jingshuge_android/app/app_theme.dart';

void main() {
  for (final style in AppThemeStyle.values) {
    for (final brightness in Brightness.values) {
      testWidgets('hit and selected state follow $style / $brightness', (
        tester,
      ) async {
        final theme = buildAppTheme(brightness, style: style);
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: const Scaffold(
              body: Column(
                children: [
                  ReviewHitText(prefix: '保留正文。', hit: '站点推广', suffix: '后续文字。'),
                  ChoiceButton(
                    label: '采纳清理',
                    selected: true,
                    onTap: null,
                    trailing: ReviewCategoryBadge(
                      key: ValueKey('selected-badge'),
                      label: '已清理',
                      resolved: true,
                      onSelected: true,
                    ),
                  ),
                  ReviewCategoryBadge(
                    key: ValueKey('plain-badge'),
                    label: '待确认 2',
                    resolved: false,
                  ),
                ],
              ),
            ),
          ),
        );
        final hitWidget = tester.widget<SelectableText>(
          find.byType(SelectableText),
        );
        final spans = hitWidget.textSpan!.children!.cast<TextSpan>();
        final highlighted = spans.firstWhere((span) => span.text == '站点推广');
        expect(
          highlighted.style!.backgroundColor,
          theme.colorScheme.primaryContainer,
        );
        expect(highlighted.style!.color, theme.colorScheme.onPrimaryContainer);
        expect(highlighted.style!.fontWeight, FontWeight.w700);
        final panel = tester.widget<Container>(
          find
              .descendant(
                of: find.byType(ReviewHitText),
                matching: find.byType(Container),
              )
              .first,
        );
        final decoration = panel.decoration! as BoxDecoration;
        expect(
          (decoration.border! as Border).left.color,
          theme.colorScheme.primary,
        );
        for (final selected in [false, true]) {
          final badge = find.byKey(
            ValueKey(selected ? 'selected-badge' : 'plain-badge'),
          );
          final text = tester.widget<Text>(
            find.descendant(of: badge, matching: find.byType(Text)),
          );
          expect(
            text.style!.color,
            selected
                ? theme.colorScheme.onPrimary
                : theme.colorScheme.onPrimaryContainer,
          );
          final background = tester.widget<Container>(
            find.descendant(of: badge, matching: find.byType(Container)),
          );
          expect(
            (background.decoration! as BoxDecoration).color,
            selected
                ? theme.colorScheme.onPrimary.withValues(alpha: .16)
                : theme.colorScheme.primaryContainer,
          );
        }
        expect(tester.takeException(), isNull);
      });
    }
  }
}
