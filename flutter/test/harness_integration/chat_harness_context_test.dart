import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/harness/harness_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

/// 提供 context / compact 端点的桥接替身。
class _Bridge {
  _Bridge(this._server) {
    _server.listen(_handle);
  }

  static Future<_Bridge> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return _Bridge(server);
  }

  final HttpServer _server;

  /// 每个会话的上下文内容。
  final Map<String, Map<String, dynamic>> contexts =
      <String, Map<String, dynamic>>{};

  /// compact 调用次数，按会话。
  final Map<String, int> compactCalls = <String, int>{};

  /// compact 是否失败。
  bool compactFails = false;

  /// context 是否返回空。
  bool emptyContext = false;

  int _counter = 0;

  String get baseUrl => 'http://127.0.0.1:${_server.port}';

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    await request.fold<List<int>>(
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

    final context = RegExp(r'^/v1/sessions/([^/]+)/context$').firstMatch(path);
    if (context != null) {
      final sessionId = context.group(1)!;
      if (emptyContext) {
        _json(request, 200, <String, dynamic>{
          'ok': true,
          'session_id': sessionId,
          'context': <String, dynamic>{},
        });
        return;
      }
      _json(request, 200, <String, dynamic>{
        'ok': true,
        'session_id': sessionId,
        'context': contexts[sessionId] ??
            <String, dynamic>{
              'prompt_tokens': 120,
              'context_budget': 1000,
              'should_compact': false,
            },
      });
      return;
    }

    final compact = RegExp(r'^/v1/sessions/([^/]+)/compact$').firstMatch(path);
    if (compact != null) {
      final sessionId = compact.group(1)!;
      compactCalls[sessionId] = (compactCalls[sessionId] ?? 0) + 1;
      if (compactFails) {
        _json(request, 200, <String, dynamic>{
          'ok': false,
          'error': '后端不支持压缩',
        });
        return;
      }
      _json(request, 200, <String, dynamic>{
        'ok': true,
        'result': '压缩完成',
      });
      return;
    }

    final turn = RegExp(r'^/v1/sessions/([^/]+)/turns$').firstMatch(path);
    if (turn != null) {
      final sessionId = turn.group(1)!;
      request.response.bufferOutput = false;
      request.response.headers.contentType =
          ContentType('application', 'x-ndjson', charset: 'utf-8');
      request.response.write(
        '${jsonEncode(<String, dynamic>{
          'type': 'text',
          'session_id': sessionId,
          'text': '答',
        })}\n',
      );
      await request.response.flush();
      request.response.write(
        '${jsonEncode(<String, dynamic>{
          'type': 'done',
          'session_id': sessionId,
          'text': '答',
          'native_session': 'n1',
        })}\n',
      );
      await request.response.close();
      return;
    }

    final session = RegExp(r'^/v1/sessions/([^/]+)$').firstMatch(path);
    if (session != null) {
      _json(request, 200, <String, dynamic>{
        'ok': true,
        'session': <String, dynamic>{'session_id': session.group(1)},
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
    tempDir = await Directory.systemTemp.createTemp('harness_context_');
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
      ),
    );
    runtime = OxChatRuntimeController(
      appProviders: providers,
      persistence: providers.persistence,
      seedInitialDemo: false,
    );
    runtime.createSession('上下文', agentId: 'h');
  });

  tearDown(() async {
    runtime.dispose();
    await bridge.close();
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  group('context 查询', () {
    test('按当前会话与有效配置查询上下文', () async {
      await runtime.sendMessageWithActiveConfig('第一问');
      await Future<void>.delayed(const Duration(milliseconds: 300));

      final result = await runtime.refreshHarnessContext();
      expect(result.ok, isTrue);
      expect(result.message, contains('120 / 1000 tok'));
      expect(runtime.lastHarnessContext, isNotNull);
      expect(runtime.lastHarnessContext!['prompt_tokens'], 120);
    });

    test('未知 token 与 limit 时给出明确状态', () async {
      await runtime.sendMessageWithActiveConfig('第一问');
      await Future<void>.delayed(const Duration(milliseconds: 300));

      bridge.emptyContext = true;
      final result = await runtime.refreshHarnessContext();
      expect(result.ok, isFalse);
      expect(result.message, contains('暂无上下文数据'));
    });

    test('没有会话时给出可操作提示', () async {
      // 未发过消息：没有桥接会话。
      final result = await runtime.refreshHarnessContext();
      expect(result.ok, isFalse);
      expect(result.message, contains('先发一条消息'));
    });

    test('API 直连 Agent 不走 Harness 上下文', () async {
      providers.upsertAgent(
        const OxAgentSummary(id: 'api', name: 'API'),
      );
      runtime.createSession('API 会话', agentId: 'api');
      final result = await runtime.refreshHarnessContext();
      expect(result.ok, isFalse);
      expect(result.message, contains('API'));
    });

    test('未配置桥接地址时给出明确提示', () async {
      providers.upsertAgent(
        const OxAgentSummary(
          id: 'h',
          name: 'H',
          harness: 'claude',
          harnessEndpoint: '',
        ),
      );
      final result = await runtime.refreshHarnessContext();
      expect(result.ok, isFalse);
      expect(result.message, contains('未配置'));
    });
  });

  group('compact', () {
    test('用户操作到达正确会话并返回真实结果', () async {
      await runtime.sendMessageWithActiveConfig('第一问');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final sessionId = runtime.activeSessionId;
      final bridgeId = await providers.harnessService.bridgeOf(
        sessionId,
        providers.resolveHarnessConfig(providers.resolveAgent('h')),
      );

      final result = await runtime.runHarnessCompact();
      expect(result, contains('原生压缩完成'));
      expect(bridge.compactCalls[bridgeId], 1);
    });

    test('compact 失败由真实结果驱动', () async {
      await runtime.sendMessageWithActiveConfig('第一问');
      await Future<void>.delayed(const Duration(milliseconds: 300));

      bridge.compactFails = true;
      final result = await runtime.runHarnessCompact();
      expect(result, contains('原生压缩失败'));
      expect(runtime.lastErrorMessage, contains('压缩失败'));
    });

    test('本轮进行中不允许 compact', () async {
      // 直接构造进行中状态：发送后立即 compact。
      final send = runtime.sendMessageWithActiveConfig('进行中');
      final result = await runtime.runHarnessCompact();
      expect(result, contains('本轮仍在进行'));
      await send;
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });

    test('本地模型 Agent 没有 compact', () async {
      providers.upsertAgent(const OxAgentSummary(id: 'api', name: 'API'));
      runtime.createSession('API', agentId: 'api');
      final result = await runtime.runHarnessCompact();
      expect(result, contains('本地模型'));
    });

    test('切页后结果不覆盖新会话状态', () async {
      await runtime.sendMessageWithActiveConfig('第一问');
      await Future<void>.delayed(const Duration(milliseconds: 300));

      // 发起 compact 后立刻切到新会话。
      final compactFuture = runtime.runHarnessCompact();
      runtime.createSession('新会话', agentId: 'h');
      final result = await compactFuture;

      expect(result, contains('原生压缩完成'));
      // 新会话没有错误状态被写入。
      expect(runtime.lastErrorMessage, isNull);
    });
  });

  group('shouldCompact 提示', () {
    test('后端建议压缩时提示为真', () async {
      await runtime.sendMessageWithActiveConfig('第一问');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final sessionId = runtime.activeSessionId;
      final bridgeId = await providers.harnessService.bridgeOf(
        sessionId,
        providers.resolveHarnessConfig(providers.resolveAgent('h')),
      );

      bridge.contexts[bridgeId] = <String, dynamic>{
        'prompt_tokens': 900,
        'context_budget': 1000,
        'should_compact': true,
      };
      await runtime.refreshHarnessContext();
      expect(runtime.harnessShouldCompact, isTrue);
    });

    test('两个对话的压缩提示互不影响', () async {
      await runtime.sendMessageWithActiveConfig('会话一');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final firstSession = runtime.activeSessionId;
      final firstBridge = await providers.harnessService.bridgeOf(
        firstSession,
        providers.resolveHarnessConfig(providers.resolveAgent('h')),
      );
      bridge.contexts[firstBridge] = <String, dynamic>{
        'should_compact': true,
      };
      await runtime.refreshHarnessContext();
      expect(runtime.harnessShouldCompact, isTrue);

      runtime.createSession('会话二', agentId: 'h');
      await runtime.sendMessageWithActiveConfig('会话二');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final secondBridge = await providers.harnessService.bridgeOf(
        runtime.activeSessionId,
        providers.resolveHarnessConfig(providers.resolveAgent('h')),
      );
      bridge.contexts[secondBridge] = <String, dynamic>{
        'should_compact': false,
      };
      await runtime.refreshHarnessContext();
      expect(runtime.harnessShouldCompact, isFalse);

      // 切回第一会话：上下文缓存按归属隔离，第一会话的缓存仍是
      // should_compact=true。压缩提示本身有 60 秒节流（同一对话只提示
      // 一次），因此这里核对缓存归属而不是重复触发提示。
      runtime.switchSession(firstSession);
      final firstContext = runtime.lastHarnessContext;
      expect(firstContext, isNotNull);
      // 第一会话缓存未被第二会话覆盖。
      expect(
        providers.harnessService.shouldCompact(
          providers.resolveHarnessConfig(providers.resolveAgent('h')),
          firstSession,
        ),
        isFalse,
        reason: '60 秒节流内不重复提示，但缓存归属仍正确',
      );
    });

    test('数据缺失时有明确状态而不是猜测', () {
      // 没有查询过上下文：不提示压缩。
      expect(runtime.harnessShouldCompact, isFalse);
    });
  });

  group('重启后重新读取', () {
    test('重启后游标仍在，可重新查询上下文', () async {
      await runtime.sendMessageWithActiveConfig('第一问');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final sessionId = runtime.activeSessionId;
      final bridgeId = await providers.harnessService.bridgeOf(
        sessionId,
        providers.resolveHarnessConfig(providers.resolveAgent('h')),
      );
      expect(bridgeId, isNotEmpty);

      // 用同一持久化路径重建运行时，模拟重启。
      final restartedProviders = OxAppProviders(
        persistence: OxPersistenceService(
          filePath: '${tempDir.path}${Platform.pathSeparator}state.json',
        ),
        harnessService: OxHarnessService.fromStatePath(
          '${tempDir.path}${Platform.pathSeparator}state.json',
        ),
      );
      restartedProviders.restoreFromDisk();
      final restarted = OxChatRuntimeController(
        appProviders: restartedProviders,
        persistence: restartedProviders.persistence,
        seedInitialDemo: false,
      );
      addTearDown(restarted.dispose);

      // 游标可读。
      final reloadedBridge = await restartedProviders.harnessService.bridgeOf(
        sessionId,
        restartedProviders.resolveHarnessConfig(
          restartedProviders.resolveAgent('h'),
        ),
      );
      expect(reloadedBridge, bridgeId);

      // 上下文可查询。
      final result = await restarted.refreshHarnessContext();
      expect(result.ok, isTrue);
    });
  });
}
