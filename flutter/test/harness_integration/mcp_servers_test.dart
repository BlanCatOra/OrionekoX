import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_mcp_server_config.dart';
import 'package:orionekox/features/integrations/mcp_servers_page.dart';

void main() {
  late Directory dir;
  late String statePath;
  late OxAppProviders providers;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('mcp_');
    statePath = '${dir.path}/state.json';
    providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: statePath),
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

  group('MCP 配置模型', () {
    test('序列化往返保留全部字段', () {
      const c = OxMcpServerConfig(
        id: 'c1',
        name: '抓取',
        description: 'stdio',
        command: 'uvx',
        arguments: <String>['mcp-server-fetch', '--flag'],
        enabled: false,
      );
      final back = OxMcpServerConfig.fromJson(c.toJson());
      expect(back.id, 'c1');
      expect(back.name, '抓取');
      expect(back.command, 'uvx');
      expect(back.arguments, <String>['mcp-server-fetch', '--flag']);
      expect(back.enabled, isFalse);
    });

    test('非法字段回退默认值', () {
      final back = OxMcpServerConfig.fromJson(<String, dynamic>{
        'id': 1,
        'name': null,
        'arguments': '不是列表',
        'enabled': '是',
      });
      expect(back.id, 'mcp');
      expect(back.name, 'MCP 服务器');
      expect(back.arguments, isEmpty);
      expect(back.enabled, isTrue);
    });

    test('copyWith 保留未指定字段', () {
      const c = OxMcpServerConfig(
        id: 'c1',
        name: 'A',
        command: 'uvx',
        arguments: <String>['x'],
      );
      final d = c.copyWith(enabled: false);
      expect(d.name, 'A');
      expect(d.command, 'uvx');
      expect(d.arguments, <String>['x']);
      expect(d.enabled, isFalse);
    });
  });

  group('providers 持久化', () {
    test('新增后可读并可回读', () async {
      final first = OxAppProviders(
        persistence: OxPersistenceService(filePath: statePath),
      );
      first.upsertMcpServer(
        const OxMcpServerConfig(id: 'c1', name: '抓取', command: 'uvx'),
      );
      expect(first.mcpServers.length, 1);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      first.dispose();

      final second = OxAppProviders(
        persistence: OxPersistenceService(filePath: statePath),
      );
      addTearDown(second.dispose);
      second.restoreFromDisk();
      expect(second.mcpServers.length, 1);
      expect(second.mcpServers.first.name, '抓取');
    });

    test('同 id 更新不重复添加', () {
      providers.upsertMcpServer(
        const OxMcpServerConfig(id: 'c1', name: 'A', command: 'uvx'),
      );
      providers.upsertMcpServer(
        const OxMcpServerConfig(id: 'c1', name: 'B', command: 'uvx'),
      );
      expect(providers.mcpServers.length, 1);
      expect(providers.mcpServers.first.name, 'B');
    });

    test('删除与启停生效', () {
      providers.upsertMcpServer(
        const OxMcpServerConfig(id: 'c1', name: 'A', command: 'uvx'),
      );
      providers.setMcpServerEnabled('c1', false);
      expect(providers.mcpServers.first.enabled, isFalse);
      providers.removeMcpServer('c1');
      expect(providers.mcpServers, isEmpty);
    });

    test('删除不存在的 id 不报错', () {
      providers.removeMcpServer('nope');
      expect(providers.mcpServers, isEmpty);
    });
  });

  group('页面', () {
    testWidgets('无配置时显示空态', (tester) async {
      await pump(tester, McpServersPage(providers: providers));
      expect(find.textContaining('还没有 MCP 服务器'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('有配置时显示真实条目', (tester) async {
      providers.upsertMcpServer(
        const OxMcpServerConfig(
          id: 'c1',
          name: '我的抓取器',
          description: 'stdio · 网页抓取',
          command: 'uvx',
          arguments: <String>['mcp-server-fetch'],
        ),
      );
      await pump(tester, McpServersPage(providers: providers));
      expect(find.text('我的抓取器'), findsOneWidget);
      expect(find.textContaining('mcp-server-fetch'), findsOneWidget);
    });

    testWidgets('点击添加写入真实配置', (tester) async {
      await pump(tester, McpServersPage(providers: providers));
      await tester.tap(find.text('添加服务器'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(providers.mcpServers.length, 1);
      expect(providers.mcpServers.first.name, '新服务器');
    });

    testWidgets('停用后状态显示已停用', (tester) async {
      providers.upsertMcpServer(
        const OxMcpServerConfig(
          id: 'c1',
          name: 'A',
          command: 'uvx',
          enabled: false,
        ),
      );
      await pump(tester, McpServersPage(providers: providers));
      expect(find.text('已停用'), findsOneWidget);
    });

    testWidgets('点击删除移除配置', (tester) async {
      providers.upsertMcpServer(
        const OxMcpServerConfig(id: 'c1', name: 'A', command: 'uvx'),
      );
      await pump(tester, McpServersPage(providers: providers));
      await tester.tap(find.text('删除'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(providers.mcpServers, isEmpty);
    });

    testWidgets('未传 providers 时用演示条目且不写回', (tester) async {
      await pump(tester, const McpServersPage());
      expect(find.text('fetch-server'), findsOneWidget);
      expect(find.text('sqlite-inspector'), findsOneWidget);
      expect(find.text('添加服务器'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
