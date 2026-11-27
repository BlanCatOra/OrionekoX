import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/ox_chat_stream_service.dart';
import 'package:orionekox/core/services/providers/ox_provider_protocol.dart';
import 'package:orionekox/core/services/providers/ox_provider_registry.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

class _CaptureRequest extends OxChatStreamService {
  late Map<String, dynamic> captured;
  @override
  Future<void> streamCompletion({
    required Uri endpoint,
    required Map<String, String> headers,
    required Map<String, dynamic> body,
    required String sessionId,
    required void Function(String, String) onDelta,
    required FutureOr<void> Function(String) onDone,
    required void Function(String, String) onError,
    void Function(String, String)? onThinking,
    void Function(String, OxStreamToolCallDelta)? onToolCall,
  }) async {
    captured = body;
  }
}

void main() {
  final cases = <OxProviderProtocol, List<Map<String, dynamic>>>{
    OxProviderRegistry.openAi: [
      {
        'choices': [
          {
            'delta': {'content': '正文'},
          },
        ],
      },
      {
        'choices': [],
        'usage': {'prompt_tokens': 21, 'completion_tokens': 9},
      },
    ],
    OxProviderRegistry.openAiResponses: [
      {'type': 'response.output_text.delta', 'delta': '正文'},
      {
        'type': 'response.completed',
        'response': {
          'output': [
            {
              'type': 'message',
              'content': [
                {'type': 'output_text', 'text': '正文'},
              ],
            },
          ],
          'usage': {'input_tokens': 21, 'output_tokens': 9},
        },
      },
    ],
    OxProviderRegistry.anthropic: [
      {
        'type': 'message_start',
        'message': {
          'content': [],
          'usage': {
            'input_tokens': 12,
            'cache_read_input_tokens': 7,
            'cache_creation_input_tokens': 2,
            'output_tokens': 1,
          },
        },
      },
      {
        'type': 'content_block_delta',
        'index': 0,
        'delta': {'type': 'text_delta', 'text': '正文'},
      },
      {
        'type': 'message_delta',
        'usage': {'output_tokens': 4},
      },
      {
        'type': 'message_delta',
        'usage': {'output_tokens': 9},
      },
    ],
    OxProviderRegistry.gemini: [
      {
        'candidates': [
          {
            'content': {
              'parts': [
                {'text': '正文'},
              ],
            },
          },
        ],
      },
      {
        'usageMetadata': {
          'promptTokenCount': 21,
          'cachedContentTokenCount': 4,
          'candidatesTokenCount': 6,
          'thoughtsTokenCount': 3,
          'totalTokenCount': 30,
        },
      },
    ],
  };
  for (final entry in cases.entries) {
    test('${entry.key.id} 在真实流结束后保留服务端用量与耗时', () async {
      final dir = await Directory.systemTemp.createTemp('chat_usage_');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => dir.delete(recursive: true));
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        await request.drain();
        await Future<void>.delayed(const Duration(milliseconds: 28));
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        for (final event in entry.value) {
          request.response.write('data: ${jsonEncode(event)}\n\n');
        }
        switch (entry.key.id) {
          case 'anthropic':
            request.response.write('data: {"type":"message_stop"}\n\n');
          case 'gemini':
            request.response.write('data: {"candidates":[{"finishReason":"STOP"}]}\n\n');
          case 'openai':
            request.response.write('data: [DONE]\n\n');
        }
        await request.response.close();
      });
      final disk = OxPersistenceService(filePath: '${dir.path}/state.json');
      final chat = OxChatRuntimeController(
        persistence: disk,
        seedInitialDemo: false,
      );
      addTearDown(chat.dispose);
      final done = Completer<void>();
      chat.addListener(() {
        final reply = chat.messages.lastOrNull;
        if (!done.isCompleted &&
            reply?.isUser == false &&
            reply?.deliveryState == 'sent') {
          done.complete();
        }
      });
      await chat.sendLiveSse(
        endpoint: Uri.parse('http://127.0.0.1:${server.port}/api'),
        headers: const {},
        prompt: '读一段',
        protocol: entry.key,
      );
      await done.future.timeout(const Duration(seconds: 5));
      final restored = OxChatRuntimeController(
        persistence: disk,
        seedInitialDemo: false,
      );
      addTearDown(restored.dispose);
      for (final reply in [chat.messages.last, restored.messages.last]) {
        expect(reply.text, '正文');
        expect(reply.inputTokens, 21);
        expect(reply.outputTokens, 9);
        expect(reply.latencyMs, greaterThanOrEqualTo(25));
      }
    });
  }
  test('用量选项遵守实际域名和自定义请求体', () async {
    final client = _CaptureRequest();
    Future<Map<String, dynamic>> outgoing(
      String host,
      Map<String, dynamic> body,
    ) async {
      await client.streamWithProtocol(
        protocol: OxProviderRegistry.openAi,
        endpoint: Uri.https(host, '/v1/chat/completions'),
        headers: const {},
        body: body,
        sessionId: 's',
        onDelta: (_, _) {},
        onDone: (_) {},
        onError: (_, _) {},
      );
      return client.captured;
    }

    const base = {'stream': true};
    for (final host in ['api.openai.com', 'api.deepseek.com']) {
      final actual = await outgoing(host, base);
      expect(actual['stream_options'], {'include_usage': true});
      expect(base, {'stream': true});
      final custom = await outgoing(host, {
        'stream': true,
        'stream_options': {'include_obfuscation': false},
      });
      expect(custom['stream_options'], {
        'include_usage': true,
        'include_obfuscation': false,
      });
      final off = await outgoing(host, {
        'stream': true,
        'stream_options': {'include_usage': false},
      });
      expect(off['stream_options'], {'include_usage': false});
      expect(
        (await outgoing(host, {'stream': false})).containsKey('stream_options'),
        isFalse,
      );
    }
    expect(
      (await outgoing('models.example', base)).containsKey('stream_options'),
      isFalse,
    );
  });

  test('零用量、缺失值和非流式 Gemini 分片各自保留语义', () {
    final absent = OxChatMessage.fromJson({
      'id': 'old',
      'inputTokens': 0,
      'outputTokens': 0,
    });
    expect(absent.hasInputUsage, isFalse);
    expect(absent.hasOutputUsage, isFalse);
    final reported = OxChatMessage.fromJson({
      ...absent.toJson(),
      'reportedOutput': true,
    });
    expect(reported.hasOutputUsage, isTrue);
    expect(reported.toJson()['reportedOutput'], isTrue);
    expect(
      OxProviderUsage.read({'a': '7', 'b': -1}, input: 'a', output: 'b'),
      isNull,
    );
    final event = OxProviderRegistry.gemini.parseResponseBody(
      jsonEncode([
        {
          'usageMetadata': {
            'promptTokenCount': 11,
            'cachedContentTokenCount': 4,
          },
          'candidates': [
            {
              'content': {
                'parts': [
                  {'text': '答复'},
                ],
              },
            },
          ],
        },
        {
          'usageMetadata': {
            'toolUsePromptTokenCount': 2,
            'thoughtsTokenCount': 3,
            'candidatesTokenCount': 0,
          },
        },
      ]),
    );
    expect(event?.text, '答复');
    expect(event?.usage?.inputTokens, 13);
    expect(event?.usage?.outputTokens, 3);
  });
}
