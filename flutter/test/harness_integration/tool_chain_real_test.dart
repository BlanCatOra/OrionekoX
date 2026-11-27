import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/services/tools/ox_mcp_server_config.dart';
import 'package:orionekox/features/tools/tool_execution_chain_page.dart';

void main() {
  late Directory dir;
  late OxAppProviders providers;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('toolchain_');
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

  testWidgets('工具目录读真实注册表', (tester) async {
    providers.toolRegistry.upsert(
      const OxToolSpec(
        name: 'my_real_tool',
        description: '真实注册的工具',
        source: OxToolSource.builtin,
        permissions: <String>['读文件'],
      ),
    );
    await pump(tester, ToolExecutionChainPage(providers: providers));
    await tester.tap(find.text('自定义'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('my_real_tool'), findsOneWidget);
    expect(find.textContaining('真实注册的工具'), findsOneWidget);
  });

  testWidgets('注册表为空时目录为空态', (tester) async {
    await pump(tester, ToolExecutionChainPage(providers: providers));
    // 演示条目不应出现，因为传了 providers。
    expect(find.text('workspace_reader'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('MCP 分类展示当前 Agent 的实际清单，手工登记同服务器标识不能伪造工具', (tester) async {
    final cfg = OxMcpServerConfig(
      id: 'calendar',
      name: '公历',
      command: 'python3',
      arguments: [
        File('test/fixtures/mcp/calendar_server.py').absolute.path,
        'modern',
        '${dir.path}/events',
      ],
      agentIds: {providers.currentAgentId},
    );
    await tester.runAsync(() async {
      expect(await providers.saveMcpServer(cfg, approveLaunch: true), isTrue);
      expect(await providers.mcpChatTools.connect(cfg.id), isTrue);
    });
    providers.toolRegistry.upsert(
      const OxToolSpec(
        name: 'invented_weekday',
        remoteName: 'invented_weekday',
        server: 'calendar',
        description: '未由服务器声明',
        source: OxToolSource.mcp,
      ),
    );
    await pump(tester, ToolExecutionChainPage(providers: providers));
    await tester.tap(find.text('MCP 与技能'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('公历 · weekday'), findsOneWidget);
    expect(find.text('公历 · edition'), findsOneWidget);
    expect(find.textContaining('invented_weekday'), findsNothing);
  });

  testWidgets('未传 providers 时显示诚实空态无假工具', (tester) async {
    await pump(tester, const ToolExecutionChainPage());
    expect(find.text('暂无已注册内置工具'), findsOneWidget);
    expect(find.text('workspace_reader'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('注册表持久化后回读', () async {
    final first = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
    );
    first.toolRegistry.upsert(
      const OxToolSpec(
        name: 'persisted_tool',
        description: '要保留',
        source: OxToolSource.builtin,
      ),
    );
    first.persistNow();
    await Future<void>.delayed(const Duration(milliseconds: 120));
    first.dispose();

    final second = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
    );
    addTearDown(second.dispose);
    second.restoreFromDisk();
    expect(
      second.toolRegistry.tools.any((t) => t.name == 'persisted_tool'),
      isTrue,
    );
  });
}
