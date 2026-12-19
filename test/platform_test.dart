import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_android/core/engine/book_probe.dart';
import 'package:jingshuge_android/core/platform/android_platform.dart';
import 'package:jingshuge_android/core/platform/app_platform.dart';

void main() {
  test('android platform points at the packaged jniLibs library', () {
    const platform = AndroidPlatform();
    expect(platform.id, 'android');
    expect(platform.engineLibraryLocation(), 'libjingshuge_engine.so');
  });

  test('current platform factory returns the android profile', () {
    final platform = currentAppPlatform();
    expect(platform, isA<AndroidPlatform>());
  });

  test('formatBytes keeps summaries readable', () {
    expect(formatBytes(512), '512 B');
    expect(formatBytes(2048), '2.0 KiB');
    expect(formatBytes(3 * 1024 * 1024), '3.0 MiB');
  });
}
