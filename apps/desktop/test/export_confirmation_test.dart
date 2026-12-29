import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:jingshuge_cover_art/export_preflight.dart';

void main() {
  for (final width in [320.0, 1000.0]) {
    testWidgets(
      'confirmation requires an explicit final action at width $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 680);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        ExportPreflightChoice? result;
        var finished = false;
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: FilledButton(
                  onPressed: () async {
                    result = await confirmExportPreflight(
                      context,
                      pendingCleanup: 260,
                      pendingLarge: 2,
                    );
                    finished = true;
                  },
                  child: const Text('打开'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('打开'));
        await tester.pumpAndSettle();
        expect(
          find.byType(BottomSheet),
          width < 600 ? findsOneWidget : findsNothing,
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey('preflight-clean')),
        );
        await tester.tap(find.byKey(const ValueKey('preflight-clean')));
        await tester.pumpAndSettle();
        expect(finished, isFalse);
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const ValueKey('preflight-confirm')),
              )
              .onPressed,
          isNull,
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey('preflight-confirm-large')),
        );
        await tester.tap(find.byKey(const ValueKey('preflight-confirm-large')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('preflight-confirm')));
        await tester.pumpAndSettle();
        expect(result, ExportPreflightChoice.cleanPending);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
