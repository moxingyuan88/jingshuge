import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_desktop/workspace/desk_drawer.dart';
import 'package:jingshuge_desktop/workspace/desk_pages.dart';
import 'package:jingshuge_desktop/workspace/desktop_data.dart';
import 'package:jingshuge_desktop/workspace/update_check.dart';

UpdateFetcher _reply(String body, {int status = 200}) =>
    (url, timeout) async => UpdateFetchResult(statusCode: status, body: body);

UpdateChecker _checker(
  UpdateFetcher fetcher, {
  String current = '2.0.0',
  List<String> urls = const ['https://example.test/version.json'],
  String page = 'https://example.test/releases',
}) => UpdateChecker(
  versionUrls: urls,
  pageUrl: page,
  currentVersion: current,
  fetcher: fetcher,
);

void main() {
  test('weekly update check observes UTC boundary', () {
    final now = DateTime.utc(2026, 12, 19);
    expect(automaticUpdateDue('', now: now), isTrue);
    expect(automaticUpdateDue('2026-12-12T00:00:01Z', now: now), isFalse);
    expect(automaticUpdateDue('2026-12-12T08:00:00+08:00', now: now), isTrue);
  });
  test(
    'default endpoints and published version.json match current version',
    () {
      expect(kUpdateVersionUrls, isNotEmpty);
      for (final url in kUpdateVersionUrls) {
        expect(safeUpdateUrl(url), url);
      }
      expect(safeUpdateUrl(kUpdatePageUrl), kUpdatePageUrl);
      final file = File('../../version.json');
      expect(file.existsSync(), isTrue);
      final release = normalizeUpdatePayload(
        jsonDecode(file.readAsStringSync()),
        kUpdatePageUrl,
      );
      expect(release, isNotNull);
      expect(release!.version, kAppVersion);
      expect(safeUpdateUrl(release.url), isNotEmpty);
    },
  );

  test('parses and compares versions like 1.1.9', () {
    expect(parseUpdateVersion('v0.9.3')!.nums, [0, 9, 3]);
    expect(parseUpdateVersion(' 1.2.3-beta.1 ')!.pre, 'beta.1');
    expect(parseUpdateVersion('1.2'), isNull);
    expect(parseUpdateVersion('1.2.3.4'), isNull);
    expect(compareUpdateVersions('2.0.0', '2.0.0'), 0);
    expect(compareUpdateVersions('2.1.0', '2.0.9'), 1);
    expect(compareUpdateVersions('1.9.9', '2.0.0'), -1);
    expect(compareUpdateVersions('2.0.0', '2.0.0-beta.1'), 1);
    expect(compareUpdateVersions('2.0.0-beta.1', '2.0.0'), -1);
    expect(compareUpdateVersions('2.0.0-alpha.1', '2.0.0-beta.1'), -1);
    expect(compareUpdateVersions('2.0.0-alpha.9', '2.0.0-alpha.10'), -1);
    expect(compareUpdateVersions('2.0.0-alpha.10', '2.0.0-alpha.9'), 1);
    expect(compareUpdateVersions('2.0.0-alpha.1', '2.0.0-alpha.beta'), -1);
    expect(compareUpdateVersions('2.0.0-alpha', '2.0.0-alpha.1'), -1);
    expect(compareUpdateVersions('bad', '2.0.0'), 0);
    expect(safeUpdateUrl(' https://example.test/a '), 'https://example.test/a');
    expect(safeUpdateUrl('http://example.test/a'), 'http://example.test/a');
    expect(safeUpdateUrl('javascript:alert(1)'), '');
    expect(safeUpdateUrl('file:///c:/secret'), '');
    expect(safeUpdateUrl(5), '');
  });

  test('normalizes remote payload and rejects malformed shapes', () {
    final release = normalizeUpdatePayload(<String, Object?>{
      'version': 'v2.1.0',
      'url': 'javascript:bad',
      'notes': ' 说明 ',
      'date': '2026-12-17',
    }, 'https://example.test/releases')!;
    expect(release.version, '2.1.0');
    expect(release.url, 'https://example.test/releases');
    expect(release.notes, '说明');
    expect(release.date, '2026-12-17');
    final explicit = normalizeUpdatePayload(<String, Object?>{
      'version': '2.1.0',
      'url': 'https://example.test/download',
    }, 'https://example.test/releases')!;
    expect(explicit.url, 'https://example.test/download');
    expect(normalizeUpdatePayload(<String, Object?>{}, ''), isNull);
    expect(
      normalizeUpdatePayload(<String, Object?>{'version': 'latest'}, ''),
      isNull,
    );
    expect(normalizeUpdatePayload('nope', ''), isNull);
  });

  test('unconfigured check sends no request', () async {
    var calls = 0;
    final checker = UpdateChecker(
      versionUrls: const <String>[],
      currentVersion: '2.0.0',
      fetcher: (url, timeout) async {
        calls++;
        return const UpdateFetchResult(statusCode: 200, body: '{}');
      },
    );
    final result = await checker.check();
    expect(result.state, UpdateCheckState.unconfigured);
    expect(result.current, '2.0.0');
    expect(calls, 0);
  });

  test('reports newer, latest and older versions', () async {
    final newer = await _checker(
      _reply(
        jsonEncode(<String, Object?>{
          'version': 'v2.1.0',
          'url': 'https://example.test/download',
          'notes': '更新说明',
          'date': '2026-12-17',
        }),
      ),
    ).check();
    expect(newer.state, UpdateCheckState.newer);
    expect(newer.latest, '2.1.0');
    expect(newer.url, 'https://example.test/download');
    expect(newer.notes, '更新说明');

    final latest = await _checker(
      _reply(jsonEncode(<String, Object?>{'version': '2.0.0'})),
    ).check();
    expect(latest.state, UpdateCheckState.latest);
    expect(latest.latest, '2.0.0');

    final older = await _checker(
      _reply(jsonEncode(<String, Object?>{'version': '1.1.9'})),
    ).check();
    expect(older.state, UpdateCheckState.older);
  });

  test('maps http, parse, shape, timeout and network failures', () async {
    expect((await _checker(_reply('{}', status: 404)).check()).reason, 'http');
    expect((await _checker(_reply('<html>')).check()).reason, 'parse');
    expect(
      (await _checker(_reply('{"version":"bad"}')).check()).reason,
      'shape',
    );
    expect(
      (await _checker((url, timeout) async {
        throw TimeoutException('slow');
      }).check()).reason,
      'timeout',
    );
    expect(
      (await _checker((url, timeout) async {
        throw StateError('offline');
      }).check()).reason,
      'network',
    );
  });

  test('mirror attempts share the total timeout budget', () async {
    final seen = <Duration>[];
    final checker = UpdateChecker(
      versionUrls: const [
        'https://a.test/version.json',
        'https://b.test/version.json',
      ],
      currentVersion: '2.0.0',
      timeout: const Duration(milliseconds: 150),
      fetcher: (url, timeout) async {
        seen.add(timeout);
        await Future<void>.delayed(const Duration(milliseconds: 250));
        throw TimeoutException('slow');
      },
    );
    final result = await checker.check();
    expect(result.reason, 'timeout');
    expect(seen, hasLength(1));
    expect(seen.single, lessThanOrEqualTo(const Duration(milliseconds: 150)));
  });

  test('tries the next mirror after a failure', () async {
    final seen = <String>[];
    final result = await _checker(
      (url, timeout) async {
        seen.add(url);
        if (seen.length == 1) {
          throw StateError('offline');
        }
        return UpdateFetchResult(
          statusCode: 200,
          body: jsonEncode(<String, Object?>{'version': '2.2.0'}),
        );
      },
      urls: const [
        'https://a.test/version.json',
        'https://b.test/version.json',
      ],
    ).check();
    expect(seen, [
      'https://a.test/version.json',
      'https://b.test/version.json',
    ]);
    expect(result.state, UpdateCheckState.newer);
    expect(result.latest, '2.2.0');
  });

  testWidgets('about page no longer hosts update check controls', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: DeskAboutView())),
    );
    expect(find.byKey(const ValueKey('check-update')), findsNothing);
    expect(find.byKey(const ValueKey('update-download')), findsNothing);
    expect(find.text('检查更新'), findsNothing);
    expect(find.image(const AssetImage('assets/app_icon.png')), findsOneWidget);
    expect(find.text('書'), findsNothing);
  });

  testWidgets(
    'settings drawer reports unconfigured address without a request',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var calls = 0;
      final checker = UpdateChecker(
        versionUrls: const <String>[],
        fetcher: (url, timeout) async {
          calls++;
          return const UpdateFetchResult(statusCode: 200, body: '{}');
        },
      );
      await tester.pumpWidget(_drawer(checker: checker));
      await _openUpdateSection(tester);
      await tester.tap(find.byKey(const ValueKey('check-update')));
      await tester.pumpAndSettle();
      expect(calls, 0);
      expect(find.text('更新地址还没填。'), findsOneWidget);
      expect(find.byKey(const ValueKey('update-download')), findsNothing);
    },
  );

  testWidgets(
    'settings drawer shows checking, newer result and download button',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final completer = Completer<UpdateCheckResult>();
      final checker = UpdateChecker(
        versionUrls: const ['https://example.test/version.json'],
        fetcher: (url, timeout) async => throw StateError('unused'),
      );
      var opened = '';
      await tester.pumpWidget(
        _drawer(
          checker: _PendingChecker(completer.future),
          onOpenUrl: (url) async {
            opened = url;
            return true;
          },
        ),
      );
      expect(checker.versionUrls, isNotEmpty);
      await _openUpdateSection(tester);
      await tester.tap(find.byKey(const ValueKey('check-update')));
      await tester.pump();
      expect(find.text('检查中…'), findsOneWidget);
      expect(find.text('正在检查…'), findsOneWidget);
      expect(
        tester
            .widget<OutlinedButton>(find.byKey(const ValueKey('check-update')))
            .onPressed,
        isNull,
      );
      completer.complete(
        const UpdateCheckResult(
          state: UpdateCheckState.newer,
          current: '2.0.0',
          latest: '2.1.0',
          url: 'https://example.test/download',
          notes: '这一版修复了若干问题。',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('检查更新'), findsOneWidget);
      expect(find.text('有新版本 v2.1.0。'), findsOneWidget);
      expect(find.text('这一版修复了若干问题。'), findsOneWidget);
      expect(find.text('去下载 v2.1.0'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('update-download')));
      await tester.pumpAndSettle();
      expect(opened, 'https://example.test/download');
      expect(find.text('已在浏览器里打开下载页。'), findsOneWidget);
    },
  );

  testWidgets('settings drawer reports latest and failed checks', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var result = const UpdateCheckResult(
      state: UpdateCheckState.latest,
      current: '2.0.0',
      latest: '2.0.0',
    );
    await tester.pumpWidget(
      _drawer(checker: _CallbackChecker(() async => result)),
    );
    await _openUpdateSection(tester);
    await tester.tap(find.byKey(const ValueKey('check-update')));
    await tester.pumpAndSettle();
    expect(find.text('已是最新版 v2.0.0。'), findsOneWidget);

    result = const UpdateCheckResult(
      state: UpdateCheckState.error,
      current: '2.0.0',
      reason: 'network',
    );
    await tester.tap(find.byKey(const ValueKey('check-update')));
    await tester.pumpAndSettle();
    expect(find.text('检查失败，稍后再试。'), findsOneWidget);
    expect(find.byKey(const ValueKey('update-download')), findsNothing);
  });

  testWidgets(
    'settings drawer reports newer version without download address',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _drawer(
          checker: _CallbackChecker(
            () async => const UpdateCheckResult(
              state: UpdateCheckState.newer,
              current: '2.0.0',
              latest: '2.1.0',
              url: '',
            ),
          ),
        ),
      );
      await _openUpdateSection(tester);
      await tester.tap(find.byKey(const ValueKey('check-update')));
      await tester.pumpAndSettle();
      expect(find.text('有新版本 v2.1.0，还没配下载地址。'), findsOneWidget);
      expect(find.byKey(const ValueKey('update-download')), findsNothing);
    },
  );

  test('update response reader enforces the body size limit', () async {
    final tooLarge = List<int>.filled(kUpdateMaxBodyBytes + 1, 0x20);
    await expectLater(
      readLimitedUpdateBody(Stream<List<int>>.value(tooLarge)),
      throwsA(isA<FormatException>()),
    );
    await expectLater(
      readLimitedUpdateBody(
        const Stream<List<int>>.empty(),
        contentLength: kUpdateMaxBodyBytes + 1,
      ),
      throwsA(isA<FormatException>()),
    );
    final chunks = await readLimitedUpdateBody(
      Stream<List<int>>.fromIterable(<List<int>>[
        <int>[1, 2],
        <int>[3],
      ]),
      contentLength: 3,
    );
    expect(chunks, [1, 2, 3]);
  });
}

Widget _drawer({
  UpdateChecker? checker,
  Future<bool> Function(String url)? onOpenUrl,
}) => MaterialApp(
  home: Scaffold(
    body: DeskSettingsDrawer(
      preferences: const DesktopPreferences(),
      onChanged: (_) {},
      onClose: () {},
      onAbout: () {},
      checker: checker,
      onOpenUrl: onOpenUrl,
    ),
  ),
);

Future<void> _openUpdateSection(WidgetTester tester) async {
  await tester.tap(find.text('数据与更新'));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.byKey(const ValueKey('check-update')));
  await tester.pumpAndSettle();
}

class _PendingChecker extends UpdateChecker {
  _PendingChecker(this.pending)
    : super(versionUrls: const ['https://example.test/version.json']);

  final Future<UpdateCheckResult> pending;

  @override
  Future<UpdateCheckResult> check() => pending;
}

class _CallbackChecker extends UpdateChecker {
  _CallbackChecker(this.callback)
    : super(versionUrls: const ['https://example.test/version.json']);

  final Future<UpdateCheckResult> Function() callback;

  @override
  Future<UpdateCheckResult> check() => callback();
}
