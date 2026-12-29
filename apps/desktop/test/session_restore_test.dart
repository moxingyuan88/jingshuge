import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:jingshuge_desktop/src/rust/api.dart' as api;
import 'package:jingshuge_desktop/workspace/book_inspection.dart';
import 'package:jingshuge_desktop/workspace/desk_home.dart';
import 'package:jingshuge_desktop/workspace/desk_theme.dart';
import 'package:jingshuge_desktop/workspace/desktop_data.dart';
import 'package:jingshuge_desktop/workspace/review_flow.dart';
import 'package:material_ui/material_ui.dart';

const _inspection = BookInspection(
  encoding: 'UTF-8',
  inputBytes: 124000,
  characterCount: 42000,
  lineCount: 2500,
  strictCandidateCount: 5,
  looseOnlyCandidateCount: 0,
  previewTruncated: false,
  candidates: <HeadingCandidatePreview>[],
  fingerprint: 'session-hash',
  suggestedTitle: '合成书稿',
  outline: BookOutline(
    volumeCount: 2,
    chapterCount: 5,
    loose: false,
    repeatedHeaders: 0,
    recoveredNumbers: 0,
    volumes: <OutlineVolume>[
      OutlineVolume(
        name: '第一卷　春山初霁',
        startLine: 2,
        chapterCount: 3,
        chapters: <OutlineChapter>[
          OutlineChapter(
            index: 0,
            title: '山雨初晴',
            number: 1,
            startLine: 4,
            endLineInclusive: 680,
            characterCount: 3680,
          ),
          OutlineChapter(
            index: 1,
            title: '灯下归人',
            number: 2,
            startLine: 681,
            endLineInclusive: 1280,
            characterCount: 3702,
          ),
          OutlineChapter(
            index: 2,
            title: '松风入墨',
            number: 3,
            startLine: 1281,
            endLineInclusive: 1820,
            characterCount: 3821,
          ),
        ],
      ),
      OutlineVolume(
        name: '第二卷　荷塘听雨',
        startLine: 1821,
        chapterCount: 2,
        chapters: <OutlineChapter>[
          OutlineChapter(
            index: 3,
            title: '荷风',
            number: 4,
            startLine: 1821,
            endLineInclusive: 2100,
            characterCount: 5324,
          ),
          OutlineChapter(
            index: 4,
            title: '过桥',
            number: 5,
            startLine: 2101,
            endLineInclusive: 2500,
            characterCount: 4207,
          ),
        ],
      ),
    ],
  ),
);

class _MemoryStore extends DesktopStore {
  _MemoryStore() : super(Directory.systemTemp);

  Map<String, Object?>? session;
  int writes = 0;

  @override
  Future<Map<String, dynamic>?> readSession() async =>
      session == null ? null : Map<String, dynamic>.from(session!);

  @override
  Future<void> writeSession(Map<String, Object?> value) async {
    writes++;
    session = jsonDecode(jsonEncode(value)) as Map<String, Object?>;
  }

  @override
  Future<void> clearSession() async => session = null;

  @override
  Future<void> flush() async {}

  @override
  Future<void> addHistory(Map<String, Object?> entry) async {}

  @override
  Future<List<Map<String, dynamic>>> history() async =>
      const <Map<String, dynamic>>[];
}

Future<api.ReviewPage> _load({
  required String path,
  required String fingerprint,
  required List<String> allowlist,
  required int offset,
}) async => const api.ReviewPage(
  total: 1,
  offset: 0,
  rows: <api.ReviewRow>[
    api.ReviewRow(
      categoryCode: '',
      categoryLabel: '',
      line: 11,
      reason: '独立分隔线',
      deleteLine: true,
      original: '--------------------',
      replacement: '',
    ),
  ],
);

Future<api.BodyRange> _loadLines({
  required String path,
  required String fingerprint,
  required int startLine,
  required int count,
}) async => api.BodyRange(
  startLine: startLine,
  lines: <String>[for (var i = 0; i < count; i++) '合成正文第 ${startLine + i} 行'],
);

Widget _app(
  GlobalKey<DeskHomeState> key, {
  required DesktopStore store,
  Map<String, dynamic>? initialSession,
}) => MaterialApp(
  theme: DeskTheme.light,
  home: DeskHome(
    key: key,
    engineConnected: true,
    bookPicker: () async =>
        XFile(<String>['synthetic', '合成书稿.txt'].join(Platform.pathSeparator)),
    inspectionService: (_) async => _inspection,
    preferences: const DesktopPreferences(outputDirectory: 'synthetic-output'),
    store: store,
    reviewLoader: _load,
    reviewLargeLinesLoader: _loadLines,
    initialSession: initialSession,
  ),
);

