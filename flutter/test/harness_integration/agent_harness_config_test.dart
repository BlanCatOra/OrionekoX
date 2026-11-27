import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/harness/harness.dart';

void main() {
  group('Agent 配置序列化', () {
    test('完整字段往返一致', () {
      const agent = OxAgentSummary(
        id: 'a1',
        name: 'Claude 助手',
        providerId: 'p1',
        model: 'gpt-4.1',
        systemPrompt: '你是助手',
        pinned: true,
        harness: 'claude',
        harnessEndpoint: 'http://127.0.0.1:8787',
        harnessToken: 'secret',
        harnessAuthType: 'header',
        harnessHeaderName: 'X-API-Key',
        harnessCustomHeaders: '{"X-Token":"v"}',
        harnessKeyPool: 'k1,k2',
        harnessTransport: 'http',
        harnessCwd: '/work',
        harnessModel: 'claude-sonnet',
        harnessAgent: 'main',
        harnessCompactCommand: '/compact',
      );

      final restored = OxAgentSummary.fromJson(
        jsonDecode(jsonEncode(agent.toJson())) as Map<String, dynamic>,
      );

      expect(restored.id, 'a1');
      expect(restored.name, 'Claude 助手');
      expect(restored.providerId, 'p1');
      expect(restored.model, 'gpt-4.1');
      expect(restored.systemPrompt, '你是助手');
      expect(restored.pinned, isTrue);
      expect(restored.harness, 'claude');
      expect(restored.harnessEndpoint, 'http://127.0.0.1:8787');
      expect(restored.harnessToken, 'secret');
      expect(restored.harnessAuthType, 'header');
      expect(restored.harnessHeaderName, 'X-API-Key');
      expect(restored.harnessCustomHeaders, '{"X-Token":"v"}');
      expect(restored.harnessKeyPool, 'k1,k2');
      expect(restored.harnessTransport, 'http');
      expect(restored.harnessCwd, '/work');
      expect(restored.harnessModel, 'claude-sonnet');
      expect(restored.harnessAgent, 'main');
      expect(restored.harnessCompactCommand, '/compact');
    });

    test('copyWith 只改指定字段，其余保留', () {
      const agent = OxAgentSummary(
        id: 'a1',
        name: '原名',
        harness: 'claude',
        harnessEndpoint: 'http://127.0.0.1:8787',
        harnessToken: 'secret',
        harnessCwd: '/work',
      );
      final updated = agent.copyWith(name: '新名', harnessCwd: '/other');

      expect(updated.name, '新名');
      expect(updated.harnessCwd, '/other');
      expect(updated.harness, 'claude');
      expect(updated.harnessEndpoint, 'http://127.0.0.1:8787');
      expect(updated.harnessToken, 'secret');
      expect(updated.id, 'a1');
    });

    test('usesHarness 只在非 api 后端为真', () {
      expect(const OxAgentSummary(id: 'a', name: 'a').usesHarness, isFalse);
      expect(
        const OxAgentSummary(id: 'a', name: 'a', harness: 'api').usesHarness,
        isFalse,
      );
      expect(
        const OxAgentSummary(id: 'a', name: 'a', harness: 'claude').usesHarness,
        isTrue,
      );
    });
  });

  group('旧数据兼容', () {
    test('缺少 Harness 字段的旧记录按 api 读取', () {
      final legacy = <String, dynamic>{
        'id': 'old',
        'name': '旧助手',
        'providerId': 'openai_compatible',
        'model': 'gpt-4.1',
        'systemPrompt': '旧提示',
        'pinned': false,
        'builtIn': true,
        'archived': false,
      };
      final restored = OxAgentSummary.fromJson(legacy);

      expect(restored.harness, 'api');
      expect(restored.usesHarness, isFalse);
      expect(restored.harnessEndpoint, '');
      expect(restored.harnessToken, '');
      expect(restored.harnessAuthType, 'bearer');
      // 原有字段保持原值。
      expect(restored.providerId, 'openai_compatible');
      expect(restored.model, 'gpt-4.1');
      expect(restored.systemPrompt, '旧提示');
      expect(restored.builtIn, isTrue);
    });

    test('harness 为空串时归一为 api', () {
      final restored = OxAgentSummary.fromJson(<String, dynamic>{
        'id': 'a',
        'name': 'a',
        'harness': '   ',
      });
      expect(restored.harness, 'api');
    });

    test('鉴权方式为空或未知时归一为 bearer', () {
      for (final raw in <String?>[null, '', '  ', 'unknown', 'BEARER']) {
        final restored = OxAgentSummary.fromJson(<String, dynamic>{
          'id': 'a',
          'name': 'a',
          'harnessAuthType': raw,
        });
        expect(restored.harnessAuthType, 'bearer', reason: 'raw=$raw');
      }
    });

    test('已知鉴权方式保留', () {
      for (final raw in <String>['header', 'custom', 'none', 'bearer']) {
        final restored = OxAgentSummary.fromJson(<String, dynamic>{
          'id': 'a',
          'name': 'a',
          'harnessAuthType': raw,
        });
        expect(restored.harnessAuthType, raw);
      }
    });

    test('损坏的 custom headers 不阻断读取', () {
      final restored = OxAgentSummary.fromJson(<String, dynamic>{
        'id': 'a',
        'name': 'a',
        'harness': 'claude',
        'harnessCustomHeaders': '{not json',
      });
      expect(restored.harnessCustomHeaders, '{not json');
      // 解析时按空处理，不抛异常。
      final config = OxAppProviders().resolveHarnessConfig(restored);
      expect(config.customHeaders, isEmpty);
    });

    test('字段类型异常时回退默认值', () {
      final restored = OxAgentSummary.fromJson(<String, dynamic>{
        'id': 'a',
        'name': 'a',
        'harness': 42,
        'harnessEndpoint': <String>[],
        'pinned': 'yes',
      });
      expect(restored.harness, 'api');
      expect(restored.harnessEndpoint, '');
      expect(restored.pinned, isFalse);
    });
  });

  group('有效连接配置解析', () {
    late OxAppProviders providers;

    setUp(() {
      providers = OxAppProviders();
    });

    test('本机 OpenCode 审批绑定按 Agent 隔离，默认和远端沿用已有绑定', () {
      const plain = OxAgentSummary(id: 'a', name: 'A', harness: 'opencode', harnessEndpoint: oxContainerHarnessEndpoint);
      final chosen = plain.copyWith(harnessPermissionMode: oxOpenCodeApprovalMode);
      final other = OxAgentSummary.fromJson({...chosen.toJson(), 'id': 'b'});
      final baseline = providers.resolveHarnessConfig(plain);
      final enabled = providers.resolveHarnessConfig(chosen);
      expect(baseline.binding, OxHarnessDigest.sha256Hex(
        [baseline.harness, baseline.bindingEndpoint, baseline.token, baseline.cwd, baseline.model, baseline.agent].join('\u0000'),
      ));
      expect(enabled.binding, isNot(baseline.binding));
      expect(providers.resolveHarnessConfig(other).binding, isNot(enabled.binding));
      expect(OxAgentSummary.fromJson(chosen.toJson()).harnessPermissionMode, oxOpenCodeApprovalMode);
      expect(providers.resolveHarnessConfig(chosen.copyWith(harness: 'codex')).requestsOpenCodeApproval, isFalse);
      expect(providers.resolveHarnessConfig(chosen.copyWith(harnessEndpoint: 'https://example.com')).requestsOpenCodeApproval, isFalse);
      expect(providers.resolveHarnessConfig(chosen.copyWith(harnessPermissionMode: '')).binding, baseline.binding);
    });

    test('未配置 Harness 的 Agent 走本地 Provider', () {
      const agent = OxAgentSummary(id: 'a', name: 'a');
      expect(providers.agentUsesHarness(agent), isFalse);
      final config = providers.resolveHarnessConfig(agent);
      expect(config.harness, 'api');
      expect(config.isConfigured, isFalse);
    });

    test('配置了桥接地址的 Harness Agent 走桥接', () {
      const agent = OxAgentSummary(
        id: 'a',
        name: 'a',
        harness: 'claude',
        harnessEndpoint: '127.0.0.1:8787',
        harnessToken: 't',
        harnessCwd: '/work',
        harnessModel: 'm',
        harnessAgent: 'ag',
      );
      expect(providers.agentUsesHarness(agent), isTrue);
      final config = providers.resolveHarnessConfig(agent);
      expect(config.harness, 'claude');
      expect(config.isConfigured, isTrue);
      expect(config.normalizedEndpoint, 'http://127.0.0.1:8787');
      expect(config.cwd, '/work');
      expect(config.model, 'm');
      expect(config.agent, 'ag');
    });

    test('不支持桥接的后端不判为 Harness', () {
      for (final backend in <String>['oxlinux', 'lan', 'device', 'api']) {
        final agent = OxAgentSummary(
          id: 'a',
          name: 'a',
          harness: backend,
          harnessEndpoint: 'http://127.0.0.1:8787',
        );
        expect(
          providers.agentUsesHarness(agent),
          isFalse,
          reason: 'backend=$backend',
        );
      }
    });

    test('custom headers 解析为请求头映射', () {
      const agent = OxAgentSummary(
        id: 'a',
        name: 'a',
        harness: 'claude',
        harnessEndpoint: 'http://127.0.0.1:8787',
        harnessAuthType: 'custom',
        harnessCustomHeaders: '{"X-Token":"v","X-Extra":"2"}',
      );
      final config = providers.resolveHarnessConfig(agent);
      expect(config.customHeaders, <String, String>{
        'X-Token': 'v',
        'X-Extra': '2',
      });
      expect(config.authHeaders(), <String, String>{
        'X-Token': 'v',
        'X-Extra': '2',
      });
    });

    test('key 池按逗号与换行切分', () {
      const agent = OxAgentSummary(
        id: 'a',
        name: 'a',
        harness: 'claude',
        harnessEndpoint: 'http://127.0.0.1:8787',
        harnessKeyPool: 'k1, k2\nk3\n\n',
      );
      final config = providers.resolveHarnessConfig(agent);
      expect(config.keyPool, <String>['k1', 'k2', 'k3']);
      expect(config.authHeaders()['Authorization'], 'Bearer k1');
      expect(config.authHeaders(rotationIndex: 1)['Authorization'], 'Bearer k2');
    });

    test('连接指纹随配置变化', () {
      const base = OxAgentSummary(
        id: 'a',
        name: 'a',
        harness: 'claude',
        harnessEndpoint: 'http://127.0.0.1:8787',
        harnessToken: 't',
        harnessCwd: '/work',
      );
      final first = providers.resolveHarnessConfig(base).binding;

      for (final changed in <OxAgentSummary>[
        base.copyWith(harnessEndpoint: 'http://127.0.0.1:9999'),
        base.copyWith(harnessToken: 't2'),
        base.copyWith(harnessCwd: '/other'),
        base.copyWith(harnessModel: 'm'),
        base.copyWith(harnessAgent: 'ag'),
        base.copyWith(harness: 'opencode'),
      ]) {
        expect(
          providers.resolveHarnessConfig(changed).binding,
          isNot(first),
          reason: '配置变化必须换指纹',
        );
      }
    });

    test('尾部斜杠不影响连接指纹', () {
      const withSlash = OxAgentSummary(
        id: 'a',
        name: 'a',
        harness: 'claude',
        harnessEndpoint: 'http://127.0.0.1:8787/',
        harnessToken: 't',
      );
      const withoutSlash = OxAgentSummary(
        id: 'a',
        name: 'a',
        harness: 'claude',
        harnessEndpoint: 'http://127.0.0.1:8787',
        harnessToken: 't',
      );
      expect(
        providers.resolveHarnessConfig(withSlash).binding,
        providers.resolveHarnessConfig(withoutSlash).binding,
      );
    });

    test('Harness 后端允许空 model，使用后端默认', () {
      const agent = OxAgentSummary(
        id: 'a',
        name: 'a',
        harness: 'claude',
        harnessEndpoint: 'http://127.0.0.1:8787',
        harnessModel: '',
      );
      final config = providers.resolveHarnessConfig(agent);
      expect(config.model, isEmpty);
      // 有效模型解析仍返回 Provider 侧的值，供界面显示；Harness 请求体
      // 在 model 为空时不带该字段，由后端使用自己的默认模型。
      expect(providers.agentUsesHarness(agent), isTrue);
    });
  });

  group('凭据脱敏', () {
    test('连接摘要不含 token 明文', () {
      const agent = OxAgentSummary(
        id: 'a',
        name: 'a',
        harness: 'claude',
        harnessEndpoint: 'http://127.0.0.1:8787',
        harnessToken: 'super-secret-token',
      );
      final config = OxAppProviders().resolveHarnessConfig(agent);
      // 指纹是摘要，不回显 token。
      expect(config.binding, isNot(contains('super-secret-token')));
      expect(config.binding, matches(RegExp(r'^[a-f0-9]{64}$')));
    });

    test('鉴权头只在请求时组装，不进入序列化', () {
      const agent = OxAgentSummary(
        id: 'a',
        name: 'a',
        harness: 'claude',
        harnessEndpoint: 'http://127.0.0.1:8787',
        harnessToken: 't',
      );
      final json = agent.toJson();
      expect(json['harnessToken'], 't');
      // 序列化保留原值供保存；界面展示由调用方脱敏。
      expect(json.containsKey('authorization'), isFalse);
    });
  });

  group('保存恢复', () {
    test('upsertAgent 后 resolveAgent 读到新配置', () {
      final providers = OxAppProviders();
      const agent = OxAgentSummary(
        id: 'harness_agent',
        name: 'Harness 助手',
        harness: 'claude',
        harnessEndpoint: 'http://127.0.0.1:8787',
        harnessToken: 't',
      );
      providers.upsertAgent(agent);

      final resolved = providers.resolveAgent('harness_agent');
      expect(resolved.harness, 'claude');
      expect(resolved.harnessEndpoint, 'http://127.0.0.1:8787');
      expect(providers.agentUsesHarness(resolved), isTrue);
    });

    test('保存其他配置不影响 Harness 字段', () {
      final providers = OxAppProviders();
      const agent = OxAgentSummary(
        id: 'harness_agent',
        name: 'Harness 助手',
        harness: 'claude',
        harnessEndpoint: 'http://127.0.0.1:8787',
      );
      providers.upsertAgent(agent);
      providers.updateFontScale(1.5);

      final resolved = providers.resolveAgent('harness_agent');
      expect(resolved.harness, 'claude');
      expect(resolved.harnessEndpoint, 'http://127.0.0.1:8787');
    });
  });
}
