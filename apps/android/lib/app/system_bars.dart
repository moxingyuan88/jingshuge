import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 状态栏与导航栏统一用透明底，图标颜色跟随明暗主题。
///
/// 应用以边到边模式运行，内容自行留白并绘制到系统栏后面；
/// 关闭系统对比度遮罩，避免底部手势条区域出现一条异色底。
SystemUiOverlayStyle appOverlayStyle(Brightness brightness) {
  final light = brightness == Brightness.light;
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: light ? Brightness.dark : Brightness.light,
    statusBarBrightness: light ? Brightness.light : Brightness.dark,
    systemStatusBarContrastEnforced: false,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarDividerColor: Colors.transparent,
    systemNavigationBarIconBrightness: light
        ? Brightness.dark
        : Brightness.light,
    systemNavigationBarContrastEnforced: false,
  );
}
