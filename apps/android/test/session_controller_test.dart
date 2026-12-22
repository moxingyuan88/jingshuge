import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_android/core/engine/book_layout.dart';
import 'package:jingshuge_android/core/engine/book_metadata.dart';
import 'package:jingshuge_android/core/engine/book_probe.dart';
import 'package:jingshuge_android/core/engine/cover_template.dart';
import 'package:jingshuge_android/core/library/book_library.dart';
import 'package:jingshuge_android/core/session/session_snapshot.dart';
import 'package:jingshuge_android/core/session/session_store.dart';
import 'package:jingshuge_android/features/home/cover_controller.dart';
import 'package:jingshuge_android/features/home/home_controller.dart';
import 'package:jingshuge_android/features/home/manual_revision_controller.dart';
import 'package:jingshuge_android/features/home/session_controller.dart';

import 'support/fakes.dart';

class SessionHarness {
  SessionHarness(this.home, this.manual, this.cover, this.session);

  final HomeController home;
  final ManualRevisionController manual;
  final CoverController cover;
  final SessionController session;

  void dispose() {
    session.dispose();
    cover.dispose();
    manual.dispose();
    home.dispose();
  }
}

SessionHarness buildHome(Directory data, FakeEngine engine, {XFile? draft}) {
  final home = HomeController(
    platform: FakePlatform(directory: data),
    engine: engine,
    pickBook: () async => draft,
  );
  final manual = ManualRevisionController(
    engine: engine,
    currentBook: () => home.probe,
  );
  final cover = CoverController(picker: () async => null);
  final session = SessionController(
    platform: FakePlatform(directory: data),
    engine: engine,
    home: home,
    manual: manual,
    cover: cover,
  );
  return SessionHarness(home, manual, cover, session);
}

