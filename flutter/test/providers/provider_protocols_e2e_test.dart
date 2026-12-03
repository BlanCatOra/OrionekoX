import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/providers/ox_openai_protocol.dart';
import 'package:orionekox/core/services/providers/ox_provider_protocol.dart';
import 'package:orionekox/core/services/tools/ox_provider_web_tool.dart';
import 'package:orionekox/core/services/providers/ox_web_settings.dart';
import 'package:orionekox/core/services/providers/ox_deepseek_app_api.dart';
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

Future<void> _responsesReply(
  HttpResponse response, {
  required String id,
  String? previous,
  String? createdId,
  List<Map<String, Object?>> items = const [],
  String text = '',
  bool json = false,
}) async {
  final output = [
    ...items,
    if (text.isNotEmpty)
      {
        'id': 'msg_$id',
        'type': 'message',
        'role': 'assistant',
        'status': 'completed',
        'content': [{'type': 'output_text', 'text': text, 'annotations': []}],
      },
  ];
  final snapshot = {
    'id': id,
    'object': 'response',
    'status': 'completed',
    'model': 'gpt-5.4',
    'previous_response_id': previous,
    'store': true,
    'output': output,
  };
  if (json) {
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(snapshot));
  } else {
    response.headers.contentType = ContentType('text', 'event-stream', charset: 'utf-8');
    void event(String type, Map<String, Object?> data) {
      response.write(
        'event: $type\ndata: ${jsonEncode({'type': type, ...data})}\n\n',
      );
    }
    event('response.created', {
      'response': {
        ...snapshot,
        'id': createdId ?? id,
        'status': 'in_progress',
        'output': [],
      },
    });
    for (var i = 0; i < items.length; i++) {
      event('response.output_item.done', {'output_index': i, 'item': items[i]});
    }
    if (text.isNotEmpty) event('response.output_text.delta', {'delta': text});
    event('response.completed', {'response': snapshot});
  }
  await response.close();
}

const _catalogSearch = {
  'type': 'tool_search_call',
  'id': 'ts_catalog',
  'execution': 'client',
  'status': 'completed',
  'call_id': 'call_search',
  'arguments': {
    'goal': 'catalog_lookup catalog_disabled catalog_denied catalog_agent_disabled',
  },
};

