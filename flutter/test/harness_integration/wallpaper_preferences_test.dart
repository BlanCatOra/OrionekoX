import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_shell.dart';
import 'package:orionekox/core/design_tokens/ox_appearance_types.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_v4_effects.dart';
import 'package:orionekox/features/appearance/appearance_center_page.dart';
import 'package:orionekox/features/appearance/widgets/wallpaper_panel.dart';
import 'package:orionekox/features/appearance/wallpaper_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const skin = OxAppearanceConfig(
    wallpaperPreset: '浅灰纹理',
    backgroundIntensity: 0.8,
    wallpaperBlur: 8,
    wallpaperPageOverride: '全局生效',
  );

  testWidgets('全局与各页壁纸设置在保存皮肤后继续控制当前页面', (tester) async {
    final app = OxAppProviders();
    final router = OxRouter();
    addTearDown(app.dispose);
    addTearDown(router.dispose);
    app.themeSkinService.saveCommitted(
      variant: app.themeController.value,
      config: skin,
      controller: app.themeController,
    );
    app.updateBackgroundIntensity(0.8);
    app.updatePageBackgroundIntensity('chat', 0.25);
    app.updatePageBackgroundIntensity('settings', 0.75);
    app.updateWallpaperPreset('蓝色棱纹');
    app.updateWallpaperBlurRadius(3);
    await tester.pumpWidget(
      MaterialApp(
        home: OxShell(router: router, providers: app),
      ),
    );
    await tester.pumpAndSettle();
    OxPaperBackdrop backdrop() => tester.widget(find.byType(OxPaperBackdrop));
    expect(backdrop().intensity, closeTo(0.2, 0.001));
    expect(backdrop().preset, '蓝色棱纹');
    expect(backdrop().blurRadius, 3);
    router.switchTab(OxMainTab.settings);
    await tester.pumpAndSettle();
    expect(backdrop().intensity, closeTo(0.6, 0.001));
    app.setWallpaperScope('chat');
    await tester.pumpAndSettle();
    expect(backdrop().intensity, 0);
    expect(
      tester
          .widget<OxGlobalWallpaperScope>(find.byType(OxGlobalWallpaperScope))
          .active,
      isFalse,
    );
    router.switchTab(OxMainTab.chat);
    await tester.pumpAndSettle();
    expect(backdrop().intensity, closeTo(0.2, 0.001));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('设置入口可单独调整终端壁纸强度', (tester) async {
    final app = OxAppProviders();
    final router = OxRouter()..switchTab(OxMainTab.settings);
    addTearDown(app.dispose);
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: OxShell(router: router, providers: app),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('壁纸与背景'));
    await tester.pumpAndSettle();
    expect(find.byType(WallpaperPage), findsOneWidget);
    final panel = find.byType(WallpaperPage);
    await tester.scrollUntilVisible(
      find.text('终端页强度'),
      300,
      scrollable: find
          .descendant(of: panel, matching: find.byType(Scrollable))
          .first,
    );
    expect(find.text('终端页强度'), findsOneWidget);
    expect(app.pageBackgroundIntensity('terminal'), 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('外观编辑器从正在使用的壁纸创建草稿', (tester) async {
    final app = OxAppProviders();
    addTearDown(app.dispose);
    app.themeSkinService.saveCommitted(
      variant: app.themeController.value,
      config: skin,
      controller: app.themeController,
    );
    app.updateBackgroundIntensity(0.4);
    app.updateWallpaperPreset('蓝色棱纹');
    await tester.pumpWidget(
      MaterialApp(
        home: AppearanceCenterPage(
          themeController: app.themeController,
          providers: app,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('背景与壁纸'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    final panel = tester.widget<WallpaperPanel>(
      find.byType(WallpaperPanel, skipOffstage: false),
    );
    expect(panel.config.backgroundIntensity, 0.4);
    expect(panel.config.wallpaperPreset, '蓝色棱纹');
    expect(panel.config.wallpaperPageOverride, '全局生效');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('旧皮肤的壁纸逐项恢复，并保留已保存的独立设置', () {
    final dir = Directory.systemTemp.createTempSync('wallpaper-settings-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final disk = OxPersistenceService(filePath: '${dir.path}/state.json');
    final first = OxAppProviders(persistence: disk);
    first.themeSkinService.saveCommitted(
      variant: first.themeController.value,
      config: skin.copyWith(wallpaperPageOverride: '仅首页与对话'),
    );
    first.dispose();
    disk.saveSync({'wallpaperBlurRadius': 0, 'customWallpaperPath': ''});
    final cold = OxAppProviders(persistence: disk);
    addTearDown(cold.dispose);
    cold.restoreFromDisk();
    expect(cold.wallpaperScope, 'chat');
    expect(cold.wallpaperPreset, '浅灰纹理');
    expect(cold.backgroundIntensity, 0.8);
    expect(cold.customWallpaperPath, isEmpty);
    expect(cold.wallpaperBlurRadius, 0);
  });
}
