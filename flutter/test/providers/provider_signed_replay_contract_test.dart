import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

void main() {
  test('Anthropic tool continuation replays signed thinking content', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final bodies = <Map>[];
    server.listen((req) async {
      bodies.add(jsonDecode(await utf8.decoder.bind(req).join()) as Map);
      req.response.headers.contentType = ContentType('text', 'event-stream');
      void event(Map<String, dynamic> data) =>
          req.response.write('data: ${jsonEncode(data)}\n\n');
      event({
        'type': 'message_start',
        'message': {
          'id': 'm${bodies.length}',
          'type': 'message',
          'role': 'assistant',
          'content': [],
          'model': 'test',
        },
      });
      if (bodies.length == 1) {
        event({
          'type': 'content_block_start',
          'index': 0,
          'content_block': {
            'type': 'thinking',
            'thinking': '',
            'signature': '',
          },
        });
        event({
          'type': 'content_block_delta',
          'index': 0,
          'delta': {'type': 'thinking_delta', 'thinking': 'synthetic thought'},
        });
        event({
          'type': 'content_block_delta',
          'index': 0,
          'delta': {
            'type': 'signature_delta',
            'signature': 'synthetic-signature',
          },
        });
        event({'type': 'content_block_stop', 'index': 0});
        event({
          'type': 'content_block_start',
          'index': 1,
          'content_block': {
            'type': 'tool_use',
            'id': 'toolu1',
            'name': 'lookup',
            'input': {},
          },
        });
        event({
          'type': 'content_block_delta',
          'index': 1,
          'delta': {
            'type': 'input_json_delta',
            'partial_json': '{"query":"hello"}',
          },
        });
        event({'type': 'content_block_stop', 'index': 1});
        event({
          'type': 'message_delta',
          'delta': {'stop_reason': 'tool_use'},
        });
      } else {
        event({
          'type': 'content_block_start',
          'index': 0,
          'content_block': {'type': 'text', 'text': ''},
        });
        event({
          'type': 'content_block_delta',
          'index': 0,
          'delta': {'type': 'text_delta', 'text': 'completed'},
        });
        event({'type': 'content_block_stop', 'index': 0});
        event({
          'type': 'message_delta',
          'delta': {'stop_reason': 'end_turn'},
        });
      }
      event({'type': 'message_stop'});
      await req.response.close();
    });
    final p = OxAppProviders();
    p.upsertProvider(
      OxProviderConfig(
        id: 'anthropic',
        name: 'Test',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        models: const ['test'],
        selectedModel: 'test',
        apiKey: 'synthetic-token',
        supportsThinking: true,
      ),
    );
    p.upsertAgent(
      const OxAgentSummary(
        id: 'a',
        name: 'Agent',
        providerId: 'anthropic',
        model: 'test',
      ),
    );
    p.toolRegistry.upsert(
      const OxToolSpec(
        name: 'lookup',
        description: 'Lookup',
        source: OxToolSource.builtin,
        policy: OxToolPolicy.auto,
      ),
    );
    p.toolExecutor.registerHandler('lookup', (args) async => 'found');
    final runtime = OxChatRuntimeController(
      appProviders: p,
      seedInitialDemo: false,
    )..updateActiveSessionBinding(agentId: 'a');
    addTearDown(() async {
      runtime.dispose();
      p.dispose();
      await server.close(force: true);
    });
    await runtime.sendMessageWithActiveConfig('lookup');
    expect(bodies.length, 2);
    final assistant =
        (bodies[1]['messages'] as List)
                .where((m) => m['role'] == 'assistant')
                .last
            as Map;
    expect(
      assistant['content'],
      contains(
        equals({
          'type': 'thinking',
          'thinking': 'synthetic thought',
          'signature': 'synthetic-signature',
        }),
      ),
    );
    expect((assistant['content'] as List).first, {
      'type': 'thinking',
      'thinking': 'synthetic thought',
      'signature': 'synthetic-signature',
    });
    expect(runtime.messages.last.text, 'completed');
  });

  test('Anthropic approval pause and resume preserves indexed signed thinking and redacted_thinking blocks', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final bodies = <Map>[];
    server.listen((req) async {
      bodies.add(jsonDecode(await utf8.decoder.bind(req).join()) as Map);
      req.response.headers.contentType = ContentType('text', 'event-stream');
      void event(Map<String, dynamic> data) =>
          req.response.write('data: ${jsonEncode(data)}\n\n');
      event({
        'type': 'message_start',
        'message': {
          'id': 'm${bodies.length}',
          'type': 'message',
          'role': 'assistant',
          'content': [],
          'model': 'test',
        },
      });
      if (bodies.length == 1) {
        event({
          'type': 'content_block_start',
          'index': 0,
          'content_block': {
            'type': 'thinking',
            'thinking': '',
            'signature': '',
          },
        });
        event({
          'type': 'content_block_delta',
          'index': 0,
          'delta': {'type': 'thinking_delta', 'thinking': 'part-1 '},
        });
        event({
          'type': 'content_block_delta',
          'index': 0,
          'delta': {'type': 'thinking_delta', 'thinking': 'part-2'},
        });
        event({
          'type': 'content_block_delta',
          'index': 0,
          'delta': {'type': 'signature_delta', 'signature': 'sig-part-a-'},
        });
        event({
          'type': 'content_block_delta',
          'index': 0,
          'delta': {'type': 'signature_delta', 'signature': 'sig-part-b'},
        });
        event({'type': 'content_block_stop', 'index': 0});
        event({
          'type': 'content_block_start',
          'index': 1,
          'content_block': {
            'type': 'redacted_thinking',
            'data': 'redacted-payload',
          },
        });
        event({'type': 'content_block_stop', 'index': 1});
        event({
          'type': 'content_block_start',
          'index': 2,
          'content_block': {'type': 'text', 'text': ''},
        });
        event({
          'type': 'content_block_delta',
          'index': 2,
          'delta': {'type': 'text_delta', 'text': 'checking tool'},
        });
        event({'type': 'content_block_stop', 'index': 2});
        event({
          'type': 'content_block_start',
          'index': 3,
          'content_block': {
            'type': 'tool_use',
            'id': 'toolu_ask_1',
            'name': 'lookup',
            'input': {},
          },
        });
        event({
          'type': 'content_block_delta',
          'index': 3,
          'delta': {
            'type': 'input_json_delta',
            'partial_json': '{"query":"gated"}',
          },
        });
        event({'type': 'content_block_stop', 'index': 3});
      } else {
        event({
          'type': 'content_block_delta',
          'index': 0,
          'delta': {'type': 'text_delta', 'text': 'approved-done'},
        });
      }
      event({'type': 'message_stop'});
      await req.response.close();
    });

    final p = OxAppProviders();
    p.upsertProvider(
      OxProviderConfig(
        id: 'anthropic',
        name: 'Test',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        models: const ['test'],
        selectedModel: 'test',
        apiKey: 'synthetic-token',
        supportsThinking: true,
      ),
    );
    p.upsertAgent(
      const OxAgentSummary(
        id: 'a',
        name: 'Agent',
        providerId: 'anthropic',
        model: 'test',
      ),
    );
    p.toolRegistry.upsert(
      const OxToolSpec(
        name: 'lookup',
        description: 'Lookup',
        source: OxToolSource.builtin,
        policy: OxToolPolicy.ask,
      ),
    );
    p.toolExecutor.registerHandler('lookup', (args) async => 'gated-result');
    final runtime = OxChatRuntimeController(
      appProviders: p,
      seedInitialDemo: false,
    )..updateActiveSessionBinding(agentId: 'a');
    addTearDown(() async {
      runtime.dispose();
      p.dispose();
      await server.close(force: true);
    });

    await runtime.sendMessageWithActiveConfig('run gated lookup');
    expect(bodies.length, 1);
    final pendingReply = runtime.messages.last;
    expect(pendingReply.approvalStatus, OxApprovalStatus.pending);

    runtime.resolveApproval(pendingReply.id, OxApprovalStatus.approved);
    await Future<void>.delayed(const Duration(milliseconds: 120));

    expect(bodies.length, 2);
    final assistant =
        (bodies[1]['messages'] as List)
                .where((m) => m['role'] == 'assistant')
                .last
            as Map;
    expect(assistant['content'], [
      {
        'type': 'thinking',
        'thinking': 'part-1 part-2',
        'signature': 'sig-part-a-sig-part-b',
      },
      {'type': 'redacted_thinking', 'data': 'redacted-payload'},
      {'type': 'text', 'text': 'checking tool'},
      {
        'type': 'tool_use',
        'id': 'toolu_ask_1',
        'name': 'lookup',
        'input': {'query': 'gated'},
      },
    ]);
    expect(runtime.messages.last.text, 'approved-done');
  });

  test('Gemini tool continuation and approval resume preserve thoughtSignature on thought and functionCall parts', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final bodies = <Map>[];
    server.listen((req) async {
      bodies.add(jsonDecode(await utf8.decoder.bind(req).join()) as Map);
      req.response.headers.contentType = ContentType('text', 'event-stream');
      void event(Map<String, dynamic> data) =>
          req.response.write('data: ${jsonEncode(data)}\n\n');
      if (bodies.length == 1) {
        event({
          'candidates': [
            {
              'content': {
                'role': 'model',
                'parts': [
                  {'thought': true, 'text': 'gemini thought '},
                ],
              },
            },
          ],
        });
        event({
          'candidates': [
            {
              'index': 0,
              'finishReason': 'STOP',
              'content': {
                'role': 'model',
                'parts': [
                  {
                    'thought': true,
                    'text': 'tail',
                    'thoughtSignature': 'gem-thought-sig',
                  },
                  {
                    'functionCall': {
                      'name': 'lookup',
                      'args': {'query': 'gemini-ask'},
                    },
                    'thoughtSignature': 'gem-fc-sig',
                  },
                ],
              },
            },
          ],
        });
      } else {
        event({
          'candidates': [
            {
              'index': 0,
              'finishReason': 'STOP',
              'content': {
                'role': 'model',
                'parts': [
                  {'text': 'gemini-completed'},
                ],
              },
            },
          ],
        });
      }
      await req.response.close();
    });

    final p = OxAppProviders();
    p.upsertProvider(
      OxProviderConfig(
        id: 'gemini',
        name: 'Gemini Test',
        endpoint: 'http://127.0.0.1:${server.port}/v1beta',
        models: const ['gemini-2.5-pro'],
        selectedModel: 'gemini-2.5-pro',
        apiKey: 'synthetic-gemini-token',
        supportsThinking: true,
      ),
    );
    p.upsertAgent(
      const OxAgentSummary(
        id: 'ag',
        name: 'GeminiAgent',
        providerId: 'gemini',
        model: 'gemini-2.5-pro',
      ),
    );
    p.toolRegistry.upsert(
      const OxToolSpec(
        name: 'lookup',
        description: 'Lookup',
        source: OxToolSource.builtin,
        policy: OxToolPolicy.ask,
      ),
    );
    p.toolExecutor.registerHandler('lookup', (args) async => 'gemini-found');
    final runtime = OxChatRuntimeController(
      appProviders: p,
      seedInitialDemo: false,
    )..updateActiveSessionBinding(agentId: 'ag');
    addTearDown(() async {
      runtime.dispose();
      p.dispose();
      await server.close(force: true);
    });

    await runtime.sendMessageWithActiveConfig('gemini ask');
    expect(bodies.length, 1);
    final pendingReply = runtime.messages.last;
    expect(pendingReply.approvalStatus, OxApprovalStatus.pending);

    runtime.resolveApproval(pendingReply.id, OxApprovalStatus.approved);
    await Future<void>.delayed(const Duration(milliseconds: 120));

    expect(bodies.length, 2);
    final modelTurn =
        (bodies[1]['contents'] as List).where((c) => c['role'] == 'model').last
            as Map;
    expect(modelTurn['parts'], [
      {
        'thought': true,
        'text': 'gemini thought tail',
        'thoughtSignature': 'gem-thought-sig',
      },
      {
        'functionCall': {
          'name': 'lookup',
          'args': {'query': 'gemini-ask'},
        },
        'thoughtSignature': 'gem-fc-sig',
      },
    ]);
    expect(runtime.messages.last.text, 'gemini-completed');
  });
}
