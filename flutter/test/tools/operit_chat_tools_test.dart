import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/tools/tool_execution_chain_page.dart';

class _LoopbackHttpOverrides extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('移除已安装的工具包后，同页不再显示该条目', (tester) async {
    final folder = Directory.systemTemp.createTempSync('ox-package-ui-');
    final providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${folder.path}/state.json'),
    );
    addTearDown(() {
      providers.dispose();
      folder.deleteSync(recursive: true);
    });
    final store = providers.operitChatTools!.store;
    await tester.runAsync(() async {
      for (final (name, filename) in [
        ('Widget sample', 'widget-sample.js'),
        ('Second sample', 'second-sample.js'),
      ]) {
        final source = File('${folder.path}/$filename')
          ..writeAsStringSync('''
/* METADATA
{"name":"${filename.split('.').first}","display_name":{"values":{"en":"$name"}},"tools":[{"name":"sample"}]}
*/
exports.sample = () => 1;
''');
        final draft = await store.prepare(OxPickedFile(
          path: source.path,
          name: filename,
          sizeBytes: source.lengthSync(),
        ));
        await store.install(draft);
      }
    });

    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(home: ToolExecutionChainPage(providers: providers)),
      );
      await tester.tap(find.text('MCP 与技能'));
      await tester.pumpAndSettle();
      // 等待原生文件系统完成异步目录读取，再刷新已安装列表。
      for (var attempt = 0; attempt < 30; attempt++) {
        if (find.text('Widget sample').evaluate().isNotEmpty) return;
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
      }
    });
    expect(find.text('Widget sample'), findsOneWidget);
    await tester.tap(find.text('Widget sample'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('移除工具包'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('移除'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      for (var attempt = 0; attempt < 30; attempt++) {
        if (find.text('Second sample').evaluate().isNotEmpty) return;
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
      }
    });

    expect(find.text('Widget sample'), findsNothing);
    expect(find.text('Second sample'), findsOneWidget);
    expect(find.text('MCP 与技能'), findsOneWidget);
    expect((await tester.runAsync(store.list))!.single.package.name, 'Second sample');
  });

  testWidgets('切换内置权限预设不激活 Operit 包或改写策略', (tester) async {
    final providers = OxAppProviders()..ensureBuiltinTools();
    addTearDown(providers.dispose);
    const spec = OxToolSpec(
      name: 'operit_inactive',
      description: '示例扩展',
      source: OxToolSource.operit,
      enabled: false,
      policy: OxToolPolicy.deny,
    );
    providers.toolRegistry.upsert(spec);
    await tester.pumpWidget(
      MaterialApp(home: ToolExecutionChainPage(providers: providers)),
    );
    await tester.tap(find.text('完全'));
    await tester.pumpAndSettle();

    expect(providers.toolPermissionMode, OxToolPermissionMode.full);
    expect(providers.toolRegistry.byName(spec.name), same(spec));
  });

  test(
    '已启用的 Operit 工具进入模型 Schema，经审批执行并回传结果',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final directory = await Directory.systemTemp.createTemp(
        'ox-operit-chat-',
      );
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final statePath = '${directory.path}/state.json';
      final providers = OxAppProviders(
        persistence: OxPersistenceService(filePath: statePath),
      );
      final addon = providers.operitChatTools!;
      var calls = 0;
      const channel = MethodChannel('orionekox/operit_script');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls++;
        expect(call.arguments['tool'], 'convert');
        expect(call.arguments['arguments'], '{"value":2.5}');
        return '{"centimetres":250}';
      });
      final runtime = OxChatRuntimeController(
        appProviders: providers,
        seedInitialDemo: false,
      );
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        await server.close(force: true);
        runtime.dispose();
        providers.dispose();
        await directory.delete(recursive: true);
      });

      var version = 1;
      final file = File('${directory.path}/units.js');
      Future<void> savePackage({String? replaceDigest}) async {
        await file.writeAsString('''
/* METADATA
{"name":"units","version":"$version","tools":[
  {"name":"convert","description":"Convert to centimetres",
   "parameters":[{"name":"value","type":"number","required":true}]},
  {"name":"guide","advice":true}
]}
*/
exports.convert = function (args) { return {centimetres: args.value * 100}; };
''');
        final draft = await addon.store.prepare(
          OxPickedFile(
            path: file.path,
            name: 'units.js',
            sizeBytes: await file.length(),
          ),
        );
        await addon.store.install(draft, replaceDigest: replaceDigest);
      }

      await savePackage();
      final saved = (await addon.store.list()).single;
      addon.enable(saved);
      expect(providers.toolRegistry.tools, hasLength(1));
      final spec = providers.toolRegistry.tools.single;
      expect(spec.policy, OxToolPolicy.ask);
      final invalid = await providers.toolExecutor.execute(
        callId: 'invalid-parameter',
        toolName: spec.name,
        arguments: {'value': '2.5'},
        confirmed: true,
      );
      expect(invalid.error, contains('参数「value」需要数字'));
      expect(calls, 0);
      providers.upsertProvider(
        OxProviderConfig(
          id: 'fixture',
          name: 'Fixture',
          endpoint: 'http://127.0.0.1:${server.port}/v1',
          models: const ['fixture'],
          selectedModel: 'fixture',
        ),
      );
      providers.upsertAgent(
        const OxAgentSummary(
          id: 'fixture-agent',
          name: 'Fixture agent',
          providerId: 'fixture',
          model: 'fixture',
        ),
      );
      runtime.updateActiveSessionBinding(agentId: 'fixture-agent');

      final requests = <Map<String, dynamic>>[];
      final continued = Completer<void>();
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
        final delta = requests.length == 1
            ? {
                'tool_calls': [
                  {
                    'index': 0,
                    'id': 'call-convert',
                    'type': 'function',
                    'function': {
                      'name': spec.name,
                      'arguments': '{"value":2.5}',
                    },
                  },
                ],
              }
            : {'content': '换算完成'};
        request.response.write(
          'data: ${jsonEncode({
            'choices': [
              {'delta': delta},
            ],
          })}\n\ndata: [DONE]\n\n',
        );
        await request.response.close();
      });
      runtime.addListener(() {
        if (!continued.isCompleted &&
            runtime.messages.lastOrNull?.text == '换算完成' &&
            runtime.phase == OxStreamPhase.idle) {
          continued.complete();
        }
      });

      expect(await runtime.sendMessageWithActiveConfig('换算 2.5 米'), isTrue);
      final declared = (requests.single['tools'] as List).single['function'];
      expect(declared['name'], spec.name);
      expect(declared['parameters']['properties']['value']['type'], 'number');
      expect(declared['parameters']['required'], ['value']);
      final reply = runtime.messages.last;
      expect(reply.approvalStatus, OxApprovalStatus.pending);
      expect(calls, 0);
      runtime.resolveApproval(reply.id, OxApprovalStatus.approved);
      await continued.future.timeout(const Duration(seconds: 5));
      expect(calls, 1);
      expect(reply.toolChain.single.outputSummary, contains('250'));
      final response = (requests.last['messages'] as List).firstWhere(
        (m) => m['role'] == 'tool',
      );
      expect(response['tool_call_id'], 'call-convert');
      expect(response['content'], contains('250'));

      providers.toolRegistry.setPolicy(spec.name, OxToolPolicy.deny);
      addon.disable(saved.key);
      expect(addon.isEnabled(saved), isFalse);
      expect(providers.toolRegistry.byName(spec.name)?.enabled, isFalse);
      expect(providers.toolRegistry.byName(spec.name)?.policy, OxToolPolicy.deny);

      providers.persistNow();
      final reopened = OxAppProviders(
        persistence: OxPersistenceService(filePath: statePath),
      );
      addTearDown(reopened.dispose);
      reopened.restoreFromDisk();
      expect(reopened.toolRegistry.byName(spec.name)?.enabled, isFalse);
      final reopenedTools = reopened.operitChatTools!;
      reopenedTools.enable(saved);
      expect(reopened.toolRegistry.byName(spec.name)?.policy, OxToolPolicy.deny);
      final denied = await reopened.toolExecutor.execute(
        callId: 'denied-after-enabling',
        toolName: spec.name,
        arguments: {'value': 2.5},
        confirmed: true,
      );
      expect(denied.ok, isFalse);
      expect(calls, 1);

      addon.enable(saved);
      expect(await runtime.sendMessageWithActiveConfig('再次换算'), isTrue);
      expect(requests.last, isNot(contains('tools')));

      reopened.toolRegistry.setPolicy(spec.name, OxToolPolicy.auto);
      version = 2;
      await savePackage(replaceDigest: saved.sourceDigest);
      final stale = await reopened.toolExecutor.execute(
        callId: 'stale',
        toolName: spec.name,
        arguments: {'value': 2.5},
        confirmed: true,
      );
      expect(stale.ok, isFalse);
      expect(stale.error, contains('工具包已移除或更改'));
      expect(calls, 1);
      reopenedTools.prune();
      expect(reopened.toolRegistry.byName(spec.name), isNull);
      final updated = (await reopenedTools.store.list()).single;
      expect(reopenedTools.isEnabled(updated), isFalse);
      reopenedTools.enable(updated);
      final updatedSpec = reopened.toolRegistry.tools.single;
      expect(updatedSpec.name, isNot(spec.name));
      expect(updatedSpec.policy, OxToolPolicy.ask);
    }, _LoopbackHttpOverrides()),
  );
}
