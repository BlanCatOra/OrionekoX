import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/providers/ox_openai_protocol.dart';
import 'package:orionekox/core/services/providers/ox_provider_protocol.dart';
import 'package:orionekox/core/services/tools/ox_skill_read_tool.dart';
import 'package:orionekox/core/services/tools/ox_skill_store.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

import '../data_migration/synthetic_keyed_vault.dart';

/// 记录本地 HttpServer 收到的单次真实 HTTP 请求快照。
class RecordedHttpCall {
  const RecordedHttpCall({
    required this.method,
    required this.uri,
    required this.headers,
    required this.body,
  });

  final String method;
  final Uri uri;
  final Map<String, String> headers;
  final Map<String, dynamic> body;
}

class _RoundSamplingProtocol extends OxOpenAiProtocol {
  @override
  Map<String, dynamic> buildRequestBody({
    required String model,
    required List<Map<String, dynamic>> messages,
    List<Map<String, dynamic>> tools = const [],
    double? temperature,
    int? maxTokens,
    bool stream = true,
    OxProviderRequestOptions? options,
  }) => super.buildRequestBody(
    model: model,
    messages: messages,
    tools: tools,
    temperature: messages.any((m) => m['role'] == 'tool') ? 0.8 : 0.2,
    maxTokens: maxTokens,
    stream: stream,
    options: options,
  );
}

void writeSuccessfulStreamEnd(
  HttpResponse response,
  String protocol, {
  bool usedTool = false,
}) {
  switch (protocol) {
    case 'openai':
      final reason = usedTool ? 'tool_calls' : 'stop';
      response.write('data: {"choices":[{"index":0,"delta":{},"finish_reason":"$reason"}]}\n\ndata: [DONE]\n\n');
    case 'openai-responses':
      response.write(
        'event: response.completed\n'
        'data: {"type":"response.completed","response":{"object":"response","status":"completed"}}\n\n',
      );
    case 'anthropic':
      final reason = usedTool ? 'tool_use' : 'end_turn';
      response.write(
        'event: message_delta\n'
        'data: {"type":"message_delta","delta":{"stop_reason":"$reason","stop_sequence":null},"usage":{"output_tokens":5}}\n\n'
        'event: message_stop\n'
        'data: {"type":"message_stop"}\n\n',
      );
    case 'gemini':
      response.write('data: {"candidates":[{"index":0,"finishReason":"STOP"}]}\n\n');
    default:
      throw ArgumentError.value(protocol);
  }
}

void _writeSkillCall(
  HttpResponse response,
  String protocol,
  String callId,
  Map<String, String> arguments,
) {
  void write(Map<String, Object> event) {
    response.write('data: ${jsonEncode(event)}\n\n');
  }

  switch (protocol) {
    case 'openai':
      write({
        'choices': [
          {
            'delta': {
              'tool_calls': [
                {
                  'index': 0,
                  'id': callId,
                  'type': 'function',
                  'function': {
                    'name': OxSkillReadTool.name,
                    'arguments': jsonEncode(arguments),
                  },
                },
              ],
            },
          },
        ],
      });
    case 'openai-responses':
      write({
        'type': 'response.output_item.done',
        'output_index': 0,
        'item': {
          'id': 'fc_$callId',
          'type': 'function_call',
          'call_id': callId,
          'name': OxSkillReadTool.name,
          'arguments': jsonEncode(arguments),
        },
      });
    case 'anthropic':
      write({
        'type': 'content_block_start',
        'index': 0,
        'content_block': {
          'type': 'tool_use',
          'id': callId,
          'name': OxSkillReadTool.name,
          'input': arguments,
        },
      });
      write({'type': 'content_block_stop', 'index': 0});
  }
}

String _skillOutput(RecordedHttpCall request, String protocol, String callId) {
  final body = request.body;
  if (protocol == 'openai-responses') {
    return (body['input'] as List).whereType<Map>().singleWhere(
      (row) => row['type'] == 'function_call_output' && row['call_id'] == callId,
    )['output'] as String;
  }
  final messages = (body['messages'] as List).whereType<Map>();
  if (protocol == 'anthropic') {
    return messages
        .where((row) => row['role'] == 'user' && row['content'] is List)
        .expand((row) => (row['content'] as List).whereType<Map>())
        .singleWhere(
          (row) => row['type'] == 'tool_result' && row['tool_use_id'] == callId,
        )['content'] as String;
  }
  return messages.singleWhere(
    (row) => row['role'] == 'tool' && row['tool_call_id'] == callId,
  )['content'] as String;
}

