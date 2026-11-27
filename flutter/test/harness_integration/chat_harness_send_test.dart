import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/harness/harness_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

/// 本地桥接替身：按真实桥接的路由与 NDJSON 行为应答。
class _Bridge {
  _Bridge(this._server) {
    _server.listen(_handle);
  }

  static Future<_Bridge> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return _Bridge(server);
  }

  final HttpServer _server;
  final List<String> turnTexts = <String>[];
  final Completer<void> firstTurnReached = Completer<void>();
  final Completer<void> release = Completer<void>();

  /// 首个事件后是否挂起，用于取消测试。
  bool holdStream = false;

  /// 是否在 done 之前断开。
  bool truncate = false;

  /// 是否返回 error 事件。
  bool failTurn = false;
  Map<String, Object?> doneFields = {};

  int _counter = 0;

  String get baseUrl => 'http://127.0.0.1:${_server.port}';

  Future<void> close() async {
    if (!release.isCompleted) release.complete();
    await _server.close(force: true);
  }

  Future<void> _handle(HttpRequest request) async {
    final raw = await request.fold<List<int>>(
      <int>[],
      (buffer, chunk) => buffer..addAll(chunk),
    );
    final path = request.uri.path;

    if (path == '/v1/sessions' && request.method == 'POST') {
      _counter += 1;
      _json(request, 201, <String, dynamic>{
        'ok': true,
        'session': <String, dynamic>{
          'session_id': 'oxs_${_counter.toString().padLeft(16, '0')}',
          'native_session': '',
        },
      });
      return;
    }

    final turn = RegExp(r'^/v1/sessions/([^/]+)/turns$').firstMatch(path);
    if (turn != null) {
      final sessionId = turn.group(1)!;
      final body = jsonDecode(utf8.decode(raw)) as Map<String, dynamic>;
      turnTexts.add(body['text']?.toString() ?? '');
      if (!firstTurnReached.isCompleted) firstTurnReached.complete();

      request.response.bufferOutput = false;
      request.response.headers.contentType =
          ContentType('application', 'x-ndjson', charset: 'utf-8');
      request.response.write(
        '${jsonEncode(<String, dynamic>{
          'type': 'session',
          'session_id': sessionId,
          'native_session': 'native-$sessionId',
        })}\n',
      );
      await request.response.flush();
      request.response.write(
        '${jsonEncode(<String, dynamic>{
          'type': 'text',
          'session_id': sessionId,
          'text': '首段',
        })}\n',
      );
      await request.response.flush();

      if (holdStream) await release.future;

      if (truncate) {
        await request.response.close();
        return;
      }
      if (failTurn) {
        request.response.write(
          '${jsonEncode(<String, dynamic>{
            'type': 'error',
            'session_id': sessionId,
            'message': '后端拒绝执行',
          })}\n',
        );
        await request.response.close();
        return;
      }
      request.response.write(
        '${jsonEncode(<String, dynamic>{
          'type': 'tool_call',
          'session_id': sessionId,
          'id': 'call-1',
          'name': 'echo',
          'arguments': '{}',
        })}\n',
      );
      await request.response.flush();
      request.response.write(
        '${jsonEncode(<String, dynamic>{
          'type': 'tool_result',
          'session_id': sessionId,
          'id': 'call-1',
          'name': 'echo',
          'arguments': '{"text":"hi"}',
          'content': 'echo:hi',
          'is_error': false,
        })}\n',
      );
      await request.response.flush();
      request.response.write(
        '${jsonEncode(<String, dynamic>{
          'type': 'done',
          'session_id': sessionId,
          'text': '首段完成',
          'native_session': 'native-$sessionId',
          ...doneFields,
        })}\n',
      );
      await request.response.close();
      return;
    }

    final session = RegExp(r'^/v1/sessions/([^/]+)$').firstMatch(path);
    if (session != null) {
      _json(request, 200, <String, dynamic>{
        'ok': true,
        'session': <String, dynamic>{
          'session_id': session.group(1),
          'native_session': '',
        },
      });
      return;
    }

    _json(request, 404, <String, dynamic>{'ok': false});
  }

  void _json(HttpRequest request, int code, Map<String, dynamic> payload) {
    request.response.statusCode = code;
    request.response.headers.contentType =
        ContentType('application', 'json', charset: 'utf-8');
    request.response.write(jsonEncode(payload));
    request.response.close();
  }
}

