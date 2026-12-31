import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_cover_art/choice_controls.dart';
import 'package:jingshuge_cover_art/reader_preview_body.dart';
import 'package:jingshuge_android/core/engine/book_layout.dart';
import 'package:jingshuge_android/core/engine/book_probe.dart';
import 'package:jingshuge_android/features/home/home_page.dart';
import 'package:jingshuge_android/features/home/widgets/layout_card.dart';
import 'package:jingshuge_reader_profile/reader_profile.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fakes.dart';

void main() {
  testWidgets('layout card applies all presets, marks tweaks and resets', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    BookLayoutInput? latest;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: LayoutCard(
              previewText: '　　第一段已经结束。\n第二段也已经结束！\n软换行没有句末\n继续这一段。',
              onChanged: (value) => latest = value,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    double topOf(String name) =>
        tester.getTopLeft(find.byKey(ValueKey('layout-reader-$name'))).dy;
    expect(topOf('wechat'), closeTo(topOf('generic'), .5));
    expect(topOf('qqreader'), closeTo(topOf('generic'), .5));
    expect(topOf('duokan'), greaterThan(topOf('generic')));

    for (final profile in ReaderProfile.values) {
      final finder = find.byKey(ValueKey('layout-reader-${profile.name}'));
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();

      expect(latest!.readerProfile, profile);
      expect(latest!.readerLayout, profile.readerLayout);
      expect(latest!.mergeLines, profile.mergeLines);
      expect(latest!.tocPage, profile.tocPage);
      expect(latest!.usesDefaultMetrics, isTrue);
      expect(
        tester
            .widget<ChoiceButton>(
              find.byKey(ValueKey('layout-reader-${profile.name}')),
            )
            .selected,
        isTrue,
      );
      final buttonRect = tester.getRect(finder);
      expect(buttonRect.height, greaterThanOrEqualTo(44));
      final preview = tester.widget<ReaderPreviewBody>(
        find.byType(ReaderPreviewBody),
      );
      expect(
        preview.indentEm,
        profile.readerLayout == 'no-indent'
            ? 0
            : (profile.readerLayout == 'indent-css' ? 2 : 2),
      );
      expect(preview.paragraphGapEm, profile.previewParagraphGapEm);
      expect(
        find.byKey(const ValueKey('reader-profile-modified')),
        findsNothing,
      );
    }

    // Paragraph mode change shows modified badge; re-tap restores snapshot.
    final koboButton = find.byKey(const ValueKey('layout-reader-kobo'));
    await tester.ensureVisible(koboButton);
    await tester.tap(koboButton);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('layout-paragraph-preserve')));
    await tester.pumpAndSettle();
    expect(latest!.readerLayout, 'preserve');
    expect(latest!.readerProfile, ReaderProfile.kobo);
    expect(
      find.byKey(const ValueKey('reader-profile-modified')),
      findsOneWidget,
    );

    // Disabling default metrics uses the preset's own metric values (180%).
    await tester.tap(find.byKey(const ValueKey('layout-metrics-toggle')));
    await tester.pumpAndSettle();
    final toggleRect = tester.getRect(
      find.byKey(const ValueKey('layout-metrics-toggle')),
    );
    expect(toggleRect.height, greaterThanOrEqualTo(48));

    await tester.tap(find.widgetWithText(SwitchListTile, '使用默认字号与间距'));
    await tester.pumpAndSettle();
    expect(latest!.lineHeightPercent, ReaderProfile.kobo.lineHeightPercent);
    expect(latest!.fontSizePercent, ReaderProfile.kobo.fontSizePercent);

    await tester.tap(koboButton);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reader-profile-modified')), findsNothing);
    expect(latest!.usesDefaultMetrics, isTrue);
    expect(latest!.readerLayout, 'standard');
    expect(tester.takeException(), isNull);
  });

  testWidgets('reader buttons stay clean on narrow screen with larger text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.3)),
          child: child!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: LayoutCard(onChanged: (_) {}),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final profile in ReaderProfile.values) {
      final finder = find.byKey(ValueKey('layout-reader-${profile.name}'));
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ChoiceButton>(
              find.byKey(ValueKey('layout-reader-${profile.name}')),
            )
            .selected,
        isTrue,
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('simple preset choice carries into detail export to engine', (
    tester,
  ) async {
    for (final profile in [
      ReaderProfile.wechat,
      ReaderProfile.zhangyue,
      ReaderProfile.qqreader,
      ReaderProfile.migu,
      ReaderProfile.readest,
      ReaderProfile.kobo,
    ]) {
      tester.view.physicalSize = const Size(400, 880);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final engine = FakeEngine(
        probeResult: const BookProbeResult(
          name: '样书.txt',
          path: '/cache/sample.txt',
          fingerprint: 'sample-fp',
          sourceFormat: 'txt',
          encoding: 'UTF-8',
          inputBytes: 2048,
          lineCount: 120,
          volumeCount: 1,
          chapterCount: 2,
          candidateCount: 12,
          characterCount: 4321,
          volumes: [],
        ),
      );
      final platform = FakePlatform();
      var simple = true;
      StateSetter? outerSetState;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              outerSetState = setState;
              return HomePage(
                platform: platform,
                engine: engine,
                simpleMode: simple,
                onSimpleModeChanged: (value) => setState(() => simple = value),
                pickBook: () async => XFile('cache/sample.txt', name: '样书.txt'),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('simple-pick-book')));
      await tester.pumpAndSettle();

      final readerKey = ValueKey('simple-reader-${profile.name}');
      await tester.ensureVisible(find.byKey(readerKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(readerKey));
      await tester.pumpAndSettle();

      outerSetState!(() => simple = false);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('workflow-dock-4')));
      await tester.pumpAndSettle();

      final exportButton = find.text('导出 EPUB 并打开应用');
      await tester.ensureVisible(exportButton);
      await tester.pumpAndSettle();
      await tester.tap(exportButton);
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)),
      );
      await tester.pumpAndSettle();

      final options = engine.lastRequest?.options;
      expect(options, isNotNull, reason: profile.id);
      expect(options!.layout.readerProfile, profile);
      expect(options.layout.readerLayout, profile.readerLayout);
      expect(options.layout.mergeLines, isTrue);
      expect(options.layout.tocPage, isFalse);
      expect(options.layout.usesDefaultMetrics, isTrue);
      expect(options.layout.readerProfile.css, isNotEmpty);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });
}
