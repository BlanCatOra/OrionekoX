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

    test('远端配置校验地址和请求头，并绑定授权范围', () {
      const server = OxMcpServerConfig(
        id: 'remote-documents',
        name: 'Documents',
        command: '',
        transport: OxMcpTransport.streamableHttp,
        endpoint: 'https://mcp.example.test/documents?workspace=sample',
        headers: {'Authorization': 'Bearer synthetic-document-token'},
        agentIds: {'ox'},
        launchGrant: 'fixture-grant',
      );
      final restored = OxMcpServerConfig.fromJson(server.toJson());
      expect(restored.approved, isTrue);
      expect(restored.sameGrant(server), isTrue);
      expect(restored.remoteUri?.path, '/documents');
      expect(
        restored
            .copyWith(endpoint: 'http://mcp.example.test/documents')
            .approved,
        isFalse,
      );
      expect(
        restored
            .copyWith(
              endpoint:
                  'https://mcp.example.test/documents?access_token=example',
            )
            .approved,
        isFalse,
      );
      expect(
        restored
            .copyWith(endpoint: 'https://user@mcp.example.test/documents')
            .approved,
        isFalse,
      );
      expect(
        restored
            .copyWith(headers: {'Authorization': 'token\r\nX-Foo: data'})
            .approved,
        isFalse,
      );
      expect(
        restored.copyWith(headers: {'Mcp-Session-Id': 'session'}).approved,
        isFalse,
      );
      expect(
        restored.copyWith(headers: {'X-Key': 'v', 'x-key': 'w'}).approved,
        isFalse,
      );
      expect(
        restored.sameTarget(
          restored.copyWith(endpoint: 'https://mcp.example.test/another'),
        ),
        isFalse,
      );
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

    testWidgets('保存程序后由 Agent 确认授权，撤回后取消授权', (tester) async {
      await pump(tester, McpServersPage(providers: providers));
      await tester.tap(find.text('添加服务器'));
      await tester.pumpAndSettle();
      expect(providers.mcpServers, isEmpty);
      final fields = find.byType(EditableText);
      await tester.enterText(fields.at(0), '本机公历');
      await tester.enterText(fields.at(1), 'calendar-server');
      await tester.enterText(fields.at(2), '["one argument", "second"]');
      await tester.ensureVisible(find.text('保存配置'));
      await tester.tap(find.text('保存配置'));
      await tester.runAsync(() => providers.flushPersistence());
      await tester.pumpAndSettle();
      final cfg = providers.mcpServers.single;
      expect(cfg.name, '本机公历');
      expect(cfg.arguments, ['one argument', 'second']);
      expect(cfg.approved, isFalse);
      expect(cfg.agentIds, isEmpty);
      expect(providers.mcpChatTools.catalog(cfg.id), isNull);
      await tester.tap(find.text('Agent 授权'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('允许使用'));
      await tester.pumpAndSettle();
      expect(find.textContaining('使用此服务器？'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(providers.mcpServers.single.approved, isFalse);
      await tester.tap(find.text('允许使用'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('授权'));
      await tester.runAsync(() => providers.flushPersistence());
      await tester.pumpAndSettle();
      expect(providers.mcpServers.single.approved, isTrue);
      expect(providers.mcpServers.single.agentIds, {providers.currentAgentId});
      expect(find.text('读取工具'), findsOneWidget);
      expect(providers.mcpChatTools.catalog(cfg.id), isNull);
      await tester.tap(find.text('禁止使用'));
      await tester.runAsync(() => providers.flushPersistence());
      await tester.pumpAndSettle();
      expect(providers.mcpServers.single.approved, isFalse);
      expect(providers.mcpServers.single.agentIds, isEmpty);
    });

    testWidgets('窄屏大字号从多服务器 JSON 选中一条，只填写草稿', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 720);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pump(tester, McpServersPage(providers: providers));
      await tester.tap(find.text('添加服务器'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('粘贴配置'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(EditableText).last,
        '{"mcpServers":{"时钟":{"command":"clock"},"日历":{"command":"calendar","args":["one argument"],"enabled":true,"launchGrant":"foreign","agentIds":["foreign"]}}}',
      );
      await tester.tap(find.text('填入表单'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('日历').last);
      await tester.pumpAndSettle();
      expect(providers.mcpServers, isEmpty);
      await tester.ensureVisible(find.text('保存配置'));
      await tester.tap(find.text('保存配置'));
      await tester.runAsync(() => providers.flushPersistence());
      await tester.pumpAndSettle();
      final saved = providers.mcpServers.single;
      expect(saved.name, '日历');
      expect(saved.command, 'calendar');
      expect(saved.arguments, ['one argument']);
      expect(saved.agentIds, isEmpty);
      expect(saved.approved, isFalse);
      expect(providers.mcpChatTools.catalog(saved.id), isNull);
      expect(tester.takeException(), isNull);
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
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除').last);
      await tester.runAsync(() => providers.flushPersistence());
      await tester.pumpAndSettle();
      expect(providers.mcpServers, isEmpty);
    });

    testWidgets('未连接应用状态时显示空态', (tester) async {
      await pump(tester, const McpServersPage());
      expect(find.textContaining('还没有 MCP 服务器'), findsOneWidget);
      expect(find.text('添加服务器'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
