import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_desktop/src/rust/api.dart' as api;
import 'package:jingshuge_cover_art/workflow_module.dart';
import 'package:jingshuge_desktop/workspace/book_inspection.dart';
import 'package:jingshuge_desktop/workspace/desk_chrome.dart';
import 'package:jingshuge_desktop/workspace/desk_home.dart';
import 'package:jingshuge_desktop/workspace/desk_theme.dart';
import 'package:jingshuge_desktop/workspace/desktop_data.dart';
import 'package:material_ui/material_ui.dart';

const _book = BookInspection(
  encoding: 'UTF-8',
  inputBytes: 120,
  characterCount: 40,
  lineCount: 3,
  strictCandidateCount: 1,
  looseOnlyCandidateCount: 0,
  previewTruncated: false,
  candidates: [],
  fingerprint: 'synthetic',
  suggestedTitle: '合成书稿',
  outline: BookOutline(
    volumeCount: 1,
    chapterCount: 1,
    loose: false,
    repeatedHeaders: 0,
    recoveredNumbers: 0,
    volumes: [
      OutlineVolume(
        name: '第一卷',
        startLine: 1,
        chapterCount: 1,
        chapters: [
          OutlineChapter(
            index: 0,
            title: '第一章',
            number: 1,
            startLine: 1,
            endLineInclusive: 3,
            characterCount: 40,
          ),
        ],
      ),
    ],
  ),
);

void main() {
  for (final size in [const Size(940, 640), const Size(1440, 1000)]) {
    testWidgets('all six steps align cards with fixed actions at $size', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        MaterialApp(
          theme: size.width < 1000 ? DeskTheme.dark : DeskTheme.light,
          home: DeskHome(
            engineConnected: true,
            preferences: const DesktopPreferences(simpleMode: false),
            bookPicker: () async => XFile('synthetic.txt'),
            inspectionService: (_) async => _book,
            reviewLoader: ({
              required path,
              required fingerprint,
              required allowlist,
              required offset,
            }) async => const api.ReviewPage(total: 0, offset: 0, rows: []),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('welcome-pick-button')));
      await tester.pumpAndSettle();
      final footer = find.byKey(const ValueKey('workflow-actions'));
      final bounds = tester.getRect(footer);
      expect(bounds.width, size.width < 1000 ? 900 : 1160);
      for (var step = 1; step <= 6; step++) {
        if (step > 1) {
          await tester.tap(find.widgetWithText(FilledButton, '下一步'));
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull);
        expect(find.text('第 $step 步 / 共 6 步'), findsOneWidget);
        expect(tester.getRect(footer), bounds);
        final panels = find
            .byWidgetPredicate(
              (widget) => widget is DeskCard || widget is WorkflowModule,
            )
            .evaluate()
            .where((e) => e.widget.key != const ValueKey('workflow-actions'))
            .toList();
        expect(panels, isNotEmpty);
        final rects = panels
            .map((e) => tester.getRect(find.byWidget(e.widget)))
            .toList();
        expect(
          rects.any((r) => (r.left - bounds.left).abs() < .01),
          isTrue,
          reason: 'left edge of step $step',
        );
        expect(
          rects.any((r) => (r.right - bounds.right).abs() < .01),
          isTrue,
          reason: 'right edge of step $step',
        );
      }
    });
  }
}
