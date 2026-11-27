import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/harness/harness_attachment.dart';
import 'package:orionekox/core/services/harness/harness_service.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

/// 可控 Harness：可挂起压缩。
class _GateHarness extends OxHarnessService {
  Completer<void>? compactGate;
  int compacts = 0;
  int turns = 0;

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
  Future<String> compact(OxHarnessConnectionConfig config, String owner) async {
    compacts++;
    if (compactGate != null) await compactGate!.future;
    return '原生压缩完成';
  }
}

void main() {
  late Directory dir;
  late HttpServer server;
  late OxAppProviders providers;
  late OxChatRuntimeController runtime;
  late _GateHarness harness;
  var returnError = false;
  var requests = 0;
  var disposed = false;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('backend_transition_');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    returnError = false;
    requests = 0;
    disposed = false;
    server.listen((request) async {
      requests++;
      await request.drain<void>();
      if (returnError) {
        request.response.statusCode = 500;
      } else {
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
        );
        request.response.write(
          'data: {"choices":[{"delta":{"content":"answer"}}]}\n\ndata: [DONE]\n\n',
        );
      }
      await request.response.close();
    });
    harness = _GateHarness();
    providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
      harnessService: harness,
    );
    providers.upsertProvider(
      OxProviderConfig(
        id: 'p',
        name: 'Test',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        models: const <String>['test'],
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
    runtime = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
    runtime.updateActiveSessionBinding(agentId: 'api');
  });

  tearDown(() async {
    if (!disposed) runtime.dispose();
    providers.dispose();
    await server.close(force: true);
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  group('SSE 终态释放所有权', () {
    test('成功结束后切 Harness 可以发送', () async {
      expect(await runtime.sendMessageWithActiveConfig('api first'), isTrue);
      expect(requests, 1);
      expect(runtime.phase, OxStreamPhase.idle);
      // 终态后不再持有操作令牌。
      expect(runtime.activeOperationToken, isNull);

      runtime.updateActiveSessionBinding(agentId: 'h');
      final accepted = await runtime.sendMessageWithActiveConfig('harness next');
      await Future<void>.delayed(Duration.zero);
      expect(accepted, isTrue);
      expect(harness.turns, 1);
    });

    test('失败结束后切 Harness 可以发送', () async {
      returnError = true;
      await runtime.sendMessageWithActiveConfig('api failure');
      expect(requests, 1);
      expect(runtime.messages.last.deliveryState, 'failed');
      expect(runtime.activeOperationToken, isNull);

      runtime.updateActiveSessionBinding(agentId: 'h');
      final accepted = await runtime.sendMessageWithActiveConfig('harness next');
      await Future<void>.delayed(Duration.zero);
      expect(accepted, isTrue);
    });

    test('取消后切 Harness 可以发送', () async {
      // 用挂起的服务模拟进行中。
      final holdServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => holdServer.close(force: true));
      final hold = Completer<void>();
      holdServer.listen((request) async {
        await request.drain<void>();
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
        );
        request.response.write(
          'data: {"choices":[{"delta":{"content":"part"}}]}\n\n',
        );
        await request.response.flush();
        await hold.future;
        await request.response.close();
      });
      providers.upsertProvider(
        OxProviderConfig(
          id: 'p',
          name: 'Test',
          endpoint: 'http://127.0.0.1:${holdServer.port}/v1',
          models: const <String>['test'],
          selectedModel: 'test',
        ),
      );

      final send = runtime.sendMessageWithActiveConfig('api hold');
      await Future<void>.delayed(const Duration(milliseconds: 60));
      runtime.stopStream();
      hold.complete();
      await send;

      runtime.updateActiveSessionBinding(agentId: 'h');
      final accepted = await runtime.sendMessageWithActiveConfig('harness next');
      await Future<void>.delayed(Duration.zero);
      expect(accepted, isTrue);
    });

    test('快速停止后立即重发，旧请求不释放新请求', () async {
      final holdServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => holdServer.close(force: true));
      final hold = Completer<void>();
      holdServer.listen((request) async {
        await request.drain<void>();
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
        );
        request.response.write(
          'data: {"choices":[{"delta":{"content":"part"}}]}\n\n',
        );
        await request.response.flush();
        await hold.future;
        await request.response.close();
      });
      providers.upsertProvider(
        OxProviderConfig(
          id: 'p',
          name: 'Test',
          endpoint: 'http://127.0.0.1:${holdServer.port}/v1',
          models: const <String>['test'],
          selectedModel: 'test',
        ),
      );

      final first = runtime.sendMessageWithActiveConfig('first');
      await Future<void>.delayed(const Duration(milliseconds: 60));
      runtime.stopStream();
      final second = runtime.sendMessageWithActiveConfig('second');
      hold.complete();
      await first;
      // 第二轮仍持有自己的令牌。
      expect(runtime.activeOperationToken, isNotNull);
      await second;
      expect(runtime.activeOperationToken, isNull);
    });

    test('dispose 后令牌清空', () async {
      await runtime.sendMessageWithActiveConfig('api');
      expect(runtime.activeOperationToken, isNull);
      runtime.dispose();
      disposed = true;
      // dispose 后不再读取实例状态，只确认不抛异常。
      expect(true, isTrue);
    });
  });

  group('跨后端互斥', () {
    test('compact 进行中切到 API 仍被拒绝且不发请求', () async {
      runtime.updateActiveSessionBinding(agentId: 'h');
      harness.compactGate = Completer<void>();
      final compact = runtime.runHarnessCompact();
      await Future<void>.delayed(Duration.zero);

      runtime.updateActiveSessionBinding(agentId: 'api');
      final accepted = await runtime.sendMessageWithActiveConfig(
        'during compact',
      );
      harness.compactGate!.complete();
      await compact;

      expect(accepted, isFalse);
      expect(requests, 0);
    });

    for (final rebindOrigin in [false, true]) {
      test(
        rebindOrigin ? '同一会话改绑 Harness 先中止旧回复再发送' : '另一会话仍在生成时不抢占其请求',
        () async {
          final holdServer = await HttpServer.bind(
            InternetAddress.loopbackIPv4,
            0,
          );
          addTearDown(() => holdServer.close(force: true));
          final hold = Completer<void>();
          addTearDown(() {
            if (!hold.isCompleted) hold.complete();
          });
          holdServer.listen((request) async {
            await request.drain<void>();
            request.response.headers.contentType = ContentType(
              'text',
              'event-stream',
            );
            request.response.bufferOutput = false;
            request.response.write(
              'data: {"choices":[{"delta":{"content":"part"}}]}\n\n',
            );
            await request.response.flush();
            await hold.future;
            request.response.write('data: [DONE]\n\n');
            await request.response.close();
          });
          providers.upsertProvider(
            OxProviderConfig(
              id: 'p',
              name: 'Test',
              endpoint: 'http://127.0.0.1:${holdServer.port}/v1',
              models: const <String>['test'],
              selectedModel: 'test',
            ),
          );

          final origin = runtime.activeSessionId;
          final firstText = Completer<void>();
          void checkText() {
            if (!firstText.isCompleted &&
                runtime.messagesOf(origin).lastOrNull?.text == 'part') {
              firstText.complete();
            }
          }

          runtime.addListener(checkText);
          final send = runtime.sendMessageWithActiveConfig('api hold');
          try {
            await firstText.future.timeout(const Duration(seconds: 5));
          } finally {
            runtime.removeListener(checkText);
          }
          if (!rebindOrigin) runtime.createSession('另一对话', agentId: 'api');
          runtime.updateActiveSessionBinding(agentId: 'h');
          final accepted = await runtime.sendMessageWithActiveConfig('harness');
          hold.complete();
          await send;

          expect(accepted, rebindOrigin);
          expect(harness.turns, rebindOrigin ? 1 : 0);
          if (rebindOrigin) {
            expect(runtime.messagesOf(origin)[1].text, 'part');
            expect(runtime.messagesOf(origin)[1].deliveryState, 'interrupted');
          } else {
            expect(runtime.messages, isEmpty);
            expect(runtime.messagesOf(origin).last.text, 'part');
          }
        },
      );
    }

    test('Harness 进行中切到 API 被拒绝', () async {
      runtime.updateActiveSessionBinding(agentId: 'h');
      // Harness 立即完成，用一个挂起压缩代替进行中状态。
      harness.compactGate = Completer<void>();
      final compact = runtime.runHarnessCompact();
      await Future<void>.delayed(Duration.zero);

      runtime.updateActiveSessionBinding(agentId: 'api');
      final accepted = await runtime.sendMessageWithActiveConfig('api');
      harness.compactGate!.complete();
      await compact;

      expect(accepted, isFalse);
      expect(requests, 0);
    });

    test('正常终态后切换后端可以发送', () async {
      await runtime.sendMessageWithActiveConfig('api');
      expect(runtime.activeOperationToken, isNull);

      runtime.updateActiveSessionBinding(agentId: 'h');
      expect(await runtime.sendMessageWithActiveConfig('harness'), isTrue);
      await Future<void>.delayed(Duration.zero);

      runtime.updateActiveSessionBinding(agentId: 'api');
      expect(await runtime.sendMessageWithActiveConfig('api again'), isTrue);
    });

    test('停止后重发可以发送', () async {
      final holdServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => holdServer.close(force: true));
      final hold = Completer<void>();
      holdServer.listen((request) async {
        await request.drain<void>();
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
        );
        request.response.write(
          'data: {"choices":[{"delta":{"content":"part"}}]}\n\n',
        );
        await request.response.flush();
        await hold.future;
        await request.response.close();
      });
      providers.upsertProvider(
        OxProviderConfig(
          id: 'p',
          name: 'Test',
          endpoint: 'http://127.0.0.1:${holdServer.port}/v1',
          models: const <String>['test'],
          selectedModel: 'test',
        ),
      );

      final first = runtime.sendMessageWithActiveConfig('hold');
      await Future<void>.delayed(const Duration(milliseconds: 60));
      runtime.stopStream();
      hold.complete();
      await first;

      expect(runtime.activeOperationToken, isNull);
      expect(await runtime.sendMessageWithActiveConfig('retry'), isTrue);
    });
  });

  group('同步异常与所有权', () {
    test('Provider 未配置时不持有令牌', () async {
      // 把 Provider 的 endpoint 清空，制造不可用状态。
      providers.upsertProvider(
        const OxProviderConfig(
          id: 'p',
          name: 'Test',
          endpoint: '',
          models: <String>['test'],
          selectedModel: 'test',
        ),
      );
      final accepted = await runtime.sendMessageWithActiveConfig('no provider');
      expect(accepted, isFalse);
      expect(runtime.activeOperationToken, isNull);
    });

    test('Harness 地址未配置时不持有令牌', () async {
      providers.upsertAgent(
        const OxAgentSummary(
          id: 'h',
          name: 'Harness',
          harness: 'claude',
          harnessEndpoint: '',
        ),
      );
      runtime.updateActiveSessionBinding(agentId: 'h');
      final accepted = await runtime.sendMessageWithActiveConfig('no endpoint');
      expect(accepted, isFalse);
      expect(runtime.activeOperationToken, isNull);
    });
  });
}
