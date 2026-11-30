import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_appearance_types.dart';
import 'package:orionekox/core/design_tokens/ox_contrast_audit.dart';
import 'package:orionekox/core/design_tokens/ox_sun_schedule.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/features/about/about_page.dart';
import 'package:orionekox/features/agent/agent_workspace_page.dart';
import 'package:orionekox/features/appearance/appearance_center_page.dart';
import 'package:orionekox/features/backup/backup_page.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/collection/collection_page.dart';
import 'package:orionekox/features/context_governance/context_governance_page.dart';
import 'package:orionekox/features/cross_platform/cross_platform_page.dart';
import 'package:orionekox/features/data_security/data_security_hub_page.dart';
import 'package:orionekox/features/diagnostics/diagnostics_page.dart';
import 'package:orionekox/features/integrations/mcp_servers_page.dart';
import 'package:orionekox/features/life/life_hub_page.dart';
import 'package:orionekox/features/memory/memory_workbench_page.dart';
import 'package:orionekox/features/notifications/notifications_page.dart';
import 'package:orionekox/features/providers/providers_page.dart';
import 'package:orionekox/features/search/search_page.dart';
import 'package:orionekox/features/terminal/terminal_session_page.dart';
import 'package:orionekox/features/tools/tool_execution_chain_page.dart';
import 'package:orionekox/features/workspace/workspace_page.dart';

void main() {
  test('四套主题分别响应浅色、深色和系统外观', () {
    final controller = OxThemeController();
    addTearDown(controller.dispose);
    final day = <Color>{};
    final night = <Color>{};
    for (final variant in OxThemeVariant.values) {
      controller.select(variant);
      controller.setBrightnessMode(OxBrightnessMode.system);
      final light = controller.resolveTokens(platformBrightness: Brightness.light);
      final dark = controller.resolveTokens(platformBrightness: Brightness.dark);
      expect(light.brightness, Brightness.light);
      expect(dark.brightness, Brightness.dark);
      day.add(light.colors.canvas);
      night.add(dark.colors.canvas);
      for (final tokens in [light, dark]) {
        expect(OxContrastAudit.contrastRatio(
          tokens.colors.inkPrimary,
          tokens.colors.canvas,
        ), greaterThanOrEqualTo(4.5));
        expect(OxContrastAudit.contrastRatio(
          tokens.colors.inkMuted,
          tokens.colors.surfaceElevated,
        ), greaterThanOrEqualTo(4.5));
      }
      controller.setBrightnessMode(OxBrightnessMode.light);
      expect(controller.resolveTokens(platformBrightness: Brightness.dark)
          .colors.canvas, light.colors.canvas);
      controller.setBrightnessMode(OxBrightnessMode.dark);
      expect(controller.resolveTokens(platformBrightness: Brightness.light)
          .colors.canvas, dark.colors.canvas);
    }
    expect(day, hasLength(OxThemeVariant.values.length));
    expect(night, hasLength(OxThemeVariant.values.length));
    expect(controller.tokens.id, 'orrery_astral');
  });

  test('已保存的灰阶保留自定义版式及配色原件', () {
    final controller = OxThemeController(OxThemeVariant.orreryAstral);
    addTearDown(controller.dispose);
    final custom = OxAppearanceConfig.forVariant(controller.value)
        .copyWith(customRadius: 21, bubbleOutHex: 0xFFF1C4AA);
    controller.applyCommittedSkin(variant: controller.value, config: custom);
    controller.setBrightnessMode(OxBrightnessMode.dark);
    expect(controller.tokens.brightness, Brightness.dark);
    expect(controller.tokens.radius.lg, 21);
    expect(controller.appearanceFor(Brightness.dark)?.bubbleOutHex, isNull);
    controller.setBrightnessMode(OxBrightnessMode.light);
    expect(controller.tokens.brightness, Brightness.light);
    expect(controller.appearanceFor(Brightness.light), same(custom));
  });

  test('日出日落计划在各切换点计算下一次刷新', () {
    final controller = OxThemeController();
    addTearDown(controller.dispose);
    final today = DateTime(2026, 12, 1, 12);
    final sun = OxSunSchedule.computeSunTimes(
      date: today,
      latitude: controller.sunLatitude,
      longitude: controller.sunLongitude,
    );
    controller.setBrightnessMode(OxBrightnessMode.sunSchedule);
    expect(controller.nextBrightnessChange(
      sun.sunrise.subtract(const Duration(seconds: 1)),
    ), sun.sunrise);
    expect(controller.isDarkActive(now: sun.sunrise), isFalse);
    expect(controller.nextBrightnessChange(sun.sunrise), sun.sunset);
    expect(controller.isDarkActive(now: sun.sunset), isTrue);
    expect(controller.nextBrightnessChange(sun.sunset), isNotNull);
  });

  for (final variant in OxThemeVariant.values) {
    testWidgets('核心页面在 ${variant.name} 主题下全量渲染无异常', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final providers = OxAppProviders(initialTheme: variant);
      final pages = <Widget>[
        ChatWorkbenchPage(providers: providers),
        const MemoryWorkbenchPage(),
        const ContextGovernancePage(),
        const ToolExecutionChainPage(),
        const AgentWorkspacePage(),
        const LifeHubPage(),
        const CollectionPage(),
        AppearanceCenterPage(themeController: providers.themeController),
        const DataSecurityHubPage(),
        const CrossPlatformPage(),
        const WorkspacePage(),
        const NotificationsPage(),
        TerminalSessionPage(providers: providers),
        const BackupPage(),
        const ProvidersPage(),
        const SearchPage(),
        const McpServersPage(),
        const AboutPage(),
        const DiagnosticsPage(),
      ];

      for (final page in pages) {
        await tester.pumpWidget(
          MaterialApp(
            theme: OxThemes.toMaterialTheme(OxThemes.of(variant)),
            home: OxThemeHost(
              controller: providers.themeController,
              child: page,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 120));
        expect(tester.takeException(), isNull);
        expect(find.byType(Text), findsWidgets);
      }
      providers.dispose();
    });
  }
}