void main() {
  Future<
    ({
      Directory dir,
      OxAppProviders providers,
      OxChatRuntimeController runtime,
      HttpServer server,
      List<RecordedHttpCall> recorded,
    })
  >
  setupProtocolHarness({
    required OxProviderConfig Function(int port) buildProvider,
    required Future<void> Function(
      HttpRequest request,
      int requestIndex,
      RecordedHttpCall call,
    )
    onRequest,
    String systemPrompt = 'Follow technical protocol rules.',
    String toolPolicy = 'auto',
  }) async {
    final dir = await Directory.systemTemp.createTemp('provider_proto_e2e_');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final recorded = <RecordedHttpCall>[];
    var index = 0;

    server.listen((request) async {
      index += 1;
      final raw = await utf8.decoder.bind(request).join();
      final decodedBody = raw.trim().isEmpty
          ? <String, dynamic>{}
          : Map<String, dynamic>.from(jsonDecode(raw) as Map);
      final headerMap = <String, String>{};
      request.headers.forEach((name, values) {
        headerMap[name.toLowerCase()] = values.join(', ');
      });
      final call = RecordedHttpCall(
        method: request.method,
        uri: request.uri,
        headers: headerMap,
        body: decodedBody,
      );
      recorded.add(call);
      await onRequest(request, index, call);
    });

    final providers = OxAppProviders(
      persistence: OxPersistenceService(
        filePath: '${dir.path}/state.json',
        vaultClient: SyntheticKeyedVault(),
      ),
    );
    final config = buildProvider(server.port);
    expect(await providers.saveProvider(config), isTrue);
    providers.upsertAgent(
      OxAgentSummary(
        id: 'agent_proto',
        name: 'ProtocolAgent',
        providerId: config.id,
        model: config.selectedModel,
        systemPrompt: systemPrompt,
        toolPolicy: toolPolicy,
      ),
    );

    final runtime = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    )..updateActiveSessionBinding(agentId: 'agent_proto');

    addTearDown(() async {
      runtime.dispose();
      providers.dispose();
      await server.close(force: true);
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    return (
      dir: dir,
      providers: providers,
      runtime: runtime,
      server: server,
      recorded: recorded,
    );
  }

  void registerWorkspaceTool(
    OxAppProviders providers, {
    String name = 'read_entry',
    OxToolPolicy policy = OxToolPolicy.auto,
    required Future<String> Function(Map<String, dynamic> args) handler,
  }) {
    providers.toolRegistry.upsert(
      OxToolSpec(
        name: name,
        description: 'Read structured entry by key',
        source: OxToolSource.builtin,
        policy: policy,
        inputSchema: const <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'key': <String, dynamic>{'type': 'string'},
          },
          'required': <String>['key'],
        },
      ),
    );
    providers.toolExecutor.registerHandler(name, handler);
  }

  void expectParameters(
    OxChatMessage reply,
    String protocol,
    Map<String, dynamic> expected,
  ) {
    expect(reply.firstRequest?.protocol, protocol);
    expect(reply.firstRequest?.fields, expected);
    final restored = OxChatMessage.fromJson(reply.toJson());
    expect(restored.firstRequest?.fields, expected);
  }

  group('sendMessageWithActiveConfig 四类协议真实请求、分片工具续轮与多轮对话', () {
    test('工具续轮改变实际请求参数时详情保留首轮', () async {
      final h = await setupProtocolHarness(
        buildProvider: (port) => OxProviderConfig(
          id: 'round-sampling',
          name: 'Round sampling',
          models: const ['test-model'],
          endpoint: 'http://127.0.0.1:$port/v1',
          selectedModel: 'test-model',
        ),
        onRequest: (request, index, _) async {
          final response = request.response;
          response.headers.contentType = ContentType('text', 'event-stream');
          final delta = index == 1
              ? {
                  'tool_calls': [
                    {
                      'index': 0,
                      'id': 'one',
                      'type': 'function',
                      'function': {'name': 'read_entry', 'arguments': '{"key":"x"}'},
                    },
                  ],
                }
              : {'content': 'done'};
          response.write('data: ${jsonEncode({'choices': [{'index': 0, 'delta': delta}]})}\n\n');
          writeSuccessfulStreamEnd(response, 'openai', usedTool: index == 1);
          await response.close();
        },
      );
      registerWorkspaceTool(h.providers, handler: (_) async => 'x');
      await h.runtime.sendLiveSse(
        endpoint: Uri.parse('http://127.0.0.1:${h.server.port}/v1/chat/completions'),
        headers: const {},
        prompt: 'check',
        model: 'test-model',
        protocol: _RoundSamplingProtocol(),
      );
      expect(h.recorded.map((r) => r.body['temperature']), [0.2, 0.8]);
      expect(h.runtime.messages.last.text, 'done');
      expect(h.runtime.messages.last.firstRequest?.fields['temperature'], 0.2);
    });

    test('OpenAI Chat Completions 断言请求结构、思考、工具分片续轮与高级参数', () async {
      final executed = <String>[];
      final h = await setupProtocolHarness(
        buildProvider: (port) => OxProviderConfig(
          id: 'p_openai',
          name: 'Synthetic OpenAI',
          protocol: 'openai',
          endpoint: 'http://127.0.0.1:$port/v1',
          models: const <String>['synth-gpt-model'],
          selectedModel: 'synth-gpt-model',
          apiKey: 'synth-openai-credential',
          customHeaders: const <String, String>{'X-Client-Tag': 'ox-test'},
          temperature: 0.4,
          topP: 0.9,
          topK: 20,
          maxTokens: 1024,
          presencePenalty: 0.2,
          frequencyPenalty: 0.1,
          seed: 42,
          stop: 'END_A, END_B',
          reasoningEffort: 'high',
          parallelToolCalls: false,
          extraBody: '{"store":false,"messages":"ignored"}',
        ),
        onRequest: (request, index, call) async {
          request.response.headers.contentType = ContentType(
            'text',
            'event-stream',
          );
          if (index == 1) {
            request.response.write(
              'data: ${jsonEncode({
                'choices': [
                  {
                    'delta': {'reasoning_content': 'step-1 '},
                  },
                ],
              })}\n\n',
            );
            request.response.write(
              'data: ${jsonEncode({
                'choices': [
                  {
                    'delta': {
                      'tool_calls': [
                        {
                          'index': 0,
                          'id': 'call_oai_1',
                          'type': 'function',
                          'function': {'name': 'read_entry', 'arguments': '{"ke'},
                        },
                      ],
                    },
                  },
                ],
              })}\n\n',
            );
            request.response.write(
              'data: ${jsonEncode({
                'choices': [
                  {
                    'delta': {
                      'tool_calls': [
                        {
                          'index': 0,
                          'function': {'arguments': 'y":"alpha"}'},
                        },
                      ],
                    },
                  },
                ],
              })}\n\n',
            );
          } else if (index == 2) {
            request.response.write(
              'data: ${jsonEncode({
                'choices': [
                  {
                    'delta': {'content': 'openai-turn-1-done'},
                  },
                ],
              })}\n\n',
            );
          } else {
            request.response.write(
              'data: ${jsonEncode({
                'choices': [
                  {
                    'delta': {'content': 'openai-turn-2-done'},
                  },
                ],
              })}\n\n',
            );
          }
          request.response.write('data: [DONE]\n\n');
          await request.response.close();
        },
      );

      registerWorkspaceTool(
        h.providers,
        handler: (args) async {
          executed.add('read_entry:${args['key']}');
          return 'val-${args['key']}';
        },
      );

      expect(
        await h.runtime.sendMessageWithActiveConfig('check alpha'),
        isTrue,
      );
      expect(executed, <String>['read_entry:alpha']);
      expect(h.recorded, hasLength(2));

      final req1 = h.recorded[0];
      expect(req1.method, 'POST');
      expect(req1.uri.path, '/v1/chat/completions');
      expect(req1.headers['authorization'], 'Bearer synth-openai-credential');
      expect(req1.headers['x-client-tag'], 'ox-test');
      expect(req1.headers['accept'], contains('text/event-stream'));
      expect(req1.body['model'], 'synth-gpt-model');
      expect(req1.body['stream'], isTrue);
      expect(req1.body['temperature'], 0.4);
      expect(req1.body['top_p'], 0.9);
      expect(req1.body['top_k'], 20);
      expect(req1.body['max_tokens'], 1024);
      expect(req1.body['presence_penalty'], 0.2);
      expect(req1.body['frequency_penalty'], 0.1);
      expect(req1.body['seed'], 42);
      expect(req1.body['stop'], <String>['END_A', 'END_B']);
      expect(req1.body['reasoning_effort'], 'high');
      expect(req1.body['parallel_tool_calls'], isFalse);
      expect(req1.body['store'], isFalse);
      expect(req1.body['messages'], isA<List<dynamic>>());

      final req2Msgs = h.recorded[1].body['messages'] as List<dynamic>;
      final toolMsg = req2Msgs.last as Map<String, dynamic>;
      expect(toolMsg['role'], 'tool');
      expect(toolMsg['tool_call_id'], 'call_oai_1');
      expect(toolMsg['content'], 'val-alpha');
      expect(toolMsg.containsKey('is_error'), isFalse);

      final firstReply = h.runtime.messages.last;
      expectParameters(firstReply, 'openai', {
        for (final name in [
          'model', 'temperature', 'top_p', 'top_k', 'max_tokens',
          'presence_penalty', 'frequency_penalty', 'seed', 'reasoning_effort',
        ]) name: req1.body[name],
      });
      expect(firstReply.thinkingText, 'step-1 ');
      expect(firstReply.text, 'openai-turn-1-done');
      expect(firstReply.deliveryState, 'sent');

      expect(await h.runtime.sendMessageWithActiveConfig('follow up'), isTrue);
      expect(h.recorded, hasLength(3));
      final req3Msgs = h.recorded[2].body['messages'] as List<dynamic>;
      expect(
        req3Msgs.any(
          (m) =>
              m is Map &&
              m['role'] == 'assistant' &&
              m['content'] == 'openai-turn-1-done',
        ),
        isTrue,
      );
      expect(h.runtime.messages.last.text, 'openai-turn-2-done');
    });

    test('OpenAI Responses 断言 /responses、instructions、扁平工具、分片与续轮', () async {
      final executed = <String>[];
      final h = await setupProtocolHarness(
        buildProvider: (port) => OxProviderConfig(
          id: 'openai_responses',
          name: 'OpenAI Responses',
          endpoint: 'http://127.0.0.1:$port/v1',
          models: const <String>['synth-responses-model'],
          selectedModel: 'synth-responses-model',
          apiKey: 'synth-responses-credential',
          temperature: 0.5,
          topP: 0.85,
          maxTokens: 2048,
          reasoningEffort: 'medium',
          parallelToolCalls: false,
          extraBody: '{"truncation":"auto","input":"ignored"}',
        ),
        onRequest: (request, index, call) async {
          request.response.headers.contentType = ContentType(
            'text',
            'event-stream',
          );
          if (index == 1) {
            request.response.write(
              'event: response.reasoning_summary_text.delta\n'
              'data: ${jsonEncode({'type': 'response.reasoning_summary_text.delta', 'delta': 'plan-a '})}\n\n',
            );
            request.response.write(
              'data: ${jsonEncode({'type': 'response.reasoning_summary_text.delta', 'delta': 'plan-b'})}\n\n',
            );
            request.response.write(
              'data: ${jsonEncode({
                'type': 'response.output_item.added',
                'output_index': 0,
                'item': {'id': 'fc_001', 'type': 'function_call', 'call_id': 'call_resp_01', 'name': 'read_entry', 'arguments': ''},
              })}\n\n',
            );
            request.response.write(
              'data: ${jsonEncode({'type': 'response.function_call_arguments.delta', 'output_index': 0, 'delta': '{"key":'})}\n\n',
            );
            request.response.write(
              'data: ${jsonEncode({'type': 'response.function_call_arguments.delta', 'output_index': 0, 'delta': '"beta"}'})}\n\n',
            );
            request.response.write(
              'data: ${jsonEncode({
                'type': 'response.output_item.done',
                'output_index': 0,
                'item': {'id': 'fc_001', 'type': 'function_call', 'call_id': 'call_resp_01', 'name': 'read_entry', 'arguments': '{"key":"beta"}'},
              })}\n\n',
            );
          } else if (index == 2) {
            request.response.write(
              'data: ${jsonEncode({'type': 'response.output_text.delta', 'delta': 'responses-'})}\n\n',
            );
            request.response.write(
              'data: ${jsonEncode({'type': 'response.output_text.delta', 'delta': 'complete'})}\n\n',
            );
          } else {
            request.response.write(
              'data: ${jsonEncode({'type': 'response.output_text.delta', 'delta': 'responses-turn-2'})}\n\n',
            );
          }
          writeSuccessfulStreamEnd(request.response, 'openai-responses');
          await request.response.close();
        },
      );

      registerWorkspaceTool(
        h.providers,
        handler: (args) async {
          executed.add('read_entry:${args['key']}');
          return 'out-${args['key']}';
        },
      );

      expect(await h.runtime.sendMessageWithActiveConfig('query beta'), isTrue);
      expect(executed, <String>['read_entry:beta']);
      expect(h.recorded, hasLength(2));

      final req1 = h.recorded[0];
      expect(req1.method, 'POST');
      expect(req1.uri.path, '/v1/responses');
      expect(
        req1.headers['authorization'],
        'Bearer synth-responses-credential',
      );
      expect(req1.body['model'], 'synth-responses-model');
      expect(
        req1.body['instructions'],
        allOf(
          h.providers.composeModularSystemPrompt(
            h.providers.resolveAgent('agent_proto'),
          ),
          contains('Follow technical protocol rules.'),
        ),
      );
      expect(req1.body['max_output_tokens'], 2048);
      expect(req1.body['temperature'], 0.5);
      expect(req1.body['top_p'], 0.85);
      expect(req1.body['parallel_tool_calls'], isFalse);
      expect(req1.body['truncation'], 'auto');
      expect(req1.body['reasoning'], <String, dynamic>{
        'effort': 'medium',
        'summary': 'auto',
      });
      final flatTool = (req1.body['tools'] as List).single as Map;
      expect(flatTool['type'], 'function');
      expect(flatTool['name'], 'read_entry');
      expect(flatTool.containsKey('function'), isFalse);

      final req2Input = h.recorded[1].body['input'] as List<dynamic>;
      final fcItem = req2Input.whereType<Map>().firstWhere(
        (i) => i['type'] == 'function_call',
      );
      expect(fcItem['call_id'], 'call_resp_01');
      expect(fcItem['name'], 'read_entry');
      expect(fcItem['arguments'], '{"key":"beta"}');
      final fcoItem = req2Input.whereType<Map>().firstWhere(
        (i) => i['type'] == 'function_call_output',
      );
      expect(fcoItem['call_id'], 'call_resp_01');
      expect(fcoItem['output'], 'out-beta');

      final reply = h.runtime.messages.last;
      expectParameters(reply, 'openai-responses', {
        for (final name in ['model', 'temperature', 'top_p', 'max_output_tokens'])
          name: req1.body[name],
        'reasoning.effort': req1.body['reasoning']['effort'],
      });
      expect(reply.thinkingText, 'plan-a plan-b');
      expect(reply.text, 'responses-complete');
      expect(reply.toolChain.single.callId, 'call_resp_01');
      expect(reply.toolChain.single.argsSummary, '{"key":"beta"}');

      expect(
        await h.runtime.sendMessageWithActiveConfig('second turn'),
        isTrue,
      );
      expect(h.runtime.messages.last.text, 'responses-turn-2');
    });

    test('Anthropic Messages 预设自动路由、x-api-key、并行 input_json_delta 分片与合并续轮', () async {
      final executed = <String>[];
      final h = await setupProtocolHarness(
        buildProvider: (port) => OxProviderConfig(
          id: 'anthropic',
          name: 'Anthropic Claude',
          endpoint: 'http://127.0.0.1:$port/v1',
          models: const <String>['synth-claude-model'],
          selectedModel: 'synth-claude-model',
          apiKey: 'synth-anthropic-credential',
          temperature: 0.3,
          topK: 15,
          maxTokens: 2048,
          reasoningBudget: 1500,
          stop: 'HALT',
        ),
        onRequest: (request, index, call) async {
          request.response.headers.contentType = ContentType(
            'text',
            'event-stream',
          );
          if (index == 1) {
            request.response.write(
              'event: content_block_start\n'
              'data: ${jsonEncode({
                'type': 'content_block_start',
                'index': 0,
                'content_block': {'type': 'thinking', 'thinking': ''},
              })}\n\n',
            );
            request.response.write(
              'data: ${jsonEncode({
                'type': 'content_block_delta',
                'index': 0,
                'delta': {'type': 'thinking_delta', 'thinking': 'claude-thought'},
              })}\n\n',
            );
            request.response.write(
              'data: ${jsonEncode({
                'type': 'content_block_start',
                'index': 1,
                'content_block': {'type': 'tool_use', 'id': 'toolu_01', 'name': 'read_entry', 'input': <String, dynamic>{}},
              })}\n\n',
            );
            request.response.write(
              'data: ${jsonEncode({
                'type': 'content_block_start',
                'index': 2,
                'content_block': {'type': 'tool_use', 'id': 'toolu_02', 'name': 'read_entry', 'input': <String, dynamic>{}},
              })}\n\n',
            );
            request.response.write(
              'data: ${jsonEncode({
                'type': 'content_block_delta',
                'index': 1,
                'delta': {'type': 'input_json_delta', 'partial_json': '{"key":'},
              })}\n\n',
            );
            request.response.write(
              'data: ${jsonEncode({
                'type': 'content_block_delta',
                'index': 2,
                'delta': {'type': 'input_json_delta', 'partial_json': '{"key":"k2"}'},
              })}\n\n',
            );
            request.response.write(
              'data: ${jsonEncode({
                'type': 'content_block_delta',
                'index': 1,
                'delta': {'type': 'input_json_delta', 'partial_json': '"k1"}'},
              })}\n\n',
            );
          } else if (index == 2) {
            request.response.write(
              'data: ${jsonEncode({
                'type': 'content_block_delta',
                'index': 0,
                'delta': {'type': 'text_delta', 'text': 'claude-final'},
              })}\n\n',
            );
          } else {
            request.response.write(
              'data: ${jsonEncode({
                'type': 'content_block_delta',
                'index': 0,
                'delta': {'type': 'text_delta', 'text': 'claude-followup'},
              })}\n\n',
            );
          }
          writeSuccessfulStreamEnd(request.response, 'anthropic', usedTool: index == 1);
          await request.response.close();
        },
      );

      registerWorkspaceTool(
        h.providers,
        handler: (args) async {
          executed.add('read_entry:${args['key']}');
          return 'res-${args['key']}';
        },
      );

      expect(await h.runtime.sendMessageWithActiveConfig('read k1 k2'), isTrue);
      expect(executed, <String>['read_entry:k1', 'read_entry:k2']);
      expect(h.recorded, hasLength(2));

      final req1 = h.recorded[0];
      expect(req1.method, 'POST');
      expect(req1.uri.path, '/v1/messages');
      expect(req1.headers['x-api-key'], 'synth-anthropic-credential');
      expect(req1.headers['anthropic-version'], '2023-06-01');
      expect(req1.headers.containsKey('authorization'), isFalse);
      expect(
        req1.body['system'],
        allOf(
          h.providers.composeModularSystemPrompt(
            h.providers.resolveAgent('agent_proto'),
          ),
          contains('Follow technical protocol rules.'),
        ),
      );
      expect(req1.body['max_tokens'], greaterThan(1500));
      expect(req1.body['thinking'], <String, dynamic>{
        'type': 'enabled',
        'budget_tokens': 1500,
      });
      // Anthropic 启用 extended thinking 时上游禁止同时传 temperature 与 top_k。
      expect(req1.body.containsKey('temperature'), isFalse);
      expect(req1.body.containsKey('top_k'), isFalse);
      expect(req1.body['stop_sequences'], <String>['HALT']);
      final antTool = (req1.body['tools'] as List).single as Map;
      expect(antTool['name'], 'read_entry');
      expect(antTool['input_schema'], isA<Map<dynamic, dynamic>>());

      final req2Msgs = h.recorded[1].body['messages'] as List<dynamic>;
      expect(
        req2Msgs,
        hasLength(3),
        reason: '并行工具结果必须合并进单条 user 消息的 content 数组中',
      );
      final assistantBlocks = (req2Msgs[1] as Map)['content'] as List<dynamic>;
      expect(assistantBlocks, hasLength(2));
      expect((assistantBlocks[0] as Map)['type'], 'tool_use');
      expect((assistantBlocks[0] as Map)['id'], 'toolu_01');
      expect((assistantBlocks[0] as Map)['input'], <String, dynamic>{
        'key': 'k1',
      });

      final userResultMsg = req2Msgs[2] as Map<String, dynamic>;
      expect(userResultMsg['role'], 'user');
      final resultBlocks = userResultMsg['content'] as List<dynamic>;
      expect(resultBlocks, hasLength(2));
      expect((resultBlocks[0] as Map)['type'], 'tool_result');
      expect((resultBlocks[0] as Map)['tool_use_id'], 'toolu_01');
      expect((resultBlocks[0] as Map)['content'], 'res-k1');
      expect((resultBlocks[1] as Map)['tool_use_id'], 'toolu_02');
      expect((resultBlocks[1] as Map)['content'], 'res-k2');

      final reply = h.runtime.messages.last;
      expectParameters(reply, 'anthropic', {
        'model': req1.body['model'],
        'max_tokens': req1.body['max_tokens'],
        if (req1.body.containsKey('top_p')) 'top_p': req1.body['top_p'],
        'thinking.type': req1.body['thinking']['type'],
        'thinking.budget_tokens': req1.body['thinking']['budget_tokens'],
      });
      expect(reply.thinkingText, 'claude-thought');
      expect(reply.text, 'claude-final');

      expect(await h.runtime.sendMessageWithActiveConfig('continue'), isTrue);
      expect(h.runtime.messages.last.text, 'claude-followup');
    });

    for (final protocol in ['openai', 'openai-responses', 'anthropic']) {
      test('$protocol 按需列出、读取技能并停止重发已撤回的正文', () async {
        const skill = OxSkillEntry(
          name: 'map-index',
          source: OxSkillSource.user,
          description: '按架号整理地图。',
          version: '1.4.2',
          body: '地图补订记录使用手写朱印。',
        );
        const disabled = OxSkillEntry(
          name: 'retired-index',
          source: OxSkillSource.local,
          body: '封存的馆藏编目指令。',
          enabled: false,
        );
        const prefix = '依据目录核对图册。';
        const finalText = '技能已核对。';
        const timeout = Duration(seconds: 8);
        final bodyReceived = Completer<void>();
        final released = Completer<void>();
        addTearDown(() {
          if (!released.isCompleted) released.complete();
        });
        final h = await setupProtocolHarness(
          buildProvider: (port) => OxProviderConfig(
            id: 'skill-api',
            name: '目录接口',
            endpoint: 'http://127.0.0.1:$port/v1',
            protocol: protocol,
            authType: 'none',
            models: const ['catalogue-model'],
            selectedModel: 'catalogue-model',
          ),
          systemPrompt: prefix,
          onRequest: (request, index, _) async {
            request.response.headers.contentType = ContentType(
              'text',
              'event-stream',
              charset: 'utf-8',
            );
            if (index == 3) {
              bodyReceived.complete();
              await released.future;
            }
            final call = switch (index) {
              1 => (id: 'list-skills', args: const {'action': 'list'}),
              2 || 3 => (
                id: 'read-skill-$index',
                args: {'action': 'read', 'name': skill.name},
              ),
              _ => null,
            };
            if (call != null) {
              _writeSkillCall(request.response, protocol, call.id, call.args);
            } else {
              final event = switch (protocol) {
                'openai-responses' => {
                  'type': 'response.output_text.delta',
                  'delta': finalText,
                },
                'anthropic' => {
                  'type': 'content_block_delta',
                  'index': 0,
                  'delta': {'type': 'text_delta', 'text': finalText},
                },
                _ => {
                  'choices': [
                    {'delta': {'content': finalText}},
                  ],
                },
              };
              request.response.write('data: ${jsonEncode(event)}\n\n');
            }
            writeSuccessfulStreamEnd(
              request.response,
              protocol,
              usedTool: call != null,
            );
            await request.response.close();
          },
        );
        h.providers.ensureBuiltinTools();
        await h.providers.replaceSkill(null, skill);
        await h.providers.replaceSkill(null, disabled);

        final send = h.runtime.sendMessageWithActiveConfig('先查看技能目录。');
        await bodyReceived.future.timeout(timeout);
        await h.providers.replaceSkill(
          skill,
          protocol == 'anthropic' ? null : skill.copyWith(enabled: false),
        );
        released.complete();
        expect(await send.timeout(timeout), isTrue);
        expect(h.recorded, hasLength(4));
        final [first, listed, read, revoked] = h.recorded;
        expect(jsonEncode(first.body['tools']), contains(OxSkillReadTool.name));
        expect(jsonEncode(first.body), contains(prefix));
        expect(jsonEncode(first.body), isNot(contains(skill.name)));
        expect(jsonEncode(first.body), isNot(contains(skill.body)));
        expect(jsonEncode(listed.body), isNot(contains(skill.body)));
        expect(jsonDecode(_skillOutput(listed, protocol, 'list-skills')), {
          'skills': [
            {
              'name': skill.name,
              'description': skill.description,
              'version': skill.version,
            },
          ],
        });
        expect(jsonDecode(_skillOutput(read, protocol, 'read-skill-2')), {
          'name': skill.name,
          'version': skill.version,
          'body': skill.body,
        });
        expect(
          _skillOutput(revoked, protocol, 'read-skill-3'),
          contains('不存在、未启用或没有正文'),
        );
        expect(
          _skillOutput(revoked, protocol, 'read-skill-2'),
          contains('读取授权已变更'),
        );
        expect(jsonEncode(revoked.body), isNot(contains(skill.body)));
        final reply = h.runtime.messages.last;
        expect(reply.text, finalText);
        expect(reply.toolChain.map((trace) => trace.success), [true, true, false]);
        expect(jsonEncode(reply.toJson()), isNot(contains(skill.body)));
      });
    }

    test('Gemini GenerateContent 断言路径模型、header/query 鉴权、thought 分离与 functionResponse 续轮', () async {
      final executed = <String>[];
      final h = await setupProtocolHarness(
        buildProvider: (port) => OxProviderConfig(
          id: 'gemini',
          name: 'Google Gemini',
          endpoint: 'http://127.0.0.1:$port/v1beta',
          models: const <String>['gemini-2.5-flash'],
          selectedModel: 'gemini-2.5-flash',
          apiKey: 'synth-gemini-credential',
          temperature: 0.6,
          topP: 0.95,
          topK: 32,
          maxTokens: 1536,
          reasoningBudget: 2048,
          stop: 'STOP_SEQ',
        ),
        onRequest: (request, index, call) async {
          request.response.headers.contentType = ContentType(
            'text',
            'event-stream',
          );
          if (index == 1) {
            request.response.write(
              'data: ${jsonEncode({
                'candidates': [
                  {
                    'content': {
                      'role': 'model',
                      'parts': [
                        {'thought': true, 'text': 'gemini-reasoning'},
                      ],
                    },
                  },
                ],
              })}\n\n',
            );
            request.response.write(
              'data: ${jsonEncode({
                'candidates': [
                  {
                    'content': {
                      'role': 'model',
                      'parts': [
                        {
                          'functionCall': {
                            'id': 'gem_call_1',
                            'name': 'read_entry',
                            'args': {'key': 'gamma'},
                          },
                        },
                        {
                          'functionCall': {
                            'name': 'read_entry',
                            'args': {'key': 'delta'},
                          },
                        },
                      ],
                    },
                  },
                ],
              })}\n\n',
            );
          } else if (index == 2) {
            request.response.write(
              'data: ${jsonEncode({
                'candidates': [
                  {
                    'content': {
                      'role': 'model',
                      'parts': [
                        {'text': 'gemini-answer-1'},
                      ],
                    },
                  },
                ],
              })}\n\n',
            );
          } else {
            request.response.write(
              'data: ${jsonEncode({
                'candidates': [
                  {
                    'content': {
                      'role': 'model',
                      'parts': [
                        {'text': 'gemini-query-auth-ok'},
                      ],
                    },
                  },
                ],
              })}\n\n',
            );
          }
          writeSuccessfulStreamEnd(request.response, 'gemini');
          await request.response.close();
        },
      );

      registerWorkspaceTool(
        h.providers,
        handler: (args) async {
          executed.add('read_entry:${args['key']}');
          return 'gem-${args['key']}';
        },
      );

      expect(await h.runtime.sendMessageWithActiveConfig('run gemini'), isTrue);
      expect(executed, <String>['read_entry:gamma', 'read_entry:delta']);
      expect(h.recorded, hasLength(2));

      final req1 = h.recorded[0];
      expect(req1.method, 'POST');
      expect(
        req1.uri.path,
        '/v1beta/models/gemini-2.5-flash:streamGenerateContent',
      );
      expect(req1.uri.queryParameters['alt'], 'sse');
      expect(req1.headers['x-goog-api-key'], 'synth-gemini-credential');
      expect(req1.body.containsKey('model'), isFalse);
      expect(req1.body.containsKey('stream'), isFalse);
      expect(
        ((req1.body['systemInstruction'] as Map)['parts'] as List)
            .first['text'],
        allOf(
          h.providers.composeModularSystemPrompt(
            h.providers.resolveAgent('agent_proto'),
          ),
          contains('Follow technical protocol rules.'),
        ),
      );
      final genCfg = req1.body['generationConfig'] as Map<String, dynamic>;
      expect(genCfg['temperature'], 0.6);
      expect(genCfg['topP'], 0.95);
      expect(genCfg['topK'], 32);
      expect(genCfg['maxOutputTokens'], 1536);
      expect(genCfg['stopSequences'], <String>['STOP_SEQ']);
      expect(genCfg['thinkingConfig'], <String, dynamic>{
        'includeThoughts': true,
        'thinkingBudget': 2048,
      });

      final req2Contents = h.recorded[1].body['contents'] as List<dynamic>;
      expect(req2Contents, hasLength(3));
      expect((req2Contents[1] as Map)['role'], 'model');
      final respTurn = req2Contents[2] as Map<String, dynamic>;
      expect(respTurn['role'], 'user');
      final respParts = respTurn['parts'] as List<dynamic>;
      expect(respParts, hasLength(2));
      final fr1 = (respParts[0] as Map)['functionResponse'] as Map;
      final fr2 = (respParts[1] as Map)['functionResponse'] as Map;
      expect(fr1['id'], 'gem_call_1');
      expect(fr1['name'], 'read_entry');
      expect(fr1['response'], <String, dynamic>{'result': 'gem-gamma'});
      expect((fr2['id'] as String).isNotEmpty, isTrue);
      expect(fr2['id'], isNot('gem_call_1'));
      expect(fr2['response'], <String, dynamic>{'result': 'gem-delta'});

      final reply = h.runtime.messages.last;
      expectParameters(reply, 'gemini', {
        'model': 'gemini-2.5-flash',
        for (final name in ['temperature', 'topP', 'topK', 'maxOutputTokens'])
          'generationConfig.$name': genCfg[name],
        'generationConfig.thinkingConfig.includeThoughts': true,
        'generationConfig.thinkingConfig.thinkingBudget': genCfg['thinkingConfig']['thinkingBudget'],
      });
      expect(reply.thinkingText, 'gemini-reasoning');
      expect(reply.text, 'gemini-answer-1');

      // 切换 query 鉴权模式并发起第二轮对话，验证 ?key= 与 alt=sse 并存且不带 x-goog-api-key。
      final updated = h.providers.activeProvider!.copyWith(authType: 'query');
      h.providers.upsertProvider(updated);
      expect(await h.runtime.sendMessageWithActiveConfig('turn two'), isTrue);
      final req3 = h.recorded[2];
      expect(req3.uri.queryParameters['alt'], 'sse');
      expect(req3.uri.queryParameters['key'], 'synth-gemini-credential');
      expect(req3.headers.containsKey('x-goog-api-key'), isFalse);
      final req3Roles = (req3.body['contents'] as List)
          .map((e) => (e as Map)['role'])
          .toList();
      expect(req3Roles, <String>['user', 'model', 'user']);
      expect(h.runtime.messages.last.text, 'gemini-query-auth-ok');
    });
  });

  group('跨协议工具审批、六轮预算、取消与失败恢复', () {
    for (final proto in <String>[
      'openai',
      'openai-responses',
      'anthropic',
      'gemini',
    ]) {
      test('$proto 协议工具 ask 审批拒绝与批准均保持原协议续轮', () async {
        var invocations = 0;
        final h = await setupProtocolHarness(
          buildProvider: (port) => OxProviderConfig(
            id: 'p_$proto',
            name: 'Synthetic $proto',
            protocol: proto,
            endpoint: 'http://127.0.0.1:$port/v1',
            models: const <String>['synth-model'],
            selectedModel: 'synth-model',
            apiKey: 'synth-key-$proto',
          ),
          onRequest: (request, index, call) async {
            request.response.headers.contentType = ContentType(
              'text',
              'event-stream',
            );
            if (index == 1 || index == 3) {
              final cid = 'ask_call_$index';
              if (proto == 'openai') {
                request.response.write(
                  'data: ${jsonEncode({
                    'choices': [
                      {
                        'delta': {
                          'tool_calls': [
                            {
                              'index': 0,
                              'id': cid,
                              'type': 'function',
                              'function': {'name': 'read_entry', 'arguments': '{"key":"secret"}'},
                            },
                          ],
                        },
                      },
                    ],
                  })}\n\n',
                );
              } else if (proto == 'openai-responses') {
                request.response.write(
                  'data: ${jsonEncode({
                    'type': 'response.output_item.done',
                    'output_index': 0,
                    'item': {'type': 'function_call', 'call_id': cid, 'name': 'read_entry', 'arguments': '{"key":"secret"}'},
                  })}\n\n',
                );
              } else if (proto == 'anthropic') {
                request.response.write(
                  'data: ${jsonEncode({
                    'type': 'content_block_start',
                    'index': 0,
                    'content_block': {
                      'type': 'tool_use',
                      'id': cid,
                      'name': 'read_entry',
                      'input': {'key': 'secret'},
                    },
                  })}\n\n',
                );
              } else {
                request.response.write(
                  'data: ${jsonEncode({
                    'candidates': [
                      {
                        'content': {
                          'role': 'model',
                          'parts': [
                            {
                              'functionCall': {
                                'id': cid,
                                'name': 'read_entry',
                                'args': {'key': 'secret'},
                              },
                            },
                          ],
                        },
                      },
                    ],
                  })}\n\n',
                );
              }
            } else {
              final text = index == 2 ? 'after-reject' : 'after-approve';
              if (proto == 'openai') {
                request.response.write(
                  'data: ${jsonEncode({
                    'choices': [
                      {
                        'delta': {'content': text},
                      },
                    ],
                  })}\n\n',
                );
              } else if (proto == 'openai-responses') {
                request.response.write(
                  'data: ${jsonEncode({'type': 'response.output_text.delta', 'delta': text})}\n\n',
                );
              } else if (proto == 'anthropic') {
                request.response.write(
                  'data: ${jsonEncode({
                    'type': 'content_block_delta',
                    'index': 0,
                    'delta': {'type': 'text_delta', 'text': text},
                  })}\n\n',
                );
              } else {
                request.response.write(
                  'data: ${jsonEncode({
                    'candidates': [
                      {
                        'content': {
                          'role': 'model',
                          'parts': [
                            {'text': text},
                          ],
                        },
                      },
                    ],
                  })}\n\n',
                );
              }
            }
            writeSuccessfulStreamEnd(request.response, proto, usedTool: index == 1 || index == 3);
            await request.response.close();
          },
        );

        registerWorkspaceTool(
          h.providers,
          policy: OxToolPolicy.ask,
          handler: (args) async {
            invocations += 1;
            return 'approved-${args['key']}';
          },
        );

        // 第一轮：拒绝审批，不执行工具，按原协议上报拒绝错误并完成续轮。
        await h.runtime.sendMessageWithActiveConfig('first ask');
        final reply1 = h.runtime.messages.last;
        expect(reply1.approvalStatus, OxApprovalStatus.pending);
        h.runtime.resolveApproval(reply1.id, OxApprovalStatus.rejected);
        await Future<void>.delayed(const Duration(milliseconds: 120));
        expect(invocations, 0);
        expect(reply1.text, 'after-reject');
        expect(h.recorded, hasLength(2));

        if (proto == 'openai') {
          expect(h.recorded[1].uri.path, '/v1/chat/completions');
        } else if (proto == 'anthropic') {
          expect(h.recorded[1].uri.path, '/v1/messages');
          final userBlocks =
              ((h.recorded[1].body['messages'] as List).last as Map)['content']
                  as List;
          expect((userBlocks.single as Map)['is_error'], isTrue);
        } else if (proto == 'gemini') {
          expect(
            h.recorded[1].uri.path,
            '/v1/models/synth-model:streamGenerateContent',
          );
          final parts =
              ((h.recorded[1].body['contents'] as List).last as Map)['parts']
                  as List;
          final respMap =
              ((parts.single as Map)['functionResponse'] as Map)['response']
                  as Map;
          expect(respMap.containsKey('error'), isTrue);
        } else {
          expect(h.recorded[1].uri.path, '/v1/responses');
        }

        // 第二轮：批准审批，执行工具并按原协议续轮返回最终正文。
        await h.runtime.sendMessageWithActiveConfig('second ask');
        final reply2 = h.runtime.messages.last;
        expect(reply2.approvalStatus, OxApprovalStatus.pending);
        h.runtime.resolveApproval(reply2.id, OxApprovalStatus.approved);
        await Future<void>.delayed(const Duration(milliseconds: 120));
        expect(invocations, 1);
        expect(reply2.text, 'after-approve');
        expect(h.recorded, hasLength(4));
      });

      test('$proto 协议流式中断与错误状态码/流内错误事件正确收尾并可重发', () async {
        final firstChunkArrived = Completer<void>();
        final holdStream = Completer<void>();

        final h = await setupProtocolHarness(
          buildProvider: (port) => OxProviderConfig(
            id: 'p_err_$proto',
            name: 'Synthetic $proto',
            protocol: proto,
            endpoint: 'http://127.0.0.1:$port/v1',
            models: const <String>['synth-model'],
            selectedModel: 'synth-model',
            apiKey: 'synth-key-$proto',
          ),
          onRequest: (request, index, call) async {
            if (index == 1) {
              request.response.bufferOutput = false;
              request.response.headers.contentType = ContentType(
                'text',
                'event-stream',
              );
              if (proto == 'openai') {
                request.response.write(
                  'data: ${jsonEncode({
                    'choices': [
                      {
                        'delta': {'content': 'partial'},
                      },
                    ],
                  })}\n\n',
                );
              } else if (proto == 'openai-responses') {
                request.response.write(
                  'data: ${jsonEncode({'type': 'response.output_text.delta', 'delta': 'partial'})}\n\n',
                );
              } else if (proto == 'anthropic') {
                request.response.write(
                  'data: ${jsonEncode({
                    'type': 'content_block_delta',
                    'index': 0,
                    'delta': {'type': 'text_delta', 'text': 'partial'},
                  })}\n\n',
                );
              } else {
                request.response.write(
                  'data: ${jsonEncode({
                    'candidates': [
                      {
                        'content': {
                          'role': 'model',
                          'parts': [
                            {'text': 'partial'},
                          ],
                        },
                      },
                    ],
                  })}\n\n',
                );
              }
              await request.response.flush();
              if (!firstChunkArrived.isCompleted) {
                firstChunkArrived.complete();
              }
              await holdStream.future;
              await request.response.close();
              return;
            }

            if (index == 2) {
              request.response.statusCode = 401;
              request.response.headers.contentType = ContentType.json;
              request.response.write(
                jsonEncode({
                  'error': {'message': 'synthetic invalid token'},
                }),
              );
              await request.response.close();
              return;
            }

            if (index == 3) {
              request.response.headers.contentType = ContentType(
                'text',
                'event-stream',
              );
              if (proto == 'openai-responses') {
                request.response.write(
                  'data: ${jsonEncode({
                    'type': 'response.failed',
                    'response': {
                      'error': {'message': 'synthetic stream failure'},
                    },
                  })}\n\n',
                );
              } else if (proto == 'anthropic') {
                request.response.write(
                  'data: ${jsonEncode({
                    'type': 'error',
                    'error': {'message': 'synthetic stream failure'},
                  })}\n\n',
                );
              } else {
                request.response.write(
                  'data: ${jsonEncode({
                    'error': {'message': 'synthetic stream failure'},
                  })}\n\n',
                );
              }
              await request.response.close();
              return;
            }

            request.response.headers.contentType = ContentType(
              'text',
              'event-stream',
            );
            if (proto == 'openai') {
              request.response.write(
                'data: ${jsonEncode({
                  'choices': [
                    {
                      'delta': {'content': 'recovered-ok'},
                    },
                  ],
                })}\n\n',
              );
            } else if (proto == 'openai-responses') {
              request.response.write(
                'data: ${jsonEncode({'type': 'response.output_text.delta', 'delta': 'recovered-ok'})}\n\n',
              );
            } else if (proto == 'anthropic') {
              request.response.write(
                'data: ${jsonEncode({
                  'type': 'content_block_delta',
                  'index': 0,
                  'delta': {'type': 'text_delta', 'text': 'recovered-ok'},
                })}\n\n',
              );
            } else {
              request.response.write(
                'data: ${jsonEncode({
                  'candidates': [
                    {
                      'content': {
                        'role': 'model',
                        'parts': [
                          {'text': 'recovered-ok'},
                        ],
                      },
                    },
                  ],
                })}\n\n',
              );
            }
            writeSuccessfulStreamEnd(request.response, proto);
            await request.response.close();
          },
        );

        // 1. 流式中途取消：保留已接收文本，标记 interrupted，释放运行令牌。
        final send1 = h.runtime.sendMessageWithActiveConfig('cancel me');
        await firstChunkArrived.future.timeout(const Duration(seconds: 5));
        await Future<void>.delayed(const Duration(milliseconds: 20));
        h.runtime.stopStream();
        holdStream.complete();
        await send1;
        expect(h.runtime.messages.last.text, 'partial');
        expect(h.runtime.messages.last.deliveryState, 'interrupted');
        expect(h.runtime.phase, OxStreamPhase.idle);
        expect(h.runtime.activeOperationToken, isNull);

        // 2. HTTP 401 失败：携带错误摘要，标记 failed。
        await h.runtime.sendMessageWithActiveConfig('http error');
        expect(h.runtime.messages.last.deliveryState, 'failed');
        expect(h.runtime.messages.last.firstRequest?.protocol, proto);
        expect(h.runtime.lastErrorMessage, contains('401'));
        expect(h.runtime.lastErrorMessage, contains('synthetic invalid token'));
        expect(h.runtime.phase, OxStreamPhase.error);
        expect(h.runtime.activeOperationToken, isNull);

        // 3. SSE 流内协议错误事件：标记 failed，不误标 sent。
        await h.runtime.sendMessageWithActiveConfig('stream error');
        expect(h.runtime.messages.last.deliveryState, 'failed');
        expect(
          h.runtime.lastErrorMessage,
          contains('synthetic stream failure'),
        );
        expect(h.runtime.activeOperationToken, isNull);

        // 4. 后续重发恢复正常。
        expect(await h.runtime.sendMessageWithActiveConfig('recover'), isTrue);
        expect(h.runtime.messages.last.text, 'recovered-ok');
        expect(h.runtime.messages.last.deliveryState, 'sent');
        expect(h.runtime.phase, OxStreamPhase.idle);
      });
    }
  });

  group('协议持久化恢复后经 sendMessageWithActiveConfig 发送与六轮预算', () {
    test('自定义 Provider 默认保持 OpenAI 并持久化显式协议值', () async {
      final h = await setupProtocolHarness(
        buildProvider: (port) => OxProviderConfig(
          id: 'custom_default_openai',
          name: 'Custom Default',
          endpoint: 'http://127.0.0.1:$port/v1',
          models: const <String>['synth-custom-model'],
          selectedModel: 'synth-custom-model',
          apiKey: 'synth-custom-key',
          isCustom: true,
        ),
        onRequest: (request, index, call) async {
          request.response.headers.contentType = ContentType(
            'text',
            'event-stream',
          );
          request.response.write(
            'data: ${jsonEncode({
              'choices': [
                {
                  'delta': {'content': 'custom-default-ok'},
                },
              ],
            })}\n\n',
          );
          request.response.write('data: [DONE]\n\n');
          await request.response.close();
        },
      );

      final stateJson = jsonDecode(
        File('${h.dir.path}/state.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final persistedList = stateJson['providers'] as List<dynamic>;
      final persistedCustom = persistedList.whereType<Map>().singleWhere(
        (p) => p['id'] == 'custom_default_openai',
      );
      expect(persistedCustom['protocol'], 'openai');

      expect(
        await h.runtime.sendMessageWithActiveConfig('custom send'),
        isTrue,
      );
      expect(h.recorded.single.uri.path, '/v1/chat/completions');
      expect(
        h.recorded.single.headers['authorization'],
        'Bearer synth-custom-key',
      );
      expect(h.runtime.messages.last.text, 'custom-default-ok');
    });
    test('自定义 Provider 显式协议持久化恢复后走真实协议端点并遵守 6 轮工具预算', () async {
      var requests = 0;
      var toolRuns = 0;
      final h = await setupProtocolHarness(
        buildProvider: (port) => OxProviderConfig(
          id: 'custom_persisted',
          name: 'Custom Persisted',
          protocol: 'anthropic',
          endpoint: 'http://127.0.0.1:$port/v1',
          models: const <String>['synth-claude'],
          selectedModel: 'synth-claude',
          apiKey: 'synth-persisted-key',
          isCustom: true,
        ),
        onRequest: (request, index, call) async {
          requests += 1;
          request.response.headers.contentType = ContentType(
            'text',
            'event-stream',
          );
          request.response.write(
            'data: ${jsonEncode({
              'type': 'content_block_start',
              'index': 0,
              'content_block': {
                'type': 'tool_use',
                'id': 'loop_ant_$index',
                'name': 'read_entry',
                'input': {'key': 'step_$index'},
              },
            })}\n\n',
          );
          writeSuccessfulStreamEnd(request.response, 'anthropic', usedTool: true);
          await request.response.close();
        },
      );

      final restoredProviders = OxAppProviders(
        persistence: await OxPersistenceService.create(
          overrideFilePath: '${h.dir.path}/state.json',
          vaultClient: SyntheticKeyedVault(),
        ),
      );
      addTearDown(restoredProviders.dispose);
      restoredProviders.restoreFromDisk();
      registerWorkspaceTool(
        restoredProviders,
        handler: (args) async {
          toolRuns += 1;
          return 'loop-${args['key']}';
        },
      );

      final restoredRuntime = OxChatRuntimeController(
        appProviders: restoredProviders,
        seedInitialDemo: false,
      )..updateActiveSessionBinding(agentId: 'agent_proto');
      addTearDown(restoredRuntime.dispose);

      await restoredRuntime.sendMessageWithActiveConfig('budget loop');
      expect(requests, 6);
      expect(toolRuns, 6);
      expect(h.recorded.first.uri.path, '/v1/messages');
      expect(h.recorded.first.headers['x-api-key'], 'synth-persisted-key');
      expect(restoredRuntime.messages.last.deliveryState, 'failed');
      expect(restoredRuntime.lastErrorMessage, contains('上限'));
      expect(restoredRuntime.activeOperationToken, isNull);
    });
  });
}
