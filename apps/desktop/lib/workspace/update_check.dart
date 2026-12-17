import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'desktop_data.dart';

/// Manual update check, ported from 净书阁 1.1.9 (`update.js`).
///
/// It only sends a GET request for a small version JSON file and compares
/// version numbers. It never downloads, installs or writes any file.
///
/// Leave these empty until the repository publishes `version.json`; while they
/// are empty the check never makes a network request and only reports
/// "更新地址还没填。". Example values once published:
///   'https://raw.githubusercontent.com/moxingyuan88/jingshuge/main/version.json'
///   'https://cdn.jsdelivr.net/gh/moxingyuan88/jingshuge@main/version.json'
const List<String> kUpdateVersionUrls = <String>[];

/// Fallback download page used when `version.json` has no safe `url` field.
/// Example: 'https://github.com/moxingyuan88/jingshuge/releases'
const String kUpdatePageUrl = '';

const Duration kUpdateTimeout = Duration(seconds: 3);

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
  return ParsedUpdateVersion(
    <int>[
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
      int.parse(match.group(3)!),
    ],
    match.group(4) ?? '',
  );
}

/// `a > b` returns 1, `a < b` returns -1, equal or unparseable returns 0.
int compareUpdateVersions(String a, String b) {
  final x = parseUpdateVersion(a);
  final y = parseUpdateVersion(b);
  if (x == null || y == null) return 0;
  for (var i = 0; i < 3; i++) {
    if (x.nums[i] != y.nums[i]) return x.nums[i] > y.nums[i] ? 1 : -1;
  }
  if (x.pre == y.pre) return 0;
  if (x.pre.isEmpty) return 1;
  if (y.pre.isEmpty) return -1;
  return x.pre.compareTo(y.pre) > 0 ? 1 : -1;
}

/// Only http / https links may ever be handed to the browser.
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

typedef UpdateFetcher =
    Future<UpdateFetchResult> Function(String url, Duration timeout);

Future<UpdateFetchResult> fetchUpdateUrl(String url, Duration timeout) async {
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final request = await client.getUrl(Uri.parse(url)).timeout(timeout);
    request.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    final response = await request.close().timeout(timeout);
    final bytes = await response
        .fold<List<int>>(<int>[], (all, chunk) => all..addAll(chunk))
        .timeout(timeout);
    return UpdateFetchResult(
      statusCode: response.statusCode,
      body: const Utf8Decoder(allowMalformed: true).convert(bytes),
    );
  } finally {
    client.close(force: true);
  }
}

class UpdateChecker {
  const UpdateChecker({
    this.versionUrls = kUpdateVersionUrls,
    this.pageUrl = kUpdatePageUrl,
    this.currentVersion = kAppVersion,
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
    late UpdateCheckResult last;
    for (final url in versionUrls) {
      last = await _checkOne(url);
      if (last.state != UpdateCheckState.error) return last;
    }
    return last;
  }

  Future<UpdateCheckResult> _checkOne(String url) async {
    try {
      final response = await fetcher(url, timeout);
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
      final comparison = compareUpdateVersions(
        info.version,
        currentVersion,
      );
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
