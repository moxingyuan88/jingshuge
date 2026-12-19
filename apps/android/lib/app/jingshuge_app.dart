import 'package:material_ui/material_ui.dart';

import '../core/platform/app_platform.dart';
import '../features/home/home_page.dart';
import 'app_theme.dart';

/// Root widget for the Android framework.
class JingShuGeApp extends StatelessWidget {
  const JingShuGeApp({super.key, required this.platform});

  final AppPlatform platform;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '净书阁',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(Brightness.light),
      darkTheme: buildAppTheme(Brightness.dark),
      themeMode: ThemeMode.system,
      home: HomePage(platform: platform),
    );
  }
}
