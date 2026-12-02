import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/agents/ox_agent_presence.dart';
import 'package:orionekox/core/services/agents/ox_agent_task_stage.dart';
import 'package:orionekox/core/services/agents/ox_prompt_profiles.dart';
import 'package:orionekox/core/services/agents/ox_standalone_character_book.dart';
import 'package:orionekox/core/services/chat_features/ox_named_desktop_chat_state.dart';
import 'package:orionekox/core/services/harness/harness_service.dart';
import 'package:orionekox/core/services/harness/harness_transport.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

/// 故障注入桥接：按开关返回各类异常。
class _FaultBridge {
  String resumedSuffix = '续接正文';
  _FaultBridge(this._server) {
    _server.listen(_handle);
  }

  static Future<_FaultBridge> start({int port = 0}) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    return _FaultBridge(server);
  }

  final HttpServer _server;

  /// 建会话返回 401。
  bool rejectAuth = false;

  /// 建会话返回 500。
  bool serverError = false;

  bool sessionBusy = false;

  /// 轮次流返回畸形 NDJSON。
  bool malformedStream = false;

  /// 轮次流在 done 之前断开。
  bool truncate = false;
  bool resumeEvents = false;
  bool instantReplay = false;
  bool watchAvailable = true;
  bool holdResume = false;
  bool holdPostHeaders = false;
  bool truncateLookup = false;
  bool holdReplayedPrefix = false;
  Completer<void>? finishReplay;
  bool interruptReplay = false;
  String? partialNative;
  final prefixStarted = Completer<void>();
  final finishPrefix = Completer<void>();
  int turnPosts = 0;
  final turnPrompts = <String>[];
  final replayStatuses = <int>[];
  final replayCursors = <int>[];
  String? turnRequestId;
  int? turnReceiptStatus;
  bool resolveTurnRequest = false;
  final turnLookupIds = <String>[];
  final canonicalCursors = <int>[];
  final stoppedRequestIds = <String>[];
  final turnSubmitted = Completer<void>();
  final resumeRequested = Completer<void>();
  final remoteStopped = Completer<void>();
  static const turnId = '0123456789abcdef0123456789abcdef';

  /// 轮次流发送 error 事件。
  bool errorEvent = false;

  /// 轮次响应头延迟。
  Duration headerDelay = Duration.zero;

  /// 轮次流首个事件后挂起。
  bool holdStream = false;

  final Completer<void> release = Completer<void>();
  int _counter = 0;

  String get baseUrl => 'http://127.0.0.1:${_server.port}';

  Future<void> close() async {
    if (!release.isCompleted) release.complete();
    if (!remoteStopped.isCompleted) remoteStopped.complete();
    if (finishReplay case final pending? when !pending.isCompleted) {
      pending.complete();
    }
    await _server.close(force: true);
  }

  Future<void> _handle(HttpRequest request) async {
    final body = await request.fold<List<int>>(<int>[], (b, c) => b..addAll(c));
    final path = request.uri.path;

    if (path == '/v1/sessions' && request.method == 'POST') {
      if (rejectAuth) {
        _json(request, 401, <String, dynamic>{'ok': false, 'error': 'unauthorized'});
        return;
      }
      if (serverError) {
        _json(request, 500, <String, dynamic>{'ok': false, 'error': 'internal'});
        return;
      }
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

    if (path.endsWith('/turns/$turnId/watch') && request.method == 'POST') {
      if (watchAvailable) {
        _json(request, 200, {'code': 'ABCDEFGH2345', 'expires_in': 600});
      } else {
        _json(request, 404, {'code': 'turn_not_found'});
      }
      return;
    }
    final lookup = RegExp(
      r'^/v1/sessions/([^/]+)/turn-requests/([a-f0-9]{32})$',
    ).firstMatch(path);
    if (lookup != null && request.method == 'GET') {
      turnLookupIds.add(lookup.group(2)!);
      if (!resolveTurnRequest || lookup.group(2) != turnRequestId) {
        _json(request, 404, {'ok': false, 'error': 'not found'});
        return;
      }
    }
    final resumed = RegExp(
      '^/v1/sessions/([^/]+)/turns/$turnId\$',
    ).firstMatch(path) ?? lookup;
    if (resumed != null && request.method == 'DELETE') {
      if (lookup != null && lookup.group(2) != turnRequestId) {
        _json(request, 404, {'ok': false});
        return;
      }
      if (lookup != null) stoppedRequestIds.add(lookup.group(2)!);
      _json(request, 200, {'ok': true});
      if (!remoteStopped.isCompleted) remoteStopped.complete();
      return;
    }
    if (resumed != null && request.method == 'GET') {
      final resumedAfter = int.parse(request.uri.queryParameters['after']!);
      replayCursors.add(resumedAfter);
      if (lookup == null) canonicalCursors.add(resumedAfter);
      if (!resumeRequested.isCompleted) resumeRequested.complete();
      if (interruptReplay) {
        _json(request, HttpStatus.gone, {'ok': false, 'code': 'turn_interrupted'});
        return;
      }
      if (replayStatuses.isNotEmpty) {
        _json(request, replayStatuses.removeAt(0), {'ok': false});
        return;
      }
      if (holdResume) {
        await remoteStopped.future;
        await request.response.close();
        return;
      }
      request.response.bufferOutput = false;
      request.response.headers.set('x-ox-turn-id', turnId);
      void send(int sequence, Map<String, dynamic> event) {
        request.response.writeln(jsonEncode({
          'session_id': resumed.group(1),
          'event_seq': sequence,
          ...event,
        }));
      }

      if (resumedAfter == 0) {
        send(1, {'type': 'text', 'text': '首段'});
        if (holdReplayedPrefix) {
          await request.response.flush();
          prefixStarted.complete();
          await finishPrefix.future;
        }
        if (lookup != null && truncateLookup) {
          await request.response.close();
          return;
        }
      }
      if (resumedAfter < 2) {
        send(2, {'type': 'tool_call', 'id': 'call1', 'name': 'read'});
      }
      send(3, {'type': 'text', 'text': resumedSuffix});
      send(4, {
        'type': 'tool_result',
        'id': 'call1',
        'name': 'read',
        'content': '已读',
      });
      if (finishReplay case final pending?) {
        await request.response.flush();
        await pending.future;
      }
      send(5, {'type': 'done', 'native_session': 'n1'});
      await request.response.close();
      return;
    }

    final turn = RegExp(r'^/v1/sessions/([^/]+)/turns$').firstMatch(path);
    if (turn != null) {
      turnPosts++;
      turnPrompts.add((jsonDecode(utf8.decode(body)) as Map)['text'] as String);
      turnRequestId = request.headers.value('x-ox-turn-request-id');
      if (!turnSubmitted.isCompleted) turnSubmitted.complete();
      if (holdPostHeaders) {
        await release.future;
        await request.response.close();
        return;
      }
      if (turnReceiptStatus case final status?) {
        _json(request, status, {'ok': false});
        return;
      }
      if (sessionBusy) {
        _json(request, 409, <String, dynamic>{
          'ok': false,
          'code': 'session_busy',
        });
        return;
      }
      final sessionId = turn.group(1)!;
      if (headerDelay > Duration.zero) {
        await Future<void>.delayed(headerDelay);
      }
      request.response.bufferOutput = false;
      request.response.headers.contentType =
          ContentType('application', 'x-ndjson', charset: 'utf-8');

      if (instantReplay) {
        request.response.headers.set('x-ox-turn-id', turnId);
        request.response.writeln(jsonEncode({
          'session_id': sessionId,
          'event_seq': 1,
          'type': 'done',
          'text': '即时回复',
        }));
        await request.response.close();
        return;
      }

      if (resumeEvents) {
        request.response.headers.set('x-ox-turn-id', turnId);
        var sequence = 0;
        if (partialNative case final native?) {
          request.response.writeln(jsonEncode({
            'session_id': sessionId,
            'event_seq': ++sequence,
            'type': 'session',
            'native_session': native,
          }));
        }
        request.response.writeln(jsonEncode({
          'session_id': sessionId,
          'event_seq': ++sequence,
          'type': 'text',
          'text': '首段',
        }));
        request.response.writeln(jsonEncode({
          'session_id': sessionId,
          'event_seq': ++sequence,
          'type': 'tool_call',
          'id': 'call1',
          'name': 'read',
        }));
        // 断在第 3 条事件的半行中。续接时应该丢掉半行并重读第 3 条。
        final partial = utf8.encode('{"type":"text","text":"续');
        request.response.add(partial.sublist(0, partial.length - 1));
        if (holdStream) {
          await request.response.flush();
          await release.future;
        }
        await request.response.close();
        return;
      }

      if (malformedStream) {
        request.response.write('{"type":"text","text":"ok"}\n');
        await request.response.flush();
        request.response.write('{not json}\n');
        await request.response.close();
        return;
      }
      if (errorEvent) {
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
          'type': 'text',
          'session_id': sessionId,
          'text': '首段',
        })}\n',
      );
      await request.response.flush();
      if (truncate || holdStream) {
        request.response.writeln(jsonEncode(<String, dynamic>{
          'type': 'tool_call',
          'session_id': sessionId,
          'id': 'call1',
          'name': 'read',
          'arguments': '{}',
        }));
        await request.response.flush();
      }
      if (holdStream) await release.future;
      if (truncate) {
        await request.response.close();
        return;
      }
      request.response.write(
        '${jsonEncode(<String, dynamic>{
          'type': 'done',
          'session_id': sessionId,
          'text': '首段',
          'native_session': 'n1',
        })}\n',
      );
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

