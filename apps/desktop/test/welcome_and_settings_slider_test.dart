import 'dart:io';

import 'package:jingshuge_cover_art/mode_switch_slider.dart';
import 'package:file_selector/file_selector.dart';
import 'package:jingshuge_desktop/workspace/book_inspection.dart';
import 'package:jingshuge_desktop/workspace/desk_drawer.dart';
import 'package:jingshuge_desktop/workspace/desk_home.dart';
import 'package:jingshuge_desktop/workspace/desk_theme.dart';
import 'package:jingshuge_desktop/workspace/desktop_data.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemoryStore extends DesktopStore {
  _MemoryStore({this.session}) : super(Directory(''));

  final Map<String, dynamic>? session;

  @override
  Future<Map<String, dynamic>?> readSession() async => session;

  @override
  Future<void> writeSession(Map<String, Object?> session) async {}

  @override
  Future<void> clearSession() async {}
}

void main() {
  testWidgets(
    'welcome card uses theme art, highlights formats and makes whole frame clickable',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = _MemoryStore();
      var pickCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: DeskTheme.light,
          home: DeskHome(
            preferences: const DesktopPreferences(simpleMode: true),
            store: store,
            bookPicker: () async {
              pickCount++;
              return null;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final recover = find.byKey(const ValueKey('welcome-recover-button'));
      final card = find.byKey(const ValueKey('welcome-pick-card'));
      expect(card, findsOneWidget);
      expect(
        recover,
        findsNothing,
        reason: 'no recovery control without a saved workflow',
      );
      expect(find.text('把书稿拖到这里'), findsOneWidget);
      expect(find.text('自动分章、清理正文，确认后就能导出'), findsOneWidget);
      for (final format in ['TXT', 'EPUB', 'DOCX']) {
        expect(find.text(format), findsOneWidget);
      }
      expect(
        find.byType(CustomPaint),
        findsWidgets,
        reason: 'theme print uses vector art',
      );
      expect(find.text('提取文字'), findsNothing);

      final fastCardRect = tester.getRect(card);

      await tester.tap(find.byKey(const ValueKey('mode-detailed')));
      await tester.pumpAndSettle();
      expect(find.text('把书稿拖到这里'), findsOneWidget);
      expect(find.text('逐章核对目录和正文，再调整排版'), findsOneWidget);
      expect(find.text('TXT'), findsOneWidget);
      expect(find.text('提取文字'), findsNothing);
      expect(recover, findsNothing);
      expect(tester.getRect(card), fastCardRect);
      final dropRect = tester.getRect(
        find.byKey(const ValueKey('welcome-drop-area')),
      );
      await tester.tapAt(Offset(dropRect.center.dx, dropRect.top + 18));
      await tester.pumpAndSettle();
      expect(
        pickCount,
        1,
        reason: 'any point inside the frame triggers picker',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'recovery appears below format labels only for a valid saved workflow',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final directory = await tester.runAsync(
        () => Directory.systemTemp.createTemp('jsg-recovery-'),
      );
      addTearDown(() => directory!.deleteSync(recursive: true));
      final manuscript = File('${directory!.path}/sample.txt');
      await tester.runAsync(() => manuscript.writeAsString('synthetic sample'));
      final store = _MemoryStore(
        session: {
          'path': manuscript.path,
          'fingerprint': 'synthetic-fingerprint',
          'step': 0,
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: DeskTheme.light,
          home: DeskHome(
            preferences: const DesktopPreferences(
              simpleMode: true,
              autoCheckUpdates: false,
            ),
            store: store,
            bookPicker: () async => null,
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 500));
      final recovery = find.byKey(const ValueKey('welcome-recover-button'));
      expect(recovery, findsOneWidget);
      expect(
        tester.getTopLeft(recovery).dy,
        greaterThan(tester.getBottomRight(find.text('DOCX')).dy),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('settings tabs reuse widened capsule slider with tap and drag', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 920);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: DeskTheme.light,
        home: Scaffold(
          body: Align(
            alignment: Alignment.centerRight,
            child: SizedBox(
              width: 435,
              height: 860,
              child: DeskSettingsDrawer(
                preferences: const DesktopPreferences(),
                onChanged: (_) {},
                onClose: () {},
                onAbout: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final sliderFinder = find.byKey(const ValueKey('settings-tab-slider'));
    expect(sliderFinder, findsOneWidget);
    final slider = tester.widget<ModeSwitchSlider>(sliderFinder);
    expect(slider.optionLabels, hasLength(4));
    expect(slider.width, greaterThan(380));
    expect(
      find.descendant(of: sliderFinder, matching: find.byType(InkWell)),
      findsNothing,
      reason: 'capsule slider uses GestureDetector, never grey InkWell film',
    );

    await tester.tap(find.text('正文清理'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-words')), findsOneWidget);
    expect(tester.widget<ModeSwitchSlider>(sliderFinder).selectedIndex, 2);

    // Drag the capsule slider back to the first tab by dragging on the slider.
    final sliderRect = tester.getRect(sliderFinder);
    await tester.dragFrom(
      Offset(sliderRect.right - 40, sliderRect.center.dy),
      const Offset(-320, 0),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<ModeSwitchSlider>(sliderFinder).selectedIndex, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('detailed import plays arrival ink then reveals workflow bars', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: DeskTheme.light,
        home: DeskHome(
          engineConnected: true,
          preferences: const DesktopPreferences(simpleMode: false),
          bookPicker: () async => XFile('detail.txt', name: 'detail.txt'),
          inspectionService: (_) async => _detailInspection(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('workflow-step-1')), findsNothing);
    final card = find.byKey(const ValueKey('welcome-pick-card'));
    final detailEmptyRect = tester.getRect(card);

    await tester.tap(find.byKey(const ValueKey('mode-simple')));
    await tester.pumpAndSettle();
    expect(tester.getRect(card), detailEmptyRect);
    expect(find.byKey(const ValueKey('workflow-step-1')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('mode-detailed')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('welcome-pick-button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('book-arrival')), findsOneWidget);
    expect(find.byKey(const ValueKey('workflow-step-1')), findsNothing);

    // Even after gather completes (1600ms) bars stay hidden until finish ends.
    await tester.pump(const Duration(milliseconds: 2000));
    expect(find.byKey(const ValueKey('workflow-step-1')), findsNothing);

    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('book-arrival')), findsNothing);
    expect(
      find.byKey(const ValueKey('workflow-step-1')).hitTestable(),
      findsOneWidget,
    );
    expect(find.text('下一步'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}

BookInspection _detailInspection() => const BookInspection(
  encoding: 'UTF-8',
  inputBytes: 4096,
  characterCount: 4321,
  lineCount: 120,
  strictCandidateCount: 2,
  looseOnlyCandidateCount: 0,
  previewTruncated: false,
  candidates: <HeadingCandidatePreview>[],
  fingerprint: 'detail-arrival-fingerprint',
  suggestedTitle: '合成详细书稿',
  suggestedAuthor: '合成作者',
  outline: BookOutline(
    volumeCount: 1,
    chapterCount: 2,
    loose: false,
    repeatedHeaders: 0,
    recoveredNumbers: 0,
    volumes: <OutlineVolume>[],
  ),
);
