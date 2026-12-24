import 'dart:async';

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

  testWidgets(
    'text-only share error shows guidance without blocking later file share',
    (tester) async {
      const channel = MethodChannel('jingshuge/incoming_books');
      final messenger = tester.binding.defaultBinaryMessenger;
      Map<String, String>? next = const {
        'error': '收到的是文字或网页链接，当前书稿未改动。请在文件管理器中长按 TXT、EPUB 或 DOCX 文件选择分享。',
      };
      final released = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'releaseBook') {
          released.add(call.arguments as String);
          return null;
        }
        final item = next;
        next = null;
        return item;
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

      expect(find.textContaining('收到的是文字或网页链接'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byKey(const ValueKey('simple-workspace')), findsNothing);

      next = const {'name': '真实合成.txt', 'path': 'cache/real.txt'};
      unawaited(
        messenger.handlePlatformMessage(
          channel.name,
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('bookAvailable'),
          ),
          null,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('导入分享的书稿？'), findsOneWidget);
      expect(find.text('真实合成.txt'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(released, contains('cache/real.txt'));
    },
  );
}
