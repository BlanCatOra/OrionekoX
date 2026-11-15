import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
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
