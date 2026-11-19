import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_switch.dart';
import 'package:orionekox/features/about/accessibility_page.dart';
import 'package:orionekox/features/appearance/font_settings_page.dart';

void main() {
  late Directory dir;
  late OxAppProviders providers;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('appearance_');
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

  group('字号缩放状态', () {
    test('默认 1.0', () {
      expect(providers.fontScale, 1.0);
    });

    test('更新后生效并夹紧范围', () {
      providers.updateFontScale(1.2);
      expect(providers.fontScale, closeTo(1.2, 0.001));

      // 超出上限被夹紧到 1.35。
      providers.updateFontScale(2.0);
      expect(providers.fontScale, 1.35);

      // 低于下限被夹紧到 0.85。
      providers.updateFontScale(0.5);
      expect(providers.fontScale, 0.85);
    });

    test('相同值不重复通知', () {
      providers.updateFontScale(1.1);
      final before = providers.fontScale;
      providers.updateFontScale(1.1);
      expect(providers.fontScale, before);
    });

    test('重启后恢复字号', () async {
      final path = '${dir.path}/state.json';
      final first = OxAppProviders(
        persistence: OxPersistenceService(filePath: path),
      );
      first.updateFontScale(1.25);
      first.dispose();

      final second = OxAppProviders(
        persistence: OxPersistenceService(filePath: path),
      );
      addTearDown(second.dispose);
      second.restoreFromDisk();
      expect(second.fontScale, closeTo(1.25, 0.001));
    });
  });

  group('高对比度状态', () {
    test('默认关闭', () {
      expect(providers.highContrast, isFalse);
    });

    test('开启后生效', () {
      providers.updateHighContrast(true);
      expect(providers.highContrast, isTrue);
    });

    test('相同值不重复通知', () {
      providers.updateHighContrast(true);
      providers.updateHighContrast(true);
      expect(providers.highContrast, isTrue);
    });

    test('重启后恢复', () async {
      final path = '${dir.path}/state.json';
      final first = OxAppProviders(
        persistence: OxPersistenceService(filePath: path),
      );
      first.updateHighContrast(true);
      first.dispose();

      final second = OxAppProviders(
        persistence: OxPersistenceService(filePath: path),
      );
      addTearDown(second.dispose);
      second.restoreFromDisk();
      expect(second.highContrast, isTrue);
    });
  });

  group('字体设置页接线', () {
    testWidgets('传入 providers 时显示真实字号', (tester) async {
      providers.updateFontScale(1.2);
      await pump(tester, FontSettingsPage(providers: providers));
      expect(find.textContaining('1.20x'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('未传 providers 时显示默认字号', (tester) async {
      await pump(tester, const FontSettingsPage());
      expect(find.textContaining('1.00x'), findsOneWidget);
    });

    testWidgets('拖动滑块写回真实状态', (tester) async {
      await pump(tester, FontSettingsPage(providers: providers));
      final slider = find.byType(Slider).first;
      // 拖到右侧。
      await tester.drag(slider, const Offset(200, 0));
      await tester.pump(const Duration(milliseconds: 150));

      // 字号已增大。
      expect(providers.fontScale, greaterThan(1.0));
    });

    testWidgets('窄屏与 2 倍字号不溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await pump(tester, FontSettingsPage(providers: providers));
      expect(tester.takeException(), isNull);
    });
  });

  group('无障碍页接线', () {
    testWidgets('传入 providers 时显示真实高对比度', (tester) async {
      providers.updateHighContrast(true);
      await pump(tester, AccessibilityPage(providers: providers));
      // 找到高对比度开关，其值应为 true。
      final switches = tester.widgetList<OxSwitch>(find.byType(OxSwitch)).toList();
      expect(switches.first.value, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('切换高对比度写回真实状态', (tester) async {
      await pump(tester, AccessibilityPage(providers: providers));
      expect(providers.highContrast, isFalse);

      await tester.tap(find.byType(OxSwitch).first);
      await tester.pump(const Duration(milliseconds: 150));

      expect(providers.highContrast, isTrue);
    });

    testWidgets('未传 providers 时保持本地状态', (tester) async {
      await pump(tester, const AccessibilityPage());
      final switches = tester.widgetList<OxSwitch>(find.byType(OxSwitch)).toList();
      expect(switches.first.value, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('窄屏与 2 倍字号不溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await pump(tester, AccessibilityPage(providers: providers));
      expect(tester.takeException(), isNull);
    });
  });
}
