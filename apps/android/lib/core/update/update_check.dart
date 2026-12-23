import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// 安卓端当前版本号，与 `apps/android/pubspec.yaml` 的 `versionName` 保持一致。
///
/// 发布前同步更新 `pubspec.yaml`、本常量与仓库根目录 `android-version.json`；
/// `tool/check_consistency.py` 会校验三者一致。
const String kAndroidAppVersion = '1.5.0';

/// 检查更新只读取仓库根目录的 `android-version.json`，与桌面端的 `version.json` 分开维护；
/// 两者的 `url` 指向同一个合并 Release（Windows 与 Android 同页下载）。GitHub raw 不可达时
/// 尝试 jsDelivr 镜像。
const List<String> kAndroidUpdateVersionUrls = <String>[
  'https://raw.githubusercontent.com/moxingyuan88/jingshuge/main/android-version.json',
  'https://cdn.jsdelivr.net/gh/moxingyuan88/jingshuge@main/android-version.json',
];

/// `android-version.json` 没有安全链接时回落的发布页。
const String kAndroidUpdatePageUrl =
    'https://github.com/moxingyuan88/jingshuge/releases';

const Duration kUpdateTimeout = Duration(seconds: 3);
const Duration kAutomaticUpdateInterval = Duration(days: 7);

bool automaticUpdateDue(String? lastCheckAt, {DateTime? now}) {
  if (lastCheckAt == null || lastCheckAt.trim().isEmpty) return true;
  final parsed = DateTime.tryParse(lastCheckAt);
  if (parsed == null) return true;
  final current = now ?? DateTime.now().toUtc();
  return current.toUtc().difference(parsed.toUtc()) >= kAutomaticUpdateInterval;
}

/// 版本 JSON 很小；限制响应体大小，避免异常或恶意响应占满内存。
const int kUpdateMaxBodyBytes = 64 * 1024;

enum UpdateCheckState { unconfigured, latest, older, newer, error }

class ParsedUpdateVersion {
  const ParsedUpdateVersion(this.nums, this.pre);

  final List<int> nums;
  final String pre;
}

ParsedUpdateVersion? parseUpdateVersion(String? source) {
  if (source is! String) return null;
  final match = RegExp(
    r'^v?(\d{1,4})\.(\d{1,4})\.(\d{1,4})(?:-([0-9A-Za-z.-]{1,20}))?$',
  ).firstMatch(source.trim());
  if (match == null) return null;
  return ParsedUpdateVersion(<int>[
    int.parse(match.group(1)!),
    int.parse(match.group(2)!),
    int.parse(match.group(3)!),
  ], match.group(4) ?? '');
}

/// `a > b` 返回 1，`a < b` 返回 -1，相等或无法解析返回 0。
int compareUpdateVersions(String a, String b) {
  final x = parseUpdateVersion(a);
  final y = parseUpdateVersion(b);
  if (x == null || y == null) return 0;
  for (var i = 0; i < 3; i++) {
    if (x.nums[i] != y.nums[i]) return x.nums[i] > y.nums[i] ? 1 : -1;
  }
  return _comparePrerelease(x.pre, y.pre);
}

int _comparePrerelease(String a, String b) {
  if (a == b) return 0;
  if (a.isEmpty) return 1;
  if (b.isEmpty) return -1;
  final left = a.split('.');
  final right = b.split('.');
  final shared = left.length < right.length ? left.length : right.length;
  for (var i = 0; i < shared; i++) {
    final x = int.tryParse(left[i]);
    final y = int.tryParse(right[i]);
    if (x != null && y != null) {
      if (x != y) return x > y ? 1 : -1;
    } else if (x != null) {
      return -1;
    } else if (y != null) {
      return 1;
    } else {
      final order = left[i].compareTo(right[i]);
      if (order != 0) return order > 0 ? 1 : -1;
    }
  }
  return left.length.compareTo(right.length);
}

/// 只允许把 http / https 链接交给系统浏览器。
String safeUpdateUrl(Object? value) {
  if (value is! String) return '';
  final trimmed = value.trim();
  return RegExp(r'^https?://', caseSensitive: false).hasMatch(trimmed)
      ? trimmed
      : '';
}

class UpdateRelease {
  const UpdateRelease({
    required this.version,
    required this.url,
    required this.notes,
    required this.date,
  });

  final String version;
  final String url;
  final String notes;
  final String date;
}

UpdateRelease? normalizeUpdatePayload(Object? payload, String fallbackUrl) {
  if (payload is! Map) return null;
  final raw = payload['version'] is String
      ? (payload['version'] as String).trim()
      : '';
  if (parseUpdateVersion(raw) == null) return null;
  final notes = payload['notes'] is String
      ? (payload['notes'] as String).trim()
      : '';
  final date = payload['date'] is String
      ? (payload['date'] as String).trim()
      : '';
  return UpdateRelease(
    version: raw.replaceFirst(RegExp(r'^[vV]'), ''),
    url: safeUpdateUrl(payload['url']).isNotEmpty
        ? safeUpdateUrl(payload['url'])
        : safeUpdateUrl(fallbackUrl),
    notes: notes.length > 2000 ? notes.substring(0, 2000) : notes,
    date: date.length > 20 ? date.substring(0, 20) : date,
  );
}

