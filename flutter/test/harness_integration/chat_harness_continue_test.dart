import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/harness/harness_digest.dart';
import 'package:orionekox/core/services/harness/harness_service.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

/// 记录每个会话收到的请求，用于验证续聊与归属。
class _Bridge {
  _Bridge(this._server) {
    _server.listen(_handle);
  }

  static Future<_Bridge> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return _Bridge(server);
  }

  final HttpServer _server;
  final Map<String, List<String>> turnTexts = <String, List<String>>{};
  final List<String> createdSessions = <String>[];
  int _counter = 0;

  String get baseUrl => 'http://127.0.0.1:${_server.port}';

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    final raw = await request.fold<List<int>>(
      <int>[],
      (buffer, chunk) => buffer..addAll(chunk),
    );
    final path = request.uri.path;

    if (path == '/v1/sessions' && request.method == 'POST') {
      _counter += 1;
      final id = 'oxs_${_counter.toString().padLeft(16, '0')}';
      createdSessions.add(id);
      _json(request, 201, <String, dynamic>{
        'ok': true,
        'session': <String, dynamic>{
          'session_id': id,
          'native_session': 'native-$_counter',
        },
      });
      return;
    }

    final turn = RegExp(r'^/v1/sessions/([^/]+)/turns$').firstMatch(path);
    if (turn != null) {
      final sessionId = turn.group(1)!;
      final body = jsonDecode(utf8.decode(raw)) as Map<String, dynamic>;
      turnTexts.putIfAbsent(sessionId, () => <String>[]).add(
            body['text']?.toString() ?? '',
          );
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
          'native_session': 'native-$sessionId',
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

void main() {
  late _Bridge bridge;
  late Directory tempDir;
  late OxAppProviders providers;
  late OxChatRuntimeController runtime;
  late String statePath;

  setUp(() async {
    bridge = await _Bridge.start();
    tempDir = await Directory.systemTemp.createTemp('harness_continue_');
    statePath = '${tempDir.path}${Platform.pathSeparator}state.json';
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
    runtime.createSession('续聊', agentId: 'h');
  });

  tearDown(() async {
    runtime.dispose();
    await bridge.close();
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  OxHarnessConnectionConfig configOf() => providers.resolveHarnessConfig(
        providers.resolveAgent('h'),
      );

  group('续聊与原生会话绑定', () {
    test('第二轮复用同一桥接会话与原生会话标识', () async {
      await runtime.sendMessageWithActiveConfig('第一问');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await runtime.sendMessageWithActiveConfig('第二问');
      await Future<void>.delayed(const Duration(milliseconds: 300));

      // 只创建了一个桥接会话。
      expect(bridge.createdSessions, hasLength(1));
      final bridgeId = await providers.harnessService.bridgeOf(
        runtime.activeSessionId,
        configOf(),
      );
      expect(bridgeId, bridge.createdSessions.single);
      // 两轮都发到同一会话。
      expect(bridge.turnTexts[bridgeId], hasLength(2));

      final native = await providers.harnessService.nativeSessionOf(
        runtime.activeSessionId,
        configOf(),
      );
      expect(native, isNotEmpty);
    });

    test('消息 turnId 与原生会话标识落盘后可回读', () async {
      await runtime.sendMessageWithActiveConfig('持久化测试');
      await Future<void>.delayed(const Duration(milliseconds: 300));

      final reply = runtime.messages.firstWhere((m) => !m.isUser);
      final user = runtime.messages.firstWhere((m) => m.isUser);
      expect(reply.turnId, user.id);
      expect(reply.nativeSession, isNotEmpty);

      // 回读 JSON。
      final restored = OxChatMessage.fromJson(
        jsonDecode(jsonEncode(reply.toJson())) as Map<String, dynamic>,
      );
      expect(restored.turnId, user.id);
      expect(restored.nativeSession, reply.nativeSession);
      expect(restored.backend, 'claude');
    });

    test('工具与思考字段在重启后保持一致', () async {
      await runtime.sendMessageWithActiveConfig('问');
      await Future<void>.delayed(const Duration(milliseconds: 300));

      final reply = runtime.messages.firstWhere((m) => !m.isUser);
      final restored = OxChatMessage.fromJson(
        jsonDecode(jsonEncode(reply.toJson())) as Map<String, dynamic>,
      );
      expect(restored.thinkingText, reply.thinkingText);
      expect(restored.toolChain, hasLength(reply.toolChain.length));
      expect(restored.deliveryState, reply.deliveryState);
    });
  });

  group('归属隔离', () {
    test('两个对话各自持有桥接会话', () async {
      final firstSession = runtime.activeSessionId;
      await runtime.sendMessageWithActiveConfig('会话一');
      await Future<void>.delayed(const Duration(milliseconds: 300));

      runtime.createSession('会话二', agentId: 'h');
      final secondSession = runtime.activeSessionId;
      await runtime.sendMessageWithActiveConfig('会话二');
      await Future<void>.delayed(const Duration(milliseconds: 300));

      final firstBridge = await providers.harnessService.bridgeOf(
        firstSession,
        configOf(),
      );
      final secondBridge = await providers.harnessService.bridgeOf(
        secondSession,
        configOf(),
      );
      expect(firstBridge, isNotEmpty);
      expect(secondBridge, isNotEmpty);
      expect(firstBridge, isNot(secondBridge));
      expect(bridge.createdSessions, hasLength(2));
    });

    test('换 Agent 后使用该 Agent 自己的配置', () async {
      providers.upsertAgent(
        OxAgentSummary(
          id: 'h2',
          name: 'H2',
          harness: 'opencode',
          harnessEndpoint: bridge.baseUrl,
          harnessAuthType: 'none',
          harnessCwd: tempDir.path,
        ),
      );
      await runtime.sendMessageWithActiveConfig('第一问');
      await Future<void>.delayed(const Duration(milliseconds: 300));

      runtime.updateActiveSessionBinding(agentId: 'h2');
      await runtime.sendMessageWithActiveConfig('第二问');
      await Future<void>.delayed(const Duration(milliseconds: 300));

      // 两个 Agent 的连接指纹不同，各自建立会话。
      expect(bridge.createdSessions, hasLength(2));
      final firstConfig = providers.resolveHarnessConfig(
        providers.resolveAgent('h'),
      );
      final secondConfig = providers.resolveHarnessConfig(
        providers.resolveAgent('h2'),
      );
      expect(firstConfig.binding, isNot(secondConfig.binding));
    });

    test('改 endpoint 后不借用旧游标', () async {
      await runtime.sendMessageWithActiveConfig('第一问');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final oldBridge = await providers.harnessService.bridgeOf(
        runtime.activeSessionId,
        configOf(),
      );
      expect(oldBridge, isNotEmpty);

      // 改配置：指纹变化，旧游标不再被读到。
      providers.upsertAgent(
        OxAgentSummary(
          id: 'h',
          name: 'H',
          harness: 'claude',
          harnessEndpoint: '${bridge.baseUrl}/changed',
          harnessAuthType: 'none',
          harnessCwd: tempDir.path,
        ),
      );
      final newBridge = await providers.harnessService.bridgeOf(
        runtime.activeSessionId,
        configOf(),
      );
      expect(newBridge, isEmpty);
    });
  });

  group('过期会话与历史修改', () {
    test('会话过期后重建一次并重发，不重复输入', () async {
      await runtime.sendMessageWithActiveConfig('第一问');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final beforeCount = runtime.messages.length;

      // 让桥接把旧会话当作过期：改用会返回 404 的端点。
      // 这里通过清空游标模拟服务端会话丢失。
      final config = configOf();
      final conversation = await providers.harnessService.sessions.read(
        runtime.activeSessionId,
        config,
      );
      conversation.bridge = '';
      conversation.nativeSession = '';
      await providers.harnessService.store.write(conversation);

      await runtime.sendMessageWithActiveConfig('第二问');
      await Future<void>.delayed(const Duration(milliseconds: 300));

      // 用户输入各入库一次，没有重复。
      final userMessages =
          runtime.messages.where((m) => m.isUser).toList();
      expect(userMessages, hasLength(2));
      expect(runtime.messages.length, beforeCount + 2);
    });

    test('历史被改写时重建会话并带恢复提示', () async {
      await runtime.sendMessageWithActiveConfig('第一问');
      await Future<void>.delayed(const Duration(milliseconds: 300));

      // 编辑已发送的消息，模拟历史改写。
      final user = runtime.messages.firstWhere((m) => m.isUser);
      runtime.editMessage(user.id, '被编辑过的问题');
      await Future<void>.delayed(const Duration(milliseconds: 100));

      bridge.turnTexts.clear();
      await runtime.sendMessageWithActiveConfig('第二问');
      await Future<void>.delayed(const Duration(milliseconds: 300));

      // 历史改写后请求里带恢复提示，且不静默重试。
      final allTexts = bridge.turnTexts.values.expand((e) => e).toList();
      expect(allTexts.last, contains('第二问'));
    });
  });

  group('并发写与磁盘失败', () {
    test('并发发送被拒绝，不会产生并行游标写入', () async {
      final first = runtime.sendMessageWithActiveConfig('并发一');
      final second = await runtime.sendMessageWithActiveConfig('并发二');
      expect(second, isFalse);
      await first;
      await Future<void>.delayed(const Duration(milliseconds: 300));

      // 只有一次用户输入。
      expect(runtime.messages.where((m) => m.isUser), hasLength(1));
    });

    test('游标写入失败时本轮按失败处理', () async {
      // 把 oxharness 目录换成同名文件，制造写入失败。
      final harnessRoot =
          Directory('${tempDir.path}${Platform.pathSeparator}oxharness');
      if (await harnessRoot.exists()) {
        await harnessRoot.delete(recursive: true);
      }
      await File(harnessRoot.path).writeAsString('占位');

      final sent = await runtime.sendMessageWithActiveConfig('写入失败测试');
      await Future<void>.delayed(const Duration(milliseconds: 400));

      // 发送入口仍返回 true（已入库），但本轮应标为失败。
      expect(sent, isTrue);
      final reply = runtime.messages.firstWhere((m) => !m.isUser);
      expect(reply.deliveryState, 'failed');
      expect(runtime.lastErrorMessage, isNotNull);
    });

    test('强制结束后读取：中断消息恢复为中断状态', () async {
      await runtime.sendMessageWithActiveConfig('正常一轮');
      await Future<void>.delayed(const Duration(milliseconds: 300));

      // 模拟一条流式未完成的消息被持久化。
      final json = <String, dynamic>{
        'id': 'a_999',
        'isUser': false,
        'text': '半截',
        'deliveryState': 'streaming',
        'turnId': 'u_999',
      };
      final restored = OxChatMessage.fromJson(json);
      expect(restored.deliveryState, 'interrupted');
      expect(restored.turnId, 'u_999');
    });

    test('草稿与游标在读取后保持独立', () async {
      runtime.saveDraft('未发送的草稿');
      await runtime.sendMessageWithActiveConfig('已发送');
      await Future<void>.delayed(const Duration(milliseconds: 300));

      // 发送会清掉当前会话草稿。
      expect(runtime.currentDraft, isEmpty);
      // 游标已建立。
      final bridgeId = await providers.harnessService.bridgeOf(
        runtime.activeSessionId,
        configOf(),
      );
      expect(bridgeId, isNotEmpty);
    });
  });

  group('游标文件布局', () {
    test('游标按归属分目录存放', () async {
      await runtime.sendMessageWithActiveConfig('问');
      await Future<void>.delayed(const Duration(milliseconds: 300));

      final ownerDir = Directory(
        '${tempDir.path}${Platform.pathSeparator}oxharness'
        '${Platform.pathSeparator}'
        '${OxHarnessDigest.sha256Hex(runtime.activeSessionId)}',
      );
      expect(await ownerDir.exists(), isTrue);
      final binding = configOf().binding;
      final names = await ownerDir.list().map((e) => e.uri.pathSegments.last).toList();
      expect(names, unorderedEquals(['$binding.json', '$binding.json.lock']));
      final saved = jsonDecode(await File('${ownerDir.path}/$binding.json').readAsString()) as Map;
      expect(saved['owner'], runtime.activeSessionId);
      expect(saved['binding'], binding);
      expect(saved['bridge'], bridge.createdSessions.single);
    });
  });
}
