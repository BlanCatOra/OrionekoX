import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/harness/harness_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

/// 首装写入的配置能真的发出请求并续聊。
///
/// 用 `test()` 而不是 `testWidgets()`：后者跑在 FakeAsync 里，
/// 真实 HTTP 的 socket 事件不会推进，请求永远到不了服务器。
/// UI 侧「走完引导写入配置」由 `onboarding_to_request_e2e_test.dart` 覆盖。
///
/// 这里验证的是链路后半段：配置 → 建会话 → 发请求 → 收流式结果 → 续聊复用会话。
void main() {
  late _Bridge bridge;
  late Directory tempDir;
  late OxAppProviders providers;

  setUp(() async {
    bridge = await _Bridge.start();
    tempDir = await Directory.systemTemp.createTemp('onboarding_request_');
    providers = OxAppProviders(
      persistence: OxPersistenceService(
        filePath: '${tempDir.path}${Platform.pathSeparator}state.json',
      ),
      harnessService: OxHarnessService.fromStatePath(
        '${tempDir.path}${Platform.pathSeparator}state.json',
      ),
    );
  });

  tearDown(() async {
    providers.dispose();
    await bridge.close();
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  /// 复刻首装 `_complete` 对局域网服务的写入。
  ///
  /// 与 `onboarding_variants_page.dart` 的 `_complete` 保持一致：
  /// harness=generic、endpoint=地址、token=令牌、鉴权按有无令牌定。
  void applyLanOnboarding({String token = ''}) {
    providers.upsertAgent(
      OxAgentSummary(
        id: 'ox',
        name: '首装助手',
        systemPrompt: '保持简洁。',
        harness: 'generic',
        harnessEndpoint: bridge.baseUrl,
        harnessToken: token,
        harnessAuthType: token.trim().isEmpty ? 'none' : 'bearer',
      ),
    );
    providers.completeOnboarding();
  }

  group('首装配置能发出真实请求', () {
    test('配置解析成 isConfigured 的 harness config', () {
      applyLanOnboarding();
      final agent = providers.resolveAgent('ox');
      expect(providers.onboardingCompleted, isTrue);
      expect(providers.agentUsesHarness(agent), isTrue);
      final config = providers.resolveHarnessConfig(agent);
      expect(config.isConfigured, isTrue);
      expect(config.endpoint, bridge.baseUrl);
      expect(config.harness, 'generic');
    });

    test('首轮请求到达桥接并收到流式结果', () async {
      applyLanOnboarding();
      final agent = providers.resolveAgent('ox');
      final runtime = OxChatRuntimeController(
        appProviders: providers,
        persistence: providers.persistence,
        seedInitialDemo: false,
      );
      addTearDown(runtime.dispose);
      runtime.createSession('首装会话', agentId: agent.id);

      final sent = await runtime.sendMessageWithActiveConfig('首装后第一句');
      expect(sent, isTrue, reason: 'lastError=${runtime.lastErrorMessage}');

      for (var i = 0; i < 80; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        if (runtime.messages.length >= 2 &&
            runtime.messages.last.deliveryState == 'sent') {
          break;
        }
      }

      expect(bridge.turnTexts, contains('首装后第一句'));
      expect(runtime.messages, hasLength(2));
      expect(runtime.messages.first.isUser, isTrue);
      expect(runtime.messages.last.isUser, isFalse);
      expect(
        runtime.messages.last.deliveryState,
        'sent',
        reason: 'lastError=${runtime.lastErrorMessage} '
            'text=${runtime.messages.last.text}',
      );
      expect(runtime.messages.last.text, contains('首装后第一句'));
    });

    test('第二轮复用同一桥接会话', () async {
      applyLanOnboarding();
      final agent = providers.resolveAgent('ox');
      final runtime = OxChatRuntimeController(
        appProviders: providers,
        persistence: providers.persistence,
        seedInitialDemo: false,
      );
      addTearDown(runtime.dispose);
      runtime.createSession('续聊会话', agentId: agent.id);

      Future<void> sendAndWait(String text, int rows) async {
        final delivered = Completer<void>();
        void observe() {
          final messages = runtime.messages;
          if (!delivered.isCompleted && messages.length == rows &&
              !messages.last.isUser && messages.last.deliveryState == 'sent') {
            delivered.complete();
          }
        }
        runtime.addListener(observe);
        try {
          expect(await runtime.sendMessageWithActiveConfig(text), isTrue);
          await delivered.future.timeout(const Duration(seconds: 5));
        } finally {
          runtime.removeListener(observe);
        }
      }
      await sendAndWait('第一句', 2);
      await sendAndWait('第二句', 4);

      expect(bridge.turnTexts, containsAll(<String>['第一句', '第二句']));
      // 只建过一次会话：续聊复用，不是每轮新建。
      expect(bridge.sessionIds, hasLength(1));
      expect(runtime.messages, hasLength(4));
    });

    test('带令牌时请求头里有 Authorization', () async {
      applyLanOnboarding(token: 'lan-secret');
      final agent = providers.resolveAgent('ox');
      final runtime = OxChatRuntimeController(
        appProviders: providers,
        persistence: providers.persistence,
        seedInitialDemo: false,
      );
      addTearDown(runtime.dispose);
      runtime.createSession('带令牌', agentId: agent.id);

      await runtime.sendMessageWithActiveConfig('带令牌的请求');
      for (var i = 0; i < 80; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        if (runtime.messages.length >= 2) break;
      }

      expect(bridge.lastAuthHeader, 'Bearer lan-secret');
    });
  });

  group('配置缺失时不发请求', () {
    test('未配置地址时发送被拒绝且不触达桥接', () async {
      providers.upsertAgent(
        const OxAgentSummary(
          id: 'ox',
          name: '无地址',
          harness: 'generic',
          harnessEndpoint: '',
        ),
      );
      final runtime = OxChatRuntimeController(
        appProviders: providers,
        persistence: providers.persistence,
        seedInitialDemo: false,
      );
      addTearDown(runtime.dispose);
      runtime.createSession('空配置', agentId: 'ox');

      final sent = await runtime.sendMessageWithActiveConfig('不该发出');
      expect(sent, isFalse);
      expect(runtime.lastErrorMessage, contains('桥接地址未配置'));
      expect(bridge.turnTexts, isEmpty);
    });
  });
}

/// 按真实桥接路由与 NDJSON 行为应答的本地服务器。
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
  final List<String> sessionIds = <String>[];
  String? lastAuthHeader;
  int _counter = 0;

  String get baseUrl => 'http://127.0.0.1:${_server.port}';

  Future<void> close() async => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    final raw = await request.fold<List<int>>(
      <int>[],
      (b, chunk) => b..addAll(chunk),
    );
    final path = request.uri.path;
    final auth = request.headers.value(HttpHeaders.authorizationHeader);
    if (auth != null) lastAuthHeader = auth;

    if (path == '/v1/sessions' && request.method == 'POST') {
      _counter += 1;
      final id = 'oxs_${_counter.toString().padLeft(16, '0')}';
      sessionIds.add(id);
      await _json(request, 201, <String, dynamic>{
        'ok': true,
        'session': <String, dynamic>{
          'session_id': id,
          'native_session': 'native_$id',
        },
      });
      return;
    }

    final turn = RegExp(r'^/v1/sessions/([^/]+)/turns$').firstMatch(path);
    if (turn != null) {
      final body = jsonDecode(utf8.decode(raw)) as Map<String, dynamic>;
      final text = body['text']?.toString() ?? '';
      turnTexts.add(text);
      // 与真实桥接一致：NDJSON 流，事件类型是 session/text/done。
      request.response.statusCode = 200;
      request.response.bufferOutput = false;
      request.response.headers.contentType =
          ContentType('application', 'x-ndjson', charset: 'utf-8');
      request.response.write(
        '${jsonEncode(<String, dynamic>{
          'type': 'session',
          'session_id': turn.group(1),
          'native_session': 'native-${turn.group(1)}',
        })}\n',
      );
      await request.response.flush();
      request.response.write(
        '${jsonEncode(<String, dynamic>{
          'type': 'text',
          'session_id': turn.group(1),
          'text': '收到：$text',
        })}\n',
      );
      await request.response.flush();
      request.response.write(
        '${jsonEncode(<String, dynamic>{
          'type': 'done',
          'session_id': turn.group(1),
          'text': '收到：$text',
        })}\n',
      );
      await request.response.close();
      return;
    }

    await _json(request, 404, <String, dynamic>{'ok': false});
  }

  Future<void> _json(
    HttpRequest request,
    int code,
    Map<String, dynamic> payload,
  ) async {
    request.response.statusCode = code;
    request.response.headers.contentType = ContentType.json;
    request.response.write(jsonEncode(payload));
    await request.response.close();
  }
}
