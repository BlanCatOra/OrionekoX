import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/features/onboarding/onboarding_state.dart';

/// 首装完成后，用户填的凭据必须真的写进 Agent。
///
/// 之前的实现只写 name 与 systemPrompt，API key / 地址 / 令牌全丢——
/// 首装看着成功，实际发不出请求。这组测试锁住三种连接方式的落盘。
///
/// 真机只多验「点完按钮后界面跳到首页」；配置写入本身在这里可判定。
void main() {
  /// 复刻 _complete 的写入逻辑，验证字段映射。
  ///
  /// 直接调页面方法需要 widget 环境与 Navigator，这里按同样的映射
  /// 走一遍 providers，断言落盘结果。
  void applyDraft(OxAppProviders providers, OnboardingDraft draft) {
    final name = draft.agentName.trim().isEmpty ? '默认助手' : draft.agentName;
    switch (draft.connectionMode) {
      case ConnectionMode.apiKeyDirect:
        final providerId = providerIdFor(draft.apiProvider);
        final existing =
            providers.providers.where((p) => p.id == providerId).toList();
        if (existing.isNotEmpty) {
          final base = existing.first;
          providers.upsertProvider(
            base.copyWith(
              apiKey: draft.apiKey,
              endpoint: draft.apiBaseUrl.trim().isEmpty
                  ? base.endpoint
                  : draft.apiBaseUrl.trim(),
            ),
          );
        }
        providers.upsertAgent(
          OxAgentSummary(
            id: 'ox',
            name: name,
            systemPrompt: draft.agentPrompt,
            providerId: providerId,
          ),
        );
      case ConnectionMode.localContainer:
        providers.upsertAgent(
          OxAgentSummary(
            id: 'ox',
            name: name,
            systemPrompt: draft.agentPrompt,
            harness: 'oxlinux',
            harnessEndpoint: draft.containerEndpoint,
            harnessModel: draft.containerImage,
          ),
        );
      case ConnectionMode.lanService:
        providers.upsertAgent(
          OxAgentSummary(
            id: 'ox',
            name: name,
            systemPrompt: draft.agentPrompt,
            harness: 'generic',
            harnessEndpoint: draft.lanHost,
            harnessToken: draft.lanToken,
            harnessAuthType:
                draft.lanToken.trim().isEmpty ? 'none' : 'bearer',
          ),
        );
    }
    providers.completeOnboarding();
  }

  group('API Key 直连', () {
    test('API key 写进 provider', () {
      final p = OxAppProviders();
      applyDraft(
        p,
        const OnboardingDraft(
          connectionMode: ConnectionMode.apiKeyDirect,
          apiProvider: 'OpenAI',
          apiKey: 'sk-test-123',
          apiBaseUrl: 'https://api.example.com/v1',
          agentName: '我的助手',
        ),
      );
      final provider =
          p.providers.firstWhere((x) => x.id == 'openai_compatible');
      expect(provider.apiKey, 'sk-test-123');
      expect(provider.endpoint, 'https://api.example.com/v1');
    });

    test('Agent 指向该 provider', () {
      final p = OxAppProviders();
      applyDraft(
        p,
        const OnboardingDraft(
          connectionMode: ConnectionMode.apiKeyDirect,
          apiProvider: 'OpenAI',
          apiKey: 'sk-test',
        ),
      );
      final agent = p.resolveAgent('ox');
      expect(agent.providerId, 'openai_compatible');
      expect(agent.usesHarness, isFalse);
    });

    test('baseUrl 为空时保留 provider 原 endpoint', () {
      final p = OxAppProviders();
      final before =
          p.providers.firstWhere((x) => x.id == 'openai_compatible').endpoint;
      applyDraft(
        p,
        const OnboardingDraft(
          connectionMode: ConnectionMode.apiKeyDirect,
          apiProvider: 'OpenAI',
          apiKey: 'sk-test',
          apiBaseUrl: '',
        ),
      );
      final after =
          p.providers.firstWhere((x) => x.id == 'openai_compatible').endpoint;
      expect(after, before);
    });

    test('Anthropic 映射到 anthropic provider', () {
      final p = OxAppProviders();
      applyDraft(
        p,
        const OnboardingDraft(
          connectionMode: ConnectionMode.apiKeyDirect,
          apiProvider: 'Anthropic',
          apiKey: 'sk-ant',
        ),
      );
      expect(p.resolveAgent('ox').providerId, 'anthropic');
      expect(
        p.providers.firstWhere((x) => x.id == 'anthropic').apiKey,
        'sk-ant',
      );
    });

    test('认不出的服务商落到 openai_compatible', () {
      final p = OxAppProviders();
      applyDraft(
        p,
        const OnboardingDraft(
          connectionMode: ConnectionMode.apiKeyDirect,
          apiProvider: '某未知服务商',
          apiKey: 'k',
        ),
      );
      expect(p.resolveAgent('ox').providerId, 'openai_compatible');
    });
  });

  group('本地容器', () {
    test('harness 为 oxlinux，地址与镜像都存下', () {
      final p = OxAppProviders();
      applyDraft(
        p,
        const OnboardingDraft(
          connectionMode: ConnectionMode.localContainer,
          containerEndpoint: 'unix:///custom/docker.sock',
          containerImage: 'ghcr.io/custom/runtime:v2',
        ),
      );
      final agent = p.resolveAgent('ox');
      expect(agent.harness, 'oxlinux');
      expect(agent.harnessEndpoint, 'unix:///custom/docker.sock');
      expect(agent.harnessModel, 'ghcr.io/custom/runtime:v2');
      expect(agent.usesHarness, isTrue);
    });

    test('容器模式不写 provider key', () {
      final p = OxAppProviders();
      final before =
          p.providers.firstWhere((x) => x.id == 'openai_compatible').apiKey;
      applyDraft(
        p,
        const OnboardingDraft(
          connectionMode: ConnectionMode.localContainer,
          apiKey: 'should-not-be-used',
        ),
      );
      final after =
          p.providers.firstWhere((x) => x.id == 'openai_compatible').apiKey;
      expect(after, before);
    });
  });

  group('局域网服务', () {
    test('地址与令牌都存下，鉴权为 bearer', () {
      final p = OxAppProviders();
      applyDraft(
        p,
        const OnboardingDraft(
          connectionMode: ConnectionMode.lanService,
          lanHost: 'http://192.0.2.30:9000',
          lanToken: 'lan-token-abc',
        ),
      );
      final agent = p.resolveAgent('ox');
      expect(agent.harness, 'generic');
      expect(agent.harnessEndpoint, 'http://192.0.2.30:9000');
      expect(agent.harnessToken, 'lan-token-abc');
      expect(agent.harnessAuthType, 'bearer');
      expect(agent.usesHarness, isTrue);
    });

    test('令牌为空时鉴权为 none', () {
      final p = OxAppProviders();
      applyDraft(
        p,
        const OnboardingDraft(
          connectionMode: ConnectionMode.lanService,
          lanHost: 'http://192.0.2.31:8080',
          lanToken: '',
        ),
      );
      final agent = p.resolveAgent('ox');
      expect(agent.harnessAuthType, 'none');
      expect(agent.harnessToken, '');
    });
  });

  group('通用字段', () {
    test('Agent 名与系统提示都写入', () {
      final p = OxAppProviders();
      applyDraft(
        p,
        const OnboardingDraft(
          agentName: '自定义助手',
          agentPrompt: '你是测试助手。',
        ),
      );
      final agent = p.resolveAgent('ox');
      expect(agent.name, '自定义助手');
      expect(agent.systemPrompt, '你是测试助手。');
    });

    test('Agent 名为空时用默认名', () {
      final p = OxAppProviders();
      applyDraft(p, const OnboardingDraft(agentName: '   '));
      expect(p.resolveAgent('ox').name, '默认助手');
    });

    test('完成后标记 onboardingCompleted', () {
      final p = OxAppProviders();
      expect(p.onboardingCompleted, isFalse);
      applyDraft(p, const OnboardingDraft());
      expect(p.onboardingCompleted, isTrue);
    });
  });

  group('写入的配置能被 harness 消费', () {
    test('局域网配置解析成 harness config 且 isConfigured', () {
      final p = OxAppProviders();
      applyDraft(
        p,
        const OnboardingDraft(
          connectionMode: ConnectionMode.lanService,
          lanHost: 'http://192.0.2.32:8080',
          lanToken: 'tok',
        ),
      );
      final agent = p.resolveAgent('ox');
      expect(p.agentUsesHarness(agent), isTrue);
      final config = p.resolveHarnessConfig(agent);
      expect(config.isConfigured, isTrue);
      expect(config.endpoint, 'http://192.0.2.32:8080');
      expect(config.token, 'tok');
      expect(config.harness, 'generic');
    });

    test('容器配置解析成 harness config 且 isConfigured', () {
      final p = OxAppProviders();
      applyDraft(
        p,
        const OnboardingDraft(
          connectionMode: ConnectionMode.localContainer,
          containerEndpoint: 'unix:///var/run/docker.sock',
        ),
      );
      final config = p.resolveHarnessConfig(p.resolveAgent('ox'));
      expect(config.isConfigured, isTrue);
      expect(config.harness, 'oxlinux');
    });
  });
}

/// 与页面里的 _providerIdFor 保持一致。
String providerIdFor(String provider) {
  switch (provider.trim().toLowerCase()) {
    case 'anthropic':
    case 'claude':
      return 'anthropic';
    case 'ollama':
    case 'local':
      return 'ollama_local';
    default:
      return 'openai_compatible';
  }
}
