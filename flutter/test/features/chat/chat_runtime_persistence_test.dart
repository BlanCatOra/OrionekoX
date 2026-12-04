import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

Future<void> waitForChatState(
  OxChatRuntimeController chat,
  bool Function() predicate,
) async {
  if (predicate()) return;
  final reached = Completer<void>();
  void onChange() {
    if (predicate() && !reached.isCompleted) reached.complete();
  }
  chat.addListener(onChange);
  try {
    await reached.future.timeout(const Duration(seconds: 5));
  } finally {
    chat.removeListener(onChange);
  }
}

void main() {
  group('聊天持久化、草稿隔离与实时流式并发回归测试', () {
    late Directory tempDir;
    late String stateFilePath;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('ox_chat_runtime_test_');
      stateFilePath = '${tempDir.path}${Platform.pathSeparator}state.json';
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('未配置远程 API Key 时发送被拦截且保留草稿不丢失', () async {
      final persistence = OxPersistenceService(filePath: stateFilePath);
      final providers = OxAppProviders(persistence: persistence);
      final chat = OxChatRuntimeController(
        appProviders: providers,
        persistence: persistence,
        seedInitialDemo: false,
      );

      chat.saveDraft('待发送的重要问题草稿');
      chat.flushDraftNow();

      final sent = await chat.sendMessageWithActiveConfig('待发送的重要问题草稿');
      expect(sent, isFalse);
      expect(chat.lastErrorMessage, isNotNull);
      expect(chat.currentDraft, equals('待发送的重要问题草稿'));

      chat.dispose();
      providers.dispose();
    });

    test('草稿按会话隔离、长草稿保留且跨重启完整恢复', () async {
      final persistence1 = OxPersistenceService(filePath: stateFilePath);
      final providers1 = OxAppProviders(persistence: persistence1);
      providers1.upsertProvider(const OxProviderConfig(
        id: 'draft-test', name: 'Draft fixture', endpoint: 'http://localhost/v1',
        models: ['draft-model'], selectedModel: 'draft-model', authType: 'none',
      ));
      providers1.upsertAgent(const OxAgentSummary(
        id: 'architect', name: '架构助手', providerId: 'draft-test',
      ));
      final chat1 = OxChatRuntimeController(
        appProviders: providers1,
        persistence: persistence1,
        seedInitialDemo: false,
      );

      final sessionAId = chat1.activeSessionId;
      final overLongDraft = 'A' * 8500;
      chat1.saveDraft(overLongDraft);
      chat1.flushDraftNow();

      chat1.createSession('会话 B', agentId: 'architect', modelOverride: 'draft-model');
      final sessionBId = chat1.activeSessionId;
      expect(chat1.currentDraft, isEmpty);
      chat1.saveDraft('会话 B 草稿');
      chat1.flushDraftNow();

      chat1.dispose();
      providers1.dispose();

      final persistence2 = OxPersistenceService(filePath: stateFilePath);
      final providers2 = OxAppProviders(persistence: persistence2)..restoreFromDisk();
      final chat2 = OxChatRuntimeController(
        appProviders: providers2,
        persistence: persistence2,
        seedInitialDemo: false,
      );

      expect(chat2.activeSessionId, equals(sessionBId));
      expect(chat2.currentDraft, equals('会话 B 草稿'));
      expect(chat2.activeEffectiveModel, equals('draft-model'));

      chat2.switchSession(sessionAId);
      expect(chat2.currentDraft.length, equals(8500));
      expect(chat2.currentDraft, equals(overLongDraft));
      expect(providers2.currentAgentId, equals('ox'));

      chat2.dispose();
      providers2.dispose();
    });

    test('真实 HTTP 流式取消后立即发起新请求，旧连接异常退出不触发旧 onError 也不覆盖新请求状态', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() async => server.close(force: true));

      final firstReqStarted = Completer<void>();
      final secondReqRelease = Completer<void>();
      var reqIndex = 0;

      server.listen((HttpRequest req) async {
        await req.drain<void>();
        reqIndex += 1;
        final idx = reqIndex;
        req.response.bufferOutput = false;
        req.response.headers.contentType =
            ContentType('text', 'event-stream', charset: 'utf-8');
        if (idx == 1) {
          req.response.write('data: {"choices":[{"delta":{"content":"首轮部分内容"}}]}\n\n');
          await req.response.flush();
          if (!firstReqStarted.isCompleted) firstReqStarted.complete();
        } else {
          req.response.write('data: {"choices":[{"delta":{"content":"第二轮正常回复"}}]}\n\n');
          await req.response.flush();
          await secondReqRelease.future;
          req.response.write('data: [DONE]\n\n');
          await req.response.close();
        }
      });

      final persistence = OxPersistenceService(filePath: stateFilePath);
      final providers = OxAppProviders(persistence: persistence);
      providers.upsertProvider(
        OxProviderConfig(
          id: 'local_mock',
          name: '本地测试端点',
          endpoint: 'http://127.0.0.1:${server.port}/v1',
          models: const <String>['test-model-1'],
          selectedModel: 'test-model-1',
          isCustom: true,
        ),
      );
      providers.upsertAgent(
        const OxAgentSummary(
          id: 'agent_sse',
          name: 'SSE 测试助手',
          providerId: 'local_mock',
          model: 'test-model-1',
        ),
      );

      final chat = OxChatRuntimeController(
        appProviders: providers,
        persistence: persistence,
        seedInitialDemo: false,
      );
      chat.updateActiveSessionBinding(agentId: 'agent_sse');

      final req1Future = chat.sendMessageWithActiveConfig('首轮请求');
      await firstReqStarted.future;
      await waitForChatState(chat, () => chat.messages.last.text == '首轮部分内容');
      expect(chat.messages.last.text, equals('首轮部分内容'));

      chat.stopStream();
      expect(chat.messages.last.deliveryState, equals('interrupted'));

      final req2Future = chat.sendMessageWithActiveConfig('第二轮请求');
      await req1Future;
      await Future<void>.delayed(const Duration(milliseconds: 40));

      expect(chat.messages[1].deliveryState, equals('interrupted'));
      expect(chat.lastErrorMessage, isNull);
      expect(chat.phase, equals(OxStreamPhase.streaming));

      secondReqRelease.complete();
      final ok2 = await req2Future;
      expect(ok2, isTrue);
      expect(chat.phase, equals(OxStreamPhase.idle));
      expect(chat.lastErrorMessage, isNull);
      expect(chat.messages.last.text, equals('第二轮正常回复'));
      expect(chat.messages.last.deliveryState, equals('sent'));

      chat.dispose();
      providers.dispose();
    });

    test('长输出期间切会话编辑新草稿、停止与发起新请求后旧 onDone 回调不串台不覆盖状态', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() async => server.close(force: true));

      final req1SecondChunkGate = Completer<void>();
      final req2FinishGate = Completer<void>();
      var requestCount = 0;

      server.listen((HttpRequest req) async {
        await req.drain<void>();
        requestCount += 1;
        final currentReq = requestCount;
        req.response.bufferOutput = false;
        req.response.headers.contentType =
            ContentType('text', 'event-stream', charset: 'utf-8');
        if (currentReq == 1) {
          req.response.write('data: {"choices":[{"delta":{"content":"旧会话第一段"}}]}\n\n');
          await req.response.flush();
          await req1SecondChunkGate.future;
          req.response.write('data: {"choices":[{"delta":{"content":"旧会话第二段"}}]}\n\n');
          req.response.write('data: [DONE]\n\n');
          await req.response.close();
        } else {
          req.response.write('data: {"choices":[{"delta":{"content":"新会话回复"}}]}\n\n');
          await req.response.flush();
          await req2FinishGate.future;
          req.response.write('data: [DONE]\n\n');
          await req.response.close();
        }
      });

      final persistence = OxPersistenceService(filePath: stateFilePath);
      final providers = OxAppProviders(persistence: persistence);
      providers.upsertProvider(
        OxProviderConfig(
          id: 'local_mock',
          name: '本地测试端点',
          endpoint: 'http://127.0.0.1:${server.port}/v1',
          models: const <String>['test-model-1'],
          selectedModel: 'test-model-1',
          isCustom: true,
        ),
      );
      providers.upsertAgent(
        const OxAgentSummary(
          id: 'agent_sse',
          name: 'SSE 测试助手',
          providerId: 'local_mock',
          model: 'test-model-1',
        ),
      );

      final chat = OxChatRuntimeController(
        appProviders: providers,
        persistence: persistence,
        seedInitialDemo: false,
      );
      final sessionAId = chat.activeSessionId;
      chat.updateActiveSessionBinding(agentId: 'agent_sse');

      final req1Future = chat.sendMessageWithActiveConfig('会话 A 长输出问题');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(chat.phase, equals(OxStreamPhase.streaming));

      chat.createSession('会话 B', agentId: 'agent_sse');
      final sessionBId = chat.activeSessionId;
      expect(sessionBId, isNot(equals(sessionAId)));
      chat.saveDraft('会话 B 新草稿内容');

      req1SecondChunkGate.complete();
      final ok1 = await req1Future;
      expect(ok1, isTrue);
      expect(chat.currentDraft, equals('会话 B 新草稿内容'));
      expect(chat.messages, isEmpty);

      final req2Future = chat.sendMessageWithActiveConfig('会话 B 新问题');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(chat.phase, equals(OxStreamPhase.streaming));
      chat.stopStream();
      expect(chat.phase, equals(OxStreamPhase.idle));
      chat.saveDraft('停止后重新输入的新草稿');
      req2FinishGate.complete();
      await req2Future;

      expect(chat.currentDraft, equals('停止后重新输入的新草稿'));
      expect(chat.phase, equals(OxStreamPhase.idle));
      expect(chat.messages.last.deliveryState, equals('interrupted'));

      chat.switchSession(sessionAId);
      expect(chat.messages.length, equals(2));
      expect(chat.messages.last.text, equals('旧会话第一段旧会话第二段'));
      expect(chat.messages.last.deliveryState, equals('sent'));

      chat.dispose();
      providers.dispose();
    });
  });
}
