import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_android/features/home/home_page.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fakes.dart';

void main() {
  testWidgets('shared book: accept on startup, cancel replacement, no replay', (
    tester,
  ) async {
    const channel = MethodChannel('jingshuge/incoming_books');
    final messenger = tester.binding.defaultBinaryMessenger;
    String? pending = 'one.epub';
    final released = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'releaseBook') {
        released.add(call.arguments as String);
        return null;
      }
      final name = pending;
      pending = null;
      return name == null ? null : {'name': name, 'path': 'cache/$name'};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      MaterialApp(
        home: HomePage(
          platform: FakePlatform(),
          engine: FakeEngine(),
          simpleMode: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('one.epub'), findsOneWidget);
    await tester.tap(find.text('导入'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('simple-workspace')), findsOneWidget);
    pending = 'two.docx';
    for (var i = 0; i < 2; i++) {
      messenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('bookAvailable'),
        ),
        null,
      );
      await tester.pumpAndSettle();
      if (i == 0) {
        expect(find.text('更换当前书稿？'), findsOneWidget);
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
      }
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byKey(const ValueKey('simple-workspace')), findsOneWidget);
    }
    expect(released, contains('cache/two.docx'));
  });
}
