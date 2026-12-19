import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/platform/app_platform.dart';
import '../features/home/home_page.dart';
import 'app_theme.dart';
import 'system_bars.dart';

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
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: appOverlayStyle(Theme.of(context).brightness),
        child: child ?? const SizedBox.shrink(),
      ),
      home: HomePage(platform: platform),
    );
  }
}