class _FailTerminalOnce extends OxPersistenceService {
  _FailTerminalOnce(String path) : super(filePath: path);

  bool failed = false;
  @override
  void saveSync(Map<String, dynamic> state) {
    final messages = state['chatMessages'];
    if (!failed &&
        state['chatHarnessReplay'] == null &&
        messages is Map &&
        messages.values
            .whereType<List>()
            .expand((rows) => rows)
            .whereType<Map>()
            .any(
              (row) =>
                  row['isUser'] == false &&
                  row['backend'] == 'claude' &&
                  row['deliveryState'] == 'sent',
            )) {
      failed = true;
      throw const FileSystemException('terminal write unavailable');
    }
    super.saveSync(state);
  }
}

class _DeferSubmissionOnce extends OxPersistenceService {
  _DeferSubmissionOnce(String path) : super(filePath: path);

  bool deferred = false;

  @override
  void saveSync(Map<String, dynamic> state) {
    final marker = state['chatHarnessReplay'];
    if (!deferred && marker is Map && marker['request_id'] != null) {
      deferred = true;
      return;
    }
    super.saveSync(state);
  }
}

OxPromptProfiles _catalogProfile(int version) => OxPromptProfiles.fromJson({
  'enabled': true,
  'profiles': [
    {
      'id': 'catalog',
      'name': '核对稿',
      'version': version,
      'blocks': [
        {'key': 'system', 'content': '使用第 $version 版编目规则。'},
      ],
    },
  ],
  'rules': [
    {'profile_id': 'catalog', 'provider': 'claude', 'source': 'chat'},
  ],
});

