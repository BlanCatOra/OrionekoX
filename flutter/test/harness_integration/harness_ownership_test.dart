import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/harness/harness_attachment.dart';
import 'package:orionekox/core/services/harness/harness_service.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

/// 可控 Harness：可挂起附件准备、上下文与压缩。
class _GateHarness extends OxHarnessService {
  final Completer<void> prepareEntered = Completer<void>();
  Completer<void>? prepareGate;
  Completer<void>? contextGate;
  Completer<void>? compactGate;
  final Map<String, Map<String, dynamic>> contexts =
      <String, Map<String, dynamic>>{};
  int turns = 0;
  int compacts = 0;
  bool failPrepare = false;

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
    if (!prepareEntered.isCompleted) prepareEntered.complete();
    if (prepareGate != null) await prepareGate!.future;
    if (failPrepare) {
      throw OxHarnessException('附件读取失败');
    }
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
    final call = OxHarnessCall();
    final done = Completer<void>();
    scheduleMicrotask(() {
      callbacks.onDone('answer', 'native');
      done.complete();
    });
    return OxHarnessTurnHandle(call, done.future);
  }

  @override
  Future<OxHarnessContextResult> context(
    OxHarnessConnectionConfig config,
    String owner,
  ) async {
    if (contextGate != null) await contextGate!.future;
    return OxHarnessContextResult(
      ok: true,
      message: '',
      context: contexts[owner] ?? <String, dynamic>{},
    );
  }

  @override
  Future<String> compact(OxHarnessConnectionConfig config, String owner) async {
    compacts++;
    if (compactGate != null) await compactGate!.future;
    return '原生压缩完成';
  }
}