class UpdateCheckResult {
  const UpdateCheckResult({
    required this.state,
    required this.current,
    this.latest = '',
    this.url = '',
    this.notes = '',
    this.date = '',
    this.reason = '',
  });

  final UpdateCheckState state;
  final String current;
  final String latest;
  final String url;
  final String notes;
  final String date;
  final String reason;
}

class UpdateFetchResult {
  const UpdateFetchResult({required this.statusCode, required this.body});

  final int statusCode;
  final String body;
}

typedef UpdateFetcher = Future<UpdateFetchResult> Function(
  String url,
  Duration timeout,
);

Future<List<int>> readLimitedUpdateBody(
  Stream<List<int>> stream, {
  int? contentLength,
  int limit = kUpdateMaxBodyBytes,
}) async {
  if (contentLength != null && contentLength > limit) {
    throw const FormatException('update response too large');
  }
  final bytes = <int>[];
  await for (final chunk in stream) {
    if (bytes.length + chunk.length > limit) {
      throw const FormatException('update response too large');
    }
    bytes.addAll(chunk);
  }
  return bytes;
}

Future<UpdateFetchResult> fetchUpdateUrl(String url, Duration timeout) async {
  final deadline = DateTime.now().add(timeout);
  Duration remaining() {
    final left = deadline.difference(DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }

  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final request = await client.getUrl(Uri.parse(url)).timeout(remaining());
    request.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    final response = await request.close().timeout(remaining());
    final bytes = await readLimitedUpdateBody(
      response,
      contentLength: response.contentLength >= 0
          ? response.contentLength
          : null,
    ).timeout(remaining());
    return UpdateFetchResult(
      statusCode: response.statusCode,
      body: const Utf8Decoder(allowMalformed: true).convert(bytes),
    );
  } finally {
    client.close(force: true);
  }
}

/// 手动或每周自动检查更新：只查询版本 JSON 并比较版本号，不下载、不安装、不写文件。
class UpdateChecker {
  const UpdateChecker({
    this.versionUrls = kAndroidUpdateVersionUrls,
    this.pageUrl = kAndroidUpdatePageUrl,
    this.currentVersion = kAndroidAppVersion,
    this.timeout = kUpdateTimeout,
    this.fetcher = fetchUpdateUrl,
  });

  final List<String> versionUrls;
  final String pageUrl;
  final String currentVersion;
  final Duration timeout;
  final UpdateFetcher fetcher;

  Future<UpdateCheckResult> check() async {
    if (versionUrls.isEmpty) {
      return UpdateCheckResult(
        state: UpdateCheckState.unconfigured,
        current: currentVersion,
      );
    }
    final deadline = DateTime.now().add(timeout);
    UpdateCheckResult? last;
    for (final url in versionUrls) {
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero) break;
      final slot = remaining < timeout ? remaining : timeout;
      last = await _checkOne(url, slot);
      if (last.state != UpdateCheckState.error) return last;
    }
    return last ??
        UpdateCheckResult(
          state: UpdateCheckState.error,
          current: currentVersion,
          reason: 'timeout',
        );
  }

  Future<UpdateCheckResult> _checkOne(String url, Duration limit) async {
    try {
      final response = await fetcher(url, limit);
      if (response.statusCode < 200 || response.statusCode > 299) {
        return UpdateCheckResult(
          state: UpdateCheckState.error,
          current: currentVersion,
          reason: 'http',
        );
      }
      final Object? decoded;
      try {
        decoded = jsonDecode(response.body);
      } on Object {
        return UpdateCheckResult(
          state: UpdateCheckState.error,
          current: currentVersion,
          reason: 'parse',
        );
      }
      final info = normalizeUpdatePayload(decoded, pageUrl);
      if (info == null) {
        return UpdateCheckResult(
          state: UpdateCheckState.error,
          current: currentVersion,
          reason: 'shape',
        );
      }
      final comparison = compareUpdateVersions(info.version, currentVersion);
      if (comparison > 0) {
        return UpdateCheckResult(
          state: UpdateCheckState.newer,
          current: currentVersion,
          latest: info.version,
          url: info.url,
          notes: info.notes,
          date: info.date,
        );
      }
      return UpdateCheckResult(
        state: comparison < 0
            ? UpdateCheckState.older
            : UpdateCheckState.latest,
        current: currentVersion,
        latest: info.version,
      );
    } on TimeoutException {
      return UpdateCheckResult(
        state: UpdateCheckState.error,
        current: currentVersion,
        reason: 'timeout',
      );
    } on Object {
      return UpdateCheckResult(
        state: UpdateCheckState.error,
        current: currentVersion,
        reason: 'network',
      );
    }
  }
}