void main() {
  late Directory tempDir;
  late OxAppProviders providers;
  late OxChatRuntimeController runtime;

  Future<_FaultBridge> setUpBridge({
    OxPersistenceService Function(String)? storage,
    bool ubuntu = false,
  }) async {
    final bridge = await _FaultBridge.start();
    tempDir = await Directory.systemTemp.createTemp('harness_fault_');
    final statePath = '${tempDir.path}${Platform.pathSeparator}state.json';
    providers = OxAppProviders(
      persistence:
          storage?.call(statePath) ?? OxPersistenceService(filePath: statePath),
      harnessService: OxHarnessService.fromStatePath(
        statePath,
        transport: ubuntu
            ? OxHarnessTransport(
                resolveContainer: () async =>
                    (endpoint: bridge.baseUrl, token: 'container-fixture'),
              )
            : null,
      ),
    );
    providers.upsertAgent(
      OxAgentSummary(
        id: 'h',
        name: 'H',
        harness: 'claude',
        harnessEndpoint: ubuntu ? oxContainerHarnessEndpoint : bridge.baseUrl,
        harnessAuthType: 'none',
        harnessCwd: tempDir.path,
      ),
    );
    runtime = OxChatRuntimeController(
      appProviders: providers,
      persistence: providers.persistence,
      seedInitialDemo: false,
    );
    runtime.createSession('故障', agentId: 'h');
    return bridge;
  }

  Map<String, dynamic> readDisk() =>
      jsonDecode(File(providers.persistence!.filePath).readAsStringSync())
          as Map<String, dynamic>;

  void restartChat({
    void Function()? beforeRestore,
    void Function(OxAppProviders)? update,
  }) {
    final path = providers.persistence!.filePath;
    runtime.dispose();
    providers.dispose();
    beforeRestore?.call();
    final persistence = OxPersistenceService(filePath: path);
    providers = OxAppProviders(persistence: persistence)..restoreFromDisk();
    update?.call(providers);
    runtime = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
  }

  Future<void> waitForChat(bool Function() reachedState) {
    final reached = Completer<void>();
    void observe() {
      if (reachedState() && !reached.isCompleted) {
        reached.complete();
      }
    }

    runtime.addListener(observe);
    observe();
    return reached.future
        .timeout(const Duration(seconds: 6))
        .whenComplete(() => runtime.removeListener(observe));
  }

  Future<void> waitForDelivery(String state) =>
      waitForChat(() => runtime.messages.lastOrNull?.deliveryState == state);

  tearDown(() async {
    runtime.dispose();
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  test('回复已完成仍可首次观看，Host 提前清理会收回入口', () async {
    final bridge = await setUpBridge();
    addTearDown(bridge.close);
    bridge.instantReplay = true;
    final completed = Completer<void>();
    runtime.addListener(() {
      if (!completed.isCompleted && runtime.messages.any((m) => !m.isUser && m.text == '即时回复' && m.deliveryState == 'sent')) {
        completed.complete();
      }
    });
    await runtime.sendMessageWithActiveConfig('即时问答');
    await completed.future.timeout(const Duration(seconds: 5));
    final owner = runtime.activeSessionId;
    final reply = runtime.messages.last.id;
    expect(runtime.currentWatchReply, reply);
    expect(runtime.issuedWatchCode(owner, reply), isNull);
    await runtime.issueWatchCode(owner, reply);
    final code = runtime.issuedWatchCode(owner, reply)!;
    expect(code.code, 'ABCDEFGH2345');
    expect(code.expiresAt.difference(DateTime.now()), lessThanOrEqualTo(const Duration(seconds: 60)));
    bridge.watchAvailable = false;
    await expectLater(runtime.issueWatchCode(owner, reply), throwsA(isA<Exception>()));
    expect(runtime.currentWatchReply, isNull);
    expect(runtime.issuedWatchCode(owner, reply), isNull);
    expect(bridge.turnPosts, 1);
  });

  group('连接拒绝与认证', () {
    test('远端会话忙时提示占用，重新发送仍用原桥接会话', () async {
      final bridge = await setUpBridge();
      addTearDown(bridge.close);
      bridge.sessionBusy = true;
      await runtime.sendMessageWithActiveConfig('忙时发送');
      await Future<void>.delayed(const Duration(milliseconds: 500));

      expect(runtime.lastErrorMessage, contains('此会话正在执行另一项操作'));
      expect(
        runtime.messages.firstWhere((m) => !m.isUser).deliveryState,
        'failed',
      );
      expect(bridge._counter, 1);

      bridge.sessionBusy = false;
      expect(await runtime.sendMessageWithActiveConfig('再次发送'), isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(
        runtime.messages.where((m) => !m.isUser).last.deliveryState,
        'sent',
      );
      expect(bridge._counter, 1);
    });

    test('地址不可达时按失败上报，草稿保留', () async {
      final bridge = await setUpBridge();
      await bridge.close();
      providers.upsertAgent(
        OxAgentSummary(
          id: 'h',
          name: 'H',
          harness: 'claude',
          harnessEndpoint: 'http://127.0.0.1:1',
          harnessAuthType: 'none',
        ),
      );
      runtime.saveDraft('未发送的内容');

      final sent = await runtime.sendMessageWithActiveConfig('会失败');
      await Future<void>.delayed(const Duration(milliseconds: 600));

      expect(sent, isTrue);
      final reply = runtime.messages.firstWhere((m) => !m.isUser);
      expect(reply.deliveryState, 'failed');
      expect(runtime.lastErrorMessage, isNotNull);
    });

    test('401 时给出令牌提示', () async {
      final bridge = await setUpBridge();
      bridge.rejectAuth = true;

      await runtime.sendMessageWithActiveConfig('认证失败');
      await Future<void>.delayed(const Duration(milliseconds: 500));

      final reply = runtime.messages.firstWhere((m) => !m.isUser);
      expect(reply.deliveryState, 'failed');
      expect(runtime.lastErrorMessage, contains('401'));
      await bridge.close();
    });

    test('500 时按失败上报', () async {
      final bridge = await setUpBridge();
      bridge.serverError = true;

      await runtime.sendMessageWithActiveConfig('服务端错误');
      await Future<void>.delayed(const Duration(milliseconds: 500));

      final reply = runtime.messages.firstWhere((m) => !m.isUser);
      expect(reply.deliveryState, 'failed');
      expect(runtime.lastErrorMessage, contains('500'));
      await bridge.close();
    });

    test('失败后可以重新发送', () async {
      final bridge = await setUpBridge();
      bridge.serverError = true;
      await runtime.sendMessageWithActiveConfig('第一次失败');
      await Future<void>.delayed(const Duration(milliseconds: 500));

      bridge.serverError = false;
      final resent = await runtime.sendMessageWithActiveConfig('第二次');
      expect(resent, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 500));

      final replies = runtime.messages.where((m) => !m.isUser).toList();
      expect(replies.first.deliveryState, 'failed');
      expect(replies.last.deliveryState, 'sent');
      await bridge.close();
    });
  });

  group('畸形流与断流', () {
    test('只有真实远端 done 才登记本 Agent 的整理轮次', () async {
      final bridge = await setUpBridge();
      addTearDown(bridge.close);
      final memory = providers.memoryStore;
      memory.configureBackgroundDreaming('h', memory.dreamingReview('h'), enabled: true);
      final epoch = memory.dreamingRegistration('h')!;
      Future<void> send(String text) async {
        await runtime.sendMessageWithActiveConfig(text);
        for (var i = 0; i < 125 && runtime.messages.last.deliveryState == 'streaming'; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      }
      bridge.truncate = true;
      await send('只接到部分事件');
      bridge.truncate = false;
      await send('接到真实 done');
      final snapshot = OxDreamingChatSnapshot(providers.persistence!.loadSync(), 'h', epoch);
      expect(snapshot.raw.values.map((r) => r.text), ['接到真实 done']);
      expect(bridge.turnPosts, 2);
    });

    test('后台会话失败只显示在原对话，重新发送使用原输入', () async {
      final bridge = await setUpBridge();
      addTearDown(bridge.close);
      bridge.holdStream = true;
      bridge.truncate = true;
      final owner = runtime.activeSessionId;
      expect(await runtime.sendMessageWithActiveConfig('原始问题'), isTrue);
      runtime.createSession('另一条会话', agentId: 'h');
      final other = runtime.activeSessionId;
      runtime.lastErrorMessage = '另一条会话的提示';

      final failed = Completer<void>();
      void watchFailure() {
        if (runtime.messagesOf(owner).last.deliveryState == 'failed' &&
            !failed.isCompleted) {
          failed.complete();
        }
      }
      runtime.addListener(watchFailure);
      bridge.release.complete();
      await failed.future.timeout(const Duration(seconds: 4));
      runtime.removeListener(watchFailure);

      expect(runtime.lastErrorMessage, '另一条会话的提示');
      expect(await runtime.resendFailedMessage(), isFalse);
      expect(runtime.messagesOf(other), isEmpty);

      runtime.switchSession(owner);
      expect(runtime.lastErrorMessage, contains('done 之前结束'));
      expect(runtime.retryableFailedMessage?.text, '原始问题');
      runtime.saveDraft('新的草稿');
      expect(await runtime.resendFailedMessage(), isFalse);
      expect(runtime.currentDraft, '新的草稿');
      runtime.saveDraft('');

      bridge.holdStream = false;
      bridge.truncate = false;
      final sent = Completer<void>();
      void watchSuccess() {
        if (runtime.messagesOf(owner).last.deliveryState == 'sent' &&
            !sent.isCompleted) {
          sent.complete();
        }
      }
      runtime.addListener(watchSuccess);
      expect(await runtime.resendFailedMessage(), isTrue);
      await sent.future.timeout(const Duration(seconds: 4));
      runtime.removeListener(watchSuccess);

      expect(bridge.turnPrompts, hasLength(2));
      final users = runtime.messagesOf(owner).where((row) => row.isUser);
      expect(users, hasLength(1));
      expect(runtime.messagesOf(owner).last.turnId, users.single.id);
      expect(bridge.turnPrompts.last, contains('原始问题'));
      expect(bridge.turnPrompts.last, isNot(contains('新的草稿')));
      expect(
        runtime.messagesOf(owner).lastWhere((message) => message.isUser).text,
        '原始问题',
      );
      expect(runtime.lastErrorMessage, isNull);
      runtime.switchSession(other);
      expect(runtime.lastErrorMessage, '另一条会话的提示');
    });

    test('本机 Ubuntu 的活动沿原对话更新，结束后收起状态', () async {
      final bridge = await setUpBridge(ubuntu: true);
      addTearDown(bridge.close);
      bridge.holdStream = true;
      final source = providers.agentPresence;
      expect(await runtime.sendMessageWithActiveConfig('读取目录'), isTrue);
      await waitForChat(() => runtime.messages.last.toolChain.isNotEmpty);
      final task = source.conversationTasksFor('h').single;
      expect(task.source, OxAgentConversationSource.ubuntu);
      expect(task.stage, OxAgentTaskStage.tool);
      expect(task.updatedAtMs, greaterThan(0));
      expect(task.task.message, runtime.messages.last.id);
      expect(source.remoteTasksFor('h'), isEmpty);
      bridge.release.complete();
      await waitForChat(() => runtime.messages.last.deliveryState == 'sent');
      expect(source.conversationTasksFor('h'), isEmpty);
    });

    test('网关短时不可用后续接同一远端轮次的正文和工具回执', () async {
      final bridge = await setUpBridge();
      addTearDown(bridge.close);
      bridge.resumeEvents = true;
      bridge.holdStream = true;
      bridge.replayStatuses.addAll([502, 503]);
      final finishReplay = bridge.finishReplay = Completer<void>();
      final finished = Completer<void>();
      final phases = <OxStreamPhase>[];
      runtime.addListener(() {
        if (phases.isEmpty || phases.last != runtime.phase) {
          phases.add(runtime.phase);
        }
        if (runtime.messages.any((m) => !m.isUser && m.deliveryState == 'sent') &&
            !finished.isCompleted) {
          finished.complete();
        }
      });
      await runtime.sendMessageWithActiveConfig('读取示例');
      await waitForChat(() => runtime.messages.last.toolChain.isNotEmpty);
      final original = runtime.messages.last;
      final running = providers.agentPresence.remoteTasksFor('h').single;
      expect(running.task, (
        agent: 'h',
        session: runtime.activeSessionId,
        message: original.id,
        turn: original.turnId,
      ));
      expect(running.sessionTitle, runtime.activeSession.title);
      expect(running.phase, OxAgentRemotePhase.running);
      expect(running.stage, OxAgentTaskStage.tool);
      expect(running.lastSyncedAtMs, greaterThan(0));

      final disconnected = waitForChat(() => runtime.isHarnessReconnecting);
      bridge.release.complete();
      await disconnected;
      final reconnecting = providers.agentPresence.remoteTasksFor('h').single;
      expect(reconnecting.phase, OxAgentRemotePhase.reconnecting);
      expect(reconnecting.stage, isNull);
      expect(reconnecting.task, running.task);
      expect(reconnecting.lastSyncedAtMs, running.lastSyncedAtMs);
      await waitForChat(
        () => runtime.messages.last.toolChain.singleOrNull?.outputSummary == '已读',
      );
      final resumed = providers.agentPresence.remoteTasksFor('h').single;
      expect(resumed.phase, OxAgentRemotePhase.running);
      expect(resumed.stage, OxAgentTaskStage.responding);
      expect(resumed.task, running.task);
      expect(resumed.lastSyncedAtMs, greaterThan(running.lastSyncedAtMs!));
      finishReplay.complete();
      await finished.future.timeout(const Duration(seconds: 7));

      final reply = runtime.messages.firstWhere((m) => !m.isUser);
      expect(reply.id, original.id);
      expect(reply.turnId, original.turnId);
      expect(providers.agentPresence.remoteTasksFor('h'), isEmpty);
      expect(reply.text, '首段续接正文');
      expect(reply.toolChain.single.outputSummary, '已读');
      expect(reply.toolChain.single.callId, 'call1');
      expect(bridge.turnPosts, 1);
      expect(bridge.replayCursors, [2, 2, 2]);
      expect(phases, [
        OxStreamPhase.streaming,
        OxStreamPhase.reconnecting,
        OxStreamPhase.streaming,
        OxStreamPhase.idle,
      ]);
    });

    test('首个 POST 回执丢失时查询原提交并从事件 0 开始接收', () async {
      final bridge = await setUpBridge();
      addTearDown(bridge.close);
      bridge.turnReceiptStatus = 502;
      bridge.resolveTurnRequest = true;
      bridge.replayStatuses.add(503);
      final finished = Completer<void>();
      runtime.addListener(() {
        if (runtime.messages.lastOrNull?.deliveryState == 'sent' &&
            !finished.isCompleted) {
          finished.complete();
        }
      });
      expect(await runtime.sendMessageWithActiveConfig('读取示例'), isTrue);
      await finished.future.timeout(const Duration(seconds: 8));

      final reply = runtime.messages.last;
      expect(reply.text, '首段续接正文');
      expect(reply.nativeSession, 'n1');
      expect(reply.toolChain.single.outputSummary, '已读');
      expect(bridge.turnPosts, 1);
      expect(bridge.turnRequestId, matches(RegExp(r'^[a-f0-9]{32}$')));
      expect(bridge.turnLookupIds, [bridge.turnRequestId, bridge.turnRequestId]);
      expect(bridge.replayCursors, [0, 0]);
    });

    test('旧版 Host 未提供收件查询时保留原错误和单次提交', () async {
      final bridge = await setUpBridge();
      addTearDown(bridge.close);
      bridge.turnReceiptStatus = 502;
      final finished = Completer<void>();
      runtime.addListener(() {
        if (runtime.messages.lastOrNull?.deliveryState == 'failed' &&
            !finished.isCompleted) {
          finished.complete();
        }
      });
      expect(await runtime.sendMessageWithActiveConfig('读取示例'), isTrue);
      await finished.future.timeout(const Duration(seconds: 5));
      expect(runtime.lastErrorMessage, contains('桥接 HTTP 502'));
      expect(bridge.turnPosts, 1);
      expect(bridge.turnLookupIds, [bridge.turnRequestId]);
    });

    group('进程结束时尚未收到响应头', () {
      const question = '读取原记录';
      const draft = '下一条消息的草稿';

      Future<String> submitBeforeHeaders(_FaultBridge bridge) async {
        bridge.holdPostHeaders = true;
        expect(await runtime.sendMessageWithActiveConfig(question), isTrue);
        await bridge.turnSubmitted.future.timeout(const Duration(seconds: 4));
        final marker = providers.persistence!.loadSync()['chatHarnessReplay']
            as Map;
        final requestId = bridge.turnRequestId!;
        expect(marker['request_id'], requestId);
        expect(marker['owner'], runtime.activeSessionId);
        expect(marker['seen'], 0);
        expect(marker.containsKey('turn'), isFalse);
        expect(runtime.currentWatchReply, isNull);
        runtime.saveDraft(draft);
        runtime.flushDraftNow();
        return requestId;
      }

      test('查询提交后保存 Host 轮次 ID，下一次断流按原游标接续', () async {
        final bridge = await setUpBridge();
        addTearDown(bridge.close);
        final requestId = await submitBeforeHeaders(bridge);
        final connecting = providers.agentPresence.remoteTasksFor('h').single;
        expect(connecting.phase, OxAgentRemotePhase.connecting);
        expect(connecting.lastSyncedAtMs, isNull);
        bridge.resolveTurnRequest = true;
        bridge.holdReplayedPrefix = true;
        bridge.truncateLookup = true;
        restartChat();
        await bridge.prefixStarted.future.timeout(const Duration(seconds: 4));
        await waitForChat(() => runtime.currentWatchReply != null);

        final saved = readDisk()['chatHarnessReplay'] as Map;
        expect(saved['turn'], _FaultBridge.turnId);
        expect(saved.containsKey('request_id'), isFalse);
        expect(bridge.turnLookupIds, [requestId]);
        expect(bridge.canonicalCursors, isEmpty);
        bridge.finishPrefix.complete();
        await waitForDelivery('sent');

        final reply = runtime.messages.last;
        expect(runtime.messages.where((m) => m.isUser).map((m) => m.text), [question]);
        expect(runtime.currentDraft, draft);
        expect(reply.text, '首段续接正文');
        expect(reply.nativeSession, 'n1');
        expect(reply.toolChain.single.callId, 'call1');
        expect(reply.toolChain.single.outputSummary, '已读');
        expect(reply.toolChain.single.id, 'tc_${_FaultBridge.turnId}_2');
        expect(bridge.canonicalCursors, [1]);
        expect(bridge.turnPosts, 1);
        expect(readDisk()['chatHarnessReplay'], isNull);
      });

      for (final (name, changed, stoppedOrdinary, stoppedNamed) in [
        ('普通回复完成后自动续收命名历史会话', false, false, false),
        ('延期回复的连接已变更时提示中断', true, false, false),
        ('忽略已停止的普通回复，恢复中间阶段写盘的延期回复', false, true, false),
        ('忽略已有停止回执的延期回复', false, false, true),
      ]) {
        test(name, () async {
          final ordinary = await setUpBridge();
          final named = await _FaultBridge.start();
          addTearDown(ordinary.close);
          addTearDown(named.close);
          final disk = File(providers.persistence!.filePath);
          final ordinaryId = runtime.activeSessionId;
          final namedAgent = OxAgentSummary(
            id: 'named',
            name: 'Named conversation',
            harness: 'claude',
            harnessEndpoint: named.baseUrl,
            harnessAuthType: 'none',
          );
          providers.upsertAgent(namedAgent);
          final namedId = runtime
              .createSession('整理笔记', agentId: namedAgent.id)
              .id;
          const isolated = OxNamedDesktopChatState.key;
          restartChat(beforeRestore: () {
            final state = readDisk();
            final row = (state['chatSessions'] as List)
                .whereType<Map>()
                .singleWhere((row) => row['id'] == namedId);
            row[OxNamedDesktopChatState.historyMarker] = true;
            disk.writeAsStringSync(jsonEncode(state));
          });

          final namedRequest = await submitBeforeHeaders(named);
          late Map protected;
          restartChat(beforeRestore: () {
            final state = readDisk();
            protected = state.remove(isolated) as Map;
            disk.writeAsStringSync(jsonEncode(state));
          });
          runtime.switchSession(ordinaryId);
          final ordinaryRequest = await submitBeforeHeaders(ordinary);
          ordinary.resolveTurnRequest = true;
          ordinary.finishReplay = Completer<void>();
          named.resolveTurnRequest = true;

          restartChat(
            beforeRestore: () {
              final state = readDisk()..[isolated] = protected;
              if (stoppedOrdinary) {
                final regularRows = state['chatMessages'][ordinaryId] as List;
                regularRows.last['deliveryState'] = 'interrupted';
              }
              if (stoppedOrdinary || stoppedNamed) {
                final namedRows = protected['chatMessages'][namedId] as List;
                namedRows.last['deliveryState'] = 'interrupted';
                if (stoppedNamed) namedRows.last['terminalStop'] = 'accepted';
              }
              disk.writeAsStringSync(jsonEncode(state));
            },
            update: changed
                ? (app) => app.upsertAgent(OxAgentSummary(
                    id: namedAgent.id,
                    name: namedAgent.name,
                    harness: 'claude',
                    harnessEndpoint: ordinary.baseUrl,
                    harnessAuthType: 'none',
                  ))
                : null,
          );

          final selected = runtime.activeSessionId;
          if (!stoppedOrdinary) {
            await ordinary.resumeRequested.future.timeout(
              const Duration(seconds: 4),
            );
            expect(runtime.streamingSessionId, ordinaryId);
            expect(named.turnLookupIds, isEmpty);
            if (!stoppedNamed) {
              final state = providers.persistence!.loadSync();
              final queued = state[OxNamedDesktopChatState.deferredReplaysKey]
                  as Map;
              expect(queued[namedId]['request_id'], namedRequest);
            }
            ordinary.finishReplay!.complete();
          }

          final ordinaryResult = stoppedOrdinary ? 'interrupted' : 'sent';
          final namedResult = changed || stoppedNamed ? 'interrupted' : 'sent';
          await waitForChat(
            () => !runtime.hasSavedHarnessTurn &&
                runtime.messagesOf(ordinaryId).last.deliveryState == ordinaryResult &&
                runtime.messagesOf(namedId).last.deliveryState == namedResult,
          );
          expect(runtime.activeSessionId, selected);
          final namedRows = runtime.messagesOf(namedId);
          expect(namedRows.where((row) => row.isUser).single.text, question);
          expect(ordinary.turnLookupIds, stoppedOrdinary ? [] : [ordinaryRequest]);
          expect(named.turnLookupIds, changed || stoppedNamed ? [] : [namedRequest]);
          if (changed) {
            expect(runtime.errorForSession(namedId), contains('已更改'));
          } else if (!stoppedNamed) {
            expect(namedRows.last.text, '首段续接正文');
          }
          final saved = readDisk()[isolated] as Map;
          expect(saved, isNot(contains('replay')));
          expect(saved, isNot(contains('deferredReplays')));
          restartChat();
          expect(runtime.hasSavedHarnessTurn, isFalse);
          expect(runtime.messagesOf(namedId).last.deliveryState, namedResult);
          expect(ordinary.turnPosts, 1);
          expect(named.turnPosts, 1);
        });
      }

      test('原提交已中断时冷启结束续收并保留空回复及草稿', () async {
        final bridge = await setUpBridge();
        addTearDown(bridge.close);
        final requestId = await submitBeforeHeaders(bridge);
        final owner = runtime.activeSessionId;
        final replyId = runtime.messages.last.id;
        bridge.resolveTurnRequest = true;
        bridge.interruptReplay = true;
        restartChat();
        await waitForChat(() => runtime.messages.last.hostTurnInterrupted);

        expect(runtime.messages.first.text, question);
        expect(runtime.messages.last.id, replyId);
        expect(runtime.messages.last.deliveryState, 'interrupted');
        expect(runtime.messages.last.text, isEmpty);
        expect(runtime.currentDraft, draft);
        expect(runtime.activeSessionId, owner);
        expect(runtime.hasSavedHarnessTurn, isFalse);
        expect(readDisk()['chatHarnessReplay'], isNull);
        expect(bridge.turnLookupIds, [requestId]);
        expect(bridge.canonicalCursors, isEmpty);
        expect(bridge.turnPosts, 1);

        runtime.saveDraft('');
        runtime.flushDraftNow();
        restartChat();
        expect(runtime.messages.last.hostTurnInterrupted, isTrue);
        expect(runtime.retryableFailedMessage, isNull);
        expect(await runtime.resendFailedMessage(), isFalse);
        expect(bridge.turnPosts, 1);
      });

      for (final (status, reason) in [
        (404, '主机未找到原提交'),
        (401, '主机拒绝核对原提交'),
      ]) {
        test('查询返回 HTTP $status 时保留原消息和草稿', () async {
          final bridge = await setUpBridge();
          addTearDown(bridge.close);
          final requestId = await submitBeforeHeaders(bridge);
          if (status != 404) {
            bridge.resolveTurnRequest = true;
            bridge.replayStatuses.add(status);
          }
          restartChat();
          await waitForDelivery('interrupted');

          expect(runtime.lastErrorMessage, contains(reason));
          expect(runtime.messages.first.text, question);
          expect(runtime.currentDraft, draft);
          expect(readDisk()['chatHarnessReplay'], isNull);
          expect(bridge.turnLookupIds, [requestId]);
          expect(bridge.canonicalCursors, isEmpty);
          expect(bridge.turnPosts, 1);
          expect(bridge.remoteStopped.isCompleted, isFalse);
        });
      }

      test('鉴权配置变更时保留原消息和草稿，结束本地恢复', () async {
        final bridge = await setUpBridge();
        addTearDown(bridge.close);
        await submitBeforeHeaders(bridge);
        restartChat(update: (providers) {
          providers.upsertAgent(
            providers.activeAgentById('h')!.copyWith(harnessAuthType: 'header'),
          );
        });

        expect(runtime.messages.last.deliveryState, 'interrupted');
        expect(runtime.lastErrorMessage, contains('连接已更改'));
        expect(runtime.messages.first.text, question);
        expect(runtime.currentDraft, draft);
        expect(readDisk()['chatHarnessReplay'], isNull);
        expect(bridge.turnLookupIds, isEmpty);
        expect(bridge.canonicalCursors, isEmpty);
        expect(bridge.turnPosts, 1);
        expect(bridge.remoteStopped.isCompleted, isFalse);
      });

      test('重启后立即停止时按原提交取消，保留原消息和草稿', () async {
        final bridge = await setUpBridge();
        addTearDown(bridge.close);
        final requestId = await submitBeforeHeaders(bridge);
        restartChat();
        runtime.stopStream();
        await bridge.remoteStopped.future.timeout(const Duration(seconds: 4));

        expect(bridge.stoppedRequestIds, [requestId]);
        expect(bridge.turnLookupIds, isEmpty);
        expect(bridge.turnPosts, 1);
        expect(runtime.messages.last.deliveryState, 'interrupted');
        expect(runtime.messages.first.text, question);
        expect(runtime.currentDraft, draft);
        expect(readDisk()['chatHarnessReplay'], isNull);
      });
    });

    test('提交记录尚未写入磁盘时保留消息并结束发送', () async {
      final bridge = await setUpBridge(storage: _DeferSubmissionOnce.new);
      addTearDown(bridge.close);
      expect(await runtime.sendMessageWithActiveConfig('读取原记录'), isTrue);
      await waitForDelivery('failed');
      expect((providers.persistence as _DeferSubmissionOnce).deferred, isTrue);
      expect(bridge.turnPosts, 0);
      expect(bridge.turnLookupIds, isEmpty);
      expect(runtime.lastErrorMessage, contains('本轮未发送'));
      expect(runtime.retryableFailedMessage?.text, '读取原记录');
      expect(readDisk()['chatHarnessReplay'], isNull);
    });

    test('主机地址恢复监听后补收原轮次，连接中断期间保持重连', () async {
      final bridge = await setUpBridge();
      addTearDown(bridge.close);
      bridge.resumeEvents = true;
      bridge.holdStream = true;
      final port = Uri.parse(bridge.baseUrl).port;
      final received = Completer<void>();
      final finished = Completer<void>();
      runtime.addListener(() {
        final reply = runtime.messages.lastOrNull;
        if (reply == null || reply.isUser) return;
        if (reply.toolChain.isNotEmpty && !received.isCompleted) {
          received.complete();
        }
        if (reply.deliveryState == 'sent' && !finished.isCompleted) {
          finished.complete();
        }
      });
      await runtime.sendMessageWithActiveConfig('读取示例');
      await received.future.timeout(const Duration(seconds: 4));
      await bridge.close();
      // 地址持续不可达 16 秒，仍在主机保留轮次的窗口内。
      await Future<void>.delayed(const Duration(seconds: 16));
      expect(runtime.isHarnessReconnecting, isTrue);
      final recovered = await _FaultBridge.start(port: port);
      addTearDown(recovered.close);
      await finished.future.timeout(const Duration(seconds: 5));

      final reply = runtime.messages.last;
      expect(reply.text, '首段续接正文');
      expect(reply.toolChain.single.outputSummary, '已读');
      expect(bridge.turnPosts, 1);
      expect(recovered.turnPosts, 0);
      expect(recovered.replayCursors, [2]);
    });

    test('远端轮次过期时结束续接并保留已读正文', () async {
      final bridge = await setUpBridge();
      addTearDown(bridge.close);
      bridge.resumeEvents = true;
      bridge.replayStatuses.add(409);
      final finished = Completer<void>();
      runtime.addListener(() {
        if (runtime.messages.any((m) => m.deliveryState == 'failed') &&
            !finished.isCompleted) {
          finished.complete();
        }
      });

      await runtime.sendMessageWithActiveConfig('读取示例');
      await finished.future.timeout(const Duration(seconds: 4));

      expect(runtime.messages.firstWhere((m) => !m.isUser).text, '首段');
      expect(runtime.lastErrorMessage, contains('已过期'));
      expect(bridge.turnPosts, 1);
      expect(bridge.replayCursors, [2]);
    });

    test('Host 确认原轮次中断后，在原生会话中发送新消息', () async {
      final bridge = await setUpBridge();
      addTearDown(bridge.close);
      bridge
        ..resumeEvents = true
        ..holdStream = true
        ..interruptReplay = true
        ..partialNative = 'n1';
      final owner = runtime.activeSessionId;
      final config = providers.resolveHarnessConfig(providers.activeAgentById('h')!);
      expect(await runtime.sendMessageWithActiveConfig('初次输入'), isTrue);
      await waitForChat(() => runtime.messages.last.toolChain.isNotEmpty);
      final reply = runtime.messages.last;
      final input = runtime.messages.first;
      final marker = readDisk()['chatHarnessReplay'] as Map;
      runtime.saveDraft('下一条输入');
      runtime.flushDraftNow();
      bridge.release.complete();
      await waitForChat(() => reply.hostTurnInterrupted);

      expect(runtime.phase, OxStreamPhase.idle);
      expect(runtime.messages, [input, reply]);
      expect(reply.deliveryState, 'interrupted');
      expect(reply.text, '首段');
      expect(reply.nativeSession, 'n1');
      expect(reply.toolChain.single.resolvedOutcome, OxToolCallOutcome.unconfirmed);
      expect(reply.harnessEvents.single['event_seq'], 3);
      expect(runtime.currentDraft, '下一条输入');
      expect(runtime.hasSavedHarnessTurn, isFalse);
      expect(readDisk()['chatHarnessReplay'], isNull);
      expect(bridge.turnPosts, 1);
      expect(bridge.canonicalCursors, [3]);

      bridge.resumeEvents = false;
      expect(await runtime.sendMessageWithActiveConfig(runtime.currentDraft), isTrue);
      await waitForDelivery('sent');
      final record = await providers.harnessService.sessions.read(owner, config);
      expect(record.bridge, marker['bridge']);
      expect(record.nativeSession, 'n1');
      expect(bridge._counter, 1);
      expect(runtime.messages.map((m) => m.text), ['初次输入', '首段', '下一条输入', '首段']);
      expect(runtime.messages.last.nativeSession, 'n1');
      final next = jsonDecode(bridge.turnPrompts.last.split('\n').last) as Map;
      expect(next['current_user'], '下一条输入');
      expect(next['recovery_notice'], isNotEmpty);
      expect(next['history'], [{'role': 'assistant', 'content': '首段'}]);
    });

    test('仅有 HTTP 410 的响应按普通错误处理', () async {
      final bridge = await setUpBridge();
      addTearDown(bridge.close);
      bridge
        ..resumeEvents = true
        ..replayStatuses.add(HttpStatus.gone);
      expect(await runtime.sendMessageWithActiveConfig('读取示例'), isTrue);
      await waitForDelivery('failed');

      expect(runtime.messages.last.hostTurnInterrupted, isFalse);
      expect(runtime.messages.last.text, '首段');
      expect(runtime.lastErrorMessage, contains('HTTP 410'));
      expect(bridge.turnPosts, 1);
    });

    test('等待重连时仍能停止原远端轮次', () async {
      final bridge = await setUpBridge();
      addTearDown(bridge.close);
      providers.upsertAgent(
        providers.activeAgentById('h')!.copyWith(
          promptProfiles: _catalogProfile(1),
        ),
      );
      bridge.resumeEvents = true;
      bridge.holdResume = true;
      await runtime.sendMessageWithActiveConfig('读取示例');
      await bridge.resumeRequested.future.timeout(const Duration(seconds: 4));
      expect(runtime.isHarnessReconnecting, isTrue);

      runtime.stopStream();
      await bridge.remoteStopped.future.timeout(const Duration(seconds: 4));

      final reply = runtime.messages.firstWhere((m) => !m.isUser);
      expect(reply.deliveryState, 'interrupted');
      expect(reply.text, '首段');
      expect(reply.firstPromptProfile, isNull);
      expect(reply.hasPromptProfileDetails, isFalse);
      expect(providers.persistence!.loadSync()['chatHarnessReplay'], isNull);
      expect(runtime.isHarnessReconnecting, isFalse);
      expect(runtime.phase, OxStreamPhase.idle);
      expect(runtime.lastErrorMessage, isNull);
      expect(bridge.turnPosts, 1);
    });

    test('畸形事件按失败上报，保留已收到内容', () async {
      final bridge = await setUpBridge();
      bridge.malformedStream = true;

      await runtime.sendMessageWithActiveConfig('畸形流');
      await Future<void>.delayed(const Duration(milliseconds: 500));

      final reply = runtime.messages.firstWhere((m) => !m.isUser);
      expect(reply.deliveryState, 'failed');
      expect(reply.text, 'ok');
      expect(runtime.lastErrorMessage, contains('格式无效'));
      await bridge.close();
    });

    test('断流后保留正文并结束未收到结果的工具卡', () async {
      final bridge = await setUpBridge();
      bridge.truncate = true;

      await runtime.sendMessageWithActiveConfig('断流');
      await Future<void>.delayed(const Duration(milliseconds: 500));

      final reply = runtime.messages.firstWhere((m) => !m.isUser);
      expect(reply.deliveryState, 'failed');
      expect(reply.text, '首段');
      expect(
        reply.toolChain.single.resolvedOutcome,
        OxToolCallOutcome.unconfirmed,
      );
      expect(reply.harnessEvents.single['id'], 'call1');
      await bridge.close();
    });

    test('重建运行时后从远端恢复原会话，不追加消息或重复工具', () async {
      final bridge = await setUpBridge();
      addTearDown(bridge.close);
      bridge.resumeEvents = true;
      bridge.resumedSuffix = '。续接正文！';
      final original = providers.activeAgentById('h')!.copyWith(
        promptProfiles: _catalogProfile(1),
        standaloneBook: OxAgentBookAttachment(
          OxStandaloneBookSource.read('编目资料.json', jsonEncode({
            'entries': [
              {
                'name': '卷册',
                'enabled': true,
                'keys': ['原始问题'],
                'content': '统一录入卷册编号。',
              },
            ],
          })),
          enabled: true,
        ),
      );
      providers.upsertAgent(original);
      const rule = '```ox-waifu\n{"version":1,"mode":"longform"}\n```';
      providers.waifuStore.save('h', rule, previous: null);
      bridge.holdResume = true;
      final owner = runtime.activeSessionId;
      expect(await runtime.sendMessageWithActiveConfig('原始问题'), isTrue);
      await bridge.resumeRequested.future.timeout(const Duration(seconds: 4));
      final unfinished = runtime.messagesOf(owner).last;
      final previous = providers.agentPresence.remoteTasksFor('h').single;
      expect(previous.phase, OxAgentRemotePhase.reconnecting);
      expect(previous.lastSyncedAtMs, greaterThan(0));
      expect(unfinished.hasPromptProfileDetails, isFalse);
      final bookSources = List<String>.of(unfinished.characterBookSources);
      expect(bookSources.single, contains('卷册'));
      providers.upsertAgent(original.copyWith(promptProfiles: _catalogProfile(2)));
      runtime.createSession('后台会话', agentId: 'h');
      final other = runtime.activeSessionId;
      runtime.checkpointActiveReply();
      final savedReplay =
          providers.persistence!.loadSync()['chatHarnessReplay'] as Map;
      expect(savedReplay['prompt_profile']['version'], 1);
      runtime.dispose();
      providers.waifuStore.inherit('h', previous: rule);
      expect(bridge.remoteStopped.isCompleted, isFalse);
      bridge.holdResume = false;
      bridge.holdReplayedPrefix = true;
      final persistence = OxPersistenceService(
        filePath: providers.persistence!.filePath,
      );
      providers = OxAppProviders(persistence: persistence)..restoreFromDisk();
      runtime = OxChatRuntimeController(
        appProviders: providers,
        seedInitialDemo: false,
      );
      final reopening = providers.agentPresence.remoteTasksFor('h').single;
      expect(reopening.phase, OxAgentRemotePhase.reconnecting);
      expect(reopening.task, previous.task);
      expect(reopening.lastSyncedAtMs, previous.lastSyncedAtMs);
      final restored = Completer<void>();
      runtime.addListener(() {
        if (runtime.messagesOf(owner).last.deliveryState == 'sent' &&
            !restored.isCompleted) {
          restored.complete();
        }
      });
      await bridge.prefixStarted.future.timeout(const Duration(seconds: 4));
      expect(runtime.messagesOf(owner).last.text, '首段');
      expect(runtime.messagesOf(owner).last.toolChain.single.callId, 'call1');
      bridge.finishPrefix.complete();
      await restored.future.timeout(const Duration(seconds: 4));
      expect(runtime.activeSessionId, other);
      expect(runtime.messages, isEmpty);
      final rows = runtime.messagesOf(owner);
      expect(rows.map((r) => r.isUser), [true, false]);
      expect(rows.last.text, '首段。续接正文！');
      expect(rows.last.replySegments.map((s) => s.text), ['首段。', '续接正文！']);
      expect(rows.last.toolChain.single.callId, 'call1');
      expect(rows.last.characterBookSources, bookSources);
      expect(rows.last.hasPromptProfileDetails, isTrue);
      expect(rows.last.firstPromptProfile?.profile?.version, 1);
      expect(
        providers.activeAgentById('h')!.promptProfiles.profiles.single.version,
        2,
      );
      final persistedRows = persistence.loadSync()['chatMessages'][owner] as List;
      expect(
        OxChatMessage.fromJson(persistedRows.last as Map<String, dynamic>)
            .firstPromptProfile?.profile?.version,
        1,
      );
      expect(
        rows.last.toolChain.single.resolvedOutcome,
        OxToolCallOutcome.success,
      );
      expect(bridge.replayCursors, [2, 0]);
      expect(bridge.turnPosts, 1);
      expect(persistence.loadSync()['chatHarnessReplay'], isNull);
      expect(providers.agentPresence.remoteTasksFor('h'), isEmpty);
    });

    test('等待远端补收期间修改连接，仅中断原会话并保留未确认工具', () async {
      final bridge = await setUpBridge();
      addTearDown(bridge.close);
      bridge.resumeEvents = true;
      bridge.holdResume = true;
      final owner = runtime.activeSessionId;
      await runtime.sendMessageWithActiveConfig('原始问题');
      await bridge.resumeRequested.future.timeout(const Duration(seconds: 4));
      runtime.createSession('另一个会话', agentId: 'h');
      providers.upsertAgent(
        providers.activeAgentById('h')!.copyWith(harnessModel: 'changed'),
      );
      final old = runtime.messagesOf(owner).last;
      expect(runtime.messages, isEmpty);
      expect(runtime.phase, OxStreamPhase.idle);
      expect(old.deliveryState, 'interrupted');
      expect(
        old.toolChain.single.resolvedOutcome,
        OxToolCallOutcome.unconfirmed,
      );
      expect(old.harnessError, contains('连接已更改'));
      expect(providers.persistence!.loadSync()['chatHarnessReplay'], isNull);
      expect(bridge.turnPosts, 1);
      expect(bridge.remoteStopped.isCompleted, isFalse);
    });

    test('终态写入失败后，后台检查点同时更新回复和重放标记', () async {
      final bridge = await setUpBridge(storage: _FailTerminalOnce.new);
      addTearDown(bridge.close);
      bridge.resumeEvents = true;
      final storage = providers.persistence! as _FailTerminalOnce;
      final complete = Completer<void>();
      runtime.addListener(() {
        if (runtime.messages.lastOrNull?.deliveryState == 'sent' &&
            !complete.isCompleted) {
          complete.complete();
        }
      });
      expect(await runtime.sendMessageWithActiveConfig('原始问题'), isTrue);
      await complete.future.timeout(const Duration(seconds: 4));
      expect(storage.failed, isTrue);
      expect(storage.loadSync()['chatHarnessReplay'], isNotNull);
      runtime.checkpointActiveReply();
      final disk = storage.loadSync();
      expect(disk['chatHarnessReplay'], isNull);
      expect(
        disk['chatMessages'][runtime.activeSessionId].last['deliveryState'],
        'sent',
      );
    });

    test('重启时恢复正文和未收到结果的工具状态', () async {
      final bridge = await setUpBridge();
      addTearDown(bridge.close);
      bridge.holdStream = true;

      await runtime.sendMessageWithActiveConfig('正在执行工具');
      await Future<void>.delayed(const Duration(milliseconds: 400));
      final reply = runtime.messages.firstWhere((m) => !m.isUser);
      expect(reply.toolChain.single.resolvedOutcome, OxToolCallOutcome.pending);
      runtime.checkpointActiveReply();

      final restored = OxChatRuntimeController(
        appProviders: providers,
        persistence: providers.persistence,
        seedInitialDemo: false,
      );
      addTearDown(restored.dispose);
      final snapshot = restored.messages.firstWhere((m) => !m.isUser);
      expect(snapshot.deliveryState, 'interrupted');
      expect(snapshot.text, '首段');
      expect(
        snapshot.toolChain.single.resolvedOutcome,
        OxToolCallOutcome.unconfirmed,
      );
      expect(reply.toolChain.single.resolvedOutcome, OxToolCallOutcome.pending);
    });

    test('error 事件按失败上报', () async {
      final bridge = await setUpBridge();
      bridge.errorEvent = true;

      await runtime.sendMessageWithActiveConfig('错误事件');
      await Future<void>.delayed(const Duration(milliseconds: 500));

      final reply = runtime.messages.firstWhere((m) => !m.isUser);
      expect(reply.deliveryState, 'failed');
      expect(runtime.lastErrorMessage, contains('后端拒绝执行'));
      await bridge.close();
    });
  });

  group('超时与停止', () {
    test('响应头延迟期间可以停止', () async {
      final bridge = await setUpBridge();
      bridge.headerDelay = const Duration(seconds: 5);

      await runtime.sendMessageWithActiveConfig('等待响应头');
      await bridge.turnSubmitted.future.timeout(const Duration(seconds: 2));
      runtime.stopStream();
      await bridge.remoteStopped.future.timeout(const Duration(seconds: 2));

      final reply = runtime.messages.firstWhere((m) => !m.isUser);
      expect(reply.deliveryState, 'interrupted');
      expect(runtime.phase, OxStreamPhase.idle);
      expect(bridge.turnPosts, 1);
      await bridge.close();
    });

    test('正文空闲期间可以停止', () async {
      final bridge = await setUpBridge();
      bridge.holdStream = true;

      await runtime.sendMessageWithActiveConfig('正文空闲');
      await Future<void>.delayed(const Duration(milliseconds: 400));
      runtime.stopStream();
      await Future<void>.delayed(const Duration(milliseconds: 400));

      final reply = runtime.messages.firstWhere((m) => !m.isUser);
      expect(reply.deliveryState, 'interrupted');
      expect(reply.text, '首段');
      await bridge.close();
    });

    test('服务重启后可以重新发送', () async {
      final bridge = await setUpBridge();
      bridge.holdStream = true;
      await runtime.sendMessageWithActiveConfig('第一轮');
      await Future<void>.delayed(const Duration(milliseconds: 400));
      runtime.stopStream();

      // 关掉旧服务，起一个新的。
      await bridge.close();
      final newBridge = await _FaultBridge.start();
      providers.upsertAgent(
        OxAgentSummary(
          id: 'h',
          name: 'H',
          harness: 'claude',
          harnessEndpoint: newBridge.baseUrl,
          harnessAuthType: 'none',
          harnessCwd: tempDir.path,
        ),
      );

      final resent = await runtime.sendMessageWithActiveConfig('重启后');
      expect(resent, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 500));

      final replies = runtime.messages.where((m) => !m.isUser).toList();
      expect(replies.last.deliveryState, 'sent');
      await newBridge.close();
    });
  });

  group('状态可操作性', () {
    test('失败后草稿与输入可恢复', () async {
      final bridge = await setUpBridge();
      bridge.serverError = true;

      runtime.saveDraft('用户输入');
      await runtime.sendMessageWithActiveConfig('用户输入');
      await Future<void>.delayed(const Duration(milliseconds: 500));

      // 用户消息已入库，草稿被清空（发送时清）。
      expect(runtime.messages.where((m) => m.isUser), hasLength(1));
      // 失败信息可读。
      expect(runtime.lastErrorMessage, isNotNull);
      // 可以重新输入并发送。
      runtime.saveDraft('重试内容');
      expect(runtime.currentDraft, '重试内容');
      await bridge.close();
    });

    test('停止后状态回到空闲', () async {
      final bridge = await setUpBridge();
      bridge.holdStream = true;
      await runtime.sendMessageWithActiveConfig('停止');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      runtime.stopStream();

      expect(runtime.phase, OxStreamPhase.idle);
      expect(runtime.streamingSessionId, isNull);
      await bridge.close();
    });
  });
}
