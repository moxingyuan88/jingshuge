import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:jingshuge_android/app/app_theme.dart';
import 'package:jingshuge_android/core/engine/book_probe.dart';
import 'package:jingshuge_android/features/home/home_page.dart';

import 'support/fakes.dart';

void main() {
  for (final width in [390.0, 320.0]) {
    testWidgets(
      'category completion stays visible in the full home at $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final shots = Platform.environment['JSG_CATEGORY_SHOTS'];
        if (shots != null && width == 390) {
          await (FontLoader(
            'JingShuGeRound',
          )..addFont(rootBundle.load('assets/fonts/yuanti.ttf'))).load();
          await (FontLoader('MaterialIcons')
                ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf')))
              .load();
        }
        final paint = GlobalKey();
        final engine = FakeEngine(
          reviewRows: const [
            CleanupSuggestion(
              line: 3,
              reason: '广告',
              original: '请收藏本站',
              replacement: '',
              deleteLine: true,
            ),
            CleanupSuggestion(
              line: 5,
              reason: '独立分隔线',
              original: '------',
              replacement: '',
              deleteLine: true,
            ),
            CleanupSuggestion(
              line: 7,
              reason: '章节尾标记',
              original: '（本章完）',
              replacement: '',
              deleteLine: true,
            ),
            CleanupSuggestion(
              line: 77,
              reason: '章节尾标记',
              original: '（第二章完）',
              replacement: '',
              deleteLine: true,
            ),
          ],
        );
        await tester.pumpWidget(
          RepaintBoundary(
            key: paint,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: buildAppTheme(Brightness.light, style: AppThemeStyle.jade),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(width == 320 ? 1.25 : 1),
                ),
                child: child!,
              ),
              home: HomePage(
                platform: FakePlatform(),
                engine: engine,
                pickBook: () async =>
                    XFile('cache/synthetic.txt', name: '合成预览.txt'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('选择书稿'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('workflow-dock-1')));
        await tester.pumpAndSettle();
        expect(find.textContaining('原稿第 7 行'), findsOneWidget);
        expect(find.text('已清理'), findsNWidgets(2));
        Future<void> capture(String state, {bool top = true}) async {
          if (shots == null || width != 390) return;
          if (top) {
            await tester.ensureVisible(
              find.byKey(const ValueKey('module-cleanup-review')),
            );
          }
          await tester.pumpAndSettle();
          final box =
              paint.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          await tester.runAsync(() async {
            final image = await box.toImage();
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            await File('$shots/android-$state.png')
                .writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }

        await capture('pending');
        await tester.ensureVisible(
          find.byKey(const ValueKey('review-issue-next')),
        );
        await tester.pumpAndSettle();
        await capture('navigation', top: false);
        await tester.ensureVisible(
          find.byKey(const ValueKey('review-keep-original')),
        );
        await tester.tap(find.byKey(const ValueKey('review-keep-original')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const ValueKey('review-issue-next')),
        );
        await tester.tap(find.byKey(const ValueKey('review-issue-next')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const ValueKey('review-keep-original')),
        );
        await tester.tap(find.byKey(const ValueKey('review-keep-original')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('cleanup-completed-collapsed')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('review-current-card')), findsNothing);
        expect(find.text('已确认'), findsOneWidget);
        await capture('folded');
        expect(tester.takeException(), isNull);
      },
    );
  }
}
