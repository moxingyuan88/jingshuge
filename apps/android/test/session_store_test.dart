import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_android/core/engine/book_layout.dart';
import 'package:jingshuge_android/core/engine/book_metadata.dart';
import 'package:jingshuge_android/core/engine/cover_image.dart';
import 'package:jingshuge_android/core/engine/cover_template.dart';
import 'package:jingshuge_android/core/engine/manual_revision.dart';
import 'package:jingshuge_android/core/session/session_snapshot.dart';
import 'package:jingshuge_android/core/session/session_store.dart';
import 'package:jingshuge_android/features/home/widgets/layout_card.dart';
import 'package:jingshuge_reader_profile/reader_profile.dart';

void main() {
  late Directory data;

  setUp(() async {
    data = await Directory.systemTemp.createTemp('jingshuge-session');
  });

  tearDown(() async {
    if (await data.exists()) await data.delete(recursive: true);
  });

  File sessionFile() => File(
    '${data.path}${Platform.pathSeparator}session'
    '${Platform.pathSeparator}session.json',
  );

  SessionSnapshot snapshot({CoverImage? cover}) => SessionSnapshot(
    fingerprint: 'sample-fingerprint',
    fileName: 'sample-fingerprint.txt',
    sourceName: '样书.txt',
    title: '合成样书',
    author: '测试作者',
    metadata: const BookMetadataInput(
      translator: '测试译者',
      publisher: '合成出版社',
      isbn: '9780000000002',
      subjects: ['测试主题'],
      description: '合成简介',
    ),
    layout: const BookLayoutInput(
      fontSizePercent: 110,
      lineHeightPercent: 150,
      readerLayout: BookLayoutInput.noIndent,
      readerProfile: ReaderProfile.wechat,
      tocPage: false,
      mergeLines: true,
      refreshIdentifier: false,
      preserveSourceCss: true,
    ),
    template: const CoverTemplate(styleKey: 'horizon', paletteKey: 'xuan'),
    cover: cover,
    accepted: const {3, 9},
    revisions: const [
      ManualRevision(
        line: 3,
        kind: ManualRevisionKind.replace,
        replacement: '改后整行',
      ),
      ManualRevision(line: 9, kind: ManualRevisionKind.join),
    ],
  );

  test('whole-line cleanup survives session round trip without changing old fields', () async {
    final json = snapshot().encode();
    (json['revisions']! as List).add({
      'line': 15,
      'kind': 'deleteLine',
      'replacement': '',
    });
    final store = SessionStore(data);
    await store.write(SessionSnapshot.decode(Map<String, dynamic>.from(json)));
    final restored = (await store.read())!;
    expect(restored.revisions.last.kind, ManualRevisionKind.deleteLine);
    expect(restored.revisions.first.kind, ManualRevisionKind.replace);
    expect(restored.revisions.last.replacement, '');
    final revisions = ManualRevisionStore();
    for (final row in restored.revisions) {
      expect(revisions.add(row), isNull);
    }
    expect(revisions.length, 3);
  });

  test('round-trips a snapshot including cover bytes', () async {
    final cover = CoverImage(
      name: '合成封面.png',
      bytes: Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]),
      width: 900,
      height: 1200,
    );
    final store = SessionStore(data);

    await store.write(snapshot(cover: cover));
    final restored = await store.read();

    expect(restored, isNotNull);
    expect(restored!.title, '合成样书');
    expect(restored.author, '测试作者');
    expect(restored.metadata.publisher, '合成出版社');
    expect(restored.metadata.subjects, ['测试主题']);
    expect(restored.layout.fontSizePercent, 110);
    expect(restored.layout.readerLayout, BookLayoutInput.noIndent);
    expect(restored.layout.readerProfile, ReaderProfile.wechat);
    expect(restored.layout.tocPage, isFalse);
    expect(restored.layout.mergeLines, isTrue);
    expect(restored.layout.preserveSourceCss, isTrue);
    expect(restored.accepted, {3, 9});
    expect(restored.revisions.first.replacement, '改后整行');
    expect(restored.revisions.last.kind, ManualRevisionKind.join);
    expect(restored.cover?.width, 900);
    expect(restored.cover?.bytes, cover.bytes);
  });

  test('keeps default layout metrics as defaults after restore', () async {
    final store = SessionStore(data);
    final base = snapshot();

    await store.write(
      SessionSnapshot(
        fingerprint: base.fingerprint,
        fileName: base.fileName,
        sourceName: base.sourceName,
        title: base.title,
        author: base.author,
        metadata: base.metadata,
        layout: const BookLayoutInput(readerProfile: ReaderProfile.duokan),
        template: base.template,
        accepted: base.accepted,
        revisions: base.revisions,
      ),
    );
    final restored = await store.read();

    expect(restored, isNotNull);
    expect(restored!.layout.usesDefaultMetrics, isTrue);
    expect(restored.layout.fontSizePercent, 0);
    expect(restored.layout.lineHeightPercent, 0);
    expect(restored.layout.readerProfile, ReaderProfile.duokan);
    expect(restored.layout.preserveSourceCss, isFalse);
  });

  testWidgets('LayoutCard source CSS switch defaults off and emits on toggle', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    BookLayoutInput? emitted;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: LayoutCard(
              initial: const BookLayoutInput(),
              onChanged: (value) => emitted = value,
            ),
          ),
        ),
      ),
    );
    final switchFinder = find.widgetWithText(SwitchListTile, '保留原书 CSS 样式');
    expect(switchFinder, findsOneWidget);
    expect(tester.widget<SwitchListTile>(switchFinder).value, isFalse);
    await tester.ensureVisible(switchFinder);
    await tester.pumpAndSettle();
    await tester.tap(switchFinder);
    await tester.pumpAndSettle();
    expect(emitted, isNotNull);
    expect(emitted!.preserveSourceCss, isTrue);
  });

  test('drops the cover file when the next write has no cover', () async {
    final store = SessionStore(data);
    final cover = File(
      '${data.path}${Platform.pathSeparator}session'
      '${Platform.pathSeparator}cover.png',
    );

    await store.write(
      snapshot(
        cover: CoverImage(
          name: '合成封面.png',
          bytes: Uint8List.fromList([1, 2, 3]),
          width: 10,
          height: 20,
        ),
      ),
    );
    expect(await cover.exists(), isTrue);

    await store.write(snapshot());
    expect(await cover.exists(), isFalse);
    expect((await store.read())?.cover, isNull);
  });

  test('moves an unreadable snapshot aside instead of failing', () async {
    await sessionFile().parent.create(recursive: true);
    await sessionFile().writeAsString('{ not json');
    final store = SessionStore(data);

    expect(await store.read(), isNull);
    expect(store.recoveredCorruptData, isTrue);
    expect(await sessionFile().exists(), isFalse);
    final backups = sessionFile().parent.listSync().where(
      (entity) => entity.path.contains('.bad-'),
    );
    expect(backups, isNotEmpty);
  });

  test('clear removes the record so the next launch starts fresh', () async {
    final store = SessionStore(data);
    await store.write(snapshot());

    await store.clear();

    expect(await store.read(), isNull);
    expect(await sessionFile().exists(), isFalse);
  });

  test(
    'overwrites an existing snapshot in place without leaving temp files',
    () async {
      final store = SessionStore(data);
      final base = snapshot();
      await store.write(
        SessionSnapshot(
          fingerprint: base.fingerprint,
          fileName: base.fileName,
          sourceName: base.sourceName,
          title: '第一次书名',
          author: base.author,
          metadata: base.metadata,
          layout: base.layout,
          template: base.template,
          accepted: base.accepted,
          revisions: base.revisions,
        ),
      );
      await store.write(
        SessionSnapshot(
          fingerprint: base.fingerprint,
          fileName: base.fileName,
          sourceName: base.sourceName,
          title: '第二次书名',
          author: base.author,
          metadata: base.metadata,
          layout: base.layout,
          template: base.template,
          accepted: base.accepted,
          revisions: base.revisions,
        ),
      );

      expect((await store.read())?.title, '第二次书名');
      final names = sessionFile().parent
          .listSync()
          .map((entity) => entity.path)
          .toList();
      expect(names.where((path) => path.endsWith('.tmp')), isEmpty);
    },
  );
}
