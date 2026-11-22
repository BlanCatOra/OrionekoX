import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/providers/ox_anthropic_protocol.dart';
import 'package:orionekox/core/services/providers/ox_gemini_protocol.dart';
import 'package:orionekox/core/services/providers/ox_openai_protocol.dart';
import 'package:orionekox/core/services/providers/ox_openai_responses_protocol.dart';
import 'package:orionekox/core/services/providers/ox_provider_protocol.dart';
import 'package:orionekox/core/services/providers/ox_provider_registry.dart';

void main() {
  const openai = OxOpenAiProtocol();
  const responses = OxOpenAiResponsesProtocol();
  const anthropic = OxAnthropicProtocol();
  const gemini = OxGeminiProtocol();

  group('端点拼接', () {
    test('补 /chat/completions', () {
      expect(
        openai.chatUrl('https://api.example.com/v1'),
        'https://api.example.com/v1/chat/completions',
      );
    });

    test('已含端点时不重复拼', () {
      expect(
        openai.chatUrl('https://api.example.com/v1/chat/completions'),
        'https://api.example.com/v1/chat/completions',
      );
    });

    test('去掉尾部斜杠', () {
      expect(
        openai.chatUrl('https://api.example.com/v1///'),
        'https://api.example.com/v1/chat/completions',
      );
    });

    test('四类协议生成各自真实路径', () {
      expect(
        responses.chatUrl('https://api.example.com/v1/'),
        'https://api.example.com/v1/responses',
      );
      expect(
        anthropic.chatUrl('https://api.example.com/v1/'),
        'https://api.example.com/v1/messages',
      );
      expect(
        gemini.chatUrlFor('https://api.example.com/v1beta/', 'gemini-2.5-pro'),
        'https://api.example.com/v1beta/models/gemini-2.5-pro:streamGenerateContent?alt=sse',
      );
      expect(
        gemini.chatUrlFor(
          'https://api.example.com/v1beta',
          'models/gemini-2.5-flash',
        ),
        'https://api.example.com/v1beta/models/gemini-2.5-flash:streamGenerateContent?alt=sse',
      );
    });
  });

  group('请求体', () {
    test('基础字段', () {
      final body = openai.buildRequestBody(
        model: 'm1',
        messages: <Map<String, dynamic>>[
          <String, dynamic>{'role': 'user', 'content': 'hi'},
        ],
      );
      expect(body['model'], 'm1');
      expect(body['stream'], isTrue);
      expect((body['messages'] as List).length, 1);
      expect(body.containsKey('tools'), isFalse);
    });

    test('有工具时带 tools 与 tool_choice', () {
      final body = openai.buildRequestBody(
        model: 'm1',
        messages: const <Map<String, dynamic>>[],
        tools: <Map<String, dynamic>>[
          <String, dynamic>{
            'type': 'function',
            'function': <String, dynamic>{'name': 'read_file'},
          },
        ],
      );
      expect((body['tools'] as List).length, 1);
      expect(body['tool_choice'], 'auto');
    });

    test('采样参数按需带上', () {
      final body = openai.buildRequestBody(
        model: 'm1',
        messages: const <Map<String, dynamic>>[],
        temperature: 0.3,
        maxTokens: 2048,
      );
      expect(body['temperature'], 0.3);
      expect(body['max_tokens'], 2048);
    });

    test('未给采样参数时不写入', () {
      final body = openai.buildRequestBody(
        model: 'm1',
        messages: const <Map<String, dynamic>>[],
      );
      expect(body.containsKey('temperature'), isFalse);
      expect(body.containsKey('max_tokens'), isFalse);
    });

    test('系统提示词与工具格式按协议转换', () {
      final msgs = <Map<String, dynamic>>[
        <String, dynamic>{'role': 'system', 'content': 'follow spec'},
        <String, dynamic>{'role': 'user', 'content': 'hello'},
      ];
      final tools = <Map<String, dynamic>>[
        <String, dynamic>{
          'type': 'function',
          'function': <String, dynamic>{
            'name': 'lookup',
            'description': 'search item',
            'parameters': <String, dynamic>{'type': 'object'},
          },
        },
      ];

      final rBody = responses.buildRequestBody(
        model: 'gpt-4.1',
        messages: msgs,
        tools: tools,
      );
      expect(rBody['instructions'], 'follow spec');
      expect((rBody['input'] as List).length, 1);
      final rTool = (rBody['tools'] as List).single as Map<String, dynamic>;
      expect(rTool['name'], 'lookup');
      expect(rTool.containsKey('function'), isFalse);

      final aBody = anthropic.buildRequestBody(
        model: 'claude-3-7-sonnet',
        messages: msgs,
        tools: tools,
      );
      expect(aBody['system'], 'follow spec');
      expect(aBody['max_tokens'], greaterThan(0));
      expect((aBody['messages'] as List).length, 1);
      final aTool = (aBody['tools'] as List).single as Map<String, dynamic>;
      expect(aTool['input_schema'], <String, dynamic>{'type': 'object'});

      final gBody = gemini.buildRequestBody(
        model: 'gemini-2.5-flash',
        messages: msgs,
        tools: tools,
      );
      expect(gBody.containsKey('model'), isFalse);
      expect(gBody.containsKey('systemInstruction'), isTrue);
      expect((gBody['contents'] as List).length, 1);
      final gTools = (gBody['tools'] as List).single as Map<String, dynamic>;
      expect(gTools['functionDeclarations'], isA<List<dynamic>>());
    });
  });

  group('流式正文解析', () {
    test('delta.content', () {
      const line = '{"choices":[{"delta":{"content":"你好"}}]}';
      expect(openai.parseStreamLine(line), '你好');
    });

    test('[DONE] 返回空串', () {
      expect(openai.parseStreamLine('[DONE]'), '');
    });

    test('空行与非法 JSON 返回空串', () {
      expect(openai.parseStreamLine(''), '');
      expect(openai.parseStreamLine('   '), '');
      expect(openai.parseStreamLine('{坏 JSON'), '');
    });

    test('无 choices 返回空串', () {
      expect(openai.parseStreamLine('{"id":"x"}'), '');
      expect(openai.parseStreamLine('{"choices":[]}'), '');
    });

    test('非流式 message.content 也能解析', () {
      const line = '{"choices":[{"message":{"content":"完整回复"}}]}';
      expect(openai.parseStreamLine(line), '完整回复');
    });

    test('各协议流式正文与思考增量分离', () {
      expect(
        responses.parseStreamLine(
          '{"type":"response.output_text.delta","delta":"resp-text"}',
        ),
        'resp-text',
      );
      expect(
        responses
            .parseStreamEvent(
              '{"type":"response.reasoning_summary_text.delta","delta":"resp-think"}',
            )
            ?.thinking,
        'resp-think',
      );
      expect(
        anthropic.parseStreamLine(
          '{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"ant-text"}}',
        ),
        'ant-text',
      );
      expect(
        anthropic
            .parseStreamEvent(
              '{"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"ant-think"}}',
            )
            ?.thinking,
        'ant-think',
      );
      expect(
        gemini.parseStreamLine(
          '{"candidates":[{"content":{"parts":[{"text":"gem-text"}]}}]}',
        ),
        'gem-text',
      );
      final gemThought = gemini.parseStreamEvent(
        '{"candidates":[{"content":{"parts":[{"thought":true,"text":"gem-think"}]}}]}',
      );
      expect(gemThought?.thinking, 'gem-think');
      expect(gemThought?.text, isEmpty);
    });
  });

  group('流式工具调用解析', () {
    test('delta.tool_calls', () {
      final line = jsonEncode(<String, dynamic>{
        'choices': <Map<String, dynamic>>[
          <String, dynamic>{
            'delta': <String, dynamic>{
              'tool_calls': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'call_1',
                  'function': <String, dynamic>{
                    'name': 'read_file',
                    'arguments': '{"path":"a.md"}',
                  },
                },
              ],
            },
          },
        ],
      });
      final calls = openai.parseStreamToolCalls(line);
      expect(calls.length, 1);
      expect(calls.first.id, 'call_1');
      expect(calls.first.name, 'read_file');
      expect(calls.first.arguments, '{"path":"a.md"}');
    });

    test('缺 arguments 时补 {}', () {
      final line = jsonEncode(<String, dynamic>{
        'choices': <Map<String, dynamic>>[
          <String, dynamic>{
            'delta': <String, dynamic>{
              'tool_calls': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'c1',
                  'function': <String, dynamic>{'name': 'noop'},
                },
              ],
            },
          },
        ],
      });
      expect(openai.parseStreamToolCalls(line).first.arguments, '{}');
    });

    test('缺 name 的调用被丢弃', () {
      final line = jsonEncode(<String, dynamic>{
        'choices': <Map<String, dynamic>>[
          <String, dynamic>{
            'delta': <String, dynamic>{
              'tool_calls': <Map<String, dynamic>>[
                <String, dynamic>{'id': 'c1', 'function': <String, dynamic>{}},
              ],
            },
          },
        ],
      });
      expect(openai.parseStreamToolCalls(line), isEmpty);
    });

    test('无工具调用时返回空列表', () {
      expect(
        openai.parseStreamToolCalls('{"choices":[{"delta":{"content":"x"}}]}'),
        isEmpty,
      );
      expect(openai.parseStreamToolCalls('[DONE]'), isEmpty);
    });
  });

  group('鉴权头', () {
    test('Bearer', () {
      final h = openai.buildAuthHeaders(apiKey: 'synth-token-1');
      expect(h['Authorization'], 'Bearer synth-token-1');
    });

    test('Anthropic 与 Gemini 默认协议鉴权头及自定义覆盖', () {
      final antHeaders = anthropic.buildAuthHeaders(apiKey: 'synth-ant-token');
      expect(antHeaders['x-api-key'], 'synth-ant-token');
      expect(antHeaders['anthropic-version'], '2023-06-01');
      expect(antHeaders.containsKey('Authorization'), isFalse);

      final gemHeaders = gemini.buildAuthHeaders(apiKey: 'synth-gem-token');
      expect(gemHeaders['x-goog-api-key'], 'synth-gem-token');

      final customHeaders = responses.buildAuthHeaders(
        apiKey: 'synth-k',
        authTypeOverride: 'custom',
        customHeaders: <String, String>{'X-Gateway-Token': 'tok:{key}'},
      );
      expect(customHeaders['X-Gateway-Token'], 'tok:synth-k');
      expect(customHeaders.containsKey('Authorization'), isFalse);
    });
  });

  group('鉴权方式枚举', () {
    test('三种方式与回退', () {
      expect(OxProviderAuthType.fromKey('bearer'), OxProviderAuthType.bearer);
      expect(OxProviderAuthType.fromKey('header'), OxProviderAuthType.header);
      expect(OxProviderAuthType.fromKey('query'), OxProviderAuthType.query);
      expect(OxProviderAuthType.fromKey('custom'), OxProviderAuthType.custom);
      expect(OxProviderAuthType.fromKey('none'), OxProviderAuthType.none);
      expect(OxProviderAuthType.fromKey('乱写'), OxProviderAuthType.bearer);
    });
  });

  group('结果模型', () {
    test('toolOnly 判定', () {
      const onlyTool = OxProviderChatResult(
        toolCalls: <OxProviderToolCall>[
          OxProviderToolCall(id: 'c1', name: 'x'),
        ],
      );
      expect(onlyTool.toolOnly, isTrue);
      const withText = OxProviderChatResult(content: 'hi');
      expect(withText.toolOnly, isFalse);
    });
  });

  group('注册表与配置模型持久化', () {
    test('预设按真实协议路由、自定义默认 OpenAI、显式协议持久化往返', () {
      expect(OxProviderRegistry.resolve('openai').id, 'openai');
      expect(
        OxProviderRegistry.resolve('openai-responses').id,
        'openai-responses',
      );
      expect(OxProviderRegistry.resolve('claude').id, 'anthropic');
      expect(OxProviderRegistry.resolve('anthropic').id, 'anthropic');
      expect(OxProviderRegistry.resolve('gemini').id, 'gemini');
      expect(OxProviderRegistry.resolve('unknown-style').id, 'openai');

      const presetAnthropic = OxProviderConfig(
        id: 'anthropic',
        name: 'Anthropic',
        endpoint: 'https://api.example.com/v1',
        models: <String>['claude-model'],
        selectedModel: 'claude-model',
      );
      expect(presetAnthropic.protocol, 'anthropic');
      expect(presetAnthropic.toJson()['protocol'], 'anthropic');

      const customDefault = OxProviderConfig(
        id: 'custom_node',
        name: 'Custom',
        endpoint: 'http://127.0.0.1:8080/v1',
        models: <String>['local-m'],
        selectedModel: 'local-m',
        isCustom: true,
      );
      expect(customDefault.protocol, 'openai');
      expect(customDefault.toJson()['protocol'], 'openai');

      const customExplicit = OxProviderConfig(
        id: 'custom_responses',
        name: 'Custom Responses',
        endpoint: 'http://127.0.0.1:8080/v1',
        models: <String>['resp-m'],
        selectedModel: 'resp-m',
        isCustom: true,
        protocol: 'openai-responses',
      );
      final restored = OxProviderConfig.fromJson(customExplicit.toJson());
      expect(restored.protocol, 'openai-responses');
      expect(restored.isCustom, isTrue);
    });
  });

  group('上游真实参数兼容性守卫与预设校验', () {
    test('OpenAI o4-mini 推理模型使用 max_completion_tokens 并省略不兼容采样项', () {
      final body = openai.buildRequestBody(
        model: 'o4-mini',
        messages: const <Map<String, dynamic>>[
          <String, dynamic>{'role': 'user', 'content': 'prove it'},
        ],
        temperature: 0.7,
        maxTokens: 4096,
        options: const OxProviderRequestOptions(
          topP: 0.9,
          topK: 40,
          presencePenalty: 0.2,
          frequencyPenalty: 0.2,
          reasoningEffort: 'high',
        ),
      );
      expect(body['max_completion_tokens'], 4096);
      expect(body.containsKey('max_tokens'), isFalse);
      expect(body.containsKey('temperature'), isFalse);
      expect(body.containsKey('top_p'), isFalse);
      expect(body.containsKey('top_k'), isFalse);
      expect(body.containsKey('presence_penalty'), isFalse);
      expect(body.containsKey('frequency_penalty'), isFalse);
      expect(body['reasoning_effort'], 'high');

      final gpt6 = openai.buildRequestBody(
        model: 'gpt-6.2-astra',
        messages: const <Map<String, dynamic>>[
          <String, dynamic>{'role': 'user', 'content': 'analyze'},
        ],
        temperature: 0.7,
        maxTokens: 8192,
        options: const OxProviderRequestOptions(
          topP: 0.9,
          reasoningEffort: 'medium',
        ),
      );
      expect(gpt6['max_completion_tokens'], 8192);
      expect(gpt6.containsKey('max_tokens'), isFalse);
      expect(gpt6.containsKey('temperature'), isFalse);
      expect(gpt6.containsKey('top_p'), isFalse);
      expect(gpt6['reasoning_effort'], 'medium');
    });

    test('OpenAI gpt-4.1 标准模型不发送 reasoning_effort 与 top_k', () {
      final chatBody = openai.buildRequestBody(
        model: 'gpt-4.1',
        messages: const <Map<String, dynamic>>[
          <String, dynamic>{'role': 'user', 'content': 'hello'},
        ],
        temperature: 0.5,
        maxTokens: 2048,
        options: const OxProviderRequestOptions(
          topK: 20,
          reasoningEffort: 'medium',
        ),
      );
      expect(chatBody['max_tokens'], 2048);
      expect(chatBody['temperature'], 0.5);
      expect(chatBody.containsKey('top_k'), isFalse);
      expect(chatBody.containsKey('reasoning_effort'), isFalse);

      final respBody = responses.buildRequestBody(
        model: 'gpt-4.1',
        messages: const <Map<String, dynamic>>[
          <String, dynamic>{'role': 'user', 'content': 'hello'},
        ],
        options: const OxProviderRequestOptions(reasoningEffort: 'medium'),
      );
      expect(respBody.containsKey('reasoning'), isFalse);
    });

    test('Anthropic Claude 4+ 启用 thinking 时省略 temperature/top_k，关闭时保持 temperature 与 top_p 互斥', () {
      final thinkingBody = anthropic.buildRequestBody(
        model: 'claude-sonnet-4-6',
        messages: const <Map<String, dynamic>>[
          <String, dynamic>{'role': 'user', 'content': 'think'},
        ],
        temperature: 0.7,
        options: const OxProviderRequestOptions(
          topP: 0.9,
          topK: 32,
          reasoningEffort: 'medium',
        ),
      );
      expect(thinkingBody['thinking'], <String, dynamic>{
        'type': 'enabled',
        'budget_tokens': 4096,
      });
      expect(thinkingBody.containsKey('temperature'), isFalse);
      expect(thinkingBody.containsKey('top_p'), isFalse);
      expect(thinkingBody.containsKey('top_k'), isFalse);

      final regularBody = anthropic.buildRequestBody(
        model: 'claude-sonnet-4-6',
        messages: const <Map<String, dynamic>>[
          <String, dynamic>{'role': 'user', 'content': 'plain'},
        ],
        temperature: 0.6,
        options: const OxProviderRequestOptions(topP: 0.9),
      );
      expect(regularBody['temperature'], 0.6);
      expect(regularBody.containsKey('top_p'), isFalse);

      final claude5 = anthropic.buildRequestBody(
        model: 'claude-sonnet-5-5',
        messages: const <Map<String, dynamic>>[
          <String, dynamic>{'role': 'user', 'content': 'plain'},
        ],
        temperature: 0.6,
        options: const OxProviderRequestOptions(
          topP: 0.9,
          topK: 20,
          reasoningEffort: 'high',
        ),
      );
      expect(claude5['output_config'], <String, dynamic>{'effort': 'high'});
      expect(claude5.containsKey('thinking'), isFalse);
      expect(claude5.containsKey('temperature'), isFalse);
      expect(claude5.containsKey('top_p'), isFalse);
      expect(claude5.containsKey('top_k'), isFalse);

      final claudeFable = anthropic.buildRequestBody(
        model: 'claude-fable-5-2',
        messages: const <Map<String, dynamic>>[
          <String, dynamic>{'role': 'user', 'content': 'plain'},
        ],
        temperature: 0.6,
        options: const OxProviderRequestOptions(topP: 0.9),
      );
      expect(claudeFable.containsKey('temperature'), isFalse);
      expect(claudeFable.containsKey('top_p'), isFalse);
    });

    test('Gemini 2.5 使用整数 thinkingBudget，Gemini 3+ / 4+ 使用分档 thinkingLevel', () {
      final g25 = gemini.buildRequestBody(
        model: 'gemini-2.5-flash',
        messages: const <Map<String, dynamic>>[
          <String, dynamic>{'role': 'user', 'content': 'hi'},
        ],
        options: const OxProviderRequestOptions(reasoningEffort: 'medium'),
      );
      final g25Think =
          (g25['generationConfig'] as Map)['thinkingConfig'] as Map;
      expect(g25Think['thinkingBudget'], 8192);
      expect(g25Think.containsKey('thinkingLevel'), isFalse);

      final g3 = gemini.buildRequestBody(
        model: 'gemini-3.8-flash',
        messages: const <Map<String, dynamic>>[
          <String, dynamic>{'role': 'user', 'content': 'hi'},
        ],
        options: const OxProviderRequestOptions(reasoningBudget: 4096),
      );
      final g3Think = (g3['generationConfig'] as Map)['thinkingConfig'] as Map;
      expect(g3Think['thinkingLevel'], 'medium');
      expect(g3Think.containsKey('thinkingBudget'), isFalse);

      final g4 = gemini.buildRequestBody(
        model: 'gemini-4-neon',
        messages: const <Map<String, dynamic>>[
          <String, dynamic>{'role': 'user', 'content': 'hi'},
        ],
        options: const OxProviderRequestOptions(reasoningEffort: 'high'),
      );
      final g4Think = (g4['generationConfig'] as Map)['thinkingConfig'] as Map;
      expect(g4Think['thinkingLevel'], 'high');
      expect(g4Think.containsKey('thinkingBudget'), isFalse);
    });

    test('内置预设 Provider 具备真实官方 Base URL、2026 现役模型 ID 且默认思考强度为 auto', () {
      final store = OxAppProviders();
      addTearDown(store.dispose);
      final byId = <String, OxProviderConfig>{
        for (final p in store.providers) p.id: p,
      };
      expect(byId['openai_compatible']!.endpoint, 'https://api.openai.com/v1');
      expect(byId['openai_compatible']!.selectedModel, 'gpt-6.2-sol');
      expect(byId['openai_compatible']!.thinkingLevel, 'auto');
      expect(byId['openai_responses']!.selectedModel, 'gpt-6.2-astra');
      expect(byId['anthropic']!.endpoint, 'https://api.anthropic.com/v1');
      expect(byId['anthropic']!.selectedModel, 'claude-sonnet-5-5');
      expect(
        byId['gemini']!.endpoint,
        'https://generativelanguage.googleapis.com/v1beta',
      );
      expect(byId['gemini']!.selectedModel, 'gemini-4-neon');
      expect(byId['deepseek']!.endpoint, 'https://api.deepseek.com/v1');
      expect(byId['deepseek']!.selectedModel, 'deepseek-flash');
      expect(byId['openrouter']!.endpoint, 'https://openrouter.ai/api/v1');
      expect(byId['openrouter']!.selectedModel, 'openai/gpt-6.2-sol');
      expect(byId['ollama_local']!.endpoint, 'http://127.0.0.1:11434/v1');
      expect(byId['ollama_local']!.selectedModel, 'qwen3-coder:30b');
    });
  });
}
