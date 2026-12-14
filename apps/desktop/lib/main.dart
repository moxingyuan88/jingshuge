import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';

import 'src/rust/api.dart' as rust_api;
import 'src/rust/frb_generated.dart';
import 'workspace/book_inspection.dart';
import 'workspace/desk_home.dart';
import 'workspace/desk_theme.dart';
import 'workspace/rust_book_inspection.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  var engineConnected = false;
  try {
    final executableFolder = File(Platform.resolvedExecutable).parent;
    final library = File(
      '${executableFolder.path}${Platform.pathSeparator}jingshuge_engine.dll',
    );
    await RustLib.init(externalLibrary: ExternalLibrary.open(library.path));
    engineConnected =
        await rust_api.greeting(name: '书房') == '净书阁 Rust 引擎已就绪，书房';
  } on Object catch (error, stackTrace) {
    debugPrint('Rust engine connection failed: $error\n$stackTrace');
  }

  runApp(
    JingShuGeApp(
      engineConnected: engineConnected,
      inspectionService: engineConnected ? inspectBookWithRust : null,
    ),
  );
}

class JingShuGeApp extends StatelessWidget {
  const JingShuGeApp({
    super.key,
    this.engineConnected = false,
    this.bookPicker,
    this.inspectionService,
  });

  final bool engineConnected;
  final BookPicker? bookPicker;
  final BookInspectionService? inspectionService;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '净书阁',
      debugShowCheckedModeBanner: false,
      theme: DeskTheme.light,
      home: DeskHome(
        engineConnected: engineConnected,
        bookPicker: bookPicker,
        inspectionService: inspectionService,
      ),
    );
  }
}
