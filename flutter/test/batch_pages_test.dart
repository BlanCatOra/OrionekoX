import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:orionekox/features/memory/memory_page.dart';
import 'package:orionekox/features/workspace/workspace_page.dart';
import 'package:orionekox/features/search/search_page.dart';
import 'package:orionekox/features/providers/providers_page.dart';
import 'package:orionekox/features/notifications/notifications_page.dart';
import 'package:orionekox/features/tools/tools_page.dart';
import 'package:orionekox/features/backup/backup_page.dart';
import 'package:orionekox/features/diagnostics/diagnostics_page.dart';
import 'package:orionekox/features/tools/tool_execution_chain_page.dart';
import 'package:orionekox/features/agent/agent_workspace_page.dart';
import 'package:orionekox/features/life/life_hub_page.dart';
import 'package:orionekox/features/collection/collection_page.dart';
import 'package:orionekox/features/appearance/appearance_center_page.dart';
import 'package:orionekox/features/data_security/data_security_hub_page.dart';
import 'package:orionekox/features/cross_platform/cross_platform_page.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';

void main() {
  final pages = <String, Widget Function()>{
    '记忆': () => const MemoryPage(),
    '工作区': () => const WorkspacePage(),
    '搜索': () => const SearchPage(),
    'Provider': () => const ProvidersPage(),
    '通知': () => const NotificationsPage(),
    '工具': () => const ToolsPage(),
    '备份': () => const BackupPage(),
    '诊断': () => const DiagnosticsPage(),
    '工具执行链': () => const ToolExecutionChainPage(),
    'Agent 工作区': () => const AgentWorkspacePage(),
    '生活中心': () => const LifeHubPage(),
    '收藏': () => const CollectionPage(),
    '外观中心': () => AppearanceCenterPage(themeController: OxThemeController()),
    '数据安全': () => const DataSecurityHubPage(),
    '跨端': () => const CrossPlatformPage(),
  };
  pages.forEach((name, build) {
    testWidgets('$name 页可渲染', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(useMaterial3: true, brightness: Brightness.dark),
        home: build(),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$name 不应抛异常');
      if (name == '工作区') {
        expect(find.text('文件工作区'), findsOneWidget);
        expect(find.text('暂无工作区文件'), findsOneWidget);
        return;
      }
      if (name == 'Provider') {
        expect(find.text('Provider'), findsOneWidget);
        expect(find.text('添加 Provider'), findsOneWidget);
        return;
      }
      final n = tester.widgetList<Text>(find.byType(Text)).length;
      // ignore: avoid_print
      print('$name: Text=$n');
      expect(n, greaterThanOrEqualTo(4));
    });
  });
}