Future<void> _pumpUntil(WidgetTester tester, bool Function() done) async {
  for (var frame = 0; frame < 300; frame++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (done() &&
        find.byKey(const ValueKey('book-arrival')).evaluate().isEmpty) {
      await tester.pumpAndSettle();
      return;
    }
  }
  fail('Condition was not reached within 30 seconds.');
}

void main() {
  testWidgets('keyboard focus and fallback text at high DPI', (tester) async {
    tester.view.physicalSize = const Size(2360, 1720);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final key = GlobalKey<DeskHomeState>();
    await tester.pumpWidget(
      MaterialApp(
        theme: DeskTheme.lightFor(fontFamily: 'UnavailableSyntheticFont'),
        home: DeskHome(
          key: key,
          engineConnected: true,
          bookPicker: () async => XFile('synthetic.txt'),
          inspectionService: (_) async => _inspection,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final target = find.byKey(const ValueKey('welcome-pick-button'));
    expect(target, findsOneWidget);
    for (var index = 0; index < 20; index++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      if (Focus.of(tester.element(target)).hasFocus) break;
    }
    expect(Focus.of(tester.element(target)).hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _pumpUntil(
      tester,
      () => find.text('检查完成，可以进入章节分卷。').evaluate().isNotEmpty,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'workflow session survives a stop and restores on the resumed launch',
    (tester) async {
      tester.view.physicalSize = const Size(1180, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = _MemoryStore();
      final key = GlobalKey<DeskHomeState>();
      await tester.pumpWidget(_app(key, store: store));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('welcome-pick-button')));
      await _pumpUntil(
        tester,
        () => find.text('检查完成，可以进入章节分卷。').evaluate().isNotEmpty,
      );
      await tester.tap(find.widgetWithText(FilledButton, '下一步'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '下一步'));
      await _pumpUntil(tester, () => find.text('正在本机检查书稿…').evaluate().isEmpty);
      await tester.tap(find.byKey(const ValueKey('review-category-分隔线')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保留原文').last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '下一步'));
      await tester.pumpAndSettle();
      expect(find.text('第 4 步 / 共 6 步'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('epub-title')), '恢复书名');
      await tester.enterText(find.byKey(const ValueKey('epub-author')), '恢复作者');
      await tester.enterText(
        find.byKey(const ValueKey('book-translator')),
        '恢复译者',
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.runAsync(() => key.currentState!.flushSession());

      final saved = store.session;
      expect(saved, isNotNull);
      expect(saved!['path'], endsWith('合成书稿.txt'));
      expect(saved['fingerprint'], 'session-hash');
      expect(saved['step'], 3);
      final savedReview = saved['review'] as Map<String, dynamic>;
      expect(savedReview['keepLines'], [11]);
      expect(savedReview['title'], '恢复书名');
      expect(savedReview['author'], '恢复作者');
      expect(
        (savedReview['metadata'] as Map<String, dynamic>)['translator'],
        '恢复译者',
      );

      final restoredKey = GlobalKey<DeskHomeState>();
      await tester.pumpWidget(
        _app(restoredKey, store: store, initialSession: saved),
      );
      await _pumpUntil(
        tester,
        () =>
            find.text('第 4 步 / 共 6 步').evaluate().isNotEmpty &&
            find.byKey(const ValueKey('epub-title')).evaluate().isNotEmpty,
      );
      expect(find.text('第 4 步 / 共 6 步'), findsOneWidget);
      final title = tester.widget<TextField>(
        find.byKey(const ValueKey('epub-title')),
      );
      final author = tester.widget<TextField>(
        find.byKey(const ValueKey('epub-author')),
      );
      expect(title.controller!.text, '恢复书名');
      expect(author.controller!.text, '恢复作者');
      final review = tester.state<ReviewFlowState>(find.byType(ReviewFlow));
      final resumed = review.exportSession()!;
      expect(resumed['keepLines'], [11]);
      expect(resumed['title'], '恢复书名');
      expect(resumed['author'], '恢复作者');
      expect(
        (resumed['metadata'] as Map<String, Object?>)['translator'],
        '恢复译者',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('switching top-bar views keeps review selections alive', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1180, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = _MemoryStore();
    final key = GlobalKey<DeskHomeState>();
    await tester.pumpWidget(_app(key, store: store));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('welcome-pick-button')));
    await _pumpUntil(
      tester,
      () => find.text('检查完成，可以进入章节分卷。').evaluate().isNotEmpty,
    );
    await tester.tap(find.widgetWithText(FilledButton, '下一步'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '下一步'));
    await _pumpUntil(tester, () => find.text('正在本机检查书稿…').evaluate().isEmpty);
    await tester.tap(find.byKey(const ValueKey('review-category-分隔线')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保留原文').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('历史记录'));
    await tester.pumpAndSettle();
    expect(find.text('第 3 步 / 共 6 步'), findsNothing);
    expect(find.text('关于'), findsNothing);
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('关于与致谢'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-about-close')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('关闭设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('转换'));
    await tester.pumpAndSettle();
    expect(find.text('第 3 步 / 共 6 步'), findsOneWidget);
    final review = tester.state<ReviewFlowState>(find.byType(ReviewFlow));
    expect(review.exportSession()!['keepLines'], [11]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a corrupted review session falls back to a fresh manuscript', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1180, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = _MemoryStore();
    final key = GlobalKey<DeskHomeState>();
    final session = <String, dynamic>{
      'version': 1,
      'path': <String>['synthetic', '合成书稿.txt'].join(Platform.pathSeparator),
      'fingerprint': 'session-hash',
      'step': 3,
      'volumeStarts': <String, Object?>{},
      'review': <String, Object?>{'version': 1, 'format': 'not-a-format'},
    };
    await tester.pumpWidget(_app(key, store: store, initialSession: session));
    await _pumpUntil(tester, () => find.text('正在本机检查书稿…').evaluate().isEmpty);
    await _pumpUntil(
      tester,
      () => find.text('第 4 步 / 共 6 步').evaluate().isNotEmpty,
    );
    expect(find.text('第 4 步 / 共 6 步'), findsOneWidget);
    expect(find.byType(ReviewFlow), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test(
    'update stop request flushes the workflow and cleans the request',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'jingshuge-update-stop-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final store = DesktopStore(Directory('${directory.path}/appdata'));
      await store.updateStopRequestFile.parent.create(recursive: true);
      await store.updateStopRequestFile.writeAsString('stop');
      var flushed = false;
      final handled = await handleUpdateStopRequest(store, () async {
        flushed = true;
        await store.writeSession(<String, Object?>{
          'version': 1,
          'path': 'synthetic.txt',
        });
      });
      expect(handled, isTrue);
      expect(flushed, isTrue);
      expect(store.updateStopRequestFile.existsSync(), isFalse);
      expect(
        (await DesktopStore(store.directory).readSession())?['path'],
        'synthetic.txt',
      );
      expect(
        await handleUpdateStopRequest(store, () async {
          fail('flush must not run without a stop request');
        }),
        isFalse,
      );
      await store.clearSession();
      expect(await store.readSession(), isNull);
    },
  );

  test(
    'update stop request retries and records failure when session flush fails',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'jingshuge-update-stop-fail-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final store = DesktopStore(Directory('${directory.path}/appdata'));
      await store.updateStopRequestFile.parent.create(recursive: true);
      await store.updateStopRequestFile.writeAsString('stop');
      var attempts = 0;
      final handled = await handleUpdateStopRequest(store, () async {
        attempts++;
        throw StateError('disk full');
      });
      expect(handled, isFalse);
      expect(attempts, 2);
      expect(store.updateStopRequestFile.existsSync(), isFalse);
      final errorFile = File(
        '${store.directory.path}${Platform.pathSeparator}update-stop.error',
      );
      expect(errorFile.existsSync(), isTrue);
      expect(errorFile.readAsStringSync(), contains('保存工作流程失败'));
    },
  );

  test('DesktopStore reads missing or malformed sessions as absent', () async {
    final directory = await Directory.systemTemp.createTemp(
      'jingshuge-session-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final store = DesktopStore(Directory('${directory.path}/appdata'));
    expect(await store.readSession(), isNull);
    await store.directory.create(recursive: true);
    await File('${store.directory.path}/session.json').writeAsString('{bad');
    expect(await store.readSession(), isNull);
  });

  test(
    'distinct stores serialize history and publish covers only once',
    () async {
      final folder = await Directory.systemTemp.createTemp('store-lock-');
      addTearDown(() => folder.delete(recursive: true));
      final first = DesktopStore(folder);
      final second = DesktopStore(folder);
      await Future.wait([
        for (var i = 0; i < 20; i++)
          (i.isEven ? first : second).addHistory({'timestamp': i}),
      ]);
      expect(
        (await first.history())
            .map((entry) => entry['timestamp'])
            .toSet()
            .length,
        20,
      );
      final session = {
        'version': 1,
        'path': 'synthetic.txt',
        'review': {'coverPng': 'AQID'},
      };
      await first.writeSession(session);
      final file = folder.listSync().whereType<File>().singleWhere(
        (f) => f.path.endsWith('.bin'),
      );
      expect(await file.readAsBytes(), [1, 2, 3]);
      await first.writeSession(session);
      expect(file.existsSync(), isTrue);
      expect((await second.readSession())!['review']['coverPng'], 'AQID');
      expect(
        await File('${folder.path}/session.json').readAsString(),
        isNot(contains('AQID')),
      );
      await first.writeSession({
        'version': 1,
        'path': 'synthetic.txt',
        'review': {'coverPng': ''},
      });
      expect(file.existsSync(), isFalse);
      expect((await second.readSession())!['review']['coverPng'], '');
    },
  );
}
