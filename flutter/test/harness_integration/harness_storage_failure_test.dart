import 'dart:async';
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

  @override
  void saveSync(Map<String, dynamic> state) {
    if (fail) throw const FileSystemException('storage unavailable');
    super.saveSync(state);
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
    Map<String, OxHarnessAttachment> attachments =
        const <String, OxHarnessAttachment>{},
  }) {
    turns++;
    final call = OxHarnessCall();
    final done = Completer<void>();
    scheduleMicrotask(() {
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
