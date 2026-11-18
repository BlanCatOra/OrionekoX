import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

void main() {
  test('memory merge preserves separate layers sharing an identifier', () {
    final backup = OxBackupService(
      readState: () => {
        'memoryStore': {
          'agents': {
            'a': [
              {'id': 'shared', 'layer': 'L0', 'content': 'source'},
            ],
          },
        },
      },
    );
    final merged = backup.merge(
      jsonEncode({
        'format': 'orionekox.backup',
        'version': 1,
        'data': {
          'memoryStore': {
            'agents': {
              'a': [
                {'id': 'shared', 'layer': 'L1', 'content': 'fact'},
              ],
            },
          },
        },
      }),
    );
    final rows = ((merged['memoryStore'] as Map)['agents'] as Map)['a'] as List;
    expect(rows.map((e) => (e as Map)['layer']).toSet(), {'L0', 'L1'});
  });
  for (final scenario in ['fragments', 'execution']) {
    test('actual chat $scenario completes the tool chain', () async {
      final dir = await Directory.systemTemp.createTemp('tool_integration_');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      var invocations = 0;
      var requests = 0;
      server.listen((request) async {
        requests++;
        final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
        );
        void delta(Map<String, dynamic> value) => request.response.write(
          'data: ${jsonEncode({
            'choices': [
              {'delta': value},
            ],
          })}\n\n',
        );
        if (requests == 1) {
          final args = scenario == 'fragments'
              ? '{"query":'
              : '{"query":"hello"}';
          delta({
            'tool_calls': [
              {
                'index': 0,
                'id': 'call-1',
                'type': 'function',
                'function': {'name': 'lookup', 'arguments': args},
              },
            ],
          });
          if (scenario == 'fragments') {
            delta({
              'tool_calls': [
                {
                  'index': 0,
                  'function': {'arguments': '"hello"}'},
                },
              ],
            });
          }
          request.response.write(
            'data: ${jsonEncode({
              'choices': [
                {'delta': {}, 'finish_reason': 'tool_calls'},
              ],
            })}\n\n',
          );
        } else {
          expect(
            (body['messages'] as List).any((e) => (e as Map)['role'] == 'tool'),
            isTrue,
          );
          delta({'content': 'completed'});
        }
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
        const OxToolSpec(
          name: 'lookup',
          description: 'Lookup',
          source: OxToolSource.builtin,
          policy: OxToolPolicy.auto,
        ),
      );
      providers.toolExecutor.registerHandler('lookup', (arguments) async {
        invocations++;
        return 'found';
      });
      final runtime = OxChatRuntimeController(
        appProviders: providers,
        seedInitialDemo: false,
      )..updateActiveSessionBinding(agentId: 'a');
      addTearDown(() async {
        runtime.dispose();
        providers.dispose();
        await server.close(force: true);
        await dir.delete(recursive: true);
      });
      await runtime.sendMessageWithActiveConfig('lookup');
      if (scenario == 'fragments') {
        expect(runtime.messages.last.toolChain.length, 1);
        expect(
          runtime.messages.last.toolChain.single.argsSummary,
          '{"query":"hello"}',
        );
      } else {
        expect(invocations, 1);
        expect(requests, 2);
      }
    });
  }
}
