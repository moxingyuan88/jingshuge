import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('loads the official Material ink shader and renders a ripple', (
    tester,
  ) async {
    // Keep the application shader declaration covered across Flutter upgrades.
    await ui.FragmentProgram.fromAsset(
      'packages/material_ui/shaders/ink_sparkle.frag',
    );
    var pressed = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(splashFactory: InkSparkle.splashFactory),
        home: Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () => pressed = true,
              child: const Text('Shader test'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Shader test'));
    await tester.pumpAndSettle();
    expect(pressed, isTrue);
    expect(tester.takeException(), isNull);
  });
}
