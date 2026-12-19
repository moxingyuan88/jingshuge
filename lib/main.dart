import 'package:material_ui/material_ui.dart';

import 'app/jingshuge_app.dart';
import 'core/platform/app_platform.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(JingShuGeApp(platform: currentAppPlatform()));
}
