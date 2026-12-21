import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_android/core/update/update_check.dart';

UpdateFetcher _reply(String body, {int status = 200}) =>
    (url, timeout) async => UpdateFetchResult(statusCode: status, body: body);

UpdateChecker _checker(
  UpdateFetcher fetcher, {
  String current = '1.0.0',
  List<String> urls = const ['https://example.test/android-version.json'],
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
    'default endpoints and published android-version.json match current version',
    () {
      expect(kAndroidUpdateVersionUrls, isNotEmpty);
      for (final url in kAndroidUpdateVersionUrls) {
        expect(safeUpdateUrl(url), url);
      }
      expect(safeUpdateUrl(kAndroidUpdatePageUrl), kAndroidUpdatePageUrl);
      final file = File('../../android-version.json');
      expect(file.existsSync(), isTrue);
      final release = normalizeUpdatePayload(
        jsonDecode(file.readAsStringSync()),
        kAndroidUpdatePageUrl,
      );
      expect(release, isNotNull);
      expect(release!.version, kAndroidAppVersion);
      // 下载页与桌面端共用同一个合并 Release。
      final desktop =
          jsonDecode(File('../../version.json').readAsStringSync())
              as Map<String, dynamic>;
      expect(release.url, desktop['url']);
    },
  );

  test('parses and compares versions', () {
    expect(parseUpdateVersion('v0.9.3')!.nums, [0, 9, 3]);
    expect(parseUpdateVersion(' 1.2.3-beta.1 ')!.pre, 'beta.1');
    expect(parseUpdateVersion('1.2'), isNull);
    expect(parseUpdateVersion('1.2.3.4'), isNull);
    expect(compareUpdateVersions('1.0.0', '1.0.0'), 0);
    expect(compareUpdateVersions('1.1.0', '1.0.9'), 1);
    expect(compareUpdateVersions('1.9.9', '2.0.0'), -1);
    expect(compareUpdateVersions('1.0.0', '1.0.0-beta.1'), 1);
    expect(compareUpdateVersions('1.0.0-beta.1', '1.0.0'), -1);
    expect(compareUpdateVersions('1.0.0-alpha.1', '1.0.0-beta.1'), -1);
    expect(compareUpdateVersions('1.0.0-alpha.9', '1.0.0-alpha.10'), -1);
    expect(compareUpdateVersions('1.0.0-alpha.10', '1.0.0-alpha.9'), 1);
    expect(compareUpdateVersions('1.0.0-alpha.1', '1.0.0-alpha.beta'), -1);
    expect(compareUpdateVersions('1.0.0-alpha', '1.0.0-alpha.1'), -1);
    expect(compareUpdateVersions('bad', '1.0.0'), 0);
    expect(safeUpdateUrl(' https://example.test/a '), 'https://example.test/a');
    expect(safeUpdateUrl('http://example.test/a'), 'http://example.test/a');
    expect(safeUpdateUrl('javascript:alert(1)'), '');
    expect(safeUpdateUrl('file:///secret'), '');
    expect(safeUpdateUrl(5), '');
  });

  test('normalizes remote payload and rejects malformed shapes', () {
    final release = normalizeUpdatePayload(<String, Object?>{
      'version': 'v1.2.0',
      'url': 'javascript:bad',
      'notes': ' 说明 ',
      'date': '2026-12-21',
    }, 'https://example.test/releases')!;
    expect(release.version, '1.2.0');
    expect(release.url, 'https://example.test/releases');
    expect(release.notes, '说明');
    expect(release.date, '2026-12-21');
    final explicit = normalizeUpdatePayload(<String, Object?>{
      'version': '1.2.0',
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
      currentVersion: '1.0.0',
      fetcher: (url, timeout) async {
        calls++;
        return const UpdateFetchResult(statusCode: 200, body: '{}');
      },
    );
    final result = await checker.check();
    expect(result.state, UpdateCheckState.unconfigured);
    expect(result.current, '1.0.0');
    expect(calls, 0);
  });

  test('reports newer, latest and older versions', () async {
    final newer = await _checker(
      _reply(
        jsonEncode(<String, Object?>{
          'version': 'v1.2.0',
          'url': 'https://example.test/download',
          'notes': '更新说明',
          'date': '2026-12-21',
        }),
      ),
    ).check();
    expect(newer.state, UpdateCheckState.newer);
    expect(newer.latest, '1.2.0');
    expect(newer.url, 'https://example.test/download');
    expect(newer.notes, '更新说明');

    final latest = await _checker(
      _reply(jsonEncode(<String, Object?>{'version': '1.0.0'})),
    ).check();
    expect(latest.state, UpdateCheckState.latest);
    expect(latest.latest, '1.0.0');

    final older = await _checker(
      _reply(jsonEncode(<String, Object?>{'version': '0.9.9'})),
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
        'https://a.test/android-version.json',
        'https://b.test/android-version.json',
      ],
      currentVersion: '1.0.0',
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
          body: jsonEncode(<String, Object?>{'version': '1.3.0'}),
        );
      },
      urls: const [
        'https://a.test/android-version.json',
        'https://b.test/android-version.json',
      ],
    ).check();
    expect(seen, [
      'https://a.test/android-version.json',
      'https://b.test/android-version.json',
    ]);
    expect(result.state, UpdateCheckState.newer);
    expect(result.latest, '1.3.0');
  });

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
