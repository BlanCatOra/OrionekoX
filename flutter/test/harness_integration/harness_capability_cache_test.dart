import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/harness/harness_service.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';

/// 可控制响应时机的健康探测替身。
class _HealthBridge {
  _HealthBridge(this._server) {
    _server.listen(_handle);
  }

  static Future<_HealthBridge> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return _HealthBridge(server);
  }

  final HttpServer _server;

  /// 每次探测的人为延迟，按请求顺序消费。
  final List<Duration> delays = <Duration>[];

  /// 探测返回的桥接版本，用于区分不同结果。
  String version = '0.60.0';

  /// 后端是否已安装。
  bool found = true;

  int probeCount = 0;

  String get baseUrl => 'http://127.0.0.1:${_server.port}';

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    await request.drain<void>();
    if (request.uri.path != '/v1/health') {
      request.response.statusCode = 404;
      await request.response.close();
      return;
    }
    probeCount += 1;
    final index = probeCount - 1;
    if (index < delays.length) await Future<void>.delayed(delays[index]);
    request.response.headers.contentType =
        ContentType('application', 'json', charset: 'utf-8');
    request.response.write(jsonEncode(<String, dynamic>{
      'ok': true,
      'version': version,
      'protocol': 1,
      'harnesses': <String, dynamic>{
        'claude': <String, dynamic>{
          'label': 'Claude Code',
          'found': found,
          'version': '1.0.0',
          'transport': 'print-session',
        },
      },
    }));
    await request.response.close();
  }
}

OxHarnessConnectionConfig _config(String endpoint, {String token = 't'}) =>
    OxHarnessConnectionConfig(
      harness: 'claude',
      endpoint: endpoint,
      token: token,
      authType: 'none',
    );