void main() {
  late _Bridge bridge;
  late Directory tempDir;
  late OxAppProviders providers;
  late OxChatRuntimeController runtime;

  setUp(() async {
    bridge = await _Bridge.start();
    tempDir = await Directory.systemTemp.createTemp('harness_send_');
    providers = OxAppProviders(
      persistence: OxPersistenceService(
        filePath: '${tempDir.path}${Platform.pathSeparator}state.json',
      ),
      harnessService: OxHarnessService.fromStatePath(
        '${tempDir.path}${Platform.pathSeparator}state.json',
      ),
    );
    providers.upsertAgent(
      OxAgentSummary(
        id: 'harness_agent',
        name: 'Harness 助手',
        harness: 'claude',
        harnessEndpoint: bridge.baseUrl,
        harnessAuthType: 'none',
        harnessCwd: tempDir.path,
      ),
    );
    runtime = OxChatRuntimeController(
      appProviders: providers,
      persistence: providers.persistence,
      seedInitialDemo: false,
    );
    runtime.createSession('测试会话', agentId: 'harness_agent');
  });

  tearDown(() async {
    runtime.dispose();
    await bridge.close();
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  group('发送分流', () {
    test('角色卡开场白不进入首次宿主回合', () async {
      providers.upsertAgent(
        OxAgentSummary(
          id: 'station_card',
          name: '夜班员',
          harness: 'claude',
          harnessEndpoint: bridge.baseUrl,
          harnessAuthType: 'none',
          harnessCwd: tempDir.path,
          characterCardJson: '{"version":2,"data":{"first_mes":"LOCAL_CARD_GREETING"}}',
        ),
      );
      runtime.createSession('独立车站', agentId: 'station_card');
      expect(runtime.messages.single.text, 'LOCAL_CARD_GREETING');
      expect(bridge.turnTexts, isEmpty);
      expect(await runtime.sendMessageWithActiveConfig('校对班次'), true);
      await bridge.firstTurnReached.future.timeout(const Duration(seconds: 5));
      expect(bridge.turnTexts, hasLength(1));
      expect(bridge.turnTexts.single, contains('校对班次'));
      expect(bridge.turnTexts.single, isNot(contains('LOCAL_CARD_GREETING')));
    });

    test('远端对话保存本轮主机，之后调整连接仍可从设备页找回', () async {
      expect(runtime.remoteConversations, isEmpty);
      await runtime.sendMessageWithActiveConfig('核对远程记录');
      await bridge.firstTurnReached.future.timeout(const Duration(seconds: 5));
      final entry = runtime.remoteConversations.single;
      expect(entry.session.id, runtime.activeSessionId);
      expect(entry.reply.remoteOrigin, bridge.baseUrl);
      final agent = providers.activeAgentById('harness_agent')!;
      providers.upsertAgent(agent.copyWith(harnessEndpoint: 'https://other.example'));
      expect(runtime.remoteConversations.single.reply.remoteOrigin, bridge.baseUrl);
      expect(OxChatMessage.fromJson(entry.reply.toJson()).remoteOrigin, bridge.baseUrl);
    });

    test('旧会话只有在主机回执、原生 ID 和回复正文都相符时恢复来源', () async {
      await runtime.sendMessageWithActiveConfig('找到旧记录');
      final latest = runtime.messages.last;
      for (var i = 0; latest.deliveryState == 'streaming' && i < 100; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(latest.deliveryState, 'sent');
      expect(latest.nativeSession, isNotEmpty);
      latest.remoteOrigin = '';
      final agent = providers.activeAgentById('harness_agent')!;
      providers.upsertAgent(agent.copyWith(harnessEndpoint: 'https://other.example'));
      await runtime.recoverRemoteOrigins();
      expect(runtime.remoteConversations, isEmpty);
      providers.upsertAgent(agent);
      final original = latest.text;
      latest.text = '手动改写的消息';
      await runtime.recoverRemoteOrigins();
      expect(runtime.remoteConversations, isEmpty);
      latest.text = original;
      await runtime.recoverRemoteOrigins();
      expect(runtime.remoteConversations.single.reply.remoteOrigin, bridge.baseUrl);
      final saved = providers.persistence!.loadSync()['chatMessages'][runtime.activeSessionId] as List;
      expect(saved.last['remoteOrigin'], bridge.baseUrl);
    });

    test('配置了 Harness 的 Agent 无需 Provider 即可发送', () async {
      // 未配置任何 Provider 的可用性检查：Harness 分支不应依赖它。
      final sent = await runtime.sendMessageWithActiveConfig('你好');
      expect(sent, isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 400));
      final messages = runtime.messages;
      expect(messages, hasLength(2));
      expect(messages.first.isUser, isTrue);
      expect(messages.first.text, '你好');
      expect(messages.last.isUser, isFalse);
      // 诊断：失败时把错误信息带出来。
      expect(
        messages.last.deliveryState,
        'sent',
        reason: 'lastError=${runtime.lastErrorMessage} '
            'text=${messages.last.text}',
      );
      expect(messages.last.text, '首段完成');
    });

    for (final sample in [
      (
        metrics: <String, Object?>{'input_tokens': 31, 'output_tokens': 7, 'elapsed_ms': 1260},
        input: 31, output: 7, elapsed: '1.26s',
      ),
      (
        metrics: <String, Object?>{'input_tokens': 0, 'output_tokens': 0, 'elapsed_ms': 0},
        input: 0, output: 0, elapsed: '0ms',
      ),
      (
        metrics: <String, Object?>{'input_tokens': -1, 'output_tokens': 4, 'elapsed_ms': '200'},
        input: null, output: 4, elapsed: '',
      ),
      (metrics: null, input: null, output: null, elapsed: ''),
    ]) {
      test('Host 轮次用量与耗时保存在原回复 ${sample.metrics}', () async {
        bridge.doneFields = {
          'context': {
            'prompt_tokens': 9000,
            'usage': {'input_tokens': 9000, 'output_tokens': 600},
          },
          if (sample.metrics != null) 'turn_metrics': sample.metrics,
        };
        final done = Completer<void>();
        runtime.addListener(() {
          final reply = runtime.messages.lastOrNull;
          if (reply != null && !reply.isUser &&
              reply.deliveryState == 'sent' && !done.isCompleted) {
            done.complete();
          }
        });
        expect(await runtime.sendMessageWithActiveConfig('用量'), isTrue);
        await done.future.timeout(const Duration(seconds: 5));
        final reopened = OxChatRuntimeController(
          appProviders: providers,
          persistence: providers.persistence,
          seedInitialDemo: false,
        );
        addTearDown(reopened.dispose);
        for (final reply in [runtime.messages.last, reopened.messages.last]) {
          expect(reply.hasInputUsage ? reply.inputTokens : null, sample.input);
          expect(reply.hasOutputUsage ? reply.outputTokens : null, sample.output);
          expect(reply.formatLatency(), sample.elapsed);
        }
      });
    }

    test('未配置桥接地址时保留输入并给出可操作提示', () async {
      providers.upsertAgent(
        const OxAgentSummary(
          id: 'harness_agent',
          name: 'Harness 助手',
          harness: 'claude',
          harnessEndpoint: '',
        ),
      );
      final sent = await runtime.sendMessageWithActiveConfig('你好');

      expect(sent, isFalse);
      expect(runtime.lastErrorMessage, contains('桥接地址未配置'));
      // 输入没有被吞掉：草稿仍在。
      expect(runtime.messages, isEmpty);
    });

    test('API Agent 仍走原 SSE 分支', () async {
      providers.upsertAgent(
        const OxAgentSummary(id: 'api_agent', name: 'API 助手'),
      );
      runtime.createSession('API 会话', agentId: 'api_agent');
      final sent = await runtime.sendMessageWithActiveConfig('你好');

      // 没有可用 Provider，SSE 分支按原逻辑拒绝并提示。
      expect(sent, isFalse);
      expect(runtime.lastErrorMessage, contains('服务商或模型'));
    });

    test('双击发送不会产生两个并行请求', () async {
      bridge.holdStream = true;
      final first = runtime.sendMessageWithActiveConfig('第一次');
      final second = await runtime.sendMessageWithActiveConfig('第二次');

      expect(await first, isTrue);
      expect(second, isFalse);
      expect(runtime.lastErrorMessage, contains('上一轮仍在进行'));

      bridge.release.complete();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      // 只入库一次用户输入。
      expect(
        runtime.messages.where((m) => m.isUser).length,
        1,
      );
    });
  });

  group('身份与归属', () {
    test('用户输入只入库一次且回复带 turnId', () async {
      await runtime.sendMessageWithActiveConfig('身份测试');
      await Future<void>.delayed(const Duration(milliseconds: 400));

      final messages = runtime.messages;
      final user = messages.firstWhere((m) => m.isUser);
      final reply = messages.firstWhere((m) => !m.isUser);
      expect(messages.where((m) => m.isUser), hasLength(1));
      expect(reply.turnId, user.id);
      expect(reply.backend, 'claude');
      expect(reply.nativeSession, isNotEmpty);
    });

    test('第二轮复用同一桥接会话', () async {
      await runtime.sendMessageWithActiveConfig('第一问');
      await Future<void>.delayed(const Duration(milliseconds: 400));
      await runtime.sendMessageWithActiveConfig('第二问');
      await Future<void>.delayed(const Duration(milliseconds: 400));

      final config = providers.resolveHarnessConfig(
        providers.resolveAgent('harness_agent'),
      );
      final bridgeId = await providers.harnessService.bridgeOf(
        runtime.activeSessionId,
        config,
      );
      expect(bridgeId, isNotEmpty);
      // 第二轮请求里带上了历史。
      expect(bridge.turnTexts, hasLength(2));
      expect(bridge.turnTexts.last, contains('第二问'));
    });

    test('切到别的会话后晚回不写入原会话以外的消息', () async {
      bridge.holdStream = true;
      await runtime.sendMessageWithActiveConfig('会话一的问题');
      final originSession = runtime.activeSessionId;

      // 切到新会话。
      runtime.createSession('另一个会话', agentId: 'harness_agent');
      expect(runtime.activeSessionId, isNot(originSession));

      bridge.release.complete();
      await Future<void>.delayed(const Duration(milliseconds: 400));

      // 原会话仍持有它自己的两条消息。
      final originMessages = runtime.messagesOf(originSession);
      expect(originMessages, hasLength(2));
      // 新会话没有被写入。
      expect(runtime.messages, isEmpty);
    });
  });

  group('事件投影', () {
    test('正文、工具与原始事件都落到回复上', () async {
      await runtime.sendMessageWithActiveConfig('投影测试');
      await Future<void>.delayed(const Duration(milliseconds: 400));

      final reply = runtime.messages.firstWhere((m) => !m.isUser);
      expect(reply.text, '首段完成');
      expect(reply.toolChain, hasLength(1));
      expect(reply.toolChain.first.toolName, 'echo');
      expect(reply.toolChain.first.callId, 'call-1');
      expect(reply.toolChain.first.argsSummary, '{"text":"hi"}');
      expect(reply.toolChain.first.outputSummary, 'echo:hi');
      expect(reply.toolChain.first.isError, isFalse);
      // 原始事件原样保留。
      expect(reply.harnessEvents, isNotEmpty);
      expect(
        reply.harnessEvents.any((e) => e['type'] == 'tool_call'),
        isTrue,
      );
      expect(
        reply.harnessEvents.firstWhere((e) => e['type'] == 'tool_call')['id'],
        'call-1',
      );
    });

    test('失败事件把回复标为失败并保留已收到内容', () async {
      bridge.failTurn = true;
      await runtime.sendMessageWithActiveConfig('失败测试');
      await Future<void>.delayed(const Duration(milliseconds: 400));

      final reply = runtime.messages.firstWhere((m) => !m.isUser);
      expect(reply.deliveryState, 'failed');
      expect(reply.text, '首段');
      expect(runtime.lastErrorMessage, contains('后端拒绝执行'));
    });

    test('done 之前断流时标为失败', () async {
      bridge.truncate = true;
      await runtime.sendMessageWithActiveConfig('断流测试');
      await Future<void>.delayed(const Duration(milliseconds: 400));

      final reply = runtime.messages.firstWhere((m) => !m.isUser);
      expect(reply.deliveryState, 'failed');
      expect(runtime.lastErrorMessage, contains('done 之前结束'));
    });
  });

  group('停止', () {
    test('停止后本轮标记为中断并保留已收到内容', () async {
      bridge.holdStream = true;
      await runtime.sendMessageWithActiveConfig('停止测试');
      await bridge.firstTurnReached.future;
      await Future<void>.delayed(const Duration(milliseconds: 100));

      runtime.stopStream();
      await Future<void>.delayed(const Duration(milliseconds: 200));

      final reply = runtime.messages.firstWhere((m) => !m.isUser);
      expect(reply.deliveryState, 'interrupted');
      expect(reply.text, '首段');
      expect(runtime.phase, OxStreamPhase.idle);
    });

    test('停止后可以重新发送', () async {
      bridge.holdStream = true;
      await runtime.sendMessageWithActiveConfig('第一次');
      await bridge.firstTurnReached.future;
      runtime.stopStream();
      await Future<void>.delayed(const Duration(milliseconds: 200));

      bridge.holdStream = false;
      final resent = await runtime.sendMessageWithActiveConfig('第二次');
      expect(resent, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 400));

      final replies = runtime.messages.where((m) => !m.isUser).toList();
      expect(replies, hasLength(2));
      expect(replies.first.deliveryState, 'interrupted');
      expect(replies.last.deliveryState, 'sent');
    });
  });

  group('历史行构造', () {
    test('中断的回复不作为完成回执', () async {
      bridge.holdStream = true;
      await runtime.sendMessageWithActiveConfig('第一问');
      await bridge.firstTurnReached.future;
      runtime.stopStream();
      await Future<void>.delayed(const Duration(milliseconds: 200));

      bridge.holdStream = false;
      bridge.turnTexts.clear();
      await runtime.sendMessageWithActiveConfig('第二问');
      await Future<void>.delayed(const Duration(milliseconds: 400));

      // 第二轮请求里，第一轮的中断回复不应被当作已完成的 final 行。
      final secondRequest = bridge.turnTexts.last;
      expect(secondRequest, contains('第二问'));
      // 中断回复没有完成回执，因此不会被当成已确认的历史重发；
      // 会话游标按「历史被改写」重建，并带上恢复提示。
      expect(secondRequest, contains('recovery_notice'));
      expect(secondRequest, isNot(contains('"final":true')));
    });
  });
}
