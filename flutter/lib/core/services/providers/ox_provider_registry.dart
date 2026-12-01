import 'package:orionekox/core/services/providers/ox_anthropic_protocol.dart';
import 'package:orionekox/core/services/providers/ox_gemini_protocol.dart';
import 'package:orionekox/core/services/providers/ox_openai_protocol.dart';
import 'package:orionekox/core/services/providers/ox_openai_responses_protocol.dart';
import 'package:orionekox/core/services/providers/ox_provider_protocol.dart';

/// Provider 协议注册表与预设协议路由。
class OxProviderRegistry {
  const OxProviderRegistry._();

  static const String defaultProtocolId = 'openai';
  static const String newProviderProtocolId = 'openai-responses';

  static const OxOpenAiProtocol openAi = OxOpenAiProtocol();
  static const OxOpenAiResponsesProtocol openAiResponses =
      OxOpenAiResponsesProtocol();
  static const OxAnthropicProtocol anthropic = OxAnthropicProtocol();
  static const OxGeminiProtocol gemini = OxGeminiProtocol();

  /// 供配置选择与展示使用的四个标准协议标识。
  static const List<String> selectableProtocolIds = <String>[
    'openai',
    'openai-responses',
    'anthropic',
    'gemini',
  ];

  static const Map<String, OxProviderProtocol> _byKey =
      <String, OxProviderProtocol>{
        'openai': openAi,
        'openai_compatible': openAi,
        'openai-chat': openAi,
        'chat-completions': openAi,
        'custom': openAi,
        'openai-responses': openAiResponses,
        'openai_responses': openAiResponses,
        'responses': openAiResponses,
        'anthropic': anthropic,
        'claude': anthropic,
        'anthropic-messages': anthropic,
        'anthropic_messages': anthropic,
        'gemini': gemini,
        'google': gemini,
        'gemini-generate-content': gemini,
        'gemini_generate_content': gemini,
      };

  /// 按协议标识解析实现；未知或缺失值回退至 `openai`。
  static OxProviderProtocol resolve(String? protocolId) {
    final normalized = (protocolId ?? '').trim().toLowerCase();
    if (normalized.isEmpty) return openAi;
    return _byKey[normalized] ?? openAi;
  }

  /// 按预设 Provider ID 推断协议标识；自定义端点默认保持 `openai`。
  static String protocolIdForProviderId(
    String? providerId, {
    bool isCustom = false,
  }) {
    if (isCustom) return defaultProtocolId;
    final id = (providerId ?? '').trim().toLowerCase();
    switch (id) {
      case 'anthropic':
      case 'claude':
        return 'anthropic';
      case 'gemini':
      case 'google':
        return 'gemini';
      case 'openai-responses':
      case 'openai_responses':
        return 'openai-responses';
      default:
        return defaultProtocolId;
    }
  }

  /// 归一协议标识，用于配置模型构造与落盘。
  ///
  /// 显式给出已知协议值时归一为其标准 ID；空值按预设 ID 或自定义默认规则路由；
  /// 未知历史值安全回退到 `openai`。
  static String normalizeProtocol(
    String? explicitProtocol, {
    String? providerId,
    bool isCustom = false,
  }) {
    final trimmed = (explicitProtocol ?? '').trim().toLowerCase();
    if (trimmed.isEmpty) {
      return protocolIdForProviderId(providerId, isCustom: isCustom);
    }
    final matched = _byKey[trimmed];
    return matched?.id ?? defaultProtocolId;
  }

  /// 返回协议的专业术语显示名。
  static String displayNameOf(String? protocolId) {
    return resolve(protocolId).displayName;
  }

  /// 返回无截断、无省略号的紧凑标准协议标签（供移动端双列按钮完整展示）。
  static String shortDisplayNameOf(String? protocolId) {
    switch (resolve(protocolId).id) {
      case 'openai':
        return 'OpenAI Chat';
      case 'openai-responses':
        return 'OpenAI Responses';
      case 'anthropic':
        return 'Anthropic';
      case 'gemini':
        return 'Gemini';
      default:
        return 'OpenAI Chat';
    }
  }
}
