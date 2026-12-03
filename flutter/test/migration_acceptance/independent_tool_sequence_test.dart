import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

void main() {
  for (final scenario in ['multiple rounds', 'long run', 'cancel during tool']) {
    test('chat tool sequence contract: $scenario', () async {
      final dir = await Directory.systemTemp.createTemp('tool_lifecycle_');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final rounds = scenario == 'long run' ? 15 : 3;
      var requests = 0;
      final payloads = <Map>[];
      var invocations = 0;
      final started = Completer<void>();
      final release = Completer<void>();
      server.listen((request) async {
        requests++;
        final payload =
            jsonDecode(await utf8.decoder.bind(request).join()) as Map;
        payloads.add(payload);
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
        );
        final toolRound =
            requests == 1 || (scenario != 'cancel during tool' && requests <= rounds);
        final delta = toolRound
            ? {
                'tool_calls': [
                  {
                    'index': 0,
                    'id': 'call-$requests',
                    'type': 'function',
                    'function': {
                      'name': 'lookup',
                      'arguments': scenario == 'invalid arguments'
                          ? '{bad'
                          : '{"query":"hello"}',
                    },
                  },
                ],
              }
            : {'content': 'completed'};
        request.response.write(
          'data: ${jsonEncode({
            'choices': [
              {'delta': delta},
            ],
          })}\n\n',
        );
        request.response.write('data: [DONE]\n\n');
        await request.response.close();
      });
      final providers = OxAppProviders(
        persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
      );
      providers.upsertProvider(
        OxProviderConfig(
          id: 'p',
          name: 'Test',
          endpoint: 'http://127.0.0.1:${server.port}/v1',
          models: const ['test'],
          selectedModel: 'test',
        ),
      );
      providers.upsertAgent(
        const OxAgentSummary(
          id: 'a',
          name: 'Agent',
          providerId: 'p',
          model: 'test',
        ),
      );
      providers.toolRegistry.upsert(
        OxToolSpec(
          name: 'lookup',
          description: 'Lookup',
          source: OxToolSource.builtin,
          policy: scenario == 'long run'
              ? OxToolPolicy.ask
              : OxToolPolicy.auto,
        ),
      );
      providers.toolExecutor.registerHandler('lookup', (args) async {
        invocations++;
        if (!started.isCompleted) started.complete();
        if (scenario == 'cancel during tool') await release.future;
        return 'found';
      });
      final runtime = OxChatRuntimeController(
        appProviders: providers,
        seedInitialDemo: false,
      )..updateActiveSessionBinding(agentId: 'a');
      addTearDown(() async {
        if (!release.isCompleted) release.complete();
        runtime.dispose();
        providers.dispose();
        await server.close(force: true);
        await dir.delete(recursive: true);
      });
      if (scenario == 'long run') {
        providers.setToolPermissionMode(OxToolPermissionMode.full, agentId: 'a');
      }
      final sending = runtime.sendMessageWithActiveConfig('lookup');
      if (scenario == 'cancel during tool') {
        await started.future.timeout(const Duration(seconds: 5));
        runtime.stopStream();
        final interrupted = runtime.messages.last;
        await runtime.sendMessageWithActiveConfig('new turn');
        expect(runtime.messages.last.text, 'completed');
        expect(interrupted.deliveryState, 'interrupted');
        release.complete();
      }
      await sending;
      if (scenario != 'cancel during tool') {
        expect(
          invocations,
          rounds,
          reason: 'all model tool rounds must execute',
        );
        expect(requests, rounds + 1);
        for (var n = 1; n < payloads.length; n++) {
          final messages = payloads[n]['messages'] as List;
          expect(
            messages.where((e) => e['role'] == 'user').last['content'],
            'lookup',
          );
          final ids = messages
              .where((e) => e['role'] == 'tool')
              .map((e) => e['tool_call_id'])
              .toList();
          expect(ids, [for (var i = 1; i <= n; i++) 'call-$i']);
        }
        expect(runtime.messages.last.text, 'completed');
      } else if (scenario == 'cancel during tool') {
        expect(
          requests,
          2,
          reason: 'stopped turn must not send a continuation',
        );
        expect(runtime.messages.last.text, 'completed');
        expect(runtime.messages.last.deliveryState, 'sent');
      }
    });
  }
}
