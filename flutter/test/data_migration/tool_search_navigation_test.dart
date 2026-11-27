import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/features/search/search_page.dart';
import 'package:orionekox/features/tools/tools_page.dart';
import 'package:orionekox/main.dart';

Future<({OxRouter router, OxPersistenceService disk})> _open(
  WidgetTester t, {
  bool narrow = false,
}) async {
  final dir = Directory.systemTemp.createTempSync('ox-tool-search-');
  addTearDown(() => dir.deleteSync(recursive: true));
  final disk = OxPersistenceService(filePath: '${dir.path}/state.json')
    ..saveSync({
      'onboardingCompleted': true,
      'firstSetupPending': false,
      if (narrow) 'fontScale': 1.5,
    });
  final router = OxRouter()
    ..pushSubRoute(OxSubRouteId.about)
    ..pushSubRoute(OxSubRouteId.search);
  addTearDown(router.dispose);
  t.view.physicalSize = Size(narrow ? 320 : 480, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(OxApp(persistence: disk, router: router));
  await t.pumpAndSettle();
  return (router: router, disk: disk);
}

Future<void> _type(WidgetTester t, String q) async {
  await t.enterText(find.byType(TextField), q);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('内置工具从全局和工具筛选进入同一策略页，返回查询并只修改选定工具', (t) async {
    final (:router, :disk) = await _open(t);
    final app = t.widget<SearchPage>(find.byType(SearchPage)).providers!;
    final registry = app.toolRegistry, originalAgent = app.currentAgentId;
    final allBefore = jsonEncode(registry.toJson());
    final restBefore = [
      for (final s in registry.tools)
        if (s.name != 'workspace_write') s.toJson(),
    ];
    final source = registry.byName('workspace_write')!;
    expect(source.source, OxToolSource.builtin);
    expect(source.policy, OxToolPolicy.ask);
    var invoked = 0;
    app.toolExecutor.registerHandler(source.name, (_) async {
      invoked++;
      return '';
    });
    expect(registry.byName('workspace_reader'), isNull);
    await _type(t, 'workspace_wri');
    expect(find.text('内置 · 全局已启用 · 每次询问'), findsOneWidget);
    expect(find.text('未声明权限'), findsOneWidget);
    await t.tap(find.text(source.name, findRichText: true));
    await t.pumpAndSettle();
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.toolSettings);
    expect(router.activeSubEntry?.targetId, source.name);
    expect(
      t.widget<ToolsPage>(find.byType(ToolsPage)).selected,
      source.registration,
    );
    expect(find.text('策略：每次询问'), findsOneWidget);
    expect(find.text('已启用'), findsOneWidget);
    expect(find.text('MCP 服务器'), findsNothing);
    expect(jsonEncode(registry.toJson()), allBefore);
    expect(invoked, 0);
    expect(app.currentAgentId, originalAgent);
    expect(app.workspaceStore.files, isEmpty);
    await t.tap(find.byType(OxTopBarBackAction));
    await t.pumpAndSettle();
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.search);
    expect(
      t.widget<TextField>(find.byType(TextField)).controller!.text,
      'workspace_wri',
    );
    await t.tap(find.text('工具').first);
    await t.pumpAndSettle();
    await t.tap(find.text(source.name, findRichText: true));
    await t.pumpAndSettle();
    await t.tap(find.text('策略：每次询问'));
    await t.pumpAndSettle();
    expect(find.text('策略：禁止'), findsOneWidget);
    await t.tap(find.byType(OxTopBarBackAction));
    await t.pumpAndSettle();
    expect(find.text('内置 · 全局已启用 · 禁止'), findsOneWidget);
    expect(registry.byName(source.name)!.policy, OxToolPolicy.deny);
    expect([
      for (final s in registry.tools)
        if (s.name != source.name) s.toJson(),
    ], restBefore);
    expect(
      OxToolRegistry(initial: disk.loadSync()['toolRegistry'])
          .byName(source.name)!
          .policy,
      OxToolPolicy.deny,
    );
    expect(app.currentAgentId, originalAgent);
    expect(invoked, 0);
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.search);
    router.pop();
    await t.pumpAndSettle();
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.about);
    expect(t.takeException(), isNull);
  });

  testWidgets('窄窗中按远程显示名、来源与声明权限区分同名工具，来源变化不误改新项', (t) async {
    final (:router, :disk) = await _open(t, narrow: true);
    final app = t.widget<SearchPage>(find.byType(SearchPage)).providers!;
    const west = OxToolSpec(
      name: 'mcp_lens_west',
      remoteName: 'compare_lens',
      source: OxToolSource.mcp,
      server: 'west',
      packageName: '西馆',
      description: '查阅蓝册',
      permissions: ['访问馆藏'],
      policy: OxToolPolicy.auto,
    );
    final east = west.copyWith(
      name: 'mcp_lens_east',
      server: 'east',
      packageName: '东馆',
      enabled: false,
    );
    app.toolRegistry.upsert(west);
    app.toolRegistry.upsert(east);
    await t.tap(find.text('工具').first);
    await t.pumpAndSettle();
    await _type(t, 'compare_lens');
    expect(find.text('MCP · 西馆 · 全局已启用 · 每次询问'), findsOneWidget);
    expect(find.text('MCP · 东馆 · 全局已停用 · 每次询问'), findsOneWidget);
    expect(find.text('声明权限 · 访问馆藏'), findsNWidgets(2));
    expect(find.text('当前 Agent 暂不可调用此 MCP 工具'), findsNWidgets(2));
    await _type(t, '访问馆藏');
    expect(find.text('共 2 条'), findsOneWidget);
    await _type(t, '东馆');
    expect(find.text('共 1 条'), findsOneWidget);
    await t.tap(find.text('MCP · 东馆 · 全局已停用 · 每次询问'));
    await t.pumpAndSettle();
    expect(router.activeSubEntry?.targetId, east.name);
    expect(find.text('compare_lens'), findsOneWidget);
    expect(find.text('MCP · 东馆'), findsOneWidget);
    expect(find.text('已停用'), findsOneWidget);
    expect(find.text('访问馆藏'), findsOneWidget);
    expect(find.text('策略：每次询问'), findsOneWidget);
    expect(t.takeException(), isNull);
    // 服务器更新目录时，即使旧调用名重用也不能把控件作用于新的远程工具。
    final replacement = east.copyWith(remoteName: 'new_lens');
    app.toolRegistry.upsert(replacement);
    await t.tap(find.text('已停用'));
    await t.pumpAndSettle();
    expect(app.toolRegistry.byName(east.name)!.enabled, isFalse);
    expect(app.toolRegistry.byName(west.name)!.enabled, isTrue);
    expect(find.text('这项工具已移除或来源已更改'), findsOneWidget);
    expect(find.text('策略：每次询问'), findsNothing);
    await t.tap(find.text('返回搜索'));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, '东馆');
    expect(find.text('new_lens', findRichText: true), findsOneWidget);
    expect(
      disk.loadSync()['toolRegistry'].toString(),
      isNot(contains('mcp_lens_east')),
    );
    expect(t.takeException(), isNull);
  });
}
