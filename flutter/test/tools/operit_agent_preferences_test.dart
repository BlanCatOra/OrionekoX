import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/agent/agent_workspace_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

class _LocalHttp extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late OxAppProviders app;
  late int calls;
  const agentA = OxAgentSummary(id: 'catalog', name: '目录');
  const agentB = OxAgentSummary(id: 'library', name: '书库');
  const channel = MethodChannel('orionekox/operit_script');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  OxAppProviders reopen() {
    final restored = OxAppProviders(
      persistence: OxPersistenceService(
        filePath: '${directory.path}/state.json',
      ),
    )..restoreFromDisk();
    addTearDown(restored.dispose);
    return restored;
  }

  setUp(() {
    directory = Directory.systemTemp.createTempSync('ox-package-owner-');
    app = reopen();
    app.upsertAgent(agentA);
    app.upsertAgent(agentB);
    calls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls++;
      return jsonEncode('found');
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    directory.deleteSync(recursive: true);
  });

  Future<OxInstalledOperitPackage> install(
    String id,
    int version, {
    String? old,
  }) async {
    final source = File('${directory.path}/$id.js')
      ..writeAsStringSync('''
/* METADATA
{"name":"$id","version":"$version","tools":[{"name":"lookup","description":"Find record $version"}]}
*/
exports.lookup = () => 'found';
''');
    final store = app.operitChatTools!.store;
    final draft = await store.prepare(
      OxPickedFile(
        path: source.path,
        name: '$id.js',
        sizeBytes: source.lengthSync(),
      ),
    );
    await store.install(draft, replaceDigest: old);
    return store.find(store.keyFor(draft))!;
  }

  OxToolSpec enable(OxAppProviders state, OxInstalledOperitPackage item) {
    state.operitChatTools!.enable(item);
    return state.toolRegistry.tools.singleWhere(
      (t) => t.server.startsWith('${item.key}:'),
    );
  }

  Future<bool> execute(
    OxAppProviders state,
    OxAgentSummary agent,
    String name,
  ) async => (await state.toolExecutor.execute(
    callId: 'lookup',
    toolName: name,
    confirmed: true,
    context: (agentId: agent.id, sessionId: 'catalog-search'),
  )).ok;

  test('同包同名工具升级后保留此 Agent 的停用选择，其他包和 Agent 独立', () async {
    final v1 = await install('catalog_tools', 1);
    final old = enable(app, v1);
    final sibling = enable(app, await install('library_tools', 1));
    expect(
      await app.saveAgent(agentA.copyWith(disabledTools: {old.name})),
      isTrue,
    );
    expect(await execute(app, agentA, old.name), isFalse);
    app.toolRegistry.setPolicy(old.name, OxToolPolicy.auto);

    final v2 = await install('catalog_tools', 2, old: v1.sourceDigest);
    app.operitChatTools!.forget(v1.key);
    final newer = enable(app, v2);
    expect(newer.name, isNot(old.name));
    expect(newer.policy, OxToolPolicy.ask);
    app.persistNow();

    final after = reopen();
    final a = after.activeAgentById(agentA.id)!;
    expect(
      after.toolRegistry.availableTo(a.disabledTools).map((t) => t.name),
      isNot(contains(newer.name)),
    );
    expect(after.buildAgentOxMdContext(a), isNot(contains(newer.name)));
    expect(await execute(after, a, newer.name), isFalse);
    expect(calls, 0);
    expect(await execute(after, a, sibling.name), isTrue);
    expect(await execute(after, agentB, newer.name), isTrue);
    expect(calls, 2);
  });

  test('先替换原包再冷启动，旧版保存的别名仍能恢复停用选择', () async {
    final v1 = await install('catalog_tools', 1);
    final old = enable(app, v1);
    app.persistNow();
    final path = File('${directory.path}/state.json');
    final data = jsonDecode(path.readAsStringSync()) as Map<String, dynamic>;
    final legacy = (data['agents'] as List).singleWhere(
      (a) => a['id'] == agentA.id,
    );
    legacy['disabledTools'] = [old.name, 'absent_tool'];
    path.writeAsStringSync(jsonEncode(data));
    final v2 = await install('catalog_tools', 2, old: v1.sourceDigest);

    final restored = reopen();
    expect(restored.toolRegistry.byName(old.name), isNull);
    final newTool = enable(restored, v2);
    final a = restored.activeAgentById(agentA.id)!;
    expect(a.disabledTools, contains('absent_tool'));
    expect(await execute(restored, a, newTool.name), isFalse);
    expect(await execute(restored, agentB, newTool.name), isTrue);
    expect(calls, 1);
  });

  test(
    '升级后两位 Agent 发出的工具清单和系统提示与各自选择一致',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final v1 = await install('catalog_tools', 1);
      final old = enable(app, v1);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      app.upsertProvider(
        OxProviderConfig(
          id: 'desk',
          name: 'Desk',
          endpoint: 'http://127.0.0.1:${server.port}/v1',
          models: const ['desk'],
          selectedModel: 'desk',
        ),
      );
      for (final agent in [agentA, agentB]) {
        await app.saveAgent(
          agent.copyWith(
            providerId: 'desk',
            model: 'desk',
            disabledTools: agent.id == agentA.id ? {old.name} : {},
          ),
        );
      }
      final v2 = await install('catalog_tools', 2, old: v1.sourceDigest);
      final current = enable(app, v2);
      app.persistNow();
      final restored = reopen()..ensureBuiltinTools();
      final runtime = OxChatRuntimeController(
        appProviders: restored,
        seedInitialDemo: false,
      );
      addTearDown(runtime.dispose);
      final requests = <Map<String, dynamic>>[];
      server.listen((request) async {
        requests.add(
          jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>,
        );
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        request.response.write(
          'data: {"choices":[{"delta":{"content":"ready"}}]}\n\ndata: [DONE]\n\n',
        );
        await request.response.close();
      });
      for (final agent in [agentA, agentB]) {
        runtime.createSession(agent.name, agentId: agent.id);
        expect(await runtime.sendMessageWithActiveConfig('查目录'), isTrue);
        expect(runtime.messages.last.text, 'ready');
      }
      expect(requests, hasLength(2));
      for (var i = 0; i < requests.length; i++) {
        final request = requests[i];
        final names = (request['tools'] as List? ?? []).map(
          (t) => t['function']['name'],
        );
        final system = (request['messages'] as List)
            .where((m) => m['role'] == 'system')
            .map((m) => m['content'])
            .join();
        expect(names, isNot(contains(old.name)));
        expect(system, isNot(contains(old.name)));
        expect(names.contains(current.name), i == 1);
        expect(system, isNot(contains(current.name)));
      }
    }, _LocalHttp()),
  );

  testWidgets('新版本工具在编辑器保留停用，返回放弃更改，保存后恢复使用', (tester) async {
    late OxToolSpec newer;
    await tester.runAsync(() async {
      final v1 = await install('catalog_tools', 1);
      final old = enable(app, v1);
      expect(
        await app.saveAgent(agentA.copyWith(disabledTools: {old.name})),
        isTrue,
      );
      final v2 = await install('catalog_tools', 2, old: v1.sourceDigest);
      app.operitChatTools!.forget(v1.key);
      newer = enable(app, v2);
      app.setAgent(agentA.id);
    });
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
    final toggle = find.byWidgetPredicate(
      (w) => w is OxSwitch && w.semanticLabel == 'catalog_tools · lookup',
    );
    Future<void> openEditor() async {
      final card = find.widgetWithText(OxCard, agentA.name).first;
      final configuration = find.descendant(of: card, matching: find.text('配置'));
      await tester.ensureVisible(configuration);
      await tester.tap(configuration);
      await tester.pumpAndSettle();
      await tester.tap(find.text('本机工具'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        toggle,
        260,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(tester.widget<OxSwitch>(toggle).value, isFalse);
      expect(find.text('lookup'), findsOneWidget);
      expect(find.textContaining(newer.name), findsNothing);
    }

    await openEditor();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<OxSwitch>(toggle).value, isTrue);
    await tester.tap(find.bySemanticsLabel('返回'));
    await tester.pumpAndSettle();
    await openEditor();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('编辑'), findsOneWidget);
    final restored = reopen();
    final saved = restored.activeAgentById(agentA.id)!;
    expect(saved.disabledTools, isEmpty);
    expect(
      restored.toolRegistry
          .availableTo(saved.disabledTools)
          .map((tool) => tool.name),
      contains(newer.name),
    );
    expect(restored.toolRegistry.byName(newer.name)!.policy, OxToolPolicy.ask);
  });
}
