import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_android/app/jingshuge_app.dart';
import 'package:jingshuge_android/core/settings/app_settings.dart';
import 'package:jingshuge_android/core/update/update_check.dart';

import 'support/fakes.dart';

class _CallbackChecker extends UpdateChecker {
  _CallbackChecker(this.callback) : super(currentVersion: kAndroidAppVersion);

  final Future<UpdateCheckResult> Function() callback;
  int calls = 0;

  @override
  Future<UpdateCheckResult> check() {
    calls++;
    return callback();
  }
}

/// 让真实文件读写完成，再推进界面帧。
Future<void> _settleRealIo(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump();
  }
  await tester.pump(const Duration(milliseconds: 350));
}

/// 设置先写 `.tmp` 再原子替换，异步落盘在慢速机器上可能晚于固定等待结束。
Future<Map<String, dynamic>?> _readSettingsEventually(
  WidgetTester tester,
  File file, {
  bool waitForCheckTime = false,
}) async {
  Map<String, dynamic>? result;
  await tester.runAsync(() async {
    for (var i = 0; i < 80; i++) {
      try {
        if (await file.exists()) {
          final decoded = jsonDecode(await file.readAsString());
          if (decoded is Map<String, dynamic>) {
            final stamp = decoded['lastUpdateCheckAt'];
            if (!waitForCheckTime || (stamp is String && stamp.isNotEmpty)) {
              result = decoded;
              return;
            }
          }
        }
      } on FileSystemException {
        // 原子替换瞬间文件可能暂时打不开，稍后重试。
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  });
  return result;
}

void _removeTemp(Directory directory) {
  try {
    directory.deleteSync(recursive: true);
  } on Object {
    // Windows 上偶尔仍有文件句柄未释放，临时目录留给系统清理。
  }
}

void main() {
  testWidgets('startup auto check records time and announces newer version', (
    tester,
  ) async {
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('jingshuge-app-update'),
    ))!;
    addTearDown(() => _removeTemp(directory));
    final platform = FakePlatform(directory: directory);
    final checker = _CallbackChecker(
      () async => const UpdateCheckResult(
        state: UpdateCheckState.newer,
        current: kAndroidAppVersion,
        latest: '1.2.0',
        url: 'https://example.test/android-1.2.0',
      ),
    );

    await tester.pumpWidget(
      JingShuGeApp(
        platform: platform,
        engine: FakeEngine(),
        updateChecker: checker,
      ),
    );
    await _settleRealIo(tester);

    expect(checker.calls, 1);
    expect(find.text('发现新版本 1.2.0，可在设置中查看。'), findsOneWidget);
    final settingsFile = File(
      '${directory.path}${Platform.pathSeparator}settings.json',
    );
    final saved = await _readSettingsEventually(
      tester,
      settingsFile,
      waitForCheckTime: true,
    );
    expect(saved, isNotNull);
    expect(saved!['autoCheckUpdates'], isTrue);
    expect((saved['lastUpdateCheckAt'] as String).isNotEmpty, isTrue);

    // 七天内再次启动不重复查询。
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(
      JingShuGeApp(
        key: UniqueKey(),
        platform: platform,
        engine: FakeEngine(),
        updateChecker: checker,
      ),
    );
    await _settleRealIo(tester);
    expect(checker.calls, 1);
    expect(find.text('发现新版本 1.2.0，可在设置中查看。'), findsNothing);
  });

  testWidgets('auto check stays off when disabled in settings', (tester) async {
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('jingshuge-app-update-off'),
    ))!;
    addTearDown(() => _removeTemp(directory));
    final settingsFile = File(
      '${directory.path}${Platform.pathSeparator}settings.json',
    );
    settingsFile.writeAsStringSync(
      jsonEncode(const AppSettings(autoCheckUpdates: false).toJson()),
    );
    final checker = _CallbackChecker(
      () async => const UpdateCheckResult(
        state: UpdateCheckState.newer,
        current: kAndroidAppVersion,
        latest: '1.2.0',
      ),
    );

    await tester.pumpWidget(
      JingShuGeApp(
        platform: FakePlatform(directory: directory),
        engine: FakeEngine(),
        updateChecker: checker,
      ),
    );
    await _settleRealIo(tester);

    expect(checker.calls, 0);
    expect(find.text('发现新版本 1.2.0，可在设置中查看。'), findsNothing);
  });

  testWidgets('failed auto check does not start the seven day interval', (
    tester,
  ) async {
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('jingshuge-app-update-error'),
    ))!;
    addTearDown(() => _removeTemp(directory));
    final settingsFile = File(
      '${directory.path}${Platform.pathSeparator}settings.json',
    );
    var fail = true;
    final checker = _CallbackChecker(
      () async => fail
          ? const UpdateCheckResult(
              state: UpdateCheckState.error,
              current: kAndroidAppVersion,
              reason: 'network',
            )
          : const UpdateCheckResult(
              state: UpdateCheckState.latest,
              current: kAndroidAppVersion,
              latest: kAndroidAppVersion,
            ),
    );
    final platform = FakePlatform(directory: directory);

    await tester.pumpWidget(
      JingShuGeApp(
        platform: platform,
        engine: FakeEngine(),
        updateChecker: checker,
      ),
    );
    await _settleRealIo(tester);
    expect(checker.calls, 1);
    // 网络失败不写入检查时间：文件保持原样或不存在。
    final failedSaved = await _readSettingsEventually(tester, settingsFile);
    if (failedSaved != null) {
      expect(failedSaved['lastUpdateCheckAt'], '');
    }

    // 下次启动仍会重新查询；成功后记录时间。
    fail = false;
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(
      JingShuGeApp(
        key: UniqueKey(),
        platform: platform,
        engine: FakeEngine(),
        updateChecker: checker,
      ),
    );
    await _settleRealIo(tester);
    expect(checker.calls, 2);
    final saved = await _readSettingsEventually(
      tester,
      settingsFile,
      waitForCheckTime: true,
    );
    expect(saved, isNotNull);
    expect((saved!['lastUpdateCheckAt'] as String).isNotEmpty, isTrue);
  });
}
