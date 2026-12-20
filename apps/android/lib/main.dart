import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app/jingshuge_app.dart';
import 'core/platform/app_platform.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Android 15 起系统自动边到边，Android 14 及以下需要显式开启，
  // 内容才会绘制到状态栏和底部手势条后面。
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  runApp(JingShuGeApp(platform: currentAppPlatform()));
}
