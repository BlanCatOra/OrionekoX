import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

class _LoopbackHttpOverrides extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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

      providers.persistNow();
      final reopened = OxAppProviders(
        persistence: OxPersistenceService(filePath: statePath),
      );
      addTearDown(reopened.dispose);
      reopened.restoreFromDisk();
      expect(reopened.toolRegistry.byName(spec.name), isNotNull);
      version = 2;
      await savePackage(replaceDigest: saved.sourceDigest);
      final stale = await reopened.toolExecutor.execute(
        callId: 'stale',
        toolName: spec.name,
        arguments: {'value': 2.5},
        confirmed: true,
      );
      expect(stale.ok, isFalse);
      expect(calls, 1);
      reopened.operitChatTools!.prune();
      expect(reopened.toolRegistry.byName(spec.name), isNull);
    }, _LoopbackHttpOverrides()),
  );
}
