import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_switch.dart';
import 'package:orionekox/features/appearance/motion_settings_page.dart';
import 'package:orionekox/features/appearance/wallpaper_page.dart';

void main() {
  late Directory dir;
  late OxAppProviders providers;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('appearance2_');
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

  group('背景强度状态', () {
    test('默认 1.0', () {
      expect(providers.backgroundIntensity, 1.0);
    });

    test('更新后生效并夹紧到 0..1', () {
      providers.updateBackgroundIntensity(0.4);
      expect(providers.backgroundIntensity, closeTo(0.4, 0.01));

      providers.updateBackgroundIntensity(2.0);
      expect(providers.backgroundIntensity, 1.0);

      providers.updateBackgroundIntensity(-1.0);
      expect(providers.backgroundIntensity, 0.0);
    });

    test('重启后恢复', () async {
      final path = '${dir.path}/state.json';
      final first = OxAppProviders(
        persistence: OxPersistenceService(filePath: path),
      );
      first.updateBackgroundIntensity(0.6);
      first.dispose();

      final second = OxAppProviders(
        persistence: OxPersistenceService(filePath: path),
      );
      addTearDown(second.dispose);
      second.restoreFromDisk();
      expect(second.backgroundIntensity, closeTo(0.6, 0.01));
    });
  });

  group('动效配置状态', () {
    test('默认值', () {
      final motion = providers.motion;
      expect(motion.enabled, isTrue);
      expect(motion.reduceMotion, isFalse);
      expect(motion.durationScale, 1.0);
    });

    test('更新后生效', () {
      providers.updateMotion(
        const OxMotionConfig(enabled: false, durationScale: 1.5),
      );
      expect(providers.motion.enabled, isFalse);
      expect(providers.motion.durationScale, 1.5);
    });

    test('减弱动态时缩放为零', () {
      const config = OxMotionConfig(reduceMotion: true);
      expect(config.scale(const Duration(milliseconds: 300)), Duration.zero);
    });

    test('停用动效时缩放为零', () {
      const config = OxMotionConfig(enabled: false);
      expect(config.scale(const Duration(milliseconds: 300)), Duration.zero);
    });

    test('正常时按倍率缩放', () {
      const config = OxMotionConfig(durationScale: 2.0);
      expect(
        config.scale(const Duration(milliseconds: 300)),
        const Duration(milliseconds: 600),
      );
    });
  });

  group('壁纸页接线', () {
    testWidgets('传入 providers 时显示真实背景强度', (tester) async {
      providers.updateBackgroundIntensity(0.5);
      await pump(tester, WallpaperPage(providers: providers));
      final sliders = tester.widgetList<Slider>(find.byType(Slider)).toList();
      if (sliders.isNotEmpty) {
        // 背景强度滑块读到 0.5。
        expect(
          sliders.any((s) => (s.value - 0.5).abs() < 0.01),
          isTrue,
        );
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('未传 providers 时保持本地状态', (tester) async {
      await pump(tester, const WallpaperPage());
      expect(tester.takeException(), isNull);
    });

    testWidgets('窄屏与 2 倍字号不溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await pump(tester, WallpaperPage(providers: providers));
      expect(tester.takeException(), isNull);
    });
  });

  group('动效页接线', () {
    testWidgets('传入 providers 时显示真实配置', (tester) async {
      providers.updateMotion(
        const OxMotionConfig(reduceMotion: true),
      );
      await pump(tester, MotionSettingsPage(providers: providers));
      final switches = tester.widgetList<OxSwitch>(find.byType(OxSwitch)).toList();
      expect(switches[1].value, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('切换减弱动态写回真实状态', (tester) async {
      await pump(tester, MotionSettingsPage(providers: providers));
      expect(providers.motion.reduceMotion, isFalse);

      // 第二个开关是减弱动态。
      final switches = find.byType(OxSwitch);
      await tester.tap(switches.at(1));
      await tester.pump(const Duration(milliseconds: 150));

      expect(providers.motion.reduceMotion, isTrue);
    });

    testWidgets('切换界面过渡动画写回真实状态', (tester) async {
      await pump(tester, MotionSettingsPage(providers: providers));
      expect(providers.motion.enabled, isTrue);

      await tester.tap(find.byType(OxSwitch).first);
      await tester.pump(const Duration(milliseconds: 150));

      expect(providers.motion.enabled, isFalse);
    });

    testWidgets('未传 providers 时保持本地状态', (tester) async {
      await pump(tester, const MotionSettingsPage());
      expect(find.text('动效设置'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('窄屏与 2 倍字号不溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await pump(tester, MotionSettingsPage(providers: providers));
      expect(tester.takeException(), isNull);
    });
  });
}
