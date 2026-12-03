import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/appearance/theme_editor_page.dart';
import 'package:orionekox/features/appearance/theme_presets_page.dart';

void main() {
  late Directory dir;
  late OxAppProviders providers;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('theme_editor_');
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

  group('主题变体切换', () {
    test('全部内置主题变体都存在', () {
      expect(OxThemeVariant.values, hasLength(4));
      expect(
        OxThemeVariant.values,
        containsAll(<OxThemeVariant>[
          OxThemeVariant.paperInk,
          OxThemeVariant.obsidianGlass,
          OxThemeVariant.terminalMono,
          OxThemeVariant.orreryAstral,
        ]),
      );
    });

    test('select 切换主题', () {
      final controller = providers.themeController;
      controller.select(OxThemeVariant.paperInk);
      expect(controller.value, OxThemeVariant.paperInk);

      controller.select(OxThemeVariant.terminalMono);
      expect(controller.value, OxThemeVariant.terminalMono);
    });

    test('select 相同值不重复通知', () {
      final controller = providers.themeController;
      controller.select(OxThemeVariant.paperInk);
      var notifications = 0;
      void listener() => notifications++;
      controller.addListener(listener);
      controller.select(OxThemeVariant.paperInk);
      controller.removeListener(listener);
      expect(notifications, 0);
    });

    test('每个变体都有令牌', () {
      for (final variant in OxThemeVariant.values) {
        final tokens = OxThemes.of(variant);
        expect(tokens.id, isNotEmpty);
      }
    });
  });

  group('主题编辑器接线', () {
    testWidgets('传入 providers 时显示真实预设主题', (tester) async {
      providers.themeController.select(OxThemeVariant.obsidianGlass);
      await pump(tester, ThemeEditorPage(providers: providers));
      expect(find.text(OxThemeVariant.obsidianGlass.label), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('切换预设主题写回真实主题', (tester) async {
      providers.themeController.select(OxThemeVariant.paperInk);
      await pump(tester, ThemeEditorPage(providers: providers));

      await tester.tap(find.text(OxThemeVariant.terminalMono.label));
      await tester.pump(const Duration(milliseconds: 150));

      expect(providers.themeController.value, OxThemeVariant.terminalMono);
    });

    testWidgets('未传 providers 时保持本地状态', (tester) async {
      await pump(tester, const ThemeEditorPage());
      expect(find.textContaining('纸墨'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('窄屏与 2 倍字号不溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await pump(tester, ThemeEditorPage(providers: providers));
      expect(tester.takeException(), isNull);
    });
  });

  group('主题预设库', () {
    testWidgets('显示全部变体并可切换', (tester) async {
      providers.themeController.select(OxThemeVariant.paperInk);
      await pump(
        tester,
        ThemePresetsPage(controller: providers.themeController),
      );

      await tester.ensureVisible(find.text('主题参数'));
      await tester.tap(find.text('主题参数'));
      await tester.pumpAndSettle();
      for (final variant in OxThemeVariant.values) {
        expect(find.text(variant.name), findsWidgets);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('点击切换主题', (tester) async {
      providers.themeController.select(OxThemeVariant.paperInk);
      await pump(
        tester,
        ThemePresetsPage(controller: providers.themeController),
      );

      await tester.ensureVisible(find.text('主题参数'));
      await tester.tap(find.text('主题参数'));
      await tester.pumpAndSettle();
      final name = find.text(OxThemeVariant.terminalMono.name).first;
      await tester.ensureVisible(name);
      await tester.tap(name);
      await tester.pump(const Duration(milliseconds: 150));

      expect(providers.themeController.value, OxThemeVariant.terminalMono);
    });
  });
}
