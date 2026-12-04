import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';

void main() {
  test('Markdown memory roundtrip preserves multiline content', () {
    final source = OxMemoryStore();
    final restored = OxMemoryStore();
    addTearDown(source.dispose);
    addTearDown(restored.dispose);
    source.upsert(
      const OxMemoryRecord(
        id: 'record',
        layer: OxMemoryLayer.l1,
        content: 'first line\nsecond line',
        agentId: 'agent',
      ),
    );
    restored.rebuildFromMarkdown('agent', source.exportMarkdown('agent'));
    expect(
      restored.recordsOf('agent').single.content,
      'first line\nsecond line',
    );
  });
  test('Markdown memory roundtrip preserves source turn identity', () {
    final source = OxMemoryStore();
    final restored = OxMemoryStore();
    addTearDown(source.dispose);
    addTearDown(restored.dispose);
    source.upsert(
      const OxMemoryRecord(
        id: 'record',
        layer: OxMemoryLayer.l1,
        content: 'fact',
        agentId: 'agent',
        sourceSession: 'session',
        sourceTurnId: 'turn',
      ),
    );
    restored.rebuildFromMarkdown('agent', source.exportMarkdown('agent'));
    expect(restored.recordsOf('agent').single.sourceTurnId, 'turn');
  });
  test('selected-agent restore preserves other agent memories', () {
    final state = <String, dynamic>{
      'agents': [
        {'id': 'a'},
        {'id': 'b'},
      ],
      'memoryStore': {
        'agents': {
          'a': [
            {'id': 'ma', 'content': 'alpha'},
          ],
          'b': [
            {'id': 'mb', 'content': 'beta'},
          ],
        },
      },
    };
    final backup = OxBackupService(readState: () => state);
    final data = backup.exportJson(OxBackupScope.selectedAgent, agentId: 'a');
    final merged = backup.merge(data);
    expect((merged['memoryStore'] as Map)['agents'], contains('b'));
  });
  test('backup merge preserves locally added conversation maps', () {
    final service = OxBackupService(
      readState: () => {
        'chatMessages': {
          'local': [
            {'id': 'local-message'},
          ],
        },
        'chatDrafts': {'local': 'unsent'},
      },
    );
    final incoming = jsonEncode({
      'format': 'orionekox.backup',
      'version': 1,
      'data': {
        'chatMessages': {
          'backup': [
            {'id': 'backup-message'},
          ],
        },
        'chatDrafts': {'backup': 'old'},
      },
    });
    final merged = service.merge(incoming);
    expect(merged['chatMessages'], contains('local'));
    expect(merged['chatDrafts'], contains('local'));
  });
  for (final kind in ['thinking', 'tool']) {
    test('API streaming projects $kind separately from reply text', () async {
      final root = await Directory.systemTemp.createTemp('stream_projection_');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      var requests = 0;
      server.listen((request) async {
        await request.drain<void>();
        requests++;
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
        );
        if (kind == 'thinking' || requests > 1) {
          if (kind == 'thinking') {
            request.response.write(
              'data: ${jsonEncode({
                'choices': [
                  {
                    'delta': {'reasoning_content': 'reasoned step'},
                  },
                ],
              })}\n\n',
            );
          }
          request.response.write(
            'data: ${jsonEncode({
              'choices': [
                {
                  'delta': {'content': 'answer'},
                },
              ],
            })}\n\ndata: [DONE]\n\n',
          );
        } else {
          request.response.write(
            'data: ${jsonEncode({
              'choices': [
                {
                  'delta': {
                    'tool_calls': [
                      {
                        'index': 0,
                        'id': 'call-1',
                        'type': 'function',
                        'function': {'name': 'lookup', 'arguments': '{}'},
                      },
                    ],
                  },
                },
              ],
            })}\n\ndata: [DONE]\n\n',
          );
        }
        await request.response.close();
      });
      final providers = OxAppProviders(
        persistence: OxPersistenceService(filePath: '${root.path}/state.json'),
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
      final runtime = OxChatRuntimeController(
        appProviders: providers,
        seedInitialDemo: false,
      )..updateActiveSessionBinding(agentId: 'a');
      addTearDown(() async {
        runtime.dispose();
        providers.dispose();
        await server.close(force: true);
        await root.delete(recursive: true);
      });
      expect(await runtime.sendMessageWithActiveConfig('question'), isTrue);
      final reply = runtime.messages.last;
      expect(reply.text, 'answer');
      if (kind == 'thinking') {
        expect(reply.thinkingText, 'reasoned step');
      } else {
        expect(reply.toolChain.map((e) => e.callId), contains('call-1'));
      }
    });
  }
}
