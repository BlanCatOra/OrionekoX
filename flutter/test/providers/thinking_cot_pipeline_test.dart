import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_chat_stream_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/providers/ox_anthropic_protocol.dart';
import 'package:orionekox/core/services/providers/ox_gemini_protocol.dart';
import 'package:orionekox/core/services/providers/ox_openai_protocol.dart';
import 'package:orionekox/core/services/providers/ox_openai_responses_protocol.dart';
import 'package:orionekox/core/services/providers/ox_provider_protocol.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

void main() {
  test('modelSettings 默认 auto 不覆盖 Provider 级 reasoningEffort，且支持思考能力透传', () {
    final config = OxProviderConfig(
      id: 'p1',
      name: 'Test',
      endpoint: 'https://api.example.com/v1',
      selectedModel: 'deepseek-reasoner',
      models: const ['deepseek-reasoner'],
      supportsThinking: true,
      reasoningEffort: 'high',
      modelSettings: const {
        'deepseek-reasoner': OxProviderModelSettings(thinkingLevel: 'auto'),
      },
    );

    expect(config.effectiveReasoningEffortFor('deepseek-reasoner'), 'high');
    final options = config.toRequestOptions();
    expect(options.reasoningEffort, 'high');
    expect(options.includeThoughts, isTrue);
  });

  test('Gemini 2.5 与 3+ 在开启思考（含 auto）时始终下发 includeThoughts，并正确映射 max/none', () {
    const gemini = OxGeminiProtocol();

    final g25Auto = gemini.buildRequestBody(
      model: 'gemini-2.5-pro',
      messages: const [
        {'role': 'user', 'content': 'hi'},
      ],
      options: const OxProviderRequestOptions(
        reasoningEffort: 'auto',
        includeThoughts: true,
      ),
    );
    expect(
      (g25Auto['generationConfig'] as Map)['thinkingConfig'],
      {'includeThoughts': true},
    );

    final g25Max = gemini.buildRequestBody(
      model: 'gemini-2.5-pro',
      messages: const [
        {'role': 'user', 'content': 'hi'},
      ],
      options: const OxProviderRequestOptions(
        reasoningEffort: 'max',
        includeThoughts: true,
      ),
    );
    expect(
      (g25Max['generationConfig'] as Map)['thinkingConfig'],
      {'includeThoughts': true, 'thinkingBudget': 24576},
    );

    final g3Auto = gemini.buildRequestBody(
      model: 'gemini-3-pro',
      messages: const [
        {'role': 'user', 'content': 'hi'},
      ],
      options: const OxProviderRequestOptions(
        reasoningEffort: 'auto',
        includeThoughts: true,
      ),
    );
    expect(
      (g3Auto['generationConfig'] as Map)['thinkingConfig'],
      {'includeThoughts': true},
    );
  });

  test('Anthropic 与 OpenAI Responses 正确处理 max/xhigh 与默认 auto 思考摘要', () {
    const anthropic = OxAnthropicProtocol();
    final claudeMax = anthropic.buildRequestBody(
      model: 'claude-3-7-sonnet-20250219',
      messages: const [
        {'role': 'user', 'content': 'hi'},
      ],
      options: const OxProviderRequestOptions(reasoningEffort: 'max'),
    );
    expect(claudeMax['thinking'], {'type': 'enabled', 'budget_tokens': 32768});
    expect(claudeMax['max_tokens'], greaterThan(32768));

    const responses = OxOpenAiResponsesProtocol();
    final o3Auto = responses.buildRequestBody(
      model: 'o3',
      messages: const [
        {'role': 'user', 'content': 'hi'},
      ],
      options: const OxProviderRequestOptions(
        reasoningEffort: 'auto',
        includeThoughts: true,
      ),
    );
    expect(o3Auto['reasoning'], {'summary': 'auto'});
  });

  test('OpenAI 兼容解析 thinking / reasoning_details 并拆分跨分片 <think>...</think> 到 CoT 卡片', () async {
    const openai = OxOpenAiProtocol();
    final direct = openai.parseStreamEvent(
      jsonEncode({
        'choices': [
          {
            'delta': {'thinking': '逐步推导'},
          },
        ],
      }),
    );
    expect(direct?.thinking, '逐步推导');

    final details = OxChatStreamService.parseSseEvent(
      'data: ${jsonEncode({
        'choices': [
          {
            'delta': {
              'reasoning_details': [
                {'type': 'reasoning.text', 'text': '片段A'},
                {'type': 'reasoning.summary', 'summary': '片段B'},
              ],
            },
          },
        ],
      })}',
    );
    expect(details?.thinking, '片段A片段B');

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      await request.drain<void>();
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      final chunks = ['<thi', 'nk>先分析问题\n再得出结论</thi', 'nk>\n\n最终回答在这里。'];
      for (final c in chunks) {
        request.response.write(
          'data: ${jsonEncode({
            'choices': [
              {
                'delta': {'content': c},
              },
            ],
          })}\n\n',
        );
      }
      request.response.write('data: [DONE]\n\n');
      await request.response.close();
    });

    final dir = await Directory.systemTemp.createTemp('ox_think_stream_');
    addTearDown(() => dir.delete(recursive: true));
    final disk = OxPersistenceService(filePath: '${dir.path}/state.json');
    final providers = OxAppProviders(persistence: disk);
    addTearDown(providers.dispose);
    providers.upsertProvider(
      OxProviderConfig(
        id: 'local',
        name: 'Local',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        models: const ['r1'],
        selectedModel: 'r1',
        supportsThinking: true,
      ),
    );
    providers.upsertAgent(
      const OxAgentSummary(id: 'ox', name: 'Ox', providerId: 'local'),
    );
    final chat = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
    addTearDown(chat.dispose);
    chat.createSession('CoT测试', agentId: 'ox');

    expect(await chat.sendMessageWithActiveConfig('测试'), isTrue);
    final deadline = DateTime.now().add(const Duration(seconds: 4));
    while (chat.messages.lastOrNull?.deliveryState != 'sent' &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    final reply = chat.messages.last;
    expect(reply.thinkingText, '先分析问题\n再得出结论');
    expect(reply.text, '最终回答在这里。');
  });
}
