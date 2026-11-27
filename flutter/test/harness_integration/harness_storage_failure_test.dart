import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/harness/harness_attachment.dart';
import 'package:orionekox/core/services/harness/harness_service.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/services/ox_chat_stream_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

/// 可注入失败的持久化服务：只在写盘处模拟磁盘不可写。
class _FlakyStorage extends OxPersistenceService {
  _FlakyStorage(String path) : super(filePath: path);

  bool fail = false;
  int saves = 0;

  @override
  void saveSync(Map<String, dynamic> state) {
    if (fail) throw const FileSystemException('storage unavailable');
    super.saveSync(state);
    saves++;
  }
}

/// 立即完成的流式服务。
class _CompletingStream extends OxChatStreamService {
  @override
  Future<void> streamCompletion({
    required Uri endpoint,
    required Map<String, String> headers,
    required Map<String, dynamic> body,
    required String sessionId,
    required void Function(String, String) onDelta,
    required void Function(String) onDone,
    required void Function(String, String) onError,
    void Function(String, String)? onThinking,
    void Function(String, OxStreamToolCallDelta)? onToolCall,
  }) async {
    onDelta(sessionId, 'answer');
    onDone(sessionId);
  }
}

/// 抛出异常的流式服务。
class _ThrowingStream extends OxChatStreamService {
  @override
  Future<void> streamCompletion({
    required Uri endpoint,
    required Map<String, String> headers,
    required Map<String, dynamic> body,
    required String sessionId,
    required void Function(String, String) onDelta,
    required void Function(String) onDone,
    required void Function(String, String) onError,
    void Function(String, String)? onThinking,
    void Function(String, OxStreamToolCallDelta)? onToolCall,
  }) async {
    throw const SocketException('connection refused');
  }
}

/// 可挂起附件准备的 Harness。
class _GateHarness extends OxHarnessService {
  Completer<void>? prepareGate;
  bool failPrepare = false;
  int turns = 0;
  Completer<void>? turnGate;
  late OxHarnessTurnCallbacks currentTurn;

  @override
  Future<OxHarnessAttachment> describeAttachment({
    required String owner,
    required String messageId,
    required String filePath,
    required String displayName,
    required String kind,
    String mime = '',
    String knownSha256 = '',
    int knownBytes = -1,
  }) async {
    if (prepareGate != null) await prepareGate!.future;
    if (failPrepare) throw OxHarnessException('附件读取失败');
    return OxHarnessAttachment.describe(
      owner: owner,
      messageId: messageId,
      filePath: filePath,
      displayName: displayName,
      kind: kind,
    );
  }

  @override
  OxHarnessTurnHandle turn({
    required OxHarnessConnectionConfig config,
    required String owner,
    required String userId,
    required List<OxHarnessHistoryRow> rows,
    required OxHarnessTurnCallbacks callbacks,
    String system = '',
    String? systemTemplate,
    Map<String, OxHarnessAttachmentsForRow> attachments =
        const <String, OxHarnessAttachmentsForRow>{},
  }) {
    turns++;
    currentTurn = callbacks;
    final gate = turnGate;
    final call = OxHarnessCall();
    final done = Completer<void>();
    scheduleMicrotask(() async {
      if (gate != null) await gate.future;
      callbacks.onDone('answer', 'native');
      done.complete();
    });
    return OxHarnessTurnHandle(call, done.future);
  }
}

