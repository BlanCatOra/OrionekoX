import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/settings/ox_diagnostics_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_search_field.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/about/feedback_logs_page.dart';
import 'package:orionekox/features/appearance/font_settings_page.dart';
import 'package:orionekox/features/appearance/motion_settings_page.dart';
import 'package:orionekox/features/appearance/wallpaper_page.dart';
import 'package:orionekox/features/search/search_page.dart';

void main() {
  late Directory dir;
  late OxAppProviders providers;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('tertiary_lab_');
    providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
    );
  });

  tearDown(() async {
    providers.dispose();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Future<void> pump(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: Builder(builder: (context) => page),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 200));
  }

  group('物理触感实验室与三级页升级', () {
    testWidgets('MotionSettingsPage 支持四种实时物理演示并响应减弱动态', (tester) async {
      await pump(tester, MotionSettingsPage(providers: providers));

      expect(find.text('物理触感实验室'), findsOneWidget);
      expect(find.text('弹簧模拟已启用'), findsOneWidget);
      expect(find.byType(OxMagneticSnap), findsOneWidget);

      await tester.tap(find.text('形变'));
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.byType(OxVelocityDeform), findsOneWidget);

      await tester.tap(find.text('视差'));
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.byType(OxLayeredParallax), findsOneWidget);

      await tester.tap(find.text('碰撞'));
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.byType(OxCollisionCanvas), findsOneWidget);
      expect(find.text('复位'), findsOneWidget);
      await tester.ensureVisible(find.text('复位'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('复位'));
      await tester.pump(const Duration(milliseconds: 120));

      // 开启减弱动态后实验室同步进入瞬时降级提示。
      providers.updateMotion(const OxMotionConfig(reduceMotion: true));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('瞬时降级模式'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('FontSettingsPage 快捷字号预设写回真实 fontScale', (tester) async {
      await pump(tester, FontSettingsPage(providers: providers));
      await tester.tap(find.text('舒适 1.15x'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(providers.fontScale, closeTo(1.15, 0.01));
      expect(tester.takeException(), isNull);
    });

    testWidgets('WallpaperPage 2x2 预设网格切换内置材质并写回状态', (tester) async {
      await pump(tester, WallpaperPage(providers: providers));
      await tester.tap(find.text('蓝色棱纹'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(providers.wallpaperPreset, '蓝色棱纹');
      expect(tester.takeException(), isNull);
    });

    testWidgets('FeedbackLogsPage 生成脱敏报告后提供一键复制', (tester) async {
      await pump(
        tester,
        FeedbackLogsPage(
          providers: providers,
          runDiagnostics: () async => const <OxDiagnosticItem>[
            OxDiagnosticItem(
              id: 'ok',
              title: '本地库',
              detail: 'ready',
              status: OxDiagnosticStatus.ok,
            ),
          ],
        ),
      );
      await tester.tap(find.text('打包脱敏日志并反馈'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('复制全文'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('SearchPage 使用芯片分组筛选作用域且无溢出', (tester) async {
      await pump(tester, const SearchPage());
      expect(find.byType(OxChoiceChipGroup<SearchScope>), findsOneWidget);
      await tester.tap(find.text('记忆').first);
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byType(OxSearchField), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