void main() {
  late Directory data;
  late Directory source;
  late File draftFile;

  setUp(() async {
    data = await Directory.systemTemp.createTemp('jingshuge-session-data');
    source = await Directory.systemTemp.createTemp('jingshuge-session-source');
    draftFile = File('${source.path}${Platform.pathSeparator}样书.txt');
    await draftFile.writeAsString('合成样书正文\n第二行');
  });

  tearDown(() async {
    for (final directory in [data, source]) {
      if (await directory.exists()) await directory.delete(recursive: true);
    }
  });

  XFile draft() => XFile(draftFile.path, name: '样书.txt');

  test(
    'upgrade install restores the draft saved by the previous version',
    () async {
      final engine = FakeEngine();
      final first = buildHome(data, engine, draft: draft());
      addTearDown(first.dispose);

      await first.home.pickAndProbe();
      expect(first.home.probe, isNotNull);
      expect(first.home.privateCopyMessage, contains('已保存私有副本'));
      final libraryPath = first.home.probe!.path;

      first.home.setSuggestionAccepted(3, true);
      await first.manual.loadLine(3);
      first.manual.addJoin();
      expect(first.manual.count, 1);

      first.session.scheduleSave(
        title: '合成样书',
        author: '测试作者',
        metadata: const BookMetadataInput(publisher: '合成出版社'),
        layout: const BookLayoutInput(fontSizePercent: 110),
        template: const CoverTemplate(),
      );
      await first.session.flush();
      expect(first.session.saveError, isNull);

      final saved = await SessionStore(data).read();
      expect(saved, isNotNull);
      await SessionStore(data).write(
        SessionSnapshot(
          fingerprint: saved!.fingerprint,
          fileName: saved.fileName,
          sourceName: saved.sourceName,
          title: saved.title,
          author: saved.author,
          appVersion: '1.2.0',
          metadata: saved.metadata,
          layout: saved.layout,
          template: saved.template,
          cover: saved.cover,
          accepted: saved.accepted,
          revisions: saved.revisions,
        ),
      );

      final second = buildHome(data, FakeEngine());
      addTearDown(second.dispose);

      await second.session.restore();

      expect(second.session.notice, '已恢复上次的编辑会话。');
      expect(second.home.probe?.fingerprint, 'sample-fingerprint');
      expect(second.home.probe?.path, libraryPath);
      expect(second.home.acceptedLines, {3});
      expect(second.manual.revisions.single.line, 3);
      expect(second.home.reviewLoaded, isTrue);

      final restored = second.session.takeRestored();
      expect(restored?.title, '合成样书');
      expect(restored?.author, '测试作者');
      expect(restored?.metadata.publisher, '合成出版社');
      expect(restored?.layout.fontSizePercent, 110);
      expect(second.session.takeRestored(), isNull);
    },
  );

  test('normal relaunch starts fresh instead of restoring', () async {
    final first = buildHome(data, FakeEngine(), draft: draft());
    addTearDown(first.dispose);
    await first.home.pickAndProbe();
    first.session.scheduleSave(
      title: '合成样书',
      author: '测试作者',
      metadata: const BookMetadataInput(),
      layout: const BookLayoutInput(),
      template: const CoverTemplate(),
    );
    await first.session.flush();
    expect(await SessionStore(data).read(), isNotNull);

    final second = buildHome(data, FakeEngine());
    addTearDown(second.dispose);
    await second.session.restore();

    expect(second.session.notice, contains('从头开始'));
    expect(second.home.probe, isNull);
    expect(await SessionStore(data).read(), isNull);
  });

  test('discards a session whose private copy disappeared', () async {
    final store = SessionStore(data);
    await store.write(
      const SessionSnapshot(
        fingerprint: 'sample-fingerprint',
        fileName: 'gone.txt',
        sourceName: '样书.txt',
        title: '旧会话',
        author: '',
      ),
    );
    final app = buildHome(data, FakeEngine());
    addTearDown(app.dispose);

    await app.session.restore();

    expect(app.session.notice, contains('副本已不存在'));
    expect(app.home.probe, isNull);
    expect(await SessionStore(data).read(), isNull);
  });

  test('discards a session when the fingerprint no longer matches', () async {
    final draftPath = await BookLibrary(data).store(
      sourcePath: draftFile.path,
      fingerprint: 'sample-fingerprint',
      sourceName: '样书.txt',
    );
    final fileName = BookLibrary(data).relativeName(draftPath!);
    await SessionStore(data).write(
      SessionSnapshot(
        fingerprint: 'stale-fingerprint',
        fileName: fileName!,
        sourceName: '样书.txt',
        title: '旧会话',
        author: '',
      ),
    );
    final app = buildHome(data, FakeEngine());
    addTearDown(app.dispose);

    await app.session.restore();

    expect(app.session.notice, contains('书稿已变更'));
    expect(app.home.probe, isNull);
    expect(await SessionStore(data).read(), isNull);
  });

  test('reports when a draft was imported without a private copy', () async {
    final engine = _DetachedEngine();
    final home = HomeController(
      platform: FakePlatform(directory: data),
      engine: engine,
      pickBook: () async => draft(),
    );
    addTearDown(home.dispose);
    final manual = ManualRevisionController(
      engine: engine,
      currentBook: () => home.probe,
    );
    final cover = CoverController(picker: () async => null);
    final session = SessionController(
      platform: FakePlatform(directory: data),
      engine: engine,
      home: home,
      manual: manual,
      cover: cover,
    );
    addTearDown(session.dispose);

    await home.pickAndProbe();
    expect(home.privateCopyMessage, contains('未能保存私有副本'));

    session.scheduleSave(
      title: '合成样书',
      author: '',
      metadata: const BookMetadataInput(),
      layout: const BookLayoutInput(),
      template: const CoverTemplate(),
    );
    await session.flush();

    expect(session.saveError, contains('没有私有副本'));
  });
}

/// Probes through a path the picker never handed to us, like a stale cache file.
class _DetachedEngine extends FakeEngine {
  @override
  Future<BookProbeResult> probeBook({
    required String name,
    required String path,
  }) async => probeResult;
}
