import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_mcp_server_config.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/agent/agent_workspace_page.dart';

class _Storage extends OxPersistenceService {
  _Storage({required super.filePath});

  bool failNext = false;

  @override
  Future<void> saveConfirmed(
    Map<String, dynamic> state, {
    Set<String> deletedSlots = const {},
  }) async {
    if (failNext) {
      failNext = false;
      throw const FileSystemException('写盘失败');
    }
    await super.saveConfirmed(state, deletedSlots: deletedSlots);
  }
}

void main() {
  const a = OxAgentSummary(id: 'catalog', name: '目录助手');
  const b = OxAgentSummary(id: 'index', name: '索引助手');
  late Directory dir;
  late _Storage storage;
  late OxAppProviders app;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('agent_tool_scope_');
    storage = _Storage(filePath: '${dir.path}/state.json');
    app = OxAppProviders(persistence: storage)
      ..ensureBuiltinTools()
      ..upsertAgent(a)
      ..upsertAgent(b)
      ..setAgent(a.id);
  });

  tearDown(() {
    app.dispose();
    dir.deleteSync(recursive: true);
  });

  OxAppProviders reopen() {
    final fresh = OxAppProviders(
      persistence: OxPersistenceService(filePath: storage.filePath),
    )..restoreFromDisk();
    addTearDown(fresh.dispose);
    return fresh;
  }

  Finder toggle(String tool) =>
      find.byWidgetPredicate((w) => w is OxSwitch && w.semanticLabel == tool);

  Future<void> open(WidgetTester tester) async {
    final card = find.widgetWithText(OxCard, a.name).first;
    final config = find.descendant(of: card, matching: find.text('配置'));
    await tester.ensureVisible(config);
    await tester.tap(config);
    await tester.pumpAndSettle();
    await tester.tap(find.text('本机工具'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      toggle('memory_search'),
      240,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Agent 配置可以撤回并恢复最后一份 MCP 授权', (tester) async {
    final state = OxAppProviders();
    addTearDown(state.dispose);
    final agentId = state.currentAgentId;
    const name = '标记查询';
    expect(
      await state.saveMcpServer(
        OxMcpServerConfig(
          id: 'marker',
          name: name,
          transport: OxMcpTransport.streamableHttp,
          endpoint: 'https://tools.example.test/mcp',
          command: '',
          agentIds: {agentId},
        ),
        approveLaunch: true,
      ),
      isTrue,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: state.themeController,
          child: AgentWorkspacePage(providers: state),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('配置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('MCP 授权'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(name));
    await tester.pumpAndSettle();
    final selector = find.byType(OxSegmentedControl<bool>);
    expect(tester.widget<OxSegmentedControl<bool>>(selector).selectedValue, isTrue);

    await tester.tap(find.text('禁止使用'));
    await tester.pumpAndSettle();
    expect(state.mcpServers.single.agentIds, isEmpty);
    expect(state.mcpServers.single.approved, isFalse);

    await tester.tap(find.text('允许使用'));
    await tester.pumpAndSettle();
    expect(find.textContaining('使用此服务器？'), findsOneWidget);
    expect(state.mcpServers.single.approved, isFalse);
    await tester.tap(find.text('授权'));
    await tester.pumpAndSettle();
    expect(state.mcpServers.single.agentIds, {agentId});
    expect(state.mcpServers.single.approved, isTrue);
    expect(tester.widget<OxSegmentedControl<bool>>(selector).selectedValue, isTrue);
  });

  testWidgets('工作区内停用仅改草稿，返回丢弃，写盘失败可重试，另一 Agent 仍可读取', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 900);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: app.themeController,
          child: AgentWorkspacePage(providers: app),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<bool> canRead(String id) async => (await app.toolExecutor.execute(
      callId: 'read',
      toolName: 'memory_search',
      context: (agentId: id, sessionId: 'library'),
    )).ok;
    await open(tester);
    await tester.tap(toggle('memory_search'));
    await tester.pumpAndSettle();
    expect(tester.widget<OxSwitch>(toggle('memory_search')).value, isFalse);
    expect(await canRead(a.id), isTrue);
    expect(await canRead(b.id), isTrue);
    await tester.tap(find.bySemanticsLabel('返回'));
    await tester.pumpAndSettle();
    expect(reopen().activeAgentById(a.id)!.disabledTools, isEmpty);

    await open(tester);
    expect(tester.widget<OxSwitch>(toggle('memory_search')).value, isTrue);
    await tester.tap(toggle('memory_search'));
    await tester.pumpAndSettle();
    storage.failNext = true;
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(tester.widget<OxSwitch>(toggle('memory_search')).value, isFalse);
    expect(await canRead(a.id), isTrue);
    expect(reopen().activeAgentById(a.id)!.disabledTools, isEmpty);

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('编辑'), findsOneWidget);
    expect(await canRead(a.id), isFalse);
    expect(await canRead(b.id), isTrue);
    final fresh = reopen();
    expect(fresh.activeAgentById(a.id)!.disabledTools, {'memory_search'});
    expect(fresh.activeAgentById(b.id)!.disabledTools, isEmpty);
    expect(fresh.toolRegistry.byName('memory_search')!.enabled, isTrue);
    expect(
      fresh.toolRegistry.byName('memory_search')!.policy,
      OxToolPolicy.auto,
    );
    expect(
      fresh.buildAgentOxMdContext(fresh.activeAgentById(a.id)!),
      isNot(contains('`memory_search`')),
    );
    expect(fresh.toolsForAgent(b).any((tool) => tool.name == 'memory_search'), isTrue);
    await open(tester);
    expect(tester.widget<OxSwitch>(toggle('memory_search')).value, isFalse);
    await tester.tap(toggle('memory_search'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(await canRead(a.id), isTrue);
    expect(reopen().activeAgentById(a.id)!.disabledTools, isEmpty);
  });

  testWidgets('本机工具遵守全局停用、禁止与需确认策略', (tester) async {
    app.toolRegistry.setEnabled('memory_add', false);
    app.toolRegistry.setPolicy('memory_search', OxToolPolicy.deny);
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: app.themeController,
          child: AgentWorkspacePage(providers: app),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await open(tester);
    expect(tester.widget<OxSwitch>(toggle('memory_add')).onChanged, isNull);
    expect(tester.widget<OxSwitch>(toggle('memory_search')).onChanged, isNull);
    expect(find.textContaining('全局已停用'), findsOneWidget);
    expect(find.textContaining('全局策略禁止使用'), findsOneWidget);
    final context = (agentId: a.id, sessionId: 'work');
    for (final name in ['memory_add', 'memory_search']) {
      final result = await app.toolExecutor.execute(
        callId: 'read',
        toolName: name,
        context: context,
        confirmed: true,
      );
      expect(result.denied, isTrue);
      expect(app.buildAgentOxMdContext(a), isNot(contains('`$name`')));
    }
    final ask = await app.toolExecutor.execute(
      callId: 'write',
      toolName: 'workspace_write',
      context: context,
    );
    expect(ask.needsConfirmation, isTrue);
  });

  testWidgets('从不调用时保留逐项开关，恢复自动后继续使用原设置', (tester) async {
    app.upsertAgent(a.copyWith(toolPolicy: 'never', disabledTools: {'memory_add'}));
    await tester.pumpWidget(MaterialApp(
      home: OxThemeHost(
        controller: app.themeController,
        child: AgentWorkspacePage(providers: app),
      ),
    ));
    await tester.pumpAndSettle();
    await open(tester);
    expect(tester.widget<OxSwitch>(toggle('memory_search')).value, isFalse);
    expect(tester.widget<OxSwitch>(toggle('memory_search')).onChanged, isNull);
    expect(app.buildAgentOxMdContext(app.activeAgentById(a.id)!), isEmpty);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    final saved = app.activeAgentById(a.id)!;
    expect(saved.disabledTools, {'memory_add'});
    app.upsertAgent(saved.copyWith(toolPolicy: 'auto'));
    final available = app.toolsForAgent(app.activeAgentById(a.id)!).map((tool) => tool.name);
    expect(available, contains('memory_search'));
    expect(available, isNot(contains('memory_add')));
  });

  test('两个编辑器逐工具合并并独立恢复，归档与已删除的 Agent 都不能重新保存', () async {
    final edits = await Future.wait([
      app.saveAgentProfile(a, a.copyWith(disabledTools: {'memory_search'})),
      app.saveAgentProfile(a, a.copyWith(disabledTools: {'workspace_read'})),
    ]);
    expect(edits, [true, true]);
    final both = reopen().activeAgentById(a.id)!;
    expect(both.disabledTools, {'memory_search', 'workspace_read'});
    expect(
      await app.saveAgentProfile(
        both,
        both.copyWith(disabledTools: {'workspace_read'}),
      ),
      isTrue,
    );
    final latest = app.activeAgentById(a.id)!;
    expect(latest.disabledTools, {'workspace_read'});
    await app.saveAgent(latest.copyWith(archived: true));
    expect(
      await app.saveAgentProfile(both, both.copyWith(disabledTools: {})),
      isFalse,
    );
    expect(reopen().activeAgentById(a.id), isNull);
    final archived = await app.toolExecutor.execute(
      callId: 'read',
      toolName: 'memory_search',
      context: (agentId: a.id, sessionId: 'old'),
    );
    expect(archived.denied, isTrue);
    final disk = storage.loadForBackupExportSync();
    (disk['agents'] as List).removeWhere((agent) => agent['id'] == b.id);
    await storage.saveConfirmed(disk);
    await app.restoreFromDiskAsync();
    expect(
      await app.saveAgentProfile(
        b,
        b.copyWith(disabledTools: {'memory_search'}),
      ),
      isFalse,
    );
    expect(reopen().activeAgentById(b.id), isNull);
    final removed = await app.toolExecutor.execute(
      callId: 'list',
      toolName: 'workspace_list',
      context: (agentId: b.id, sessionId: 'old'),
    );
    expect(removed.denied, isTrue);
  });

  test('禁用桌面工具后系统提示只列出仍可调用的工具，全部停用后移除操作说明', () {
    final names = app.toolRegistry.tools.map((tool) => tool.name).toSet();
    final limited = a.copyWith(
      disabledTools: {...names.where((name) => name.startsWith('desk_')), 'memory_search'},
    );
    final prompt = app.composeModularSystemPrompt(limited);
    expect(prompt, isNot(contains('应用操控协议（OX.md）')));
    expect(prompt, isNot(contains('记忆库 0 条')));
    expect(prompt, contains('ox-tools.md'));
    expect(app.toolsForAgent(limited).map((tool) => tool.name), contains('workspace_read'));
    final empty = app.composeModularSystemPrompt(a.copyWith(disabledTools: names));
    expect(empty, isNot(contains('OX.md')));
    expect(empty, isNot(contains('`workspace_read`')));
  });

  test('编辑期间在工作区归档，正在保存的工具草稿不能复活档案', () async {
    final saving = app.saveAgentProfile(
      a,
      a.copyWith(disabledTools: {'workspace_read'}),
    );
    app.upsertAgent(a.copyWith(archived: true));
    expect(await saving, isFalse);
    expect(app.activeAgentById(a.id), isNull);
    expect(reopen().activeAgentById(a.id), isNull);
    final records = storage.loadForBackupExportSync()['agents'] as List;
    final record = records.singleWhere((agent) => agent['id'] == a.id);
    expect(record['archived'], isTrue);
    expect(record['disabledTools'], isNull);
  });

  testWidgets('Harness 编辑只列出本机记忆工具，切回 API 保留其他工具选择', (tester) async {
    final host = a.copyWith(
      harness: 'codex',
      disabledTools: {'workspace_read'},
    );
    app.upsertAgent(host);
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: app.themeController,
          child: AgentWorkspacePage(providers: app),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await open(tester);
    expect(find.text('Harness 本机记忆工具'), findsOneWidget);
    expect(toggle('workspace_read'), findsNothing);
    await tester.tap(toggle('memory_search'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    final saved = reopen().activeAgentById(a.id)!;
    expect(saved.disabledTools, {'memory_search', 'workspace_read'});
    app.upsertAgent(saved.copyWith(harness: 'api'));
    await tester.pumpAndSettle();
    await open(tester);
    expect(find.text('Harness 本机记忆工具'), findsNothing);
    expect(tester.widget<OxSwitch>(toggle('workspace_read')).value, isFalse);
    await tester.tap(find.bySemanticsLabel('返回'));
    await tester.pumpAndSettle();
    app.toolRegistry.setPolicy('memory_search', OxToolPolicy.ask);
    app.upsertAgent(host);
    await tester.pumpAndSettle();
    await open(tester);
    expect(tester.widget<OxSwitch>(toggle('memory_search')).onChanged, isNull);
    expect(find.textContaining('无法自动共享记忆'), findsOneWidget);
  });

  for (final scope in [OxBackupScope.all, OxBackupScope.selectedAgent]) {
    test('「${scope.label}」备份区分缺字段、显式空列表和指定工具，冷启动保留恢复结果', () async {
      String export() => app.backupService.exportJson(scope, agentId: a.id);
      Map<String, dynamic> entry(Map<String, dynamic> snapshot) =>
          (snapshot['data']['agents'] as List)
              .cast<Map<String, dynamic>>()
              .singleWhere((item) => item['id'] == a.id);
      final empty = export();
      expect(entry(jsonDecode(empty))['disabledTools'], []);
      await app.saveAgent(a.copyWith(disabledTools: {'memory_search'}));
      final restricted = export();
      expect(entry(jsonDecode(restricted))['disabledTools'], ['memory_search']);

      final old = jsonDecode(empty) as Map<String, dynamic>;
      entry(old).remove('disabledTools');
      await app.importBackupJson(jsonEncode(old));
      expect(reopen().activeAgentById(a.id)!.disabledTools, {'memory_search'});
      final malformed = jsonDecode(empty) as Map<String, dynamic>;
      entry(malformed)['disabledTools'] = null;
      final invalid = jsonEncode(malformed);
      expect(app.backupService.preflight(invalid).ok, isFalse);
      await expectLater(app.importBackupJson(invalid), throwsFormatException);
      expect(reopen().activeAgentById(a.id)!.disabledTools, {'memory_search'});
      await app.saveAgent(a.copyWith(disabledTools: {'workspace_read'}));
      await app.importBackupJson(restricted);
      expect(reopen().activeAgentById(a.id)!.disabledTools, {'memory_search'});
      await app.importBackupJson(empty);
      expect(reopen().activeAgentById(a.id)!.disabledTools, isEmpty);
    });
  }
}