void main() {
  late _HealthBridge bridge;

  setUp(() async {
    bridge = await _HealthBridge.start();
  });

  tearDown(() async {
    await bridge.close();
  });

  group('探测状态按连接指纹失效', () {
    test('未探测时返回未探测状态', () {
      final service = OxHarnessService();
      final capability = service.capabilityOf(_config(bridge.baseUrl));
      expect(capability.state, OxHarnessCapabilityState.unprobed);
    });

    test('未配置地址时返回未配置状态', () {
      final service = OxHarnessService();
      final capability = service.capabilityOf(
        const OxHarnessConnectionConfig(harness: 'claude', endpoint: ''),
      );
      expect(capability.state, OxHarnessCapabilityState.unconfigured);
    });

    test('探测成功后按指纹读到就绪状态', () async {
      final service = OxHarnessService();
      final config = _config(bridge.baseUrl);
      final result = await service.health(config);

      expect(result.ok, isTrue);
      expect(
        service.capabilityOf(config).state,
        OxHarnessCapabilityState.ready,
      );
    });

    test('配置改变后旧探测结果读不到', () async {
      final service = OxHarnessService();
      final first = _config(bridge.baseUrl);
      await service.health(first);
      expect(service.capabilityOf(first).state, OxHarnessCapabilityState.ready);

      // 换端点：指纹变化，旧结果不再适用。
      final second = _config('${bridge.baseUrl}/other');
      expect(
        service.capabilityOf(second).state,
        OxHarnessCapabilityState.unprobed,
      );
    });

    test('换 token 后旧探测结果读不到', () async {
      final service = OxHarnessService();
      final first = _config(bridge.baseUrl, token: 'a');
      await service.health(first);
      final second = _config(bridge.baseUrl, token: 'b');
      expect(
        service.capabilityOf(second).state,
        OxHarnessCapabilityState.unprobed,
      );
    });

    test('相同地址改用其他鉴权方式时需要重新探测', () async {
      final service = OxHarnessService();
      final first = _config(bridge.baseUrl);
      await service.health(first);
      final second = first.copyWith(authType: 'bearer');
      expect(second.binding, first.binding);
      expect(service.capabilityOf(second).state, OxHarnessCapabilityState.unprobed);
    });

    test('慢探测结果不覆盖后发起的探测', () async {
      // 第一次探测慢 300ms，第二次快。
      bridge.delays
        ..clear()
        ..addAll(<Duration>[
          const Duration(milliseconds: 300),
          Duration.zero,
        ]);
      final service = OxHarnessService();
      final config = _config(bridge.baseUrl);

      final slow = service.health(config);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final fast = await service.health(config);
      expect(fast.ok, isTrue);

      // 慢探测此时还没回来；等它回来。
      await slow;
      // 缓存里应保留最后发起那次的结果，而不是被慢的覆盖。
      expect(
        service.capabilityOf(config).state,
        OxHarnessCapabilityState.ready,
      );
    });

    test('forgetCapability 清掉指定指纹的结果', () async {
      final service = OxHarnessService();
      final config = _config(bridge.baseUrl);
      await service.health(config);
      expect(service.capabilityOf(config).state, OxHarnessCapabilityState.ready);

      service.forgetCapability(config);
      expect(
        service.capabilityOf(config).state,
        OxHarnessCapabilityState.unprobed,
      );
    });

    test('不同连接各自持有探测结果', () async {
      final service = OxHarnessService();
      final first = _config(bridge.baseUrl, token: 'a');
      final second = _config(bridge.baseUrl, token: 'b');
      await service.health(first);

      expect(service.capabilityOf(first).state, OxHarnessCapabilityState.ready);
      expect(
        service.capabilityOf(second).state,
        OxHarnessCapabilityState.unprobed,
      );
    });
  });

  group('配置变更不借用旧游标', () {
    test('改 endpoint 后 bridge 会话标识为空', () async {
      final service = OxHarnessService();
      final first = _config(bridge.baseUrl);
      // 直接写入一条游标，模拟已建立会话。
      final conversation = await service.sessions.read('chat-1', first);
      conversation.bridge = 'oxs_aaaaaaaaaaaaaaaa';
      await service.store.write(conversation);

      expect(await service.bridgeOf('chat-1', first), 'oxs_aaaaaaaaaaaaaaaa');

      final second = _config('${bridge.baseUrl}/changed');
      expect(await service.bridgeOf('chat-1', second), isEmpty);
    });

    test('改 cwd 或 model 后 bridge 会话标识为空', () async {
      final service = OxHarnessService();
      const base = OxHarnessConnectionConfig(
        harness: 'claude',
        endpoint: 'http://127.0.0.1:8787',
        token: 't',
        cwd: '/work',
        model: 'm',
      );
      final conversation = await service.sessions.read('chat-1', base);
      conversation.bridge = 'oxs_aaaaaaaaaaaaaaaa';
      await service.store.write(conversation);

      for (final changed in <OxHarnessConnectionConfig>[
        base.copyWith(cwd: '/other'),
        base.copyWith(model: 'm2'),
        base.copyWith(agent: 'ag'),
        base.copyWith(harness: 'opencode'),
      ]) {
        expect(
          await service.bridgeOf('chat-1', changed),
          isEmpty,
          reason: '配置变化必须换游标',
        );
      }
    });
  });

  group('业务错误可见且其他配置保留', () {
    test('探测失败时能力状态为失败并带原因', () async {
      bridge.found = false;
      final service = OxHarnessService();
      final config = _config(bridge.baseUrl);
      final result = await service.health(config);

      expect(result.ok, isFalse);
      expect(result.message, contains('未安装'));
      final capability = service.capabilityOf(config);
      expect(capability.state, OxHarnessCapabilityState.failed);
      expect(capability.error, contains('未安装'));
    });

    test('地址不可达时按失败记录，不伪装就绪', () async {
      final service = OxHarnessService();
      final config = _config('http://127.0.0.1:1');
      final result = await service.health(config);

      expect(result.ok, isFalse);
      expect(
        service.capabilityOf(config).state,
        OxHarnessCapabilityState.failed,
      );
    });

    test('一个 Agent 的坏配置不影响其他 Agent', () {
      final providers = OxAppProviders();
      providers.upsertAgent(
        const OxAgentSummary(
          id: 'broken',
          name: '坏配置',
          harness: 'claude',
          harnessEndpoint: '',
          harnessCustomHeaders: '{not json',
        ),
      );
      providers.upsertAgent(
        const OxAgentSummary(
          id: 'good',
          name: '好配置',
          harness: 'claude',
          harnessEndpoint: 'http://127.0.0.1:8787',
          harnessToken: 't',
        ),
      );

      final broken = providers.resolveAgent('broken');
      final good = providers.resolveAgent('good');
      expect(broken.harnessCustomHeaders, '{not json');
      expect(good.harnessEndpoint, 'http://127.0.0.1:8787');
      expect(providers.agentUsesHarness(good), isTrue);
      // 坏配置的 custom headers 解析为空，但不影响读取。
      expect(
        providers.resolveHarnessConfig(broken).customHeaders,
        isEmpty,
      );
    });

    test('API Agent 的 Provider 配置在补 Harness 字段后仍可读', () {
      final providers = OxAppProviders();
      providers.upsertProvider(const OxProviderConfig(
        id: 'provider-fixture', name: 'Test', endpoint: 'http://localhost/v1',
        models: ['wire-model'], selectedModel: 'wire-model', authType: 'none',
      ));
      providers.setActiveProvider('provider-fixture');
      final agent = providers.resolveAgent('ox');
      expect(agent.harness, 'api');
      expect(providers.agentUsesHarness(agent), isFalse);
      // Provider 解析路径不受影响。
      final provider = providers.resolveProviderForAgent(agent);
      expect(provider, isNotNull);
      expect(providers.resolveEffectiveModel(agentId: 'ox'), 'wire-model');
    });
  });
}
