import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/harness/harness_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

/// 可编排事件序列的桥接替身。
class _ScriptedBridge {
  _ScriptedBridge(this._server) {
    _server.listen(_handle);
  }

  static Future<_ScriptedBridge> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return _ScriptedBridge(server);
  }

  final HttpServer _server;

  /// 本轮要发送的事件序列（不含 session 与 done）。
  List<Map<String, dynamic>> events = <Map<String, dynamic>>[];

  /// done 事件正文。
  String doneText = '完成';

  /// 是否在 done 之后保持连接。
  bool holdAfterDone = false;

  bool holdBeforeDone = false;
  String? requestedModel;
  static const approvalId = 'abcdabcdabcdabcdabcdabcdabcdabcd';
  final permission = Completer<String?>();
  int permissionPosts = 0;
  int permissionFailures = 0;
  bool emitPermissionEvent = true;

  /// 是否在 done 之前断开。
  bool truncateBeforeDone = false;

  final Completer<void> release = Completer<void>();
  int _counter = 0;

  String get baseUrl => 'http://127.0.0.1:${_server.port}';

  Future<void> close() async {
    if (!release.isCompleted) release.complete();
    if (!permission.isCompleted) permission.complete(null);
    await _server.close(force: true);
  }

  Future<void> _handle(HttpRequest request) async {
    final body = await request.fold<List<int>>(<int>[], (b, c) => b..addAll(c));
    final path = request.uri.path;

    if (path.endsWith('/permissions/$approvalId')) {
      permissionPosts++;
      if (permissionPosts <= permissionFailures) {
        _json(request, 503, {'ok': false});
        return;
      }
      permission.complete((jsonDecode(utf8.decode(body)) as Map)['decision'] as String);
      await Future<void>.delayed(const Duration(milliseconds: 150));
      _json(request, 200, {'ok': true});
      return;
    }

    if (path == '/v1/sessions' && request.method == 'POST') {
      requestedModel = (jsonDecode(utf8.decode(body)) as Map)['model'] as String?;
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
      request.response.bufferOutput = false;
      request.response.headers.contentType =
          ContentType('application', 'x-ndjson', charset: 'utf-8');
      for (final event in events) {
        final payload = Map<String, dynamic>.from(event);
        payload.putIfAbsent('session_id', () => sessionId);
        request.response.write('${jsonEncode(payload)}\n');
        await request.response.flush();
        if (event['type'] == 'permission_request') {
          final choice = await permission.future;
          if (choice == null) return;
          if (emitPermissionEvent) {
            request.response.write('${jsonEncode({
              'type': 'permission_answered', 'session_id': sessionId,
              'approval_id': approvalId, 'allowed': choice == 'allow_once',
            })}\n');
            await request.response.flush();
          }
        }
      }
      if (truncateBeforeDone) {
        await request.response.close();
        return;
      }
      if (holdBeforeDone) await release.future;
      request.response.write(
        '${jsonEncode(<String, dynamic>{
          'type': 'done',
          'session_id': sessionId,
          'text': doneText,
          'native_session': 'native-$sessionId',
        })}\n',
      );
      await request.response.flush();
      if (holdAfterDone) await release.future;
      await request.response.close();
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
  late _ScriptedBridge bridge;
  late Directory tempDir;
  late OxAppProviders providers;
  late OxChatRuntimeController runtime;

  setUp(() async {
    bridge = await _ScriptedBridge.start();
    tempDir = await Directory.systemTemp.createTemp('harness_events_');
    final statePath = '${tempDir.path}${Platform.pathSeparator}state.json';
    providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: statePath),
      harnessService: OxHarnessService.fromStatePath(statePath),
    );
    providers.upsertAgent(
      OxAgentSummary(
        id: 'h',
        name: 'H',
        harness: 'claude',
        harnessEndpoint: bridge.baseUrl,
        harnessAuthType: 'none',
        harnessCwd: tempDir.path,
        harnessModel: 'bridge-model',
      ),
    );
    runtime = OxChatRuntimeController(
      appProviders: providers,
      persistence: providers.persistence,
      seedInitialDemo: false,
    );
    runtime.createSession('事件测试', agentId: 'h');
  });

  tearDown(() async {
    runtime.dispose();
    await bridge.close();
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  OxChatMessage replyOf() => runtime.messages.firstWhere((m) => !m.isUser);

  for (final choice in [OxApprovalStatus.approved, OxApprovalStatus.rejected]) {
    test('Harness 审批归属与流终态：${choice.name}', () async {
      bridge.events = [
        {
          'type': 'permission_request',
          'approval_id': _ScriptedBridge.approvalId,
          'title': '读取文件',
          'detail': 'demo.txt',
        },
      ];
      final owner = runtime.activeSessionId;
      await runtime.sendMessageWithActiveConfig('问');
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final reply = replyOf();
      expect(runtime.harnessApprovalFor(reply.id)?.detail, 'demo.txt');
      expect(reply.approvalStatus, OxApprovalStatus.pending);

      runtime.createSession('另一会话', agentId: 'h');
      runtime.resolveApproval(reply.id, choice);
      expect(runtime.harnessApprovalFor(reply.id), isNull);
      expect(bridge.permissionPosts, 0);
      runtime.switchSession(owner);
      runtime.resolveApproval(reply.id, choice);
      runtime.resolveApproval(reply.id, choice);
      await Future<void>.delayed(const Duration(milliseconds: 350));
      expect(bridge.permissionPosts, 1);
      expect(await bridge.permission.future,
          choice == OxApprovalStatus.approved ? 'allow_once' : 'reject');
      expect(reply.approvalStatus, choice);
      expect(reply.deliveryState, 'sent');
    });
  }

  test('审批失败留在原卡，重试成功后先按 HTTP 回执确认', () async {
    bridge.permissionFailures = 1;
    bridge.emitPermissionEvent = false;
    bridge.holdBeforeDone = true;
    bridge.events = [
      {
        'type': 'permission_request',
        'approval_id': _ScriptedBridge.approvalId,
        'title': '读取文件',
        'detail': 'demo.txt',
      },
    ];

    Future<void> until(bool Function() ready) async {
      final observed = Completer<void>();
      void check() {
        if (ready() && !observed.isCompleted) observed.complete();
      }

      runtime.addListener(check);
      try {
        check();
        await observed.future.timeout(const Duration(seconds: 3));
      } finally {
        runtime.removeListener(check);
      }
    }

    await runtime.sendMessageWithActiveConfig('读取示例');
    await until(() => replyOf().approvalStatus == OxApprovalStatus.pending);
    final reply = replyOf();
    runtime.resolveApproval(reply.id, OxApprovalStatus.approved);
    await until(() => runtime.harnessApprovalFor(reply.id)?.error != null);
    expect(runtime.harnessApprovalFor(reply.id)?.error, contains('503'));
    expect(runtime.harnessApprovalFor(reply.id)?.submitting, isFalse);
    expect(runtime.lastErrorMessage, isNull);

    runtime.resolveApproval(reply.id, OxApprovalStatus.approved);
    await until(() => reply.approvalStatus == OxApprovalStatus.approved);
    expect(runtime.harnessApprovalFor(reply.id), isNull);
    expect(reply.deliveryState, 'streaming');
    expect(bridge.permissionPosts, 2);
    expect(await bridge.permission.future, 'allow_once');

    bridge.release.complete();
    await until(() => reply.deliveryState == 'sent');
  });

  group('正文增量与 done', () {
    test('增量拼接与 done 最终文本一致', () async {
      bridge.events = <Map<String, dynamic>>[
        <String, dynamic>{'type': 'text', 'text': '第一段'},
        <String, dynamic>{'type': 'text', 'text': '第二段'},
      ];
      bridge.doneText = '第一段第二段';
      await runtime.sendMessageWithActiveConfig('问');
      await Future<void>.delayed(const Duration(milliseconds: 400));

      expect(replyOf().text, '第一段第二段');
      expect(replyOf().deliveryState, 'sent');
    });

    test('done 文本优先于增量，避免分片丢失导致不完整', () async {
      bridge.events = <Map<String, dynamic>>[
        <String, dynamic>{'type': 'text', 'text': '只有前半'},
      ];
      bridge.doneText = '完整正文';
      await runtime.sendMessageWithActiveConfig('问');
      await Future<void>.delayed(const Duration(milliseconds: 400));

      expect(replyOf().text, '完整正文');
    });

    test('done 之后对端保持连接时仍及时完成', () async {
      bridge.holdAfterDone = true;
      bridge.events = <Map<String, dynamic>>[
        <String, dynamic>{'type': 'text', 'text': '正文'},
      ];
      bridge.doneText = '正文';

      final stopwatch = Stopwatch()..start();
      await runtime.sendMessageWithActiveConfig('问');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      stopwatch.stop();

      expect(replyOf().deliveryState, 'sent');
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 3)));
    });
  });

  group('原始事件保留', () {
    test('未知事件类型也原样保留', () async {
      bridge.events = <Map<String, dynamic>>[
        <String, dynamic>{
          'type': 'usage',
          'input_tokens': 12,
          'custom_field': <String, dynamic>{'nested': true},
        },
      ];
      await runtime.sendMessageWithActiveConfig('问');
      await Future<void>.delayed(const Duration(milliseconds: 400));

      final events = replyOf().harnessEvents;
      final usage = events.firstWhere((e) => e['type'] == 'usage');
      expect(usage['input_tokens'], 12);
      expect(usage['custom_field'], <String, dynamic>{'nested': true});
    });

    test('落盘回读保留原始 payload', () async {
      bridge.events = <Map<String, dynamic>>[
        <String, dynamic>{
          'type': 'tool_call',
          'id': 'c1',
          'name': 'echo',
          'arguments': '{"a":1}',
        },
      ];
      await runtime.sendMessageWithActiveConfig('问');
      await Future<void>.delayed(const Duration(milliseconds: 400));

      final reply = replyOf();
      final restored = OxChatMessage.fromJson(
        jsonDecode(jsonEncode(reply.toJson())) as Map<String, dynamic>,
      );
      expect(restored.harnessEvents, hasLength(reply.harnessEvents.length));
      final call = restored.harnessEvents.firstWhere(
        (e) => e['type'] == 'tool_call',
      );
      expect(call['id'], 'c1');
      expect(call['arguments'], '{"a":1}');
      expect(restored.turnId, reply.turnId);
      expect(restored.backend, 'claude');
    });
  });

  group('思考与状态', () {
    test('状态进状态字段，思考文本保持真实空态', () async {
      bridge.events = <Map<String, dynamic>>[
        <String, dynamic>{
          'type': 'status',
          'state': 'thinking',
          'message': '正在思考',
        },
        <String, dynamic>{'type': 'text', 'text': '正文'},
      ];
      bridge.doneText = '正文';
      await runtime.sendMessageWithActiveConfig('问');
      await Future<void>.delayed(const Duration(milliseconds: 400));

      final reply = replyOf();
      // 后端没有提供思考文本，思考字段保持为空。
      expect(reply.thinkingText, isEmpty);
      // 正文没有被状态污染。
      expect(reply.text, '正文');
    });

    test('后端未提供思考时保持空态，不用状态冒充', () async {
      bridge.events = <Map<String, dynamic>>[
        <String, dynamic>{'type': 'text', 'text': '只有正文'},
      ];
      bridge.doneText = '只有正文';
      await runtime.sendMessageWithActiveConfig('问');
      await Future<void>.delayed(const Duration(milliseconds: 400));

      expect(replyOf().thinkingText, isEmpty);
    });
  });

  group('工具配对', () {
    test('收到回执前保持等待，停止后只取消等待中的调用', () async {
      bridge.holdBeforeDone = true;
      bridge.events = [
        {'type': 'tool_call', 'id': 'a', 'name': 'read', 'arguments': '{}'},
        {
          'type': 'tool_result',
          'id': 'a',
          'name': 'read',
          'content': '已读取',
        },
        {'type': 'tool_call', 'id': 'b', 'name': 'list', 'arguments': '{}'},
      ];

      final waiting = Completer<void>();
      void observe() {
        if (waiting.isCompleted || runtime.messages.length < 2) return;
        if (replyOf().toolChain.length == 2) waiting.complete();
      }

      runtime.addListener(observe);
      final sent = runtime.sendMessageWithActiveConfig('查询目录');
      await waiting.future.timeout(const Duration(seconds: 2));
      runtime.removeListener(observe);
      final reply = replyOf();
      expect(bridge.requestedModel, 'bridge-model');
      expect(reply.modelLabel, 'bridge-model');
      expect(OxChatMessage.fromJson(reply.toJson()).modelLabel, 'bridge-model');
      expect(reply.toolChain.map((tool) => tool.resolvedOutcome), [
        OxToolCallOutcome.success,
        OxToolCallOutcome.pending,
      ]);

      runtime.stopStream();
      await sent;
      expect(reply.deliveryState, 'interrupted');
      expect(reply.toolChain.map((tool) => tool.resolvedOutcome), [
        OxToolCallOutcome.success,
        OxToolCallOutcome.cancelled,
      ]);
    });

    test('同名工具的多次调用按调用标识分别配对', () async {
      bridge.events = <Map<String, dynamic>>[
        <String, dynamic>{
          'type': 'tool_call',
          'id': 'c1',
          'name': 'echo',
          'arguments': '{"n":1}',
        },
        <String, dynamic>{
          'type': 'tool_call',
          'id': 'c2',
          'name': 'echo',
          'arguments': '{"n":2}',
        },
        <String, dynamic>{
          'type': 'tool_result',
          'id': 'c1',
          'name': 'echo',
          'content': 'out-1',
          'is_error': false,
        },
        <String, dynamic>{
          'type': 'tool_result',
          'id': 'c2',
          'name': 'echo',
          'content': 'out-2',
          'is_error': false,
        },
      ];
      await runtime.sendMessageWithActiveConfig('问');
      await Future<void>.delayed(const Duration(milliseconds: 400));

      final chain = replyOf().toolChain;
      expect(chain, hasLength(2));
      expect(chain[0].callId, 'c1');
      expect(chain[0].outputSummary, 'out-1');
      expect(chain[1].callId, 'c2');
      expect(chain[1].outputSummary, 'out-2');
    });

    test('交错返回的结果仍配到正确的调用', () async {
      bridge.events = <Map<String, dynamic>>[
        <String, dynamic>{
          'type': 'tool_call',
          'id': 'a',
          'name': 'read',
          'arguments': '{}',
        },
        <String, dynamic>{
          'type': 'tool_call',
          'id': 'b',
          'name': 'write',
          'arguments': '{}',
        },
        <String, dynamic>{
          'type': 'tool_result',
          'id': 'b',
          'name': 'write',
          'content': '写完成',
          'is_error': false,
        },
        <String, dynamic>{
          'type': 'tool_result',
          'id': 'a',
          'name': 'read',
          'content': '读完成',
          'is_error': false,
        },
      ];
      await runtime.sendMessageWithActiveConfig('问');
      await Future<void>.delayed(const Duration(milliseconds: 400));

      final chain = replyOf().toolChain;
      final read = chain.firstWhere((t) => t.toolName == 'read');
      final write = chain.firstWhere((t) => t.toolName == 'write');
      expect(read.outputSummary, '读完成');
      expect(write.outputSummary, '写完成');
    });

    test('失败的工具结果标记为错误', () async {
      bridge.events = <Map<String, dynamic>>[
        <String, dynamic>{
          'type': 'tool_call',
          'id': 'f1',
          'name': 'exec',
          'arguments': '{}',
        },
        <String, dynamic>{
          'type': 'tool_result',
          'id': 'f1',
          'name': 'exec',
          'content': '命令失败',
          'is_error': true,
        },
      ];
      await runtime.sendMessageWithActiveConfig('问');
      await Future<void>.delayed(const Duration(milliseconds: 400));

      final trace = replyOf().toolChain.single;
      expect(trace.isError, isTrue);
      expect(trace.success, isFalse);
      expect(trace.outputSummary, '命令失败');
    });

    test('没有对应调用的孤立结果也保留', () async {
      bridge.events = <Map<String, dynamic>>[
        <String, dynamic>{
          'type': 'tool_result',
          'id': 'orphan',
          'name': 'unknown_tool',
          'content': '孤立结果',
          'is_error': false,
        },
      ];
      await runtime.sendMessageWithActiveConfig('问');
      await Future<void>.delayed(const Duration(milliseconds: 400));

      final trace = replyOf().toolChain.single;
      expect(trace.toolName, 'unknown_tool');
      expect(trace.outputSummary, '孤立结果');
    });

    test('重复的相同事件不会互相覆盖', () async {
      bridge.events = <Map<String, dynamic>>[
        <String, dynamic>{
          'type': 'tool_call',
          'id': 'dup',
          'name': 'echo',
          'arguments': '{}',
        },
        <String, dynamic>{
          'type': 'tool_result',
          'id': 'dup',
          'name': 'echo',
          'content': '第一次',
          'is_error': false,
        },
        <String, dynamic>{
          'type': 'tool_call',
          'id': 'dup',
          'name': 'echo',
          'arguments': '{}',
        },
        <String, dynamic>{
          'type': 'tool_result',
          'id': 'dup',
          'name': 'echo',
          'content': '第二次',
          'is_error': false,
        },
      ];
      await runtime.sendMessageWithActiveConfig('问');
      await Future<void>.delayed(const Duration(milliseconds: 400));

      final chain = replyOf().toolChain;
      expect(chain, hasLength(2));
      expect(chain[0].outputSummary, '第一次');
      expect(chain[1].outputSummary, '第二次');
    });

    test('空结果保持成功，重复结果不能覆盖已完成的调用', () async {
      bridge.events = <Map<String, dynamic>>[
        <String, dynamic>{
          'type': 'tool_call',
          'id': 'dup',
          'name': 'echo',
          'arguments': '{}',
        },
        <String, dynamic>{
          'type': 'tool_result',
          'id': 'dup',
          'name': 'echo',
          'content': '',
          'is_error': false,
        },
        <String, dynamic>{
          'type': 'tool_result',
          'id': 'dup',
          'name': 'echo',
          'content': '重复结果',
          'is_error': true,
        },
        <String, dynamic>{
          'type': 'tool_call',
          'id': 'awaiting',
          'name': 'echo',
          'arguments': '{}',
        },
      ];
      await runtime.sendMessageWithActiveConfig('问');
      await Future<void>.delayed(const Duration(milliseconds: 400));

      final chain = replyOf().toolChain;
      expect(chain, hasLength(3));
      expect(chain[0].resolvedOutcome, OxToolCallOutcome.success);
      expect(chain[0].outputSummary, isEmpty);
      expect(chain[1].resolvedOutcome, OxToolCallOutcome.late);
      expect(chain[1].outputSummary, '重复结果');
      expect(chain[2].resolvedOutcome, OxToolCallOutcome.unconfirmed);
    });
  });

  group('单一终态', () {
    test('正常完成只产生 sent', () async {
      bridge.events = <Map<String, dynamic>>[
        <String, dynamic>{'type': 'text', 'text': '正文'},
      ];
      bridge.doneText = '正文';
      await runtime.sendMessageWithActiveConfig('问');
      await Future<void>.delayed(const Duration(milliseconds: 400));

      expect(replyOf().deliveryState, 'sent');
      expect(runtime.phase, OxStreamPhase.idle);
    });

    test('done 后保持连接不会产生第二个终态', () async {
      bridge.holdAfterDone = true;
      bridge.events = <Map<String, dynamic>>[
        <String, dynamic>{'type': 'text', 'text': '正文'},
      ];
      bridge.doneText = '正文';
      await runtime.sendMessageWithActiveConfig('问');
      await Future<void>.delayed(const Duration(milliseconds: 400));

      final reply = replyOf();
      expect(reply.deliveryState, 'sent');
      // 再等一会，确认状态没有被后续事件改写。
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(reply.deliveryState, 'sent');
    });

    test('断流只产生 failed', () async {
      bridge.truncateBeforeDone = true;
      bridge.events = <Map<String, dynamic>>[
        <String, dynamic>{'type': 'text', 'text': '半截'},
      ];
      await runtime.sendMessageWithActiveConfig('问');
      await Future<void>.delayed(const Duration(milliseconds: 400));

      expect(replyOf().deliveryState, 'failed');
    });

    test('取消后不再产生终态', () async {
      bridge.events = <Map<String, dynamic>>[
        <String, dynamic>{'type': 'text', 'text': '正文'},
      ];
      await runtime.sendMessageWithActiveConfig('问');
      runtime.stopStream();
      await Future<void>.delayed(const Duration(milliseconds: 400));

      expect(replyOf().deliveryState, 'interrupted');
    });
  });
}