void main() {
  late Directory dir;
  late _GateHarness service;
  late OxAppProviders providers;
  late OxChatRuntimeController runtime;
  bool disposed = false;

  setUp(() async {
    disposed = false;
    dir = await Directory.systemTemp.createTemp('harness_ownership_');
    service = _GateHarness();
    providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
      harnessService: service,
    );
    providers.upsertAgent(
      const OxAgentSummary(
        id: 'h',
        name: 'Harness',
        harness: 'claude',
        harnessEndpoint: 'http://127.0.0.1:9000',
      ),
    );
    runtime = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
    runtime.updateActiveSessionBinding(agentId: 'h');
  });

  tearDown(() async {
    if (!disposed) runtime.dispose();
    providers.dispose();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Future<void> addFile(String name) async {
    final f = File('${dir.path}/$name');
    await f.writeAsString('payload');
    runtime.addPendingAttachment(
      OxChatAttachment(
        id: name,
        name: name,
        kind: OxAttachmentKind.file,
        sizeLabel: '7 B',
        path: f.path,
      ),
    );
  }

  group('准备阶段所有权', () {
    test('准备期间停止后不再发起请求', () async {
      await addFile('note.txt');
      service.prepareGate = Completer<void>();
      final send = runtime.sendMessageWithActiveConfig('file');
      await service.prepareEntered.future;
      runtime.stopStream();
      service.prepareGate!.complete();
      await send;

      expect(service.turns, 0);
    });

    test('准备期间双击只接受一次', () async {
      await addFile('note.txt');
      service.prepareGate = Completer<void>();
      final first = runtime.sendMessageWithActiveConfig('first');
      await service.prepareEntered.future;
      final second = await runtime.sendMessageWithActiveConfig('second');
      expect(second, isFalse);
      expect(runtime.lastErrorMessage, contains('上一轮仍在进行'));
      service.prepareGate!.complete();
      await first;
      expect(service.turns, 1);
    });

    test('准备失败后释放所有权，可再次发送', () async {
      await addFile('note.txt');
      service.failPrepare = true;
      final first = await runtime.sendMessageWithActiveConfig('fail');
      expect(first, isFalse);
      expect(runtime.lastErrorMessage, contains('附件无法准备'));

      service.failPrepare = false;
      final second = await runtime.sendMessageWithActiveConfig('retry');
      expect(second, isTrue);
    });

    test('dispose 后准备完成不发起请求', () async {
      await addFile('note.txt');
      service.prepareGate = Completer<void>();
      final send = runtime.sendMessageWithActiveConfig('file');
      await service.prepareEntered.future;
      runtime.dispose();
      // tearDown 不再重复 dispose。
      disposed = true;
      service.prepareGate!.complete();
      await send;
      expect(service.turns, 0);
    });

    test('准备期间切会话不污染新会话', () async {
      await addFile('note.txt');
      service.prepareGate = Completer<void>();
      final origin = runtime.activeSessionId;
      final send = runtime.sendMessageWithActiveConfig('file');
      await service.prepareEntered.future;

      runtime.createSession('second', agentId: 'h');
      service.prepareGate!.complete();
      await send;

      // 新会话没有被写入消息。
      expect(runtime.messages, isEmpty);
      // 原会话保留它自己的两条消息。
      expect(runtime.messagesOf(origin), hasLength(2));
    });

    test('准备期间编辑消息不触发并发修改', () async {
      await addFile('note.txt');
      service.prepareGate = Completer<void>();
      final send = runtime.sendMessageWithActiveConfig('file');
      await service.prepareEntered.future;

      // 准备期间编辑本轮用户消息：输入快照已固定，遍历不受影响。
      final user = runtime.messages.firstWhere((m) => m.isUser);
      runtime.editMessage(user.id, '被编辑的内容');
      service.prepareGate!.complete();
      // 不抛 Concurrent modification。
      await send;
      expect(service.turns, 1);
      // 快照是发起时的内容，编辑不影响已发出的请求。
      expect(runtime.messages.firstWhere((m) => m.isUser).text, '被编辑的内容');
    });
  });

  group('多附件恢复路径', () {
    test('拒绝后待发送附件保留且可移除重发', () async {
      for (var i = 0; i < 9; i++) {
        await addFile('$i.txt');
      }
      final first = await runtime.sendMessageWithActiveConfig('files');
      expect(first, isFalse);
      expect(runtime.pendingAttachments, hasLength(9));
      // 历史没有被污染。
      expect(runtime.messages, isEmpty);

      runtime.removePendingAttachment('8.txt');
      final second = await runtime.sendMessageWithActiveConfig('八个文件');
      expect(second, isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(runtime.messages.where((m) => m.isUser), hasLength(1));
    });

    test('拒绝后纯文字消息可以正常发送', () async {
      for (var i = 0; i < 9; i++) {
        await addFile('$i.txt');
      }
      await runtime.sendMessageWithActiveConfig('files');
      runtime.clearPendingAttachments();
      final plain = await runtime.sendMessageWithActiveConfig('plain');
      expect(plain, isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(runtime.messages.where((m) => m.isUser), hasLength(1));
    });
  });

  group('待发送附件持久化', () {
    test('重启后恢复名称、路径与类型', () async {
      await addFile('note.txt');
      runtime.flushDraftNow();
      final restarted = OxChatRuntimeController(
        appProviders: providers,
        seedInitialDemo: false,
      );
      addTearDown(restarted.dispose);
      final restored = restarted.pendingAttachments;
      expect(restored, hasLength(1));
      expect(restored.single.name, 'note.txt');
      expect(restored.single.path, endsWith('note.txt'));
      expect(restored.single.kind, OxAttachmentKind.file);
    });

    test('删除会话清掉待发送引用，原文件保留', () async {
      await addFile('note.txt');
      final session = runtime.activeSessionId;
      final path = runtime.pendingAttachments.single.path;
      runtime.createSession('other', agentId: 'h');
      runtime.deleteSession(session);
      // 新会话没有待发送附件。
      expect(runtime.pendingAttachments, isEmpty);
      // 原文件按现有所有权保留。
      expect(await File(path).exists(), isTrue);
    });

    test('恢复后不自动发送', () async {
      await addFile('note.txt');
      runtime.flushDraftNow();
      final restarted = OxChatRuntimeController(
        appProviders: providers,
        seedInitialDemo: false,
      );
      addTearDown(restarted.dispose);
      expect(restarted.pendingAttachments, hasLength(1));
      // 恢复后没有产生任何轮次。
      expect(service.turns, 0);
    });
  });

  group('上下文连接指纹', () {
    test('换配置后旧连接结果写不回', () async {
      final owner = runtime.activeSessionId;
      service.contexts[owner] = <String, dynamic>{'prompt_tokens': 120};
      service.contextGate = Completer<void>();
      final request = runtime.refreshHarnessContext();
      providers.upsertAgent(
        providers
            .resolveAgent('h')
            .copyWith(harnessEndpoint: 'http://127.0.0.1:9001'),
      );
      service.contextGate!.complete();
      await request;
      expect(runtime.lastHarnessContext, isNull);
    });

    test('换 Agent 后旧连接结果写不回', () async {
      providers.upsertAgent(
        const OxAgentSummary(
          id: 'h2',
          name: 'H2',
          harness: 'opencode',
          harnessEndpoint: 'http://127.0.0.1:9002',
        ),
      );
      final owner = runtime.activeSessionId;
      service.contexts[owner] = <String, dynamic>{'prompt_tokens': 120};
      await runtime.refreshHarnessContext();
      expect(runtime.lastHarnessContext, isNotNull);

      runtime.updateActiveSessionBinding(agentId: 'h2');
      expect(runtime.lastHarnessContext, isNull);
    });

    test('删除会话清掉所有连接下的上下文', () async {
      final owner = runtime.activeSessionId;
      service.contexts[owner] = <String, dynamic>{'prompt_tokens': 120};
      await runtime.refreshHarnessContext();
      expect(runtime.lastHarnessContext, isNotNull);

      runtime.createSession('other', agentId: 'h');
      runtime.deleteSession(owner);
      // 会话已删除：当前会话不是它，读不到它的上下文。
      expect(runtime.lastHarnessContext, isNull);
    });
  });

  group('压缩所有权', () {
    test('停止不释放未完成的压缩', () async {
      service.compactGate = Completer<void>();
      final first = runtime.runHarnessCompact();
      await Future<void>.delayed(Duration.zero);
      runtime.stopStream();
      final second = await runtime.runHarnessCompact();
      expect(second, contains('正在压缩'));
      service.compactGate!.complete();
      await first;
      expect(service.compacts, 1);
    });

    test('压缩进行中发送被挡住', () async {
      service.compactGate = Completer<void>();
      final compact = runtime.runHarnessCompact();
      await Future<void>.delayed(Duration.zero);
      final accepted = await runtime.sendMessageWithActiveConfig('during');
      expect(accepted, isFalse);
      service.compactGate!.complete();
      await compact;
    });

    test('压缩完成后释放，可再次压缩', () async {
      await runtime.runHarnessCompact();
      expect(service.compacts, 1);
      await runtime.runHarnessCompact();
      expect(service.compacts, 2);
    });

    test('dispose 清掉压缩所有权', () async {
      service.compactGate = Completer<void>();
      final compact = runtime.runHarnessCompact();
      await Future<void>.delayed(Duration.zero);
      expect(runtime.isCompacting, isTrue);
      runtime.dispose();
      disposed = true;
      // dispose 后不再读取实例状态，只确认不抛异常。
      service.compactGate!.complete();
      await compact;
    });
  });
}
