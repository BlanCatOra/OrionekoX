import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/features/tools/tools_page.dart';

void main() {
  group('工具注册表', () {
    test('登记与查询', () {
      final registry = OxToolRegistry();
      registry.upsert(
        const OxToolSpec(
          name: 'shell',
          description: '执行命令',
          source: OxToolSource.builtin,
          policy: OxToolPolicy.ask,
        ),
      );
      expect(registry.tools, hasLength(1));
      expect(registry.byName('shell')?.description, '执行命令');
      expect(registry.byName('missing'), isNull);
    });

    test('空名不登记', () {
      final registry = OxToolRegistry();
      registry.upsert(
        const OxToolSpec(
          name: '',
          description: 'x',
          source: OxToolSource.builtin,
        ),
      );
      expect(registry.tools, isEmpty);
    });

    test('策略与启用状态写回', () {
      final registry = OxToolRegistry();
      registry.upsert(
        const OxToolSpec(
          name: 'shell',
          description: '执行命令',
          source: OxToolSource.builtin,
        ),
      );
      registry.setPolicy('shell', OxToolPolicy.deny);
      registry.setEnabled('shell', false);

      final tool = registry.byName('shell')!;
      expect(tool.policy, OxToolPolicy.deny);
      expect(tool.enabled, isFalse);
    });

    test('未登记工具的修改是空操作', () {
      final registry = OxToolRegistry();
      registry.setPolicy('missing', OxToolPolicy.deny);
      registry.setEnabled('missing', false);
      expect(registry.tools, isEmpty);
    });

    test('执行前判断：未登记与停用与禁止', () {
      final registry = OxToolRegistry();
      expect(registry.denyReason('missing'), contains('未登记'));

      registry.upsert(
        const OxToolSpec(
          name: 'a',
          description: '',
          source: OxToolSource.builtin,
          enabled: false,
        ),
      );
      expect(registry.denyReason('a'), contains('停用'));

      registry.setEnabled('a', true);
      registry.setPolicy('a', OxToolPolicy.deny);
      expect(registry.denyReason('a'), contains('禁止'));

      registry.setPolicy('a', OxToolPolicy.auto);
      expect(registry.denyReason('a'), isNull);
    });

    test('执行前判断：是否需要确认', () {
      final registry = OxToolRegistry();
      registry.upsert(
        const OxToolSpec(
          name: 'auto',
          description: '',
          source: OxToolSource.builtin,
          policy: OxToolPolicy.auto,
        ),
      );
      registry.upsert(
        const OxToolSpec(
          name: 'ask',
          description: '',
          source: OxToolSource.builtin,
          policy: OxToolPolicy.ask,
        ),
      );
      expect(registry.needsConfirmation('auto'), isFalse);
      expect(registry.needsConfirmation('ask'), isTrue);
      // 未登记的工具按最保守处理。
      expect(registry.needsConfirmation('missing'), isTrue);
    });

    test('持久化往返', () {
      final registry = OxToolRegistry();
      registry.upsert(
        const OxToolSpec(
          name: 'mcp_fetch',
          description: '抓取网页',
          source: OxToolSource.mcp,
          policy: OxToolPolicy.ask,
          server: 'fetch-server',
          permissions: <String>['访问网络'],
        ),
      );
      final json = registry.toJson();

      final restored = OxToolRegistry(initial: json);
      expect(restored.tools, hasLength(1));
      final tool = restored.byName('mcp_fetch')!;
      expect(tool.source, OxToolSource.mcp);
      expect(tool.server, 'fetch-server');
      expect(tool.permissions, <String>['访问网络']);
    });

    test('损坏条目跳过，不影响其他工具', () {
      final registry = OxToolRegistry();
      registry.restore(<String, dynamic>{
        'tools': <dynamic>[
          <String, dynamic>{'name': 'good', 'description': 'ok'},
          'not a map',
          <String, dynamic>{'description': '缺名'},
        ],
      });
      expect(registry.tools, hasLength(1));
      expect(registry.byName('good'), isNotNull);
    });

    test('字符串恢复：空与损坏都不抛', () {
      final registry = OxToolRegistry();
      registry.restoreFromString(null);
      expect(registry.tools, isEmpty);
      registry.restoreFromString('');
      expect(registry.tools, isEmpty);
      registry.restoreFromString('{bad json');
      expect(registry.tools, isEmpty);
    });

    test('字符串往返', () {
      final registry = OxToolRegistry();
      registry.upsert(
        const OxToolSpec(
          name: 'skill_x',
          description: '技能',
          source: OxToolSource.skill,
        ),
      );
      final restored = OxToolRegistry();
      restored.restoreFromString(registry.toJsonString());
      expect(restored.byName('skill_x')?.source, OxToolSource.skill);
    });

    test('未知策略与来源回退到保守值', () {
      expect(OxToolPolicy.fromKey('unknown'), OxToolPolicy.ask);
      expect(OxToolPolicy.fromKey(null), OxToolPolicy.ask);
      expect(OxToolSource.fromKey('unknown'), OxToolSource.builtin);
      expect(OxToolSource.fromKey(null), OxToolSource.builtin);
    });

    test('工具列表按名称排序', () {
      final registry = OxToolRegistry();
      for (final name in <String>['zeta', 'alpha', 'mid']) {
        registry.upsert(
          OxToolSpec(
            name: name,
            description: '',
            source: OxToolSource.builtin,
          ),
        );
      }
      expect(
        registry.tools.map((t) => t.name).toList(),
        <String>['alpha', 'mid', 'zeta'],
      );
    });

    test('enabledTools 只返回启用的', () {
      final registry = OxToolRegistry();
      registry.upsert(
        const OxToolSpec(
          name: 'on',
          description: '',
          source: OxToolSource.builtin,
        ),
      );
      registry.upsert(
        const OxToolSpec(
          name: 'off',
          description: '',
          source: OxToolSource.builtin,
          enabled: false,
        ),
      );
      expect(registry.enabledTools.map((t) => t.name), <String>['on']);
    });
  });

  group('工具页接线', () {
    late Directory dir;
    late OxAppProviders providers;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('tools_page_');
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

    testWidgets('传入 providers 时显示注册表工具', (tester) async {
      providers.toolRegistry.upsert(
        const OxToolSpec(
          name: 'real_tool',
          description: '真实工具',
          source: OxToolSource.builtin,
          permissions: <String>['读文件'],
        ),
      );
      await pump(tester, ToolsPage(providers: providers));

      expect(find.textContaining('real_tool'), findsOneWidget);
      expect(find.text('真实工具'), findsOneWidget);
      // 演示工具不出现。
      expect(find.textContaining('workspace_reader'), findsNothing);
    });

    testWidgets('未传 providers 时保持演示数据', (tester) async {
      await pump(tester, const ToolsPage());
      expect(find.textContaining('workspace_reader'), findsOneWidget);
    });

    testWidgets('切换启用状态写回注册表', (tester) async {
      providers.toolRegistry.upsert(
        const OxToolSpec(
          name: 'toggle_me',
          description: '可切换',
          source: OxToolSource.builtin,
        ),
      );
      await pump(tester, ToolsPage(providers: providers));
      expect(providers.toolRegistry.byName('toggle_me')!.enabled, isTrue);

      await tester.tap(find.text('已启用'));
      await tester.pump(const Duration(milliseconds: 100));

      expect(providers.toolRegistry.byName('toggle_me')!.enabled, isFalse);
    });

    testWidgets('切换策略循环 auto → ask → deny', (tester) async {
      providers.toolRegistry.upsert(
        const OxToolSpec(
          name: 'policy_me',
          description: '可切策略',
          source: OxToolSource.builtin,
          policy: OxToolPolicy.auto,
        ),
      );
      await pump(tester, ToolsPage(providers: providers));

      await tester.tap(find.textContaining('策略：自动执行'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        providers.toolRegistry.byName('policy_me')!.policy,
        OxToolPolicy.ask,
      );

      await tester.tap(find.textContaining('策略：每次询问'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        providers.toolRegistry.byName('policy_me')!.policy,
        OxToolPolicy.deny,
      );
    });

    testWidgets('打开空注册表显示真实空态', (tester) async {
      await pump(tester, ToolsPage(providers: providers));
      expect(providers.toolRegistry.tools, isEmpty);
      expect(find.text('尚无已登记工具'), findsOneWidget);
      expect(find.textContaining('workspace_reader'), findsNothing);
      expect(find.textContaining('shell_runner'), findsNothing);
    });

    testWidgets('MCP 工具显示服务器名', (tester) async {
      providers.toolRegistry.upsert(
        const OxToolSpec(
          name: 'fetch',
          description: '抓取',
          source: OxToolSource.mcp,
          server: 'fetch-server',
        ),
      );
      await pump(tester, ToolsPage(providers: providers));
      expect(find.textContaining('fetch-server'), findsWidgets);
    });
  });

  group('工具注册表持久化', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('tools_persist_');
    });

    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    test('重启后恢复策略与启用状态', () async {
      final path = '${dir.path}/state.json';
      final first = OxAppProviders(
        persistence: OxPersistenceService(filePath: path),
      );
      first.toolRegistry.upsert(
        const OxToolSpec(
          name: 'persisted',
          description: '持久化工具',
          source: OxToolSource.builtin,
          policy: OxToolPolicy.deny,
          enabled: false,
        ),
      );
      first.persistNow();
      first.dispose();

      final second = OxAppProviders(
        persistence: OxPersistenceService(filePath: path),
      );
      addTearDown(second.dispose);
      second.restoreFromDisk();

      final tool = second.toolRegistry.byName('persisted');
      expect(tool, isNotNull);
      expect(tool!.policy, OxToolPolicy.deny);
      expect(tool.enabled, isFalse);
    });
  });
}
