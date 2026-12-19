import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 状态栏与导航栏统一用透明底，图标颜色跟随明暗主题。
///
/// Android 15 起系统强制边到边绘制，透明底配合内容自行留白；
/// 三键导航的对比度遮罩交给系统处理，不关闭 `systemNavigationBarContrastEnforced`。
SystemUiOverlayStyle appOverlayStyle(Brightness brightness) {
  final light = brightness == Brightness.light;
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: light ? Brightness.dark : Brightness.light,
    statusBarBrightness: light ? Brightness.light : Brightness.dark,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarDividerColor: Colors.transparent,
    systemNavigationBarIconBrightness: light ? Brightness.dark : Brightness.light,
  );
}