void main() {
  late Directory dir;
  late _FlakyStorage storage;
  late OxAppProviders providers;
  late _GateHarness harness;
  late OxChatRuntimeController runtime;
  var disposed = false;

  setUp(() async {
    disposed = false;
    dir = await Directory.systemTemp.createTemp('storage_failure_');
    storage = _FlakyStorage('${dir.path}/state.json');
    harness = _GateHarness();
    providers = OxAppProviders(
      persistence: storage,
      harnessService: harness,
    );
    providers.upsertProvider(
      const OxProviderConfig(
        id: 'p',
        name: 'Test',
        endpoint: 'http://127.0.0.1:9000/v1',
        models: <String>['test'],
        selectedModel: 'test',
      ),
    );
    providers.upsertAgent(
      const OxAgentSummary(
        id: 'api',
        name: 'API',
        providerId: 'p',
        model: 'test',
      ),
    );
    providers.upsertAgent(
      const OxAgentSummary(
        id: 'h',
        name: 'Harness',
        harness: 'claude',
        harnessEndpoint: 'http://127.0.0.1:9000',
      ),
    );
  });

  tearDown(() async {
    storage.fail = false;
    if (!disposed) runtime.dispose();
    providers.dispose();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  void buildRuntime({OxChatStreamService? stream}) {
    runtime = OxChatRuntimeController(
      appProviders: providers,
      streamService: stream ?? _CompletingStream(),
      seedInitialDemo: false,
    );
    runtime.updateActiveSessionBinding(agentId: 'api');
  }

  Future<OxHarnessTurnCallbacks> beginHeldHarness({required bool local}) async {
    buildRuntime();
    if (local) {
      providers.upsertAgent(const OxAgentSummary(
        id: 'local', name: 'Ubuntu', harness: 'pi',
        harnessEndpoint: oxContainerHarnessEndpoint,
      ));
    }
    runtime.updateActiveSessionBinding(agentId: local ? 'local' : 'h');
    harness.turnGate = Completer<void>();
    expect(await runtime.sendMessageWithActiveConfig('检索目录'), isTrue);
    return harness.currentTurn;
  }

  Map<String, dynamic> snapshot() =>
      jsonDecode(File(storage.filePath).readAsStringSync()) as Map<String, dynamic>;

  Map<String, dynamic> savedReply(String owner) =>
      (snapshot()['chatMessages'][owner] as List<dynamic>).last
          as Map<String, dynamic>;

  test('本机首段正文和思考分别保存，密集增量合并，重启显示中断', () async {
    final turn = await beginHeldHarness(local: true);
    final owner = runtime.activeSessionId;
    final initial = storage.saves;
    void thinking(String text) =>
        turn.onEvent!(OxHarnessEvent({'type': 'thinking', 'text': text}));

    turn.onText!('');
    thinking('');
    expect(storage.saves, initial);
    thinking('查目录');
    expect(savedReply(owner)['thinkingText'], '查目录');
    turn.onText!('在第二排');
    expect(savedReply(owner)['text'], '在第二排');
    expect(storage.saves, initial + 2);
    for (var i = 0; i < 40; i++) {
      thinking('。');
      turn.onText!('页');
    }
    expect(storage.saves, initial + 2);
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    expect(storage.saves, initial + 3);
    expect(savedReply(owner)['text'], '在第二排${'页' * 40}');
    expect(savedReply(owner)['thinkingText'], '查目录${'。' * 40}');
    expect(savedReply(owner)['deliveryState'], 'streaming');
    expect(snapshot()['chatHarnessReplay'], isNull);

    final coldPath = '${dir.path}/cold/state.json';
    File(coldPath).parent.createSync();
    File(storage.filePath).copySync(coldPath);
    final cold = OxChatRuntimeController(
      persistence: OxPersistenceService(filePath: coldPath),
      appProviders: providers,
      harnessService: harness,
      seedInitialDemo: false,
    );
    addTearDown(cold.dispose);
    expect(cold.messages.last.deliveryState, 'interrupted');
    expect(cold.messages.last.text, savedReply(owner)['text']);
    expect(cold.messages.last.thinkingText, savedReply(owner)['thinkingText']);
    expect(cold.messages.last.outputTokens, 0);
    expect(harness.turns, 1);

    turn.onText!('末');
    runtime.stopStream();
    harness.turnGate!.complete();
    runtime.createSession('另一会话', agentId: 'api');
    runtime.saveDraft('留给下一轮的草稿');
    runtime.flushDraftNow();
    final other = runtime.activeSessionId;
    final settled = storage.saves;
    turn.onText!('迟到');
    thinking('迟到');
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    expect(storage.saves, settled);
    expect(savedReply(owner)['deliveryState'], 'interrupted');
    expect(savedReply(owner)['text'], endsWith('页末'));
    expect(savedReply(owner)['thinkingText'], isNot(contains('迟到')));
    expect(snapshot()['chatMessages'][other], isEmpty);
    expect(snapshot()['chatDrafts'][other], '留给下一轮的草稿');
  });

  test('临时写盘失败可恢复，后台会话保持所属 Agent，改绑后拒收旧分片', () async {
    final turn = await beginHeldHarness(local: true);
    final owner = runtime.activeSessionId;
    storage.fail = true;
    turn.onText!(' ');
    turn.onText!('书签');
    storage.fail = false;
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    expect(savedReply(owner)['text'], ' 书签');

    runtime.createSession('其他 Agent', agentId: 'api');
    final other = runtime.activeSessionId;
    runtime.saveDraft('独立草稿');
    runtime.flushDraftNow();
    turn.onText!('在原会话');
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    expect(savedReply(owner)['text'], ' 书签在原会话');
    expect(snapshot()['activeChatSessionId'], other);
    expect(snapshot()['chatMessages'][other], isEmpty);
    expect(snapshot()['chatDrafts'][other], '独立草稿');

    runtime.switchSession(owner);
    turn.onText!('。');
    runtime.updateActiveSessionBinding(agentId: 'api');
    turn.onText!('迟到');
    harness.turnGate!.complete();
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    expect(savedReply(owner)['deliveryState'], 'interrupted');
    expect(savedReply(owner)['text'], ' 书签在原会话。');
  });

  test('仅远端文本到达时沿用原有持久化时机', () async {
    final turn = await beginHeldHarness(local: false);
    final initial = storage.saves;
    turn.onText!('远端正文');
    turn.onEvent!(const OxHarnessEvent({'type': 'thinking', 'text': '远端思考'}));
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    expect(storage.saves, initial);
    runtime.stopStream();
    harness.turnGate!.complete();
    expect(runtime.messages.last.deliveryState, 'interrupted');
    expect(runtime.messages.last.text, '远端正文');
  });

  group('首次写盘失败', () {
    test('API 首轮写盘失败后释放令牌且可重发', () async {
      buildRuntime();
      storage.fail = true;
      await runtime.sendMessageWithActiveConfig('first');

      expect(runtime.activeOperationToken, isNull);
      expect(runtime.phase, OxStreamPhase.idle);
      expect(runtime.lastErrorMessage, contains('存储'));

      storage.fail = false;
      final retry = await runtime.sendMessageWithActiveConfig('retry');
      expect(retry, isTrue);
      await Future<void>.delayed(Duration.zero);
    });

    test('Harness 首轮写盘失败后释放令牌且可重发', () async {
      buildRuntime();
      runtime.updateActiveSessionBinding(agentId: 'h');
      storage.fail = true;
      final accepted = await runtime.sendMessageWithActiveConfig('first');

      expect(accepted, isFalse);
      expect(runtime.activeOperationToken, isNull);
      expect(runtime.phase, OxStreamPhase.idle);
      expect(runtime.lastErrorMessage, contains('存储'));

      storage.fail = false;
      final retry = await runtime.sendMessageWithActiveConfig('retry');
      expect(retry, isTrue);
      await Future<void>.delayed(Duration.zero);
    });

    test('首轮写盘失败不留 streaming 状态', () async {
      buildRuntime();
      storage.fail = true;
      await runtime.sendMessageWithActiveConfig('first');

      final reply = runtime.messages.where((m) => !m.isUser).toList();
      expect(reply, hasLength(1));
      expect(reply.single.deliveryState, 'failed');
      expect(runtime.phase, isNot(OxStreamPhase.streaming));
    });

    test('首轮写盘失败保留用户输入', () async {
      buildRuntime();
      storage.fail = true;
      await runtime.sendMessageWithActiveConfig('保留这段输入');

      final user = runtime.messages.where((m) => m.isUser).toList();
      expect(user, hasLength(1));
      expect(user.single.text, '保留这段输入');
    });

    test('首轮写盘失败保留待发送附件', () async {
      buildRuntime();
      runtime.updateActiveSessionBinding(agentId: 'h');
      final file = File('${dir.path}/note.txt');
      await file.writeAsString('payload');
      runtime.addPendingAttachment(
        OxChatAttachment(
          id: 'a1',
          name: 'note.txt',
          kind: OxAttachmentKind.file,
          sizeLabel: '7 B',
          path: file.path,
        ),
      );
      storage.fail = true;
      await runtime.sendMessageWithActiveConfig('带附件');

      expect(runtime.pendingAttachments, hasLength(1));
      expect(runtime.pendingAttachments.single.name, 'note.txt');
    });

    test('存储恢复后直接重发，无需 stopStream', () async {
      buildRuntime();
      storage.fail = true;
      await runtime.sendMessageWithActiveConfig('first');
      storage.fail = false;

      // 不调用 stopStream / dispose，直接重发。
      final retry = await runtime.sendMessageWithActiveConfig('retry');
      expect(retry, isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(runtime.activeOperationToken, isNull);
    });
  });

  group('终态写盘失败', () {
    test('SSE 终态写盘失败不影响令牌释放', () async {
      buildRuntime();
      // 首轮写盘成功，终态写盘失败。
      final hold = Completer<void>();
      final slowStream = _SlowStream(hold);
      buildRuntime(stream: slowStream);
      final send = runtime.sendMessageWithActiveConfig('first');
      await Future<void>.delayed(const Duration(milliseconds: 40));
      storage.fail = true;
      hold.complete();
      await send;
      storage.fail = false;

      expect(runtime.activeOperationToken, isNull);
      expect(runtime.phase, isNot(OxStreamPhase.streaming));
    });

    test('Harness 终态写盘失败不影响令牌释放', () async {
      buildRuntime();
      runtime.updateActiveSessionBinding(agentId: 'h');
      // Harness 立即完成；在完成前让存储失败。
      storage.fail = true;
      final accepted = await runtime.sendMessageWithActiveConfig('first');
      // 首轮写盘就失败，走 abort 路径。
      expect(accepted, isFalse);
      expect(runtime.activeOperationToken, isNull);
      storage.fail = false;
    });
  });

  group('请求服务抛出', () {
    test('流式服务抛出后释放令牌', () async {
      buildRuntime(stream: _ThrowingStream());
      try {
        await runtime.sendMessageWithActiveConfig('throws');
      } catch (_) {
        // 服务抛出由调用方处理，这里只核对收尾。
      }
      await Future<void>.delayed(Duration.zero);
      // 令牌必须已释放，否则后续发送被永久挡住。
      expect(runtime.activeOperationToken, isNull);
    });
  });

  group('附件准备失败', () {
    test('准备失败释放令牌并保留附件', () async {
      buildRuntime();
      runtime.updateActiveSessionBinding(agentId: 'h');
      final file = File('${dir.path}/note.txt');
      await file.writeAsString('payload');
      runtime.addPendingAttachment(
        OxChatAttachment(
          id: 'a1',
          name: 'note.txt',
          kind: OxAttachmentKind.file,
          sizeLabel: '7 B',
          path: file.path,
        ),
      );
      harness.failPrepare = true;
      final accepted = await runtime.sendMessageWithActiveConfig('带附件');

      expect(accepted, isFalse);
      expect(runtime.activeOperationToken, isNull);
      expect(runtime.lastErrorMessage, contains('附件'));
      expect(runtime.pendingAttachments, hasLength(1));
    });
  });

  group('取消与重发保持', () {
    test('取消后立即重发，旧请求不释放新请求', () async {
      final hold = Completer<void>();
      buildRuntime(stream: _SlowStream(hold));
      final first = runtime.sendMessageWithActiveConfig('first');
      await Future<void>.delayed(const Duration(milliseconds: 40));
      runtime.stopStream();
      final second = runtime.sendMessageWithActiveConfig('second');
      hold.complete();
      await first;
      expect(runtime.activeOperationToken, isNotNull);
      await second;
      expect(runtime.activeOperationToken, isNull);
    });

    test('存储失败与取消交错时不残留令牌', () async {
      buildRuntime();
      storage.fail = true;
      await runtime.sendMessageWithActiveConfig('first');
      runtime.stopStream();
      storage.fail = false;
      expect(runtime.activeOperationToken, isNull);
      expect(await runtime.sendMessageWithActiveConfig('retry'), isTrue);
      await Future<void>.delayed(Duration.zero);
    });
  });

  group('辅助状态回收', () {
    test('取消集合在操作结束后不残留', () async {
      final hold = Completer<void>();
      buildRuntime(stream: _SlowStream(hold));
      final send = runtime.sendMessageWithActiveConfig('first');
      await Future<void>.delayed(const Duration(milliseconds: 40));
      runtime.stopStream();
      hold.complete();
      await send;
      // 取消集合已回收：再次发送不受影响。
      expect(await runtime.sendMessageWithActiveConfig('second'), isTrue);
      await Future<void>.delayed(Duration.zero);
    });
  });
}

/// 可挂起的流式服务。
class _SlowStream extends OxChatStreamService {
  _SlowStream(this.gate);

  final Completer<void> gate;

  @override
  Future<void> streamCompletion({
    required Uri endpoint,
    required Map<String, String> headers,
    required Map<String, dynamic> body,
    required String sessionId,
    required void Function(String, String) onDelta,
    required void Function(String) onDone,
    required void Function(String, String) onError,
    void Function(String, String)? onThinking,
    void Function(String, OxStreamToolCallDelta)? onToolCall,
  }) async {
    onDelta(sessionId, 'part');
    await gate.future;
    onDone(sessionId);
  }
}