const _catalogLookup = {
  'type': 'function_call',
  'id': 'fc_catalog_lookup',
  'name': 'catalog_lookup',
  'namespace': 'catalog_lookup',
  'status': 'completed',
  'call_id': 'call_lookup',
  'arguments': '{"key":"D-7"}',
};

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
  final network = HttpOverrides.current;
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = network;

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

  OxProviderConfig streamingFixture(int port, {int timeoutSec = 5}) =>
      OxProviderConfig(
        id: 'event-relay',
        name: '本地事件服务',
        endpoint: 'http://127.0.0.1:$port/v1/chat/completions',
        models: const ['text-model'],
        selectedModel: 'text-model',
        authType: 'none',
        timeoutSec: timeoutSec,
      );

  String deltaFrame(String text) => 'data: ${jsonEncode({
    'choices': [{'delta': {'content': text}}],
  })}\n\n';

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

  Future<void> refuseRequest(
    HttpResponse response,
    int status,
    String message, {
    String retryAfter = '0',
  }) async {
    response.statusCode = status;
    response.headers.set(HttpHeaders.retryAfterHeader, retryAfter);
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode({'error': {'message': message}}));
    await response.close();
  }

  test('Provider 首个临时拒绝按配置重试并保留同一对话轮次', () async {
    final h = await setupProtocolHarness(
      buildProvider: (port) => streamingFixture(port).copyWith(maxRetries: 0),
      onRequest: (request, index, _) async {
        final response = request.response;
        if (index == 4) {
          response.headers.contentType = ContentType('text', 'event-stream', charset: 'utf-8');
          response.write(deltaFrame('已恢复'));
          writeSuccessfulStreamEnd(response, 'openai');
          await response.close();
        } else {
          await refuseRequest(response, index == 2 ? 429 : 503, '临时拒绝 $index');
        }
      },
    );
    var accepted = 0;
    h.runtime.onHumanTurnAccepted = (_) => accepted++;

    expect(await h.runtime.sendMessageWithActiveConfig('比较第一组记录'), isTrue);
    expect(h.recorded, hasLength(1));
    expect(h.runtime.lastErrorMessage, contains('503'));
    expect(h.runtime.retryableFailedMessage?.text, '比较第一组记录');
    expect(h.runtime.messages.last.firstRequest?.protocol, 'openai');

    final provider = h.providers.resolveProviderForAgent(
      h.providers.activeAgentById('agent_proto')!,
    )!;
    expect(await h.providers.saveProvider(provider.copyWith(maxRetries: 2)), isTrue);
    const prompt = '比较第二组记录';
    expect(await h.runtime.sendMessageWithActiveConfig(prompt), isTrue);
    expect(h.recorded, hasLength(4));
    final attempts = h.recorded.skip(1).toList();
    for (final attempt in attempts) {
      expect(attempt.uri, attempts.first.uri);
      expect(attempt.headers[HttpHeaders.authorizationHeader], attempts.first.headers[HttpHeaders.authorizationHeader]);
      expect(attempt.body, attempts.first.body);
    }
    final user = h.runtime.messages.singleWhere((row) => row.isUser && row.text == prompt);
    final reply = h.runtime.messages.last;
    expect(reply.turnId, user.id);
    expect(h.runtime.messages.where((row) => !row.isUser && row.turnId == user.id), hasLength(1));
    expect(reply.deliveryState, 'sent');
    expect(reply.text, '已恢复');
    expect(reply.firstRequest?.protocol, 'openai');
    expect(accepted, 2);

    expect(await h.runtime.sendMessageWithActiveConfig('比较第三组记录'), isTrue);
    expect(h.recorded, hasLength(7));
    expect(h.runtime.messages.last.deliveryState, 'failed');
    expect(h.runtime.lastErrorMessage, contains('临时拒绝 7'));
    expect(h.runtime.retryableFailedMessage?.text, '比较第三组记录');
    expect(accepted, 3);
  });

  test('Provider 对话只重放同轮成功回复，保留界面中的中断尝试', () async {
    final h = await setupProtocolHarness(
      buildProvider: streamingFixture,
      onRequest: (request, index, _) async {
        final response = request.response;
        response.headers.contentType = ContentType('text', 'event-stream', charset: 'utf-8');
        response.write(deltaFrame(switch (index) {
          1 => '中断尝试的首段',
          2 => '完整回答',
          _ => '下一题的回复',
        }));
        if (index != 1) writeSuccessfulStreamEnd(response, 'openai');
        await response.close();
      },
    );

    const question = '整理这一批记录';
    expect(await h.runtime.sendMessageWithActiveConfig(question), isTrue);
    final userId = h.runtime.retryableFailedMessage?.id;
    expect(userId, isNotNull);
    expect(h.runtime.messages.last.deliveryState, 'interrupted');
    expect(await h.runtime.resendFailedMessage(), isTrue);

    List<(String, Object?)> messagesOf(RecordedHttpCall call) => [
      for (final row in (call.body['messages'] as List).whereType<Map>())
        if (row['role'] == 'user' || row['role'] == 'assistant')
          (row['role'] as String, row['content']),
    ];

    expect(messagesOf(h.recorded[1]), [('user', question)]);
    final replies = h.runtime.messages
        .where((row) => !row.isUser && row.turnId == userId);
    expect(replies.map((row) => (row.deliveryState, row.text)), [
      ('interrupted', '中断尝试的首段'),
      ('sent', '完整回答'),
    ]);
    expect(h.runtime.messages.where((row) => row.isUser && row.id == userId),
        hasLength(1));

    const next = '继续整理另一批';
    expect(await h.runtime.sendMessageWithActiveConfig(next), isTrue);
    expect(h.recorded, hasLength(3));
    expect(messagesOf(h.recorded.last), [
      ('user', question),
      ('assistant', '完整回答'),
      ('user', next),
    ]);
  });

  test('Provider 冷读后在原会话重发中断问题', () async {
    final h = await setupProtocolHarness(
      buildProvider: streamingFixture,
      onRequest: (request, index, _) async {
        final response = request.response;
        response.headers.contentType = ContentType('text', 'event-stream', charset: 'utf-8');
        response.write(deltaFrame(index == 1 ? '已收到首段' : '重发后的完整正文'));
        if (index == 2) writeSuccessfulStreamEnd(response, 'openai');
        await response.close();
      },
    );

    const question = '核对原始记录';
    expect(await h.runtime.sendMessageWithActiveConfig(question), isTrue);
    final sessionId = h.runtime.activeSessionId;
    final userId = h.runtime.retryableFailedMessage?.id;
    expect(userId, isNotNull);
    final originalReply = h.runtime.messages.last;

    final restored = OxChatRuntimeController(
      appProviders: h.providers,
      persistence: OxPersistenceService(filePath: '${h.dir.path}/state.json'),
      seedInitialDemo: false,
      resumeHarness: false,
    );
    addTearDown(restored.dispose);
    expect(restored.activeSessionId, sessionId);
    expect(restored.lastErrorMessage, '连接中断');
    expect(restored.retryableFailedMessage?.id, userId);
    expect(restored.messages.last.id, originalReply.id);
    expect(restored.messages.last.text, '已收到首段');
    expect(h.recorded, hasLength(1));

    expect(await restored.resendFailedMessage(), isTrue);
    expect(restored.activeSessionId, sessionId);
    expect(restored.sessions, hasLength(1));
    expect(restored.messages.where((row) => row.isUser).map((row) => row.id), [userId]);
    expect(restored.messages.last.turnId, userId);
    expect(restored.messages.last.text, '重发后的完整正文');
    expect(restored.messages.last.deliveryState, 'sent');
    expect(h.recorded, hasLength(2));
  });

  test('Provider 自动重试让出鉴权、正文事件与工具续轮的失败', () async {
    final h = await setupProtocolHarness(
      buildProvider: (port) => streamingFixture(port).copyWith(maxRetries: 2),
      onRequest: (request, index, _) async {
        final response = request.response;
        switch (index) {
          case 1:
            await refuseRequest(response, 401, '凭据已失效');
          case 2:
            response.headers.contentType = ContentType('text', 'event-stream', charset: 'utf-8');
            response.headers.set(HttpHeaders.retryAfterHeader, '0');
            response.write(deltaFrame('第一段已收到'));
            response.write('data: {"error":{"message":"协议流已结束"}}\n\n');
            await response.close();
          case 3:
            response.headers.contentType = ContentType('text', 'event-stream', charset: 'utf-8');
            response.write('data: ${jsonEncode({
              'choices': [
                {'delta': {
                  'tool_calls': [
                    {'index': 0, 'id': 'entry-a', 'type': 'function',
                     'function': {'name': 'read_entry', 'arguments': '{"key":"A"}'}},
                  ],
                }},
              ],
            })}\n\n');
            writeSuccessfulStreamEnd(response, 'openai', usedTool: true);
            await response.close();
          default:
            await refuseRequest(response, 503, '续轮错误');
        }
      },
    );
    final reads = <String>[];
    registerWorkspaceTool(h.providers, handler: (args) async {
      reads.add(args['key'] as String);
      return '档案正文';
    });

    expect(await h.runtime.sendMessageWithActiveConfig('整理登录状态'), isTrue);
    expect(h.recorded, hasLength(1));
    expect(h.runtime.lastErrorMessage, contains('401'));
    expect(h.runtime.retryableFailedMessage?.text, '整理登录状态');

    expect(await h.runtime.sendMessageWithActiveConfig('整理图册'), isTrue);
    expect(h.recorded, hasLength(2));
    expect(h.runtime.messages.last.text, '第一段已收到');
    expect(h.runtime.lastErrorMessage, contains('协议流已结束'));
    expect(h.runtime.retryableFailedMessage?.text, '整理图册');

    expect(await h.runtime.sendMessageWithActiveConfig('读取档案 A'), isTrue);
    expect(h.recorded, hasLength(4));
    expect(reads, ['A']);
    expect(h.runtime.messages.last.toolChain.single.success, isTrue);
    expect(h.runtime.lastErrorMessage, contains('续轮错误'));
    expect(h.runtime.retryableFailedMessage?.text, '读取档案 A');
  });

  test('Provider 重试等待随停止或切会话解除，正常后台正文继续接收', () async {
    final refusals = List.generate(2, (_) => Completer<void>());
    final streamReady = Completer<void>();
    final finishStream = Completer<void>();
    final h = await setupProtocolHarness(
      buildProvider: (port) => streamingFixture(port).copyWith(maxRetries: 2),
      onRequest: (request, index, _) async {
        final response = request.response;
        if (index <= refusals.length) {
          await refuseRequest(response, 503, '临时拒绝 $index', retryAfter: '4');
          refusals[index - 1].complete();
          return;
        }
        response.bufferOutput = false;
        response.headers.contentType = ContentType('text', 'event-stream', charset: 'utf-8');
        response.write(deltaFrame('第一段'));
        await response.flush();
        await finishStream.future;
        response.write(deltaFrame('继续收到'));
        writeSuccessfulStreamEnd(response, 'openai');
        await response.close();
      },
    );
    final runtime = h.runtime;
    final a = runtime.activeSession;
    final b = runtime.createSession('备用记录', agentId: a.agentId, select: false);
    runtime.addListener(() {
      if (!streamReady.isCompleted && runtime.messagesOf(b.id).lastOrNull?.text == '第一段') {
        streamReady.complete();
      }
    });

    try {
      final switched = runtime.sendMessageWithActiveConfig('切换中的发送');
      await refusals[0].future.timeout(const Duration(seconds: 2));
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(runtime.phase, OxStreamPhase.streaming);
      runtime.switchSession(b.id);
      await switched.timeout(const Duration(seconds: 1));
      expect(h.recorded, hasLength(1));
      expect(runtime.activeSessionId, b.id);
      expect(runtime.messagesOf(a.id).last.deliveryState, 'failed');
      expect(runtime.errorForSession(a.id), contains('临时拒绝 1'));
      expect(runtime.errorForSession(b.id), isNull);

      final stopped = runtime.sendMessageWithActiveConfig('主动停止的发送');
      await refusals[1].future.timeout(const Duration(seconds: 2));
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(runtime.phase, OxStreamPhase.streaming);
      runtime.stopStream();
      await stopped.timeout(const Duration(seconds: 1));
      expect(h.recorded, hasLength(2));
      expect(runtime.messagesOf(b.id).last.deliveryState, 'interrupted');

      final background = runtime.sendMessageWithActiveConfig('继续接收正文');
      await streamReady.future.timeout(const Duration(seconds: 2));
      runtime.switchSession(a.id);
      finishStream.complete();
      await background.timeout(const Duration(seconds: 2));
      expect(h.recorded, hasLength(3));
      expect(runtime.activeSessionId, a.id);
      expect(runtime.messagesOf(a.id).last.deliveryState, 'failed');
      expect(runtime.messagesOf(b.id).last.text, '第一段继续收到');
      expect(runtime.messagesOf(b.id).last.deliveryState, 'sent');
    } finally {
      if (!finishStream.isCompleted) finishStream.complete();
    }
  });

  test('多行事件和 JSON MIME 网关在连接关闭前收到正文与结束', () async {
    for (final mime in ['text/event-stream', 'application/json']) {
      final finish = Completer<void>();
      final close = Completer<void>();
      void release(Completer<void> signal) {
        if (!signal.isCompleted) signal.complete();
      }

      final h = await setupProtocolHarness(
        buildProvider: streamingFixture,
        onRequest: (request, _, _) async {
          final response = request.response..bufferOutput = false;
          response.headers.set(HttpHeaders.contentTypeHeader, '$mime; charset=utf-8');
          final bytes = utf8.encode(
            ': ready\r\nevent: message\r\ndata: {"choices":[\r\n'
            'data: {"delta":{"content":"图録 한글"}}]}\r\n\r\n',
          );
          final split = bytes.indexWhere((byte) => byte >= 128) + 1;
          response.add(bytes.sublist(0, split));
          await response.flush();
          response.add(bytes.sublist(split));
          await response.flush();
          await finish.future;
          final second = deltaFrame('。').trimRight();
          final third = deltaFrame('记录完成').trimRight();
          response.write('$second\n$third\ndata: [DONE]\n\n${deltaFrame('结束后的数据')}');
          await response.flush();
          await close.future;
          await response.close();
        },
      );
      final operation = h.runtime.sendMessageWithActiveConfig('整理图册');
      try {
        final limit = DateTime.now().add(const Duration(seconds: 3));
        while (h.runtime.messages.lastOrNull?.text != '图録 한글' &&
            DateTime.now().isBefore(limit)) {
          await Future<void>.delayed(const Duration(milliseconds: 15));
        }
        expect(h.runtime.messages.last.text, '图録 한글', reason: mime);
        expect(h.runtime.messages.last.deliveryState, 'streaming');
        release(finish);
        await operation.timeout(const Duration(seconds: 3));
        expect(h.runtime.messages.last.text, '图録 한글。记录完成');
        expect(h.runtime.messages.last.deliveryState, 'sent');
        expect(h.recorded, hasLength(1));
      } finally {
        release(finish);
        release(close);
      }
    }
  });

  test('Provider 等响应头和正文空闲按配置超时，保留分片并可重试', () async {
    for (final partial in [false, true]) {
      final release = Completer<void>();
      final h = await setupProtocolHarness(
        buildProvider: (port) => streamingFixture(port, timeoutSec: 1),
        onRequest: (request, index, _) async {
          final response = request.response..bufferOutput = false;
          response.headers.contentType = ContentType('text', 'event-stream', charset: 'utf-8');
          if (index == 1) {
            if (partial) {
              response.write(deltaFrame('已收到第一段'));
              await response.flush();
            }
            await release.future;
          } else {
            response.write('${deltaFrame('已恢复')}data: [DONE]\n\n');
          }
          await response.close();
        },
      );
      try {
        await h.runtime.sendMessageWithActiveConfig('查找图册').timeout(const Duration(seconds: 4));
        expect(h.runtime.messages.last.deliveryState, 'failed');
        expect(h.runtime.lastErrorMessage, '服务商响应超时。');
        expect(h.runtime.messages.last.text, partial ? '已收到第一段' : '服务商响应超时。');
        expect(h.runtime.retryableFailedMessage?.text, '查找图册');
      } finally {
        release.complete();
      }
      expect(await h.runtime.resendFailedMessage(), isTrue);
      expect(h.runtime.messages.last.text, '已恢复');
      expect(h.runtime.messages.where((message) => message.isUser), hasLength(1));
      expect(h.recorded, hasLength(2));
    }
  });

  test('HTTP 200 网关登录网页报告接口错误，完整 JSON 可在原轮重试', () async {
    for (final mime in ['text/html', 'application/json']) {
      final h = await setupProtocolHarness(
        buildProvider: streamingFixture,
        onRequest: (request, index, _) async {
          final response = request.response;
          if (index == 1) {
            response.headers.set(HttpHeaders.contentTypeHeader, '$mime; charset=utf-8');
            response.write(' \n<!doctype html><title>Sign in</title>');
          } else {
            response.headers.contentType = ContentType.json;
            response.write(jsonEncode({
              'choices': [
                {'message': {'content': '接口已恢复'}, 'finish_reason': 'stop'},
              ],
            }));
          }
          await response.close();
        },
      );
      await h.runtime.sendMessageWithActiveConfig('打开图册');
      expect(h.runtime.messages.last.deliveryState, 'failed');
      expect(h.runtime.lastErrorMessage, contains('检查接口地址或网关登录状态'));
      expect(h.runtime.messages.last.text, contains('服务商返回了网页'));
      expect(h.runtime.retryableFailedMessage?.text, '打开图册');

      expect(await h.runtime.resendFailedMessage(), isTrue);
      expect(h.runtime.messages.last.text, '接口已恢复');
      expect(h.runtime.messages.last.deliveryState, 'sent');
      expect(h.runtime.messages.where((message) => message.isUser), hasLength(1));
      expect(h.recorded, hasLength(2));
    }
  });

  test('只在官方地址使用 DeepSeek 搜索，旧连接直接启用通用工具', () async {
    for (final suffix in [
      '',
      '/',
      ':443/v1',
      '/v1/',
      '/anthropic',
      '/anthropic/v1',
    ]) {
      final p = OxProviderConfig.fromJson({
        'endpoint': 'https://api.deepseek.com$suffix',
      });
      expect(p.web.search, OxWebEngine.provider);
      expect(p.web.fetch, OxWebEngine.direct);
      expect(
        OxDeepSeekAppApi.endpoint(p, 'search').toString(),
        'https://api.deepseek.com/v1/tools/search',
      );
    }
    for (final url in [
      'http://api.deepseek.com/v1',
      'https://api.deepseek.com.evil.example/v1',
      'https://api.deepseek.com:444/v1',
      'https://a@api.deepseek.com/',
      'https://api.deepseek.com/other/../v1',
      'https://api.deepseek.com/v1?k=v',
      'https://api.deepseek.com/v1#v',
      'https://api.deepseek.com/V1',
    ]) {
      final p = OxProviderConfig.fromJson({
        'endpoint': url,
        'deepSeekWebServices': true,
      });
      expect(p.web, oxDefaultWeb, reason: url);
      expect(p.copyWith(webSettings: oxProviderWeb).web, oxDefaultWeb);
      expect(OxProviderWebTool.available(OxProviderWebTool.name, p), isFalse);
    }
    expect(
      OxProviderConfig.fromJson({
        'endpoint': 'https://api.deepseek.com',
        'deepSeekWebServices': false,
      }).web,
      oxDefaultWeb,
    );
  });

  test('独立搜索不携带聊天凭据，可单独关闭且能识别异常回执', () async {
    final h = await setupProtocolHarness(
      buildProvider: (port) => OxProviderConfig(
        id: 'web-fixture',
        name: '联网测试',
        protocol: 'openai',
        endpoint: 'http://127.0.0.1:$port/relay/v1/chat/completions',
        apiKey: 'test-credential',
        customHeaders: const {'X-Private': 'synthetic'},
        models: const ['deepseek-example'],
        selectedModel: 'deepseek-example',
        deepSeekWebServices: true,
      ),
      onRequest: (request, _, call) async => request.response.close(),
    );
    final app = h.providers..ensureBuiltinTools();
    final agent = app.activeAgentById('agent_proto')!;
    OxProviderConfig current() => app.resolveProviderForAgent(agent)!;
    Iterable<String> offered() => app.toolsForAgent(agent).map((t) => t.name);
    expect(current().web, oxDefaultWeb);
    expect(
      offered(),
      containsAll([OxProviderWebTool.search, OxProviderWebTool.fetch]),
    );
    expect(offered(), isNot(contains(OxProviderWebTool.name)));
    final host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => host.close(force: true));
    final calls = <String>[];
    var status = 200;
    host.listen((request) async {
      expect(request.headers.value('Authorization'), isNull);
      expect(request.headers.value('X-Private'), isNull);
      expect(Uri.splitQueryString(await utf8.decoder.bind(request).join()), {
        'q': '技术文档',
        'format': 'json',
      });
      calls.add(request.uri.path);
      request.response.statusCode = status;
      request.response.write(
        jsonEncode({
          'results': [
            {'url': 'https://example.com', 'title': '资料', 'content': '站点内容'},
            {'url': 'http://127.0.0.1', 'title': '内部'},
          ],
        }),
      );
      await request.response.close();
    });
    Future<String> call(String name, Map<String, String> args) async {
      final result = await app.toolExecutor.execute(
        callId: name,
        toolName: name,
        arguments: args,
        context: (agentId: agent.id, sessionId: h.runtime.activeSessionId),
      );
      expect(result.needsConfirmation, isFalse);
      return result.ok ? result.output : result.error;
    }

    final settings = (
      search: OxWebEngine.searxng,
      fetch: OxWebEngine.off,
      instance: 'http://127.0.0.1:${host.port}/custom',
    );
    expect(await app.setProviderWebSettings(current(), settings), isTrue);
    expect(OxProviderConfig.fromJson(current().toJson()).web, settings);
    expect(offered(), isNot(contains(OxProviderWebTool.fetch)));
    final result = await call(OxProviderWebTool.search, {'query': '技术文档'});
    expect(result, contains('站点内容'));
    expect(result, isNot(contains('内部')));
    status = 404;
    final failed = await call(OxProviderWebTool.search, {'query': '技术文档'});
    expect(failed, contains('HTTP 404'));
    expect(failed, contains('更换'));
    expect(await app.setProviderWebSettings(current(), oxNoWeb), isTrue);
    expect(offered().where(OxProviderWebTool.names.contains), isEmpty);
    expect(
      await call(OxProviderWebTool.search, {'query': '技术文档'}),
      contains('没有启用'),
    );
    expect(calls, ['/custom/search', '/custom/search']);
    expect(h.recorded, isEmpty);
  });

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
    test('Responses Tool Search 只回送已授权定义并沿用单独的执行审批', () async {
      final executed = <String>[];
      final h = await setupProtocolHarness(
        buildProvider: (port) => OxProviderConfig(
          id: 'responses_search',
          name: 'Responses search',
          endpoint: 'http://127.0.0.1:$port/v1',
          authType: 'none',
          protocol: 'openai-responses',
          models: const ['gpt-5.4'],
          selectedModel: 'gpt-5.4',
          responsesToolSearch: true,
          extraBody: '{"prompt_cache_key":"catalogue-contract"}',
        ),
        onRequest: (request, index, _) => switch (index) {
          1 => _responsesReply(request.response, id: 'resp_search', items: [_catalogSearch]),
          2 => _responsesReply(
            request.response, id: 'resp_lookup', previous: 'resp_search',
            items: [_catalogLookup], json: true,
          ),
          3 => _responsesReply(
            request.response, id: 'resp_final', previous: 'resp_lookup', text: '目录已核对。',
          ),
          4 => _responsesReply(request.response, id: 'resp_guide', items: [
            {
              'type': 'function_call',
              'id': 'fc_read_guide',
              'name': OxSkillReadTool.name,
              'status': 'completed',
              'call_id': 'call_read_guide',
              'arguments': '{"action":"read","source":"module","name":"ox-app.md"}',
            },
          ]),
          _ => _responsesReply(
            request.response, id: 'resp_guide_ready', previous: 'resp_guide',
            text: '操作说明已核对。',
          ),
        },
      );
      h.providers.ensureBuiltinTools();
      registerWorkspaceTool(
        h.providers, name: 'catalog_lookup', policy: OxToolPolicy.ask,
        handler: (args) async {
          executed.add(args['key'] as String);
          return 'entry-${args['key']}';
        },
      );
      registerWorkspaceTool(
        h.providers, name: 'catalog_disabled',
        handler: (_) async => throw StateError('disabled'),
      );
      h.providers.toolRegistry.setEnabled('catalog_disabled', false);
      registerWorkspaceTool(
        h.providers, name: 'catalog_denied', policy: OxToolPolicy.deny,
        handler: (_) async => throw StateError('denied'),
      );
      registerWorkspaceTool(
        h.providers, name: 'catalog_agent_disabled',
        handler: (_) async => throw StateError('disabled for agent'),
      );
      final owner = h.providers.activeAgentById('agent_proto')!;
      h.providers.upsertAgent(owner.copyWith(disabledTools: {'catalog_agent_disabled'}));

      expect(await h.runtime.sendMessageWithActiveConfig('核对目录 D-7。'), isTrue);
      final reply = h.runtime.messages.last;
      expect(h.recorded, hasLength(2));
      expect(h.recorded.map((request) => request.uri.path), everyElement('/v1/responses'));
      expect(reply.approvalStatus, OxApprovalStatus.pending);
      expect(reply.toolChain.single.toolName, 'catalog_lookup');
      expect(executed, isEmpty);
      final first = h.recorded.first.body;
      final second = h.recorded[1].body;
      final tools = (first['tools'] as List).cast<Map>();
      final native = tools.singleWhere((tool) => tool['type'] == 'tool_search');
      expect(native['execution'], 'client');
      expect(native['parameters']['required'], ['goal']);
      expect(tools.map((tool) => tool['name']), contains('skill_read'));
      expect(tools.map((tool) => tool['name']), isNot(contains('catalog_lookup')));
      expect(first, isNot(contains('previous_response_id')));
      expect(first['instructions'], contains('# OX.md'));
      expect(first['instructions'], contains('按需操作说明'));
      expect(first['instructions'], contains('ox-tools.md'));
      expect(first['instructions'], isNot(contains('catalog_lookup')));
      expect(first['instructions'], isNot(contains('catalog_disabled')));
      expect(first['instructions'], isNot(contains('catalog_denied')));
      expect(first['instructions'], isNot(contains('catalog_agent_disabled')));
      expect(first['parallel_tool_calls'], isFalse);
      expect(first['store'], isTrue);
      expect(second['previous_response_id'], 'resp_search');
      expect(second['store'], isTrue);
      expect(second['tools'], first['tools']);
      expect(second['instructions'], first['instructions']);
      expect(second['prompt_cache_key'], 'catalogue-contract');
      expect(second['input'], [
        {
          'type': 'tool_search_output',
          'execution': 'client',
          'status': 'completed',
          'call_id': 'call_search',
          'tools': [
            {
              'type': 'function',
              'name': 'catalog_lookup',
              'description': 'Read structured entry by key',
              'defer_loading': true,
              'parameters': {
                'type': 'object',
                'properties': {'key': {'type': 'string'}},
                'required': ['key'],
              },
            },
          ],
        },
      ]);

      final finished = Completer<void>();
      void finish() {
        if (!finished.isCompleted && reply.deliveryState != 'streaming' &&
            reply.approvalStatus != OxApprovalStatus.pending) {
          finished.complete();
        }
      }
      h.runtime.addListener(finish);
      try {
        h.runtime.resolveApproval(reply.id, OxApprovalStatus.approved);
        await finished.future.timeout(const Duration(seconds: 8));
      } finally {
        h.runtime.removeListener(finish);
      }
      expect(executed, ['D-7']);
      expect(reply.text, '目录已核对。');
      expect(reply.toolChain.single.success, isTrue);
      expect(h.recorded, hasLength(3));
      final afterApproval = h.recorded.last.body;
      expect(afterApproval['previous_response_id'], 'resp_lookup');
      expect(afterApproval['input'], [
        {'type': 'function_call_output', 'call_id': 'call_lookup', 'output': 'entry-D-7'},
      ]);

      expect(await h.runtime.sendMessageWithActiveConfig('阅读应用操作说明。'), isTrue);
      expect(h.recorded, hasLength(5));
      final nextTurn = h.recorded[3].body;
      expect(nextTurn, isNot(contains('previous_response_id')));
      expect(
        (nextTurn['input'] as List).whereType<Map>()
            .map((item) => item['type']),
        isNot(contains('tool_search_output')),
      );
      expect(h.recorded.last.body['previous_response_id'], 'resp_guide');
      expect(
        _skillOutput(h.recorded.last, 'openai-responses', 'call_read_guide'),
        contains('# OrionekoX 应用操作'),
      );
      expect(h.runtime.messages.last.text, '操作说明已核对。');
    });

    for (final scenario in ['关闭', '旧模型', 'GPT-5.4 nano', '禁用上游存储']) {
      test('Responses Tool Search 在$scenario时沿用普通工具声明', () async {
        final model = switch (scenario) {
          '旧模型' => 'gpt-5.3',
          'GPT-5.4 nano' => 'gpt-5.4-nano-2026-03-17',
          _ => 'gpt-5.4',
        };
        final h = await setupProtocolHarness(
          buildProvider: (port) => OxProviderConfig(
            id: 'responses_search_off',
            name: 'Responses',
            endpoint: 'http://127.0.0.1:$port/v1',
            authType: 'none',
            protocol: 'openai-responses',
            models: [model],
            selectedModel: model,
            nativeToolSearch: true,
            responsesToolSearch: scenario != '关闭',
            extraBody: scenario == '禁用上游存储' ? '{"store":false}' : '',
          ),
          onRequest: (request, _, _) =>
              _responsesReply(request.response, id: 'resp_plain', text: '已核对。'),
        );
        registerWorkspaceTool(h.providers, name: 'catalog_lookup', handler: (_) async => 'unused');
        expect(await h.runtime.sendMessageWithActiveConfig('核对目录。'), isTrue);
        final body = h.recorded.single.body;
        final tools = (body['tools'] as List).cast<Map>();
        expect(tools.map((tool) => tool['type']), everyElement('function'));
        expect(tools.map((tool) => tool['name']), contains('catalog_lookup'));
        expect(body, isNot(contains('previous_response_id')));
        final lookup = tools.singleWhere((tool) => tool['name'] == 'catalog_lookup');
        expect(lookup, isNot(contains('defer_loading')));
        expect(body['store'], scenario == '禁用上游存储' ? false : null);
        expect(h.runtime.messages.last.text, '已核对。');
      });
    }

    test('审批前更新常驻记忆，会结束引用旧正文的 Responses 续轮', () async {
      final h = await setupProtocolHarness(
        buildProvider: (port) => OxProviderConfig(
          id: 'responses_memory',
          name: 'Responses',
          endpoint: 'http://127.0.0.1:$port/v1',
          authType: 'none',
          protocol: 'openai-responses',
          models: const ['gpt-5.4'],
          selectedModel: 'gpt-5.4',
          responsesToolSearch: true,
        ),
        onRequest: (request, index, _) => index == 1
            ? _responsesReply(
                request.response, id: 'resp_search', items: [_catalogSearch],
              )
            : _responsesReply(
                request.response, id: 'resp_lookup', previous: 'resp_search',
                items: [_catalogLookup],
              ),
      );
      h.providers.ensureBuiltinTools();
      const initial = OxMemoryRecord(
        id: 'catalog-note', layer: OxMemoryLayer.l3, agentId: 'agent_proto',
        content: '旧目录放在木匣中。',
      );
      h.providers.memoryStore.upsert(initial);
      var called = false;
      registerWorkspaceTool(
        h.providers, name: 'catalog_lookup', policy: OxToolPolicy.ask,
        handler: (_) async {
          called = true;
          return 'entry-D-7';
        },
      );
      expect(await h.runtime.sendMessageWithActiveConfig('核对目录 D-7。'), isTrue);
      final reply = h.runtime.messages.last;
      expect(h.recorded, hasLength(2));
      expect(h.recorded.first.body['instructions'], contains(initial.content));
      expect(reply.approvalStatus, OxApprovalStatus.pending);
      final saved = h.providers.memoryStore.recordsOf('agent_proto').single;
      h.providers.memoryStore.upsert(
        saved.copyWith(content: '现在的目录放在绿盒里。'), replacing: saved,
      );
      final finished = Completer<void>();
      void finish() {
        if (!finished.isCompleted && reply.deliveryState == 'failed') {
          finished.complete();
        }
      }
      h.runtime.addListener(finish);
      try {
        h.runtime.resolveApproval(reply.id, OxApprovalStatus.approved);
        await finished.future.timeout(const Duration(seconds: 8));
      } finally {
        h.runtime.removeListener(finish);
      }
      expect(called, isFalse);
      expect(h.recorded, hasLength(2));
      expect(h.runtime.lastErrorMessage, contains('常驻记忆来源已更改'));
    });

    for (final scenario in ['响应标识不匹配', '上一响应不匹配', '重复调用标识', '未加载函数', '撤销工具授权']) {
      test('Responses Tool Search 阻断$scenario', () async {
        late final OxAppProviders providers;
        final executed = <String>[];
        final h = await setupProtocolHarness(
          buildProvider: (port) => OxProviderConfig(
            id: 'responses_search_invalid',
            name: 'Responses',
            endpoint: 'http://127.0.0.1:$port/v1',
            authType: 'none',
            protocol: 'openai-responses',
            models: const ['gpt-5.4'],
            selectedModel: 'gpt-5.4',
            responsesToolSearch: true,
          ),
          onRequest: (request, index, _) {
            if (index == 1) {
              if (scenario == '撤销工具授权') {
                providers.toolRegistry.setEnabled('catalog_lookup', false);
              }
              return _responsesReply(
                request.response,
                id: 'resp_search',
                createdId: scenario == '响应标识不匹配' ? 'resp_different' : null,
                items: [_catalogSearch],
              );
            }
            return _responsesReply(
              request.response,
              id: 'resp_lookup',
              previous: scenario == '上一响应不匹配' ? 'resp_different' : 'resp_search',
              items: [
                switch (scenario) {
                  '重复调用标识' => _catalogSearch,
                  '未加载函数' => {
                    ..._catalogLookup,
                    'name': 'other_lookup',
                    'namespace': 'other_lookup',
                  },
                  _ => _catalogLookup,
                },
              ],
            );
          },
        );
        providers = h.providers;
        for (final name in ['catalog_lookup', 'other_lookup']) {
          registerWorkspaceTool(
            providers, name: name, handler: (_) async {
              executed.add(name);
              return 'entry';
            },
          );
        }
        expect(await h.runtime.sendMessageWithActiveConfig('核对目录。'), isTrue);
        expect(h.recorded, hasLength(
          scenario == '响应标识不匹配' || scenario == '撤销工具授权' ? 1 : 2,
        ));
        expect(executed, isEmpty);
        expect(h.runtime.messages.last.deliveryState, 'failed');
        expect(h.runtime.messages.last.toolChain, isEmpty);
      });
    }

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

    for (final scenario in ['发现并执行', '撤权阻断续轮', '旧模型保持普通调用']) {
      test('Anthropic Tool Search $scenario', () async {
        const path = 'evening-plan.md';
        const text = '晚班阅览计划。';
        const args = {'path': path, 'content': text, 'scope': 'agent'};
        const discovered = {
          'type': 'tool_search_tool_result',
          'tool_use_id': 'srvtoolu_catalogue',
          'content': {
            'type': 'tool_search_tool_search_result',
            'tool_references': [
              {'type': 'tool_reference', 'tool_name': 'workspace_write'},
            ],
          },
        };
        final native = scenario != '旧模型保持普通调用';
        final revoke = scenario == '撤权阻断续轮';
        final model = native ? 'claude-sonnet-4-6' : 'claude-opus-4-1-20250805';
        final h = await setupProtocolHarness(
          buildProvider: (port) => OxProviderConfig(
            id: 'anthropic_tool_search',
            name: 'Claude',
            endpoint: 'http://127.0.0.1:$port/v1',
            protocol: 'anthropic',
            models: [model],
            selectedModel: model,
            nativeToolSearch: true,
          ),
          onRequest: (request, index, _) async {
            final response = request.response;
            response.headers.contentType = ContentType(
              'text',
              'event-stream',
              charset: 'utf-8',
            );
            void event(String type, int index, Map<String, Object?> block) {
              final key = type == 'content_block_delta' ? 'delta' : 'content_block';
              response.write('event: $type\ndata: ${jsonEncode({
                'type': type,
                'index': index,
                if (type != 'content_block_stop') key: block,
              })}\n\n');
            }

            if (index == 1) {
              if (native) {
                event('content_block_start', 0, {
                  'type': 'text', 'text': '正在找编目工具。',
                });
                event('content_block_stop', 0, {});
                event('content_block_start', 1, {
                  'type': 'server_tool_use',
                  'id': 'srvtoolu_catalogue',
                  'name': 'tool_search_tool_bm25',
                });
                for (final part in ['{"query":', '"保存工作区文本","limit":2}']) {
                  event('content_block_delta', 1, {
                    'type': 'input_json_delta', 'partial_json': part,
                  });
                }
                event('content_block_stop', 1, {});
                event('content_block_start', 2, discovered);
                event('content_block_stop', 2, {});
              }
              final toolIndex = native ? 3 : 0;
              event('content_block_start', toolIndex, {
                'type': 'tool_use',
                'id': 'toolu_catalogue',
                'name': 'workspace_write',
                'input': <String, dynamic>{},
              });
              event('content_block_delta', toolIndex, {
                'type': 'input_json_delta',
                'partial_json': jsonEncode(args),
              });
              event('content_block_stop', toolIndex, {});
            } else {
              event('content_block_delta', 0, {
                'type': 'text_delta', 'text': '阅览计划已保存。',
              });
            }
            writeSuccessfulStreamEnd(response, 'anthropic', usedTool: index == 1);
            await response.close();
          },
        );
        h.providers.ensureBuiltinTools();
        h.providers.toolRegistry.setEnabled('shell_exec', false);

        expect(await h.runtime.sendMessageWithActiveConfig('保存阅览计划。'), isTrue);
        expect(h.recorded, hasLength(1));
        final first = h.recorded.single;
        expect(first.uri.path, '/v1/messages');
        expect(first.headers['anthropic-version'], '2023-06-01');
        final tools = {
          for (final row in (first.body['tools'] as List).whereType<Map>())
            row['name']: row,
        };
        expect(tools.containsKey('shell_exec'), isFalse);
        expect(tools['skill_read']?.containsKey('defer_loading'), isFalse);
        if (native) {
          expect(tools['tool_search_tool_bm25'], {
            'name': 'tool_search_tool_bm25',
            'type': 'tool_search_tool_bm25_20251119',
          });
          expect(tools['workspace_write']?['defer_loading'], isTrue);
        } else {
          expect(tools.containsKey('tool_search_tool_bm25'), isFalse);
          expect(tools['workspace_write']?.containsKey('defer_loading'), isFalse);
        }
        expect(tools['workspace_write']?['input_schema']['required'], ['path', 'content']);

        final reply = h.runtime.messages.last;
        expect(reply.approvalStatus, OxApprovalStatus.pending);
        expect(reply.toolChain.single.toolName, 'workspace_write');
        expect(reply.toolChain.single.callId, 'toolu_catalogue');
        expect(
          h.providers.workspaceStore.byPath(path, ownerId: 'agent_proto'),
          isNull,
        );
        final finished = Completer<void>();
        var revoked = false;
        void complete() {
          if (revoke && !revoked && reply.toolChain.single.success) {
            revoked = true;
            h.providers.toolRegistry.setEnabled('workspace_write', false);
          }
          if (!finished.isCompleted &&
              (reply.deliveryState == 'sent' || reply.deliveryState == 'failed')) {
            finished.complete();
          }
        }

        h.runtime.addListener(complete);
        try {
          h.runtime.resolveApproval(reply.id, OxApprovalStatus.approved);
          await finished.future.timeout(const Duration(seconds: 5));
        } finally {
          h.runtime.removeListener(complete);
        }
        expect(reply.toolChain.single.success, isTrue);
        expect(
          h.providers.workspaceStore.byPath(path, ownerId: 'agent_proto')?.content,
          text,
        );

        if (revoke) {
          expect(revoked, isTrue);
          expect(h.recorded, hasLength(1));
          expect(h.runtime.lastErrorMessage, contains('工具搜索授权已更改'));
        } else {
          expect(h.recorded, hasLength(2));
          expect(h.recorded.last.body['tools'], first.body['tools']);
          final messages = h.recorded.last.body['messages'] as List;
          expect((messages[messages.length - 2] as Map)['content'], [
            if (native) ...[
              {'type': 'text', 'text': '正在找编目工具。'},
              {
                'type': 'server_tool_use',
                'id': 'srvtoolu_catalogue',
                'name': 'tool_search_tool_bm25',
                'input': {'query': '保存工作区文本', 'limit': 2},
              },
              discovered,
            ],
            {
              'type': 'tool_use',
              'id': 'toolu_catalogue',
              'name': 'workspace_write',
              'input': args,
            },
          ]);
          final result = ((messages.last as Map)['content'] as List).single as Map;
          expect(result['type'], 'tool_result');
          expect(result['tool_use_id'], 'toolu_catalogue');
          expect(result['content'], contains('已写入 Agent 工作区文件 $path'));
          expect(reply.text, '阅览计划已保存。');
        }
      });
    }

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
            {
              'name': 'ox-tools.md',
              'description': '工具目录、主动联系、确认与回执',
              'version': '5',
              'source': 'module',
            },
            {
              'name': 'ox-memory.md',
              'description': '记忆分层、检索、写入与来源',
              'version': '2',
              'source': 'module',
            },
            {
              'name': 'ox-app.md',
              'description': '应用工作区、作品与桌面卡片',
              'version': '2',
              'source': 'module',
            },
            {
              'name': 'ox-container.md',
              'description': '本机 Ubuntu 容器与 CLI',
              'version': '1',
              'source': 'module',
            },
            {
              'name': 'ox-devices.md',
              'description': '已配对电脑、Android 系统操作、手机副屏与共享文件',
              'version': '5',
              'source': 'module',
            },
            {
              'name': 'netease-cloud-music.md',
              'description': '网易云音乐播放进度、歌词与队列',
              'version': '2',
              'source': 'module',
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

  group('跨协议工具审批、多轮续调、取消与失败恢复', () {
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

  group('协议持久化恢复后经 sendMessageWithActiveConfig 发送与多轮续调', () {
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
    test('自定义 Provider 显式协议持久化恢复后连续八轮调用后收到正文', () async {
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
          if (requests > 8) {
            request.response.write(
              'data: {"type":"content_block_delta","index":0,'
              '"delta":{"type":"text_delta","text":"finished"}}\n\n',
            );
            writeSuccessfulStreamEnd(request.response, 'anthropic');
            await request.response.close();
            return;
          }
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
      expect(requests, 9);
      expect(toolRuns, 8);
      expect(h.recorded.first.uri.path, '/v1/messages');
      expect(h.recorded.first.headers['x-api-key'], 'synth-persisted-key');
      expect(restoredRuntime.messages.last.deliveryState, 'sent');
      expect(restoredRuntime.messages.last.text, 'finished');
      expect(restoredRuntime.activeOperationToken, isNull);
    });
  });
}
