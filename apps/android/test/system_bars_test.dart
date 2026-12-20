import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_android/app/system_bars.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('浅色主题用深色状态栏和导航栏图标并关闭对比度遮罩', () {
    final style = appOverlayStyle(Brightness.light);
    expect(style.statusBarColor, Colors.transparent);
    expect(style.statusBarIconBrightness, Brightness.dark);
    expect(style.systemNavigationBarColor, Colors.transparent);
    expect(style.systemNavigationBarIconBrightness, Brightness.dark);
    expect(style.systemStatusBarContrastEnforced, isFalse);
    expect(style.systemNavigationBarContrastEnforced, isFalse);
  });

  test('深色主题用浅色状态栏和导航栏图标', () {
    final style = appOverlayStyle(Brightness.dark);
    expect(style.statusBarIconBrightness, Brightness.light);
    expect(style.systemNavigationBarIconBrightness, Brightness.light);
    expect(style.systemStatusBarContrastEnforced, isFalse);
    expect(style.systemNavigationBarContrastEnforced, isFalse);
  });
}
