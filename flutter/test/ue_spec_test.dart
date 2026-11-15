import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/appearance/appearance_center_page.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/cross_platform/cross_platform_page.dart';
import 'package:orionekox/features/data_security/data_security_hub_page.dart';
import 'package:orionekox/features/life/life_hub_page.dart';
import 'package:orionekox/features/memory/memory_workbench_page.dart';

void main() {
  testWidgets('首页默认深色主题且字号倍率四方一致传播', (tester) async {
    final providers = OxAppProviders();
    expect(providers.themeController.value, OxThemeVariant.obsidianGlass);

    double? observedFontSize;
    await tester.pumpWidget(
      AnimatedBuilder(
        animation: providers,
        builder: (context, _) {
          return MaterialApp(
            home: OxThemeHost(
              controller: providers.themeController,
              fontScale: providers.fontScale,
              child: Builder(
                builder: (innerCtx) {
                  observedFontSize =
                      OxThemeScope.of(innerCtx).typography.body.fontSize;
                  return const SizedBox.shrink();
                },
              ),
            ),
          );
        },
      ),
    );
    expect(observedFontSize, 15.0);

    providers.updateFontScale(1.25);
    await tester.pump();
    expect(observedFontSize, 18.75);
    providers.dispose();
  });

  testWidgets('360dp 窄屏与 1.3x 大字下核心页面无溢出异常', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final providers = OxAppProviders();
    final pages = <Widget>[
      ChatWorkbenchPage(providers: providers),
      const LifeHubPage(),
      AppearanceCenterPage(themeController: providers.themeController),
      const MemoryWorkbenchPage(),
      const DataSecurityHubPage(),
      const CrossPlatformPage(),
    ];

    for (final page in pages) {
      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: providers.themeController,
            fontScale: 1.3,
            child: page,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);
    }
    providers.dispose();
  });

  testWidgets('OxButton 透明胶囊与 OxEmptyState 可正常渲染', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: OxThemeController(),
          child: Scaffold(
            body: Column(
              children: [
                OxButton(
                  label: '发送指令',
                  tone: OxButtonTone.tintedCapsule,
                  onPressed: () => tapped = true,
                ),
                OxEmptyState(
                  title: '暂无记录',
                  actionHint: '添加第一条记录以开始使用。',
                  actionLabel: '新建',
                  onAction: () => tapped = true,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('发送指令'));
    await tester.pump();
    expect(tapped, isTrue);
  });
}
