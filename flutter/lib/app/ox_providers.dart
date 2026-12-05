import 'package:orionekox/core/services/agents/ox_casual_dictionary.dart';
import 'package:orionekox/core/services/agents/ox_network_resources.dart';
import 'package:orionekox/core/services/agents/ox_waifu_store.dart';
import 'package:orionekox/core/services/agents/ox_character_book.dart';
import 'package:orionekox/core/services/agents/ox_standalone_character_book.dart';
import 'package:orionekox/core/services/agents/ox_prompt_profiles.dart';
import 'package:orionekox/core/services/agents/ox_profile_delivery.dart';
import 'package:orionekox/core/services/agents/ox_prompt_block.dart';
import 'package:orionekox/core/services/agents/ox_writing_style.dart';
import 'package:orionekox/core/services/chat_features/ox_reply_split.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io' show Directory, File, FileStat, FileSystemEntity, FileSystemEntityType, FileSystemException, Platform;
import 'package:orionekox/core/services/ox_wallpaper_photo.dart';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, listEquals, mapEquals, setEquals;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_provider_models.dart';
import 'ox_session_tool_access.dart';
import 'package:orionekox/core/design_tokens/ox_sun_schedule.dart';
import 'package:orionekox/core/design_tokens/ox_appearance_types.dart' show OxAppearanceConfig;
import 'package:orionekox/core/design_tokens/ox_chat_style_settings.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';

export 'package:orionekox/app/ox_provider_models.dart';
export 'package:orionekox/core/design_tokens/ox_sun_schedule.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_account_models.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_account_store.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_accounts_service.dart';
import 'package:orionekox/core/services/credentials/ox_credential_vault.dart';
import 'package:orionekox/core/services/network/ox_app_proxy_runtime.dart';
import 'package:orionekox/core/services/network/ox_network_proxy.dart';
import 'package:orionekox/core/services/network/ox_tailscale_service.dart';
import 'package:orionekox/core/services/diary/ox_agent_diary_store.dart';
import 'package:orionekox/core/services/device_usage/ox_device_usage_sharing.dart';
import 'package:orionekox/core/services/harness/harness_digest.dart';
import 'package:orionekox/core/services/harness/harness_service.dart';
import 'package:orionekox/core/services/harness/harness_desktop_host.dart';
import 'package:orionekox/core/services/harness/harness_transport.dart';
import 'package:orionekox/core/services/harness/ox_gui_activity_monitor.dart';
import 'package:orionekox/core/services/agents/ox_agent_stats_service.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_documents.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_document_index.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_original_files.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_video_frame_index.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_vision_index.dart';
import 'package:orionekox/core/services/migration/ox_legacy_workspaces.dart';
import 'package:orionekox/core/services/migration/ox_legacy_group_history.dart';
import 'package:orionekox/core/services/migration/ox_legacy_groups.dart' show oxLegacyGroupHistoryKey;
import 'package:orionekox/core/services/tools/ox_agent_identity_tool.dart';
import 'package:orionekox/core/services/tools/ox_workspace_publish.dart';
import 'package:orionekox/core/services/tools/ox_agent_accounts_tool.dart';
import 'package:orionekox/core/services/tools/ox_agent_diary_tool.dart';
import 'package:orionekox/core/services/tools/ox_agent_contact_tool.dart';
import 'package:orionekox/core/services/tools/ox_schedule_reminder_tool.dart';
import 'package:orionekox/core/services/tools/ox_schedule_follow_up_tool.dart';
import 'package:orionekox/core/services/assessments/ox_assessment_chat.dart';
import 'package:orionekox/core/services/assessments/ox_assessment_store.dart';
import 'package:orionekox/core/services/ox_notification_sync_service.dart';
import 'package:orionekox/core/services/ox_voice_chain_service.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/backup/ox_legacy_local_backup.dart';
import 'package:orionekox/core/services/backup/ox_backup_workspace.dart';
import 'package:orionekox/core/services/backup/ox_backup_waifu.dart';
import 'package:orionekox/core/services/workflows/ox_workflow_store.dart';
import 'package:orionekox/core/services/backup/ox_operit_role_importer.dart';
import 'package:orionekox/core/services/chat_features/ox_collection_store.dart';
import 'package:orionekox/core/services/settings/ox_diagnostics_service.dart';
import 'package:orionekox/core/services/settings/ox_legacy_skin_presets.dart';
import 'package:orionekox/core/services/settings/ox_app_version.dart';
import 'package:orionekox/core/services/settings/ox_wireless_pairing.dart';
import 'package:orionekox/core/services/container/ox_container_service.dart';
import 'package:orionekox/core/services/container/ox_platform_container_channel.dart';
import 'package:orionekox/core/services/home_apps/ox_home_apps_store.dart';
import 'package:orionekox/core/services/life/ox_life_store.dart';
import 'package:orionekox/core/services/memory/ox_core_memory.dart';
import 'package:orionekox/core/services/memory/ox_dreaming_scheduler.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/phone_display/ox_phone_display_capture_store.dart';
import 'package:orionekox/core/services/tools/ox_phone_display_tools.dart';
import 'package:orionekox/core/services/desktop/ox_desktop_browser.dart';
import 'package:orionekox/core/services/tools/ox_browser_tool.dart';
import 'package:orionekox/core/services/tools/ox_desktop_window_tool.dart';
import 'package:orionekox/core/services/desktop/ox_desktop_window_control.dart';
import 'package:orionekox/core/services/tools/ox_phone_files_tool.dart';
import 'package:orionekox/core/services/tools/ox_phone_system_tool.dart';
import 'package:orionekox/core/services/tools/ox_provider_web_tool.dart';
import 'package:orionekox/core/services/tools/ox_deepseek_ocr_tool.dart';
import 'package:orionekox/core/services/providers/ox_deepseek_app_api.dart';
import 'package:orionekox/core/services/providers/ox_web_settings.dart';
import 'package:orionekox/core/services/tools/ox_music_lyrics_tool.dart';
import 'package:orionekox/core/services/chat_features/ox_search_text.dart';
import 'package:orionekox/core/services/memory/ox_local_lsa.dart';
import 'package:orionekox/core/services/terminal_features/ox_terminal_history_store.dart';
import 'package:orionekox/core/services/tools/ox_skill_store.dart';
import 'package:orionekox/core/services/tools/ox_skill_read_tool.dart';
import 'package:orionekox/core/services/tools/ox_mcp_server_config.dart';
import 'package:orionekox/core/services/credentials/ox_mcp_oauth_models.dart';
import 'package:orionekox/core/services/credentials/ox_mcp_oauth_service.dart';
import 'package:orionekox/core/services/tools/ox_mcp_chat_tools.dart';
import 'package:orionekox/core/services/tools/ox_mcp_connect_tool.dart';
import 'package:orionekox/core/services/tools/ox_credential_request_tool.dart';
import 'package:orionekox/core/services/tools/ox_builtin_tools.dart';
import 'package:orionekox/core/services/tools/ox_agent_activity_tool.dart';
import 'package:orionekox/core/services/agents/ox_agent_presence.dart';
import 'package:orionekox/core/services/agents/ox_agent_reading_store.dart';
import 'package:orionekox/core/services/tools/ox_agent_reading_tool.dart';
import 'package:orionekox/core/services/tools/ox_tool_executor.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/services/tools/ox_operit_chat_tools.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_grants.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_pipeline.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_runner.dart';
import 'package:orionekox/core/services/tools/ox_operit_tool_lifecycle.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/harness/harness_gui_drafts.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/services/ox_first_setup_progress.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/settings/ox_theme_skin_service.dart';
import 'package:orionekox/core/services/providers/ox_anthropic_protocol.dart';
import 'package:orionekox/core/services/providers/ox_provider_model_info.dart';
import 'package:orionekox/core/services/providers/ox_provider_protocol.dart';
import 'package:orionekox/core/services/providers/ox_provider_registry.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

/// 本地 Provider 直连的后端标识。其余标识走宿主桥接。
const String oxHarnessApiBackend = 'api';

enum OxLinkHealth { connected, degraded, offline }

@immutable
class OxConnectionSummary {
  const OxConnectionSummary({
    this.modelService = OxLinkHealth.connected,
    this.containerRuntime = OxLinkHealth.connected,
    this.lanHost = OxLinkHealth.degraded,
  });

  final OxLinkHealth modelService;
  final OxLinkHealth containerRuntime;
  final OxLinkHealth lanHost;

  OxConnectionSummary copyWith({
    OxLinkHealth? modelService,
    OxLinkHealth? containerRuntime,
    OxLinkHealth? lanHost,
  }) {
    return OxConnectionSummary(
      modelService: modelService ?? this.modelService,
      containerRuntime: containerRuntime ?? this.containerRuntime,
      lanHost: lanHost ?? this.lanHost,
    );
  }
}

const oxLegacyProviderPrefix = 'legacy-android-provider-';
const oxLegacyOfflineProviderId = '${oxLegacyProviderPrefix}offline';

@immutable
class OxProviderConfig {
  const OxProviderConfig({
    required this.id,
    required this.name,
    required this.endpoint,
    required this.models,
    required this.selectedModel,
    String? protocol,
    this.apiKey = '',
    this.authType = '',
    this.authHeaderName = '',
    this.customHeaders = const <String, String>{},
    this.supportsTools = true,
    this.supportsVision = true,
    this.supportsThinking = false,
    this.supportsLongContext = true,
    this.isCustom = false,
    this.userAdded = false,
    this.modelCapabilities = const <String, OxModelCapabilities>{},
    this.modelCatalog = const <String, OxProviderModelInfo>{},
    this.modelSettings = const <String, OxProviderModelSettings>{},
    this.thinkingLevel = 'auto',
    this.reasoningEffort = 'auto',
    this.reasoningBudget = 0,
    this.temperature,
    this.topP,
    this.topK = 0,
    this.maxTokens = 0,
    this.presencePenalty = 0.0,
    this.frequencyPenalty = 0.0,
    this.seed = -1,
    this.stop = '',
    this.toolChoice = 'auto',
    this.parallelToolCalls = true,
    this.nativeToolSearch = false,
    this.responsesToolSearch = false,
    this.deepSeekWebServices = false,
    this.webSettings,
    this.braveSearchKey = '',
    this.extraBody = '',
    this.timeoutSec = 30,
    this.maxRetries = 2,
  }) : _protocol = protocol ?? '';

  final String id;
  final String name;
  final String endpoint;
  final List<String> models;
  final String selectedModel;
  final String _protocol;
  final String apiKey;
  final String authType;
  final String authHeaderName;
  final Map<String, String> customHeaders;
  final bool supportsTools;
  final bool supportsVision;
  final bool supportsThinking;
  final bool supportsLongContext;
  final bool isCustom;
  final bool userAdded;
  final Map<String, OxModelCapabilities> modelCapabilities;
  final Map<String, OxProviderModelInfo> modelCatalog;
  final Map<String, OxProviderModelSettings> modelSettings;
  final String thinkingLevel;

  OxModelCapabilities capabilitiesForModel([String? modelId, bool useOverrides = true]) {
    final target = (modelId ?? selectedModel).trim();
    final explicit = modelCapabilities[target];
    if (useOverrides && explicit != null) return explicit;
    final inferred = OxModelCapabilities.inferForModel(target);
    final info = modelCatalog[target];
    if (info != null) {
      final thinking = info.thinking ?? inferred.supportsThinking;
      return inferred.copyWith(
        supportsTools: info.tools,
        supportsVision: info.vision ?? (target == selectedModel ? supportsVision : null),
        supportsThinking: thinking,
        supportsLongContext: info.contextTokens == null ? null : info.contextTokens! >= 32768,
        supportedThinkingLevels: [
          'auto',
          if (thinking)
            ...{
              ...(info.thinkingLevels ?? (
                inferred.supportsThinking
                    ? inferred.supportedThinkingLevels
                    : const ['none', 'low', 'medium', 'high']
              )).where((level) => level != 'auto'),
            },
        ],
      );
    }
    if (modelCapabilities.isEmpty && target.isNotEmpty && target == selectedModel.trim()) {
      // 早期配置把当前模型的视觉开关存放在 Provider 上，自定义模型名可能无法推断。
      return inferred.copyWith(supportsVision: supportsVision);
    }
    return inferred;
  }

  /// 更新单个模型的能力配置而不影响同 Provider 下的其他模型。
  OxProviderConfig withModelCapabilities(
    String modelId,
    OxModelCapabilities caps,
  ) {
    final next = Map<String, OxModelCapabilities>.from(modelCapabilities);
    next[modelId.trim()] = caps;
    return copyWith(
      modelCapabilities: next,
      supportsTools: caps.supportsTools,
      supportsVision: caps.supportsVision,
      supportsThinking: caps.supportsThinking,
      supportsLongContext: caps.supportsLongContext,
    );
  }
  final String reasoningEffort;
  final int reasoningBudget;
  final double? temperature;
  final double? topP;
  final int topK;
  final int maxTokens;
  final double presencePenalty;
  final double frequencyPenalty;
  final int seed;
  final String stop;
  final String toolChoice;
  final bool parallelToolCalls;
  final bool nativeToolSearch;
  final bool responsesToolSearch;
  final bool deepSeekWebServices;
  final OxWebSettings? webSettings;
  final String braveSearchKey;
  OxWebSettings get webPreference => webSettings ?? oxAutoWeb;
  OxWebSettings get web => oxEffectiveWeb(webPreference, endpoint);
  final String extraBody;
  final int timeoutSec;
  final int maxRetries;

  /// 当前生效的协议标识（`openai`、`openai-responses`、`anthropic`、`gemini`）。
  ///
  /// 显式值优先；缺省时自定义端点保持 `openai`，预设按真实协议路由。
  String get protocol => OxProviderRegistry.normalizeProtocol(
    _protocol,
    providerId: id,
    isCustom: isCustom,
  );

  bool hasSameChatDestination(OxProviderConfig? other) =>
      identical(this, other) ||
      (other != null &&
          id == other.id &&
          endpoint == other.endpoint &&
          protocol == other.protocol &&
          authType == other.authType &&
          authHeaderName == other.authHeaderName &&
          apiKey == other.apiKey &&
          mapEquals(customHeaders, other.customHeaders));

  bool get isLocalEndpoint {
    final lower = endpoint.trim().toLowerCase();
    return isCustom ||
        lower.startsWith('http://127.0.0.1') ||
        lower.startsWith('http://localhost') ||
        lower.startsWith('http://10.') ||
        lower.startsWith('http://192.168.');
  }

  bool get isConfigured =>
      selectedModel.trim().isNotEmpty && hasConfiguredEndpoint;

  bool get hasConfiguredEndpoint {
    if (endpoint.trim().isEmpty) return false;
    if (isLocalEndpoint) return true;
    final mode = authType.trim().toLowerCase();
    if (mode == 'none') return true;
    if (mode == 'custom' && customHeaders.isNotEmpty) return true;
    return apiKey.trim().isNotEmpty;
  }

  /// 解析当前生效的思考等级；显式 `reasoningEffort` 优先，其次在启用深度思考时读取 `thinkingLevel`。
  String get effectiveReasoningEffort {
    final explicit = reasoningEffort.trim().toLowerCase();
    if (explicit.isNotEmpty && explicit != 'auto') return explicit;
    if (supportsThinking) {
      final level = thinkingLevel.trim().toLowerCase();
      if (level.isNotEmpty && level != 'auto') return level;
    }
    return 'auto';
  }

  String effectiveReasoningEffortFor(String model) {
    final settings = modelSettings[model];
    if (settings == null) return effectiveReasoningEffort;
    if (!capabilitiesForModel(model).supportsThinking) return 'auto';
    final level = settings.thinkingLevel.trim().toLowerCase();
    if (level.isNotEmpty && level != 'auto') return level;
    return effectiveReasoningEffort;
  }

  /// 将当前配置映射为协议层请求参数。
  OxProviderRequestOptions toRequestOptions({
    String agentToolPolicy = 'auto',
    OxAgentSummary? agent,
    String? model,
  }) {
    final ownModel = agent?.model.trim() ?? '';
    final selected = (model ?? (ownModel.isEmpty ? selectedModel : ownModel)).trim();
    final parameters = modelSettings[selected];
    final preferredMax = parameters == null
        ? agent?.maxTokensOverride ?? maxTokens
        : parameters.maxTokens;
    final upstreamMax = modelCatalog[selected]?.outputTokens;
    final effectiveMax = preferredMax > 0
        ? (upstreamMax == null ? preferredMax : preferredMax.clamp(1, upstreamMax))
        : null;
    final stopList = <String>[
      for (final part in stop.split(','))
        if (part.trim().isNotEmpty) part.trim(),
    ];
    final explicitChoice = toolChoice.trim().toLowerCase();
    final resolvedToolChoice = switch (agent?.toolPolicy ?? agentToolPolicy) {
      'never' => 'none',
      _ when explicitChoice.isNotEmpty && explicitChoice != 'auto' => explicitChoice,
      'always' => 'required',
      _ => 'auto',
    };
    final legacyTemperature = parameters == null ? agent?.temperatureOverride : null;
    final p = parameters == null ? agent?.topPOverride : null;
    final k = parameters == null ? agent?.topKOverride : null;
    final hasOverride = p != null || k != null;
    final extra = hasOverride && extraBody.isNotEmpty
        ? OxProviderRequestOptions(extraBody: extraBody).decodeExtraBody()
        : const <String, dynamic>{};
    final support = hasOverride
        ? agentSamplingSupport(
            model ?? (ownModel.isEmpty ? selectedModel : ownModel),
            extra: extra,
          )
        : const OxAgentSamplingSupport();
    final lockedP = protocol == 'gemini'
        ? extra.containsKey('generationConfig')
        : extra.containsKey('top_p');
    final customTemperature = extra.containsKey('temperature');
    final needsTemperature =
        legacyTemperature != null || customTemperature;
    final applyP = support.acceptsTopP(p) &&
        !lockedP && !(support.temperatureExcludesTopP && needsTemperature);
    // Claude 4 的温度和 Top P 只能选一项，自定义请求体仍具有最高优先级。
    final exclusive = p != null && support.temperatureExcludesTopP;
    final suppressTemperature = exclusive && (applyP || lockedP);
    final suppressP = exclusive && customTemperature && !lockedP;
    return OxProviderRequestOptions(
      temperature: suppressTemperature
          ? null
          : legacyTemperature?.clamp(0.0, agentTemperatureMax) ??
              (parameters == null ? temperature : parameters.temperature),
      topP: suppressP ? null : (applyP ? p : (parameters == null ? topP : parameters.topP)),
      topK: support.topK && k != null && k > 0
          ? k
          : (parameters == null ? (topK > 0 ? topK : null) : parameters.topK),
      maxTokens: effectiveMax,
      presencePenalty: parameters == null
          ? (presencePenalty != 0 ? presencePenalty : null)
          : parameters.presencePenalty,
      frequencyPenalty: parameters == null
          ? (frequencyPenalty != 0 ? frequencyPenalty : null)
          : parameters.frequencyPenalty,
      seed: seed >= 0 ? seed : null,
      stop: stopList,
      reasoningEffort: effectiveReasoningEffortFor(selected),
      reasoningBudget: reasoningBudget > 0 ? reasoningBudget : null,
      includeThoughts: capabilitiesForModel(selected).supportsThinking,
      toolChoice: resolvedToolChoice,
      parallelToolCalls: parallelToolCalls,
      nativeToolSearch: nativeToolSearch,
      responsesToolSearch: responsesToolSearch,
      extraBody: extraBody,
    );
  }

  double get agentTemperatureMax => protocol == 'anthropic' ? 1.0 : 2.0;

  OxAgentSamplingSupport agentSamplingSupport(
    String model, {
    Map<String, dynamic>? extra,
  }) {
    final custom = extra ??
        OxProviderRequestOptions(extraBody: extraBody).decodeExtraBody();
    if (protocol != 'gemini' &&
        custom.containsKey('model') && custom['model'] != model) {
      return const OxAgentSamplingSupport();
    }
    if (protocol == 'anthropic') {
      final otherVersion = customHeaders.entries.any((entry) =>
          entry.key.trim().toLowerCase() == 'anthropic-version' &&
          entry.value.trim() != OxAnthropicProtocol.apiVersion);
      if (otherVersion || custom.containsKey('thinking')) {
        return const OxAgentSamplingSupport();
      }
    }
    return OxProviderRegistry.resolve(protocol).agentSamplingSupport(
      model,
      OxProviderRequestOptions(
        reasoningEffort: effectiveReasoningEffortFor(model),
        reasoningBudget: reasoningBudget > 0 ? reasoningBudget : null,
        includeThoughts: capabilitiesForModel(model).supportsThinking,
      ),
    );
  }

  OxProviderConfig copyWith({
    String? name,
    String? endpoint,
    List<String>? models,
    String? selectedModel,
    String? protocol,
    String? apiKey,
    String? authType,
    String? authHeaderName,
    Map<String, String>? customHeaders,
    bool? supportsTools,
    bool? supportsVision,
    bool? supportsThinking,
    bool? supportsLongContext,
    bool? isCustom,
    bool? userAdded,
    Map<String, OxModelCapabilities>? modelCapabilities,
    Map<String, OxProviderModelInfo>? modelCatalog,
    Map<String, OxProviderModelSettings>? modelSettings,
    String? thinkingLevel,
    String? reasoningEffort,
    int? reasoningBudget,
    double? temperature,
    bool clearTemperature = false,
    double? topP,
    bool clearTopP = false,
    int? topK,
    bool clearTopK = false,
    int? maxTokens,
    double? presencePenalty,
    double? frequencyPenalty,
    int? seed,
    String? stop,
    String? toolChoice,
    bool? parallelToolCalls,
    bool? nativeToolSearch,
    bool? responsesToolSearch,
    bool? deepSeekWebServices,
    OxWebSettings? webSettings,
    String? braveSearchKey,
    String? extraBody,
    int? timeoutSec,
    int? maxRetries,
  }) {
    return OxProviderConfig(
      id: id,
      name: name ?? this.name,
      endpoint: endpoint ?? this.endpoint,
      models: models ?? this.models,
      selectedModel: selectedModel ?? this.selectedModel,
      protocol: protocol ?? (_protocol.isEmpty ? null : _protocol),
      apiKey: apiKey ?? this.apiKey,
      authType: authType ?? this.authType,
      authHeaderName: authHeaderName ?? this.authHeaderName,
      customHeaders: customHeaders ?? this.customHeaders,
      supportsTools: supportsTools ?? this.supportsTools,
      supportsVision: supportsVision ?? this.supportsVision,
      supportsThinking: supportsThinking ?? this.supportsThinking,
      supportsLongContext: supportsLongContext ?? this.supportsLongContext,
      isCustom: isCustom ?? this.isCustom,
      userAdded: userAdded ?? this.userAdded,
      modelCapabilities: modelCapabilities ?? this.modelCapabilities,
      modelCatalog: modelCatalog ?? this.modelCatalog,
      modelSettings: modelSettings ?? this.modelSettings,
      thinkingLevel: thinkingLevel ?? this.thinkingLevel,
      reasoningEffort: reasoningEffort ?? this.reasoningEffort,
      reasoningBudget: reasoningBudget ?? this.reasoningBudget,
      temperature: clearTemperature ? null : (temperature ?? this.temperature),
      topP: clearTopP ? null : (topP ?? this.topP),
      topK: clearTopK ? 0 : (topK ?? this.topK),
      maxTokens: maxTokens ?? this.maxTokens,
      presencePenalty: presencePenalty ?? this.presencePenalty,
      frequencyPenalty: frequencyPenalty ?? this.frequencyPenalty,
      seed: seed ?? this.seed,
      stop: stop ?? this.stop,
      toolChoice: toolChoice ?? this.toolChoice,
      parallelToolCalls: parallelToolCalls ?? this.parallelToolCalls,
      nativeToolSearch: nativeToolSearch ?? this.nativeToolSearch,
      responsesToolSearch: responsesToolSearch ?? this.responsesToolSearch,
      deepSeekWebServices: webSettings == null &&
          (deepSeekWebServices ?? this.deepSeekWebServices),
      braveSearchKey: braveSearchKey ?? this.braveSearchKey,
      webSettings: webSettings ?? (deepSeekWebServices == null ? this.webSettings : null),
      extraBody: extraBody ?? this.extraBody,
      timeoutSec: timeoutSec ?? this.timeoutSec,
      maxRetries: maxRetries ?? this.maxRetries,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'endpoint': endpoint,
    'models': models,
    'selectedModel': selectedModel,
    'protocol': protocol,
    'apiKey': apiKey,
    if (authType.isNotEmpty) 'authType': authType,
    if (authHeaderName.isNotEmpty) 'authHeaderName': authHeaderName,
    if (customHeaders.isNotEmpty) 'customHeaders': customHeaders,
    'supportsTools': supportsTools,
    'supportsVision': supportsVision,
    'supportsThinking': supportsThinking,
    'supportsLongContext': supportsLongContext,
    'isCustom': isCustom,
    if (userAdded) 'userAdded': true,
    if (modelCapabilities.isNotEmpty)
      'modelCapabilities': <String, dynamic>{
        for (final entry in modelCapabilities.entries)
          entry.key: entry.value.toJson(),
      },
    if (modelCatalog.isNotEmpty)
      'modelCatalog': {
        for (final entry in modelCatalog.entries) entry.key: entry.value.toJson(),
      },
    if (modelSettings.isNotEmpty)
      'modelSettings': {
        for (final entry in modelSettings.entries) entry.key: entry.value.toJson(),
      },
    'thinkingLevel': thinkingLevel,
    'reasoningEffort': reasoningEffort,
    if (reasoningBudget > 0) 'reasoningBudget': reasoningBudget,
    if (temperature != null) 'temperature': temperature,
    if (topP != null) 'topP': topP,
    if (topK > 0) 'topK': topK,
    if (maxTokens > 0) 'maxTokens': maxTokens,
    if (presencePenalty != 0) 'presencePenalty': presencePenalty,
    if (frequencyPenalty != 0) 'frequencyPenalty': frequencyPenalty,
    if (seed >= 0) 'seed': seed,
    if (stop.isNotEmpty) 'stop': stop,
    'toolChoice': toolChoice,
    'parallelToolCalls': parallelToolCalls,
    if (nativeToolSearch) 'nativeToolSearch': true,
    if (responsesToolSearch) 'responsesToolSearch': true,
    if (webSettings != null)
      'webSettings': {
        'search': webPreference.search.name,
        'fetch': webPreference.fetch.name,
        if (web.instance.isNotEmpty) 'instance': web.instance,
      }
    else if (deepSeekWebServices) 'deepSeekWebServices': true,
    if (extraBody.isNotEmpty) 'extraBody': extraBody,
    'timeoutSec': timeoutSec,
    'maxRetries': maxRetries,
  };

  factory OxProviderConfig.fromJson(Map<String, dynamic> json) {
    final models =
        (json['models'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList() ??
        const <String>[];
    final id = json['id'] as String? ?? 'provider_custom';
    final isCustom = json['isCustom'] as bool? ?? false;
    final selected = json['selectedModel'] as String? ?? '';
    final rawProtocol =
        (json['protocol'] as String?) ?? (json['apiStyle'] as String?);
    final resolvedProtocol = OxProviderRegistry.normalizeProtocol(
      rawProtocol,
      providerId: id,
      isCustom: isCustom,
    );

    final rawHeaders = json['customHeaders'] ?? json['headers'];
    final parsedHeaders = <String, String>{};
    if (rawHeaders is Map) {
      for (final entry in rawHeaders.entries) {
        parsedHeaders[entry.key.toString()] = entry.value?.toString() ?? '';
      }
    } else if (rawHeaders is List) {
      for (final item in rawHeaders) {
        if (item is List && item.length >= 2) {
          final k = item[0]?.toString().trim() ?? '';
          if (k.isNotEmpty) parsedHeaders[k] = item[1]?.toString() ?? '';
        }
      }
    }

    final rawStop = json['stop'];
    final parsedStop = rawStop is List
        ? rawStop.map((e) => e.toString()).join(',')
        : (rawStop is String ? rawStop : '');

    final rawExtraBody = json['extraBody'] ?? json['extra_body'];
    final parsedExtraBody = rawExtraBody is Map
        ? jsonEncode(rawExtraBody)
        : (rawExtraBody is String ? rawExtraBody : '');

    final rawTemp = json['temperature'];
    final rawTopP = json['topP'] ?? json['top_p'];
    final rawTopK = json['topK'] ?? json['top_k'];
    final rawMaxTokens = json['maxTokens'] ?? json['max_tokens'];
    final rawPresence = json['presencePenalty'] ?? json['presence_penalty'];
    final rawFrequency = json['frequencyPenalty'] ?? json['frequency_penalty'];
    final rawEffort = json['reasoningEffort'] ?? json['reasoning_effort'];
    final rawBudget = json['reasoningBudget'] ?? json['reasoning_budget'];
    final rawToolChoice = json['toolChoice'] ?? json['tool_choice'];
    final rawParallel =
        json['parallelToolCalls'] ?? json['parallel_tool_calls'];
    final rawModelCaps = json['modelCapabilities'];
    final parsedModelCaps = <String, OxModelCapabilities>{};
    if (rawModelCaps is Map) {
      for (final entry in rawModelCaps.entries) {
        if (entry.value is Map) {
          parsedModelCaps[entry.key.toString()] = OxModelCapabilities.fromJson(
            Map<String, dynamic>.from(entry.value as Map),
          );
        }
      }
    }

    return OxProviderConfig(
      id: id,
      name: json['name'] as String? ?? '自定义 Provider',
      endpoint: json['endpoint'] as String? ?? '',
      models: models,
      selectedModel: selected.isNotEmpty
          ? selected
          : (models.isNotEmpty ? models.first : ''),
      protocol: resolvedProtocol,
      apiKey: json['apiKey'] as String? ?? '',
      authType: json['authType'] as String? ?? '',
      authHeaderName: json['authHeaderName'] as String? ?? '',
      customHeaders: parsedHeaders,
      supportsTools: json['supportsTools'] as bool? ?? true,
      supportsVision: json['supportsVision'] as bool? ?? false,
      supportsThinking: json['supportsThinking'] as bool? ?? false,
      supportsLongContext: json['supportsLongContext'] as bool? ?? false,
      isCustom: isCustom,
      userAdded: json['userAdded'] == true,
      modelCapabilities: parsedModelCaps,
      modelCatalog: _readModelMap(json['modelCatalog'], OxProviderModelInfo.fromJson),
      modelSettings: _readModelMap(json['modelSettings'], OxProviderModelSettings.fromJson),
      thinkingLevel: json['thinkingLevel'] as String? ?? 'auto',
      reasoningEffort: rawEffort is String ? rawEffort : 'auto',
      reasoningBudget: (rawBudget as num?)?.toInt() ?? 0,
      temperature: (rawTemp as num?)?.toDouble(),
      topP: (rawTopP as num?)?.toDouble(),
      topK: (rawTopK as num?)?.toInt() ?? 0,
      maxTokens: (rawMaxTokens as num?)?.toInt() ?? 0,
      presencePenalty: (rawPresence as num?)?.toDouble() ?? 0.0,
      frequencyPenalty: (rawFrequency as num?)?.toDouble() ?? 0.0,
      seed: (json['seed'] as num?)?.toInt() ?? -1,
      stop: parsedStop,
      toolChoice: rawToolChoice is String ? rawToolChoice : 'auto',
      parallelToolCalls: rawParallel is bool ? rawParallel : true,
      nativeToolSearch: json['nativeToolSearch'] == true,
      responsesToolSearch: json['responsesToolSearch'] == true,
      braveSearchKey: json['braveSearchKey'] is String ? json['braveSearchKey'] as String : '',
      webSettings: oxReadWebSettings(json['webSettings']) ??
          (json['deepSeekWebServices'] == false ? oxDefaultWeb : null),
      extraBody: parsedExtraBody,
      timeoutSec: (json['timeoutSec'] as num?)?.toInt() ?? 30,
      maxRetries: (json['maxRetries'] as num?)?.toInt() ?? 2,
    );
  }

  static Map<String, T> _readModelMap<T>(Object? data, T Function(Map) decode) {
    return data is Map
        ? {
            for (final entry in data.entries)
              if (entry.key is String && entry.value is Map)
                entry.key as String: decode(entry.value as Map),
          }
        : {};
  }
}

@immutable
class OxAgentSummary {
  const OxAgentSummary({
    required this.id,
    required this.name,
    this.avatar = '',
    this.providerId = '',
    this.model = '',
    this.voiceProfile,
    this.systemPrompt = '',
    this.characterCardJson = '',
    this.characterBookEnabled = false,
    this.pausedCharacterBookEntries = const {},
    this.standaloneBook,
    this.promptModules = const <OxPromptModule>[],
    this.promptProfiles = const OxPromptProfiles(),
    this.disabledTools = const <String>{},
    this.mcpAutoApprovals = const <String, String>{},
    this.pinned = false,
    this.builtIn = false,
    this.archived = false,
    this.harness = oxHarnessApiBackend,
    this.harnessEndpoint = '',
    this.harnessToken = '',
    this.harnessAuthType = 'bearer',
    this.harnessHeaderName = '',
    this.harnessCustomHeaders = '',
    this.harnessKeyPool = '',
    this.harnessTransport = '',
    this.harnessPermissionMode = '',
    this.harnessCwd = '',
    this.harnessModel = '',
    this.harnessAgent = '',
    this.harnessCompactCommand = '',
    double? temperature,
    int? maxTokens,
    this.topPOverride,
    this.topKOverride,
    this.toolPolicy = 'auto',
  }) : temperatureOverride = temperature,
       maxTokensOverride = maxTokens != null && maxTokens > 0 ? maxTokens : null;

  final String id;
  final String name;

  /// 智能体头像规格：空串为自动首字头像，`emoji:<字符>`、`color:#RRGGBB` 或 `image:<本地路径>`。
  final String avatar;
  final String providerId;
  final String model;
  final OxAgentVoiceProfile? voiceProfile;
  final String systemPrompt;

  /// 原卡的声明式资料，用于再次导出。
  final String characterCardJson;
  final bool characterBookEnabled;

  /// 此 Agent 暂停的原卡条目序号，从零开始。
  final Set<int> pausedCharacterBookEntries;
  final OxAgentBookAttachment? standaloneBook;

  bool get activeBookEnabled => standaloneBook?.enabled ?? characterBookEnabled;
  Set<int> get pausedBookEntries => standaloneBook?.paused ?? pausedCharacterBookEntries;

  bool sameBookSource(OxAgentSummary other) {
    if (id != other.id || characterCardJson != other.characterCardJson) return false;
    final source = standaloneBook?.source;
    final otherSource = other.standaloneBook?.source;
    return source == null || otherSource == null
        ? source == otherSource
        : source.sameFile(otherSource);
  }

  static final _books = Expando<({OxCharacterBook? book})>();
  OxCharacterBook? get characterBook {
    if (standaloneBook case final attached?) return attached.source.book;
    if (characterCardJson.isEmpty) return null;
    final cached = _books[this] ??= (
      book: OxCharacterBook.fromStored(characterCardJson),
    );
    return cached.book;
  }

  final List<OxPromptModule> promptModules;
  final OxPromptProfiles promptProfiles;

  /// 在全局工具策略之外，由此 Agent 单独停用的工具名。
  final Set<String> disabledTools;

  /// MCP 工具的逐项自动执行授权，以稳定的工具标识保存。
  final Map<String, String> mcpAutoApprovals;

  final bool pinned;
  final bool builtIn;
  final bool archived;

  /// 后端标识：`api` 走本地 Provider，其余走宿主桥接。
  final String harness;

  /// 宿主桥接地址，可省略协议头。
  final String harnessEndpoint;

  /// bearer / header 使用的令牌。
  final String harnessToken;

  /// bearer / header / custom / none。
  final String harnessAuthType;

  /// header 鉴权使用的请求头名。
  final String harnessHeaderName;

  /// custom 鉴权直接展开的请求头，JSON 对象字符串。
  final String harnessCustomHeaders;

  /// 多 key 池，逗号或换行分隔。
  final String harnessKeyPool;

  /// 传输层偏好，空表示按地址自动判断。
  final String harnessTransport;

  /// 用户为本机 OpenCode 会话选择的工具审批模式。
  final String harnessPermissionMode;

  /// 桥接侧工作目录。
  final String harnessCwd;

  /// 桥接侧模型名；空表示使用后端默认模型。
  final String harnessModel;

  /// 桥接侧 agent 名（OpenClaw 使用，其余后端忽略）。
  final String harnessAgent;

  /// 自定义 compact 命令模板。
  final String harnessCompactCommand;

  /// 为空时按当前服务商和协议生成请求。
  final double? temperatureOverride;
  final int? maxTokensOverride;
  final double? topPOverride;
  final int? topKOverride;

  double get temperature => temperatureOverride ?? 0.7;
  int get maxTokens => maxTokensOverride ?? 4096;

  /// 工具策略：auto / always / never，与原生编辑器一致。
  final String toolPolicy;

  bool get allowsAppToolCalls => toolPolicy != 'never';

  /// 这个 Agent 是否走宿主桥接。
  bool get usesHarness => harness != oxHarnessApiBackend;

  OxAgentSummary copyWith({
    String? name,
    String? avatar,
    String? providerId,
    String? model,
    OxAgentVoiceProfile? voiceProfile,
    String? systemPrompt,
    bool? characterBookEnabled,
    Set<int>? pausedCharacterBookEntries,
    OxAgentBookAttachment? standaloneBook,
    bool removeStandaloneBook = false,
    List<OxPromptModule>? promptModules,
    OxPromptProfiles? promptProfiles,
    Set<String>? disabledTools,
    Map<String, String>? mcpAutoApprovals,
    bool? pinned,
    bool? builtIn,
    bool? archived,
    String? harness,
    String? harnessEndpoint,
    String? harnessToken,
    String? harnessAuthType,
    String? harnessHeaderName,
    String? harnessCustomHeaders,
    String? harnessKeyPool,
    String? harnessTransport,
    String? harnessPermissionMode,
    String? harnessCwd,
    String? harnessModel,
    String? harnessAgent,
    String? harnessCompactCommand,
    double? temperature,
    int? maxTokens,
    bool inheritTemperature = false,
    bool inheritMaxTokens = false,
    double? topPOverride,
    int? topKOverride,
    bool inheritTopP = false,
    bool inheritTopK = false,
    String? toolPolicy,
  }) {
    return OxAgentSummary(
      id: id,
      name: name ?? this.name,
      avatar: avatar ?? this.avatar,
      providerId: providerId ?? this.providerId,
      model: model ?? this.model,
      voiceProfile: voiceProfile ?? this.voiceProfile,
      systemPrompt: systemPrompt ?? this.systemPrompt,
      promptModules: promptModules ?? this.promptModules,
      promptProfiles: promptProfiles ?? this.promptProfiles,
      characterCardJson: characterCardJson,
      characterBookEnabled: characterBookEnabled ?? this.characterBookEnabled,
      pausedCharacterBookEntries:
          pausedCharacterBookEntries ?? this.pausedCharacterBookEntries,
      standaloneBook: removeStandaloneBook ? null : standaloneBook ?? this.standaloneBook,
      disabledTools: disabledTools ?? this.disabledTools,
      mcpAutoApprovals: mcpAutoApprovals ?? this.mcpAutoApprovals,
      pinned: pinned ?? this.pinned,
      builtIn: builtIn ?? this.builtIn,
      archived: archived ?? this.archived,
      harness: harness ?? this.harness,
      harnessEndpoint: harnessEndpoint ?? this.harnessEndpoint,
      harnessToken: harnessToken ?? this.harnessToken,
      harnessAuthType: harnessAuthType ?? this.harnessAuthType,
      harnessHeaderName: harnessHeaderName ?? this.harnessHeaderName,
      harnessCustomHeaders: harnessCustomHeaders ?? this.harnessCustomHeaders,
      harnessKeyPool: harnessKeyPool ?? this.harnessKeyPool,
      harnessTransport: harnessTransport ?? this.harnessTransport,
      harnessPermissionMode: harnessPermissionMode ?? this.harnessPermissionMode,
      harnessCwd: harnessCwd ?? this.harnessCwd,
      harnessModel: harnessModel ?? this.harnessModel,
      harnessAgent: harnessAgent ?? this.harnessAgent,
      harnessCompactCommand:
          harnessCompactCommand ?? this.harnessCompactCommand,
      temperature: inheritTemperature ? null : temperature ?? temperatureOverride,
      maxTokens: inheritMaxTokens ? null : maxTokens ?? maxTokensOverride,
      topPOverride: inheritTopP ? null : topPOverride ?? this.topPOverride,
      topKOverride: inheritTopK ? null : topKOverride ?? this.topKOverride,
      toolPolicy: toolPolicy ?? this.toolPolicy,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    if (avatar.isNotEmpty) 'avatar': avatar,
    'providerId': providerId,
    'model': model,
    if (voiceProfile case final profile?) 'voiceProfile': profile.toJson(),
    'systemPrompt': systemPrompt,
    if (characterCardJson.isNotEmpty) 'characterCardJson': characterCardJson,
    if (characterBookEnabled) 'characterBookEnabled': true,
    if (standaloneBook != null) 'standaloneBook': standaloneBook!.toJson(),
    if (pausedCharacterBookEntries.isNotEmpty)
      'pausedCharacterBookEntries': (pausedCharacterBookEntries.toList()..sort()),
    if (!promptProfiles.isEmpty || promptProfiles.unreadable != null)
      'promptProfiles': promptProfiles.stored,
    if (promptModules.isNotEmpty)
      'promptModules': promptModules.map((module) => module.toJson()).toList(),
    if (disabledTools.isNotEmpty) 'disabledTools': (disabledTools.toList()..sort()),
    if (mcpAutoApprovals.isNotEmpty) 'mcpAutoApprovals': mcpAutoApprovals,
    'pinned': pinned,
    'builtIn': builtIn,
    'archived': archived,
    'harness': harness,
    'harnessEndpoint': harnessEndpoint,
    'harnessToken': harnessToken,
    'harnessAuthType': harnessAuthType,
    'harnessHeaderName': harnessHeaderName,
    'harnessCustomHeaders': harnessCustomHeaders,
    'harnessKeyPool': harnessKeyPool,
    'harnessTransport': harnessTransport,
    if (harnessPermissionMode.isNotEmpty) 'harnessPermissionMode': harnessPermissionMode,
    'harnessCwd': harnessCwd,
    'harnessModel': harnessModel,
    'harnessAgent': harnessAgent,
    'harnessCompactCommand': harnessCompactCommand,
    if (temperatureOverride != null || maxTokensOverride != null)
      'explicitSampling': true,
    if (temperatureOverride != null) 'temperature': temperatureOverride,
    if (maxTokensOverride != null) 'maxTokens': maxTokensOverride,
    if (topPOverride != null) 'topPOverride': topPOverride,
    if (topKOverride != null) 'topKOverride': topKOverride,
    'toolPolicy': toolPolicy,
  };

  /// 从持久记录还原。
  ///
  /// 旧记录没有 Harness 字段：`harness` 缺省为 `api`，其余为空串，
  /// 因此老配置继续走本地 Provider，行为不变。字段类型异常时同样回退到
  /// 默认值：一条坏记录不能让整个 Agent 列表读不出来。
  factory OxAgentSummary.fromJson(Map<String, dynamic> json) {
    final harness = _readString(json, 'harness').trim();
    final modules = json['promptModules'];
    final disabledTools = json['disabledTools'];
    final mcpAutoApprovals = json['mcpAutoApprovals'];
    final paused = json['pausedCharacterBookEntries'];
    // 旧格式会为每个 Agent 都写入编辑器初始值。
    final explicit = json['explicitSampling'] == true;
    final temp = json['temperature'];
    final limit = json['maxTokens'];
    final p = json['topPOverride'];
    final k = json['topKOverride'];
    return OxAgentSummary(
      id: _readString(json, 'id', fallback: 'ox'),
      name: _readString(json, 'name', fallback: 'Ox 助手'),
      avatar: _readString(json, 'avatar'),
      providerId: _readString(json, 'providerId'),
      model: _readString(json, 'model'),
      voiceProfile: OxAgentVoiceProfile.restore(json['voiceProfile']),
      systemPrompt: _readString(json, 'systemPrompt'),
      promptProfiles: OxPromptProfiles.restore(json['promptProfiles']),
      characterBookEnabled: json['characterBookEnabled'] == true,
      standaloneBook: OxAgentBookAttachment.restore(json['standaloneBook']),
      pausedCharacterBookEntries: paused is List
          ? Set.unmodifiable(paused.whereType<int>().where((i) => i >= 0))
          : const {},
      characterCardJson: json['characterCardJson'] is String
          ? json['characterCardJson'] as String
          : '',
      promptModules: modules is List
          ? List<OxPromptModule>.unmodifiable(
              modules.whereType<Map<String, dynamic>>().map(OxPromptModule.fromJson),
            )
          : const <OxPromptModule>[],
      disabledTools: disabledTools is List
          ? Set<String>.unmodifiable(disabledTools.whereType<String>())
          : const <String>{},
      mcpAutoApprovals: mcpAutoApprovals is Map
          ? Map<String, String>.unmodifiable({
              for (final entry in mcpAutoApprovals.entries)
                if (entry.key is String && entry.value is String)
                  entry.key as String: entry.value as String,
            })
          : const <String, String>{},
      pinned: _readBool(json, 'pinned'),
      builtIn: _readBool(json, 'builtIn'),
      archived: _readBool(json, 'archived'),
      harness: harness.isEmpty ? oxHarnessApiBackend : harness,
      harnessEndpoint: _readString(json, 'harnessEndpoint'),
      harnessToken: _readString(json, 'harnessToken'),
      harnessAuthType: _normalizeAuthType(_readString(json, 'harnessAuthType')),
      harnessHeaderName: _readString(json, 'harnessHeaderName'),
      harnessCustomHeaders: _readString(json, 'harnessCustomHeaders'),
      harnessKeyPool: _readString(json, 'harnessKeyPool'),
      harnessTransport: _readString(json, 'harnessTransport'),
      harnessPermissionMode: _readString(json, 'harnessPermissionMode'),
      harnessCwd: _readString(json, 'harnessCwd'),
      harnessModel: _readString(json, 'harnessModel'),
      harnessAgent: _readString(json, 'harnessAgent'),
      harnessCompactCommand: _readString(json, 'harnessCompactCommand'),
      temperature: temp is num && temp.isFinite && (explicit || temp != 0.7)
          ? temp.toDouble().clamp(0.0, 2.0)
          : null,
      maxTokens: limit is num && limit.isFinite && limit > 0 &&
              (explicit || limit != 4096)
          ? limit.toInt().clamp(1, 200000)
          : null,
      topPOverride: p is num && p >= 0 && p <= 1 ? p.toDouble() : null,
      topKOverride: k is int && k > 0 ? k : null,
      toolPolicy: _normalizeToolPolicy(_readString(json, 'toolPolicy')),
    );
  }

  /// 读取字符串字段；类型不符或缺失时用默认值。
  static String _readString(
    Map<String, dynamic> json,
    String key, {
    String fallback = '',
  }) {
    final value = json[key];
    return value is String ? value : fallback;
  }

  /// 工具策略归一：空或未知按 auto，与原生实现一致。
  static String _normalizeToolPolicy(String? raw) {
    final value = (raw ?? '').trim().toLowerCase();
    switch (value) {
      case 'auto':
      case 'always':
      case 'never':
        return value;
      default:
        return 'auto';
    }
  }

  /// 读取布尔字段；类型不符或缺失时按 false。
  static bool _readBool(Map<String, dynamic> json, String key) {
    final value = json[key];
    return value is bool ? value : false;
  }

  /// 鉴权方式归一：空或未知按 bearer，与原生实现一致。
  static String _normalizeAuthType(String? raw) {
    final value = (raw ?? '').trim().toLowerCase();
    switch (value) {
      case 'header':
      case 'custom':
      case 'none':
      case 'bearer':
        return value;
      default:
        return 'bearer';
    }
  }
}

typedef OxTurnPromptBuilder = OxProfileDelivery Function(
  OxAgentSummary current,
  String source,
  List<Map<String, dynamic>> messages, {
  Set<String>? excludedTools,
  void Function(bool Function(OxAgentSummary))? onRecallAuthorization,
});

typedef OxScheduleReminderWriter =
    OxWorkflowRule Function({
      required String name,
      required String agent,
      required String session,
      required String prompt,
      required DateTime at,
      String? sourceKey,
    });

typedef OxScheduleFollowUpWriter =
    OxWorkflowRule Function(
      OxFollowUpRequest request, {
      required String agent,
      required String session,
      required String sourceKey,
    });

class OxAppProviders extends ChangeNotifier {
  static const maxNicknameLength = 24;

  OxAppProviders({
    OxThemeVariant initialTheme = OxThemeVariant.paperInk,
    this.persistence,
    OxHarnessService? harnessService,
    this._desktopWindowControl,
    this._providedAgentAccounts,
    this._providedDeviceUsage,
    OxMcpOAuthService? mcpOAuth,
  }) : themeController = OxThemeController(initialTheme),
       mcpOAuth = mcpOAuth ?? OxMcpOAuthService(),
       // ignore: prefer_initializing_formals
       _harnessService = harnessService {
    themeController.addListener(_handleThemeChanged);
    persistence?.onVaultErrorChanged = _handleVaultErrorChanged;
    _lastCredentialError = persistence?.lastVaultError;
    _seedDefaultsIfEmpty();
    notificationSync.onPersistedChange = _persistNotificationSync;
    addListener(guiActivity.configurationChanged);
  }

  void _persistNotificationSync() {
    if (_disposed) return;
    persistence?.saveSync(_composeStateMap());
  }

  final OxThemeController themeController;
  final OxMcpOAuthService mcpOAuth;
  late final OxThemeSkinService themeSkinService =
      OxThemeSkinService.fromStatePath(persistence?.filePath ?? '');
  final OxPersistenceService? persistence;
  List<OxLegacyGroupHistory> _legacyGroupHistory = const [];
  List<OxLegacyGroupHistory> get legacyGroupHistory => _legacyGroupHistory;

  Future<bool> removeLegacyGroupHistory(String id) async {
    final disk = persistence;
    if (disk == null || _disposed) return false;
    var removed = false;
    await disk.migrateLegacyAndroidState((current) async {
      final groups = current[oxLegacyGroupHistoryKey];
      if (groups is! List) return null;
      final remaining = [
        for (final row in groups)
          if (row is! Map || row['id'] != id) row,
      ];
      if (remaining.length == groups.length) return null;
      removed = true;
      return {...current, oxLegacyGroupHistoryKey: remaining};
    });
    if (!removed || _disposed) return false;
    _legacyGroupHistory = OxLegacyGroupHistory.readAll(
      disk.loadSync()[oxLegacyGroupHistoryKey],
    );
    notifyListeners();
    return true;
  }
  late final OxAssessmentStore assessmentStore = OxAssessmentStore(
    persistence?.filePath,
  );
  late final OxAgentDiaryStore agentDiaryStore = OxAgentDiaryStore(
    persistence?.filePath,
  );
  late final agentReading = OxAgentReadingStore(persistence?.filePath, workspaceStore);
  late final agentPresence = OxAgentPresence(agentReading, workspaceStore);
  final OxAgentAccountsService? _providedAgentAccounts;
  late final OxAgentAccountsService agentAccounts = _providedAgentAccounts ??
      OxAgentAccountsService(
        OxAgentAccountStore(persistence?.filePath),
        isAgentActive: (id) => activeAgentById(id) != null,
      );
  final OxDeviceUsageSharing? _providedDeviceUsage;
  late final OxDeviceUsageSharing deviceUsage = _providedDeviceUsage ??
      OxDeviceUsageSharing(isAgentActive: (id) => activeAgentById(id) != null);
  late final OxGuiHandoffDrafts guiHandoffDrafts = OxGuiHandoffDrafts(
    persistence?.filePath,
  );
  late final OxGuiActivityMonitor guiActivity = OxGuiActivityMonitor(
    service: () => harnessService,
    configurationOf: (agentId) {
      final agent = activeAgentById(agentId);
      return agent == null || !agentUsesHarness(agent) ||
              persistence?.hasPendingUnlock == true
          ? null
          : resolveHarnessConfig(agent);
    },
    persist: () => persistence?.saveSync(_composeStateMap()),
  );
  late final OxWaifuStore waifuStore = OxWaifuStore(
    persistence?.filePath,
    beforeEdit: (id) {
      if (_waifuRestoreError != null) {
        persistence?.recoverWaifuRulesSync(waifuStore, owner: id);
      }
    },
  );
  String? _waifuRestoreError;
  int _waifuRetained = 0;

  void _recoverWaifuRules(Map<String, dynamic>? state, {bool failOnError = false}) {
    _waifuRetained = 0;
    _waifuRestoreError = null;
    if (state?[OxBackupWaifu.pendingKey] == null) return;
    try {
      _waifuRetained = persistence!.recoverWaifuRulesSync(waifuStore);
    } on Exception {
      _waifuRestoreError = '备份已保存，切句规则待恢复。请检查可用空间和文件权限后重试。';
      if (failOnError) throw FormatException(_waifuRestoreError!);
    }
  }

  OxReplyMode _replyMode = OxReplyMode.off;
  OxReplyMode get replyMode => _replyMode;

  void updateReplyMode(OxReplyMode mode) {
    if (mode == _replyMode) return;
    _replyMode = mode;
    persistNow();
    notifyListeners();
  }

  bool _disposed = false;
  bool _suppressThemeSave = false;
  String? _lastCredentialError;
  String? _appliedWorkflowImport;
  String? _pendingWorkflowImport;
  String? workflowRestoreError;
  void Function(Map<String, dynamic>?)? onWorkflowBackupRestored;
  OxAgentContactBinding? agentContact;
  OxScheduleReminderWriter? onScheduleReminder;
  OxScheduleFollowUpWriter? onScheduleFollowUp;

  void _restoreWorkflowBackup(Map<String, dynamic>? state) {
    final path = persistence?.filePath;
    _pendingWorkflowImport = null;
    if (state == null || path == null || state[OxWorkflowBackup.pendingKey] == null) {
      workflowRestoreError = null;
      return;
    }
    final pending = state[OxWorkflowBackup.pendingKey];
    if (pending is Map && _appliedWorkflowImport != null && pending['id'] == _appliedWorkflowImport) {
      workflowRestoreError = null;
      return;
    }
    try {
      _appliedWorkflowImport = OxWorkflowBackup.recover(path, state);
      workflowRestoreError = null;
    } catch (_) {
      workflowRestoreError = '备份已保存，工作流待恢复。请检查可用空间和写入权限后重试。';
      if (pending case {'id': final String id}) _pendingWorkflowImport = id;
      return;
    }
    onWorkflowBackupRestored?.call(pending is Map && pending['chatSessions'] == true ? state : null);
  }

  String? get pendingWorkflowImport => _pendingWorkflowImport;

  bool workflowBackupApplied(String id) => _appliedWorkflowImport == id;

  void ensureWorkflowBackupRestored({String? expectedImport}) {
    if (expectedImport != null && workflowBackupApplied(expectedImport)) return;
    final current = persistence?.loadSync();
    if (expectedImport != null) {
      final pending = current?[OxWorkflowBackup.pendingKey];
      if (pending is! Map || pending['id'] != expectedImport) {
        throw const FormatException('待恢复的工作流已变更，请重新打开备份页。');
      }
    }
    final previous = _pendingWorkflowImport;
    final applied = _appliedWorkflowImport;
    _restoreWorkflowBackup(current);
    if (!_disposed && (previous != _pendingWorkflowImport || applied != _appliedWorkflowImport)) {
      notifyListeners();
    }
    if (workflowRestoreError case final String message) throw FormatException(message);
  }

  /// 最近一次凭据加解密、密文校验或持久化失败原因；正常时为 null。
  String? get lastCredentialError => _lastCredentialError;

  /// 当前检测到损坏或不可解密密文的槽位映射（只读）。
  Map<String, String> get corruptedCredentialSlots =>
      persistence?.corruptedSlots ?? const <String, String>{};

  void clearCredentialError() {
    if (_lastCredentialError == null) return;
    _lastCredentialError = null;
    if (!_disposed) notifyListeners();
  }

  void _handleVaultErrorChanged(String? error) {
    if (_disposed || _lastCredentialError == error) return;
    _lastCredentialError = error;
    notifyListeners();
  }

  /// 外部注入的 Harness 服务。为空时按持久化路径惰性建立。
  OxHarnessService? _harnessService;
  OxDesktopHarnessHost? _desktopHost;

  /// 本实例是否拥有 Harness 服务（决定 dispose 时是否清理）。
  bool _ownsHarnessService = false;

  /// 工具注册表：保存工具清单、授权策略与启用状态。
  final OxToolRegistry toolRegistry = OxToolRegistry();
  late final OxOperitChatTools? operitChatTools = persistence == null
      ? null
      : OxOperitChatTools(OxOperitPackageStore(statePath: persistence!.filePath), toolRegistry);

  late final OxOperitPromptPipeline? operitPromptPipeline = persistence == null
      ? null
      : OxOperitPromptPipeline(
          OxOperitPromptGrants(persistence!.filePath),
          OxOperitPromptRunner(
            operitChatTools!.store,
            readAppLanguage: () => appLanguage,
          ),
        );
  late final OxOperitToolLifecycle? operitToolLifecycle = operitPromptPipeline == null
      ? null
      : OxOperitToolLifecycle(operitPromptPipeline!.grants, operitPromptPipeline!.runner);

  int _operitPackagesRevision = 0;
  int get operitPackagesRevision => _operitPackagesRevision;

  Future<void> setOperitPackageEnabled(
    OxInstalledOperitPackage package, {
    required bool enabled,
  }) => _enqueueConfirmedMutation(() async {
    final tools = operitChatTools!;
    final current = tools.store.currentInstallation(package);
    if (tools.isEnabled(package) == enabled) return;
    if (enabled && current.requiresTypeScript) {
      await tools.store.readExecutable(current);
    }
    await _saveOperitChange(package.key, package.sourceDigest, (tools) {
      if (enabled) {
        tools.enable(package);
      } else {
        for (final spec in tools.entriesFor(package)) {
          tools.registry.setEnabled(spec.name, false);
        }
      }
    });
  });

  Future<void> registerGrantedOperitTools(OxInstalledOperitPackage package) =>
      _enqueueConfirmedMutation(() async {
        final tools = operitChatTools!;
        final current = tools.store.currentInstallation(package);
        if (tools.missingGrantedLinuxTools(current).isEmpty) return;
        await _saveOperitChange(package.key, package.sourceDigest, (staged) {
          final latest = staged.store.currentInstallation(package);
          for (final spec in staged.missingGrantedLinuxTools(latest)) {
            staged.registry.upsert(spec);
          }
        });
      });

  Future<void> setOperitToolPolicy(
    OxToolSpec spec, {
    bool? enabled,
    OxToolPolicy? policy,
  }) => _enqueueConfirmedMutation(() async {
    final package = operitChatTools!.store.find(spec.server.split(':').first);
    if (package == null ||
        !operitChatTools!
            .entriesFor(package)
            .any((entry) => entry.name == spec.name)) {
      throw const FormatException('工具包已更改，请重新打开');
    }
    await _saveOperitChange(package.key, package.sourceDigest, (tools) {
      final current = tools.registry.byName(spec.name);
      if (current == null || current.server != spec.server) {
        throw const FormatException('工具包已更改，请重新打开');
      }
      tools.registry.upsert(current.copyWith(enabled: enabled, policy: policy));
    });
  });

  Future<void> _saveOperitChange(
    String key,
    String? expectedDigest,
    void Function(OxOperitChatTools) change,
  ) async {
    final tools = operitChatTools!;
    late OxOperitChatTools staged;
    String? legacyDigest;
    await persistence!.saveToolRegistryConfirmed(
      _composeStateMap(),
      registryAtCommit: () {
        final installed = tools.store.find(key);
        if (installed?.sourceDigest != expectedDigest) {
          throw const FormatException('工具包已更改，请重新打开');
        }
        legacyDigest = installed?.needsIndexUpdate == true
            ? expectedDigest
            : null;
        staged = OxOperitChatTools(
          tools.store,
          OxToolRegistry(initial: toolRegistry.toJson()),
        );
        change(staged);
        return staged.registry.toJson();
      },
      publish: () =>
          tools.publishPackage(key, staged, legacyDigest: legacyDigest),
    );
    if (!_disposed) notifyListeners();
  }

  Future<void> installOperitPackage(
    OxOperitPackageDraft draft, {
    OxInstalledOperitPackage? replacing,
  }) => _enqueueConfirmedMutation(() async {
    final store = operitChatTools!.store;
    await store.install(
      draft,
      replaceDigest: replacing?.sourceDigest,
      replacingSnapshot: replacing,
      confirmReplacement: replacing?.sourceDigest == draft.sourceDigest
          ? null
          : (commit) => _changeInstalledOperitPackage(
              store.keyFor(draft),
              replacing,
              commit,
            ),
    );
    _operitPackagesRevision++;
    if (!_disposed) notifyListeners();
  });

  Future<void> removeOperitPackage(OxInstalledOperitPackage package) =>
      _enqueueConfirmedMutation(() async {
        await _changeInstalledOperitPackage(
          package.key,
          package,
          () => operitChatTools!.store.removeSync(package),
        );
        _operitPackagesRevision++;
        if (!_disposed) notifyListeners();
      });

  Future<void> _changeInstalledOperitPackage(
    String key,
    OxInstalledOperitPackage? installed,
    void Function() commit,
  ) async {
    final tools = operitChatTools!;
    final previous = tools.entriesForKey(key).toList();
    // 旧版本可能只清理了运行时注册表。重装相同原件前也要检查磁盘授权。
    if (previous.isEmpty) {
      final raw = persistence!.loadSync()['toolRegistry'];
      final saved = OxToolRegistry();
      if (raw is Map<String, dynamic>) saved.restore(raw);
      if (raw is String) saved.restoreFromString(raw);
      if (OxOperitChatTools(tools.store, saved).entriesForKey(key).isEmpty) {
        commit();
        return;
      }
    }
    await _saveOperitChange(
      key,
      installed?.sourceDigest,
      (tools) => tools.forget(key),
    );
    try {
      commit();
    } on Exception {
      if (installed != null &&
          previous.isNotEmpty &&
          tools.store.find(key)?.sourceDigest == installed.sourceDigest) {
        await _saveOperitChange(key, installed.sourceDigest, (tools) {
          for (final spec in previous) {
            if (spec.server.startsWith('$key:${installed.sourceDigest}:')) {
              tools.registry.upsert(spec);
            }
          }
        });
      }
      rethrow;
    }
  }

  bool _builtinToolsEnabled = false;
  ({
    Object owner,
    List<OxMemoryRecord> Function(String agent) read,
    OxDreamingChatSource Function(String agent) evidence,
  })? _chatMemory;

  void bindChatMemory(
    Object owner,
    List<OxMemoryRecord> Function(String agent) readSummaries,
    OxDreamingChatSource Function(String agent) readEvidence,
  ) {
    _chatMemory = (owner: owner, read: readSummaries, evidence: readEvidence);
  }

  void unbindChatMemory(Object owner) {
    if (identical(_chatMemory?.owner, owner)) _chatMemory = null;
  }

  List<OxMemoryRecord> memorySessionSummaries(String agent) =>
      activeAgentById(agent) == null ? const [] : _chatMemory?.read(agent) ?? const [];

  OxMemoryRecord? memorySessionSummary(String agent, String id) =>
      id.startsWith('chat:')
      ? memorySessionSummaries(agent).where((row) => row.id == id).singleOrNull
      : null;

  /// 是否已在运行态挂载内置本机工具与 `OX.md` 上下文清单。
  bool get builtinToolsEnabled => _builtinToolsEnabled;

  /// 登记内置本机工具并绑定真实 Store 执行器（不覆盖用户已自定义的策略与开关）。
  void ensureBuiltinTools() {
    OxBuiltinTools.registerMissingSpecs(toolRegistry);
    OxSkillReadTool.bind(toolExecutor, skillStore);
    OxAgentIdentityTool.bind(
      toolExecutor,
      registry: toolRegistry,
      statePath: persistence?.filePath,
      current: (id) {
        final self = activeAgentById(id);
        return self == null ? null : (name: self.name, avatar: self.avatar);
      },
      save: (id, before, after, checkCurrent) => _enqueueConfirmedMutation(
        () => _saveAgentLocked(id, (agent) {
          checkCurrent();
          if (agent == null || agent.archived ||
              agent.name != before.name || agent.avatar != before.avatar) {
            return null;
          }
          return agent.copyWith(name: after.name, avatar: after.avatar);
        }),
      ),
    );
    OxBuiltinTools.bindHandlers(
      executor: toolExecutor,
      memoryStore: memoryStore,
      homeAppsStore: homeAppsStore,
      workspaceStore: workspaceStore,
      workspaceDocumentIndex: workspaceDocumentIndex,
      isCurrentWorkspaceFile: isCurrentWorkspaceFile,
      activeAgentId: () => _currentAgentId,
      embeddingModel: () => _embeddingModel,
      readSessionSummaries: memorySessionSummaries,
      readChatEvidence: (agent) => _chatMemory?.evidence(agent),
      onMutated: () {
        persistNow();
        if (!_disposed) notifyListeners();
      },
      onMemoryMutated: notifyMemoryChanged,
      saveWorkspace: saveWorkspaceFile,
      askAssessment: (arguments, _, ask, checkCurrent) =>
          OxAssessmentChat.ask(assessmentStore, arguments, ask, checkCurrent),
    );
    toolExecutor.registerHandler(
      OxAssessmentChat.catalogTool.name,
      (arguments) => OxAssessmentChat.read(assessmentStore, arguments),
    );
    toolExecutor.registerCancellableLocalHandler(
      OxMcpConnectTool.name,
      (arguments, owner, _, checkCurrent, invocation) async {
        final request = invocation?.requestMcpConnection;
        if (owner == null || invocation == null || invocation.workflow || request == null) {
          throw const OxToolExecutionError('请在所属 Agent 的聊天中连接 MCP 服务。');
        }
        try {
          final task = OxMcpConnectTool.parse(arguments);
          checkCurrent();
          final result = await request(task, checkCurrent);
          checkCurrent();
          return (text: result, memorySources: null, image: null);
        } on FormatException catch (error) {
          throw OxToolExecutionError(error.message);
        }
      },
    );
    toolExecutor.registerCancellableLocalHandler(
      OxCredentialRequestTool.name,
      (arguments, owner, _, checkCurrent, invocation) async {
        final request = invocation?.requestCredential;
        if (owner == null ||
            invocation == null ||
            invocation.workflow ||
            request == null) {
          throw const OxToolExecutionError('请在所属 Agent 的聊天中授权凭据。');
        }
        try {
          final purpose = OxCredentialRequestTool.parse(arguments);
          checkCurrent();
          final result = await request(purpose, checkCurrent);
          checkCurrent();
          return (text: result, memorySources: null, image: null);
        } on FormatException catch (error) {
          throw OxToolExecutionError(error.message);
        }
      },
    );
    toolExecutor.registerCancellableLocalHandler(
      OxAgentContactTool.name,
      (arguments, owner, _, checkCurrent, invocation) async {
        final binding = agentContact;
        if (owner == null || invocation == null || invocation.workflow || binding == null) {
          throw const OxToolExecutionError('请在已授权主动联系的会话中安排。');
        }
        checkCurrent();
        try {
          return (
            text: binding.execute(owner.agentId, owner.sessionId, invocation.turnId, arguments),
            memorySources: null, image: null,
          );
        } on FormatException catch (e) {
          throw OxToolExecutionError(e.message);
        } on StateError catch (e) {
          throw OxToolExecutionError(e.message);
        }
      },
    );
    toolExecutor.registerCancellableLocalHandler(
      OxScheduleReminderTool.name,
      (arguments, owner, _, checkCurrent, invocation) async {
        final schedule = onScheduleReminder;
        if (owner == null || invocation == null || invocation.workflow || schedule == null) {
          throw const OxToolExecutionError('请在所属 Agent 的聊天中确认提醒。');
        }
        try {
          final request = OxScheduleReminderTool.parse(arguments);
          final at = request.timeAtConfirmation(DateTime.now());
          final source = OxHarnessDigest.sha256Hex(jsonEncode([
            OxScheduleReminderTool.name,
            owner.agentId,
            owner.sessionId,
            invocation.turnId,
            invocation.replayId ?? invocation.callId,
            invocation.sourceMessageDigest,
          ]));
          checkCurrent();
          final rule = schedule(
            name: request.title,
            agent: owner.agentId,
            session: owner.sessionId,
            prompt: request.reminder,
            at: at,
            sourceKey: source,
          );
          final original = DateTime.fromMillisecondsSinceEpoch(rule.onceAtMs!, isUtc: true);
          return (
            text: jsonEncode({
              'id': rule.id,
              'at': original.toIso8601String(),
              'status': rule.enabled ? 'scheduled' : 'recorded',
            }),
            memorySources: null,
            image: null,
          );
        } on FormatException catch (error) {
          throw OxToolExecutionError(error.message);
        } on StateError catch (error) {
          throw OxToolExecutionError(error.message);
        }
      },
    );
    toolExecutor.registerCancellableLocalHandler(
      OxScheduleFollowUpTool.name,
      (arguments, owner, _, checkCurrent, invocation) async {
        final schedule = onScheduleFollowUp;
        if (owner == null || invocation == null || invocation.workflow ||
            schedule == null) {
          throw const OxToolExecutionError('请在所属 Agent 的聊天中确认跟进。');
        }
        try {
          final request = OxScheduleFollowUpTool.parse(arguments);
          final sourceKey = OxHarnessDigest.sha256Hex(jsonEncode([
            OxScheduleFollowUpTool.name,
            owner.agentId,
            owner.sessionId,
            invocation.turnId,
            invocation.replayId ?? invocation.callId,
            invocation.sourceMessageDigest,
          ]));
          checkCurrent();
          final rule = schedule(
            request,
            agent: owner.agentId,
            session: owner.sessionId,
            sourceKey: sourceKey,
          );
          return (
            text: jsonEncode({
              'id': rule.id,
              'status': rule.enabled ? 'scheduled' : 'recorded',
              if (rule.nextMs case final next?)
                'next_at': DateTime.fromMillisecondsSinceEpoch(
                  next,
                  isUtc: true,
                ).toIso8601String(),
            }),
            memorySources: null,
            image: null,
          );
        } on FormatException catch (error) {
          throw OxToolExecutionError(error.message);
        } on StateError catch (error) {
          throw OxToolExecutionError(error.message);
        }
      },
    );
    toolExecutor.registerCancellableLocalHandler(
      oxDeviceUsageToolName,
      (arguments, owner, _, checkCurrent, invocation) async {
        final accept = invocation?.onDeviceUsageRead;
        if (owner == null || accept == null || invocation?.workflow == true) {
          throw const OxToolExecutionError('请在所属 Agent 的聊天中确认设备使用分享。');
        }
        if (arguments.isNotEmpty) {
          throw const OxToolExecutionError('设备使用分享无需参数。');
        }
        try {
          final read = await deviceUsage.readToday(owner.agentId, checkCurrent);
          checkCurrent();
          accept(read);
          return (text: jsonEncode(read.summary), memorySources: null, image: null);
        } on OxDeviceUsageException catch (error) {
          throw OxToolExecutionError(error.message);
        }
      },
    );
    toolExecutor.registerCancellableLocalHandler(
      OxAgentAccountsTool.name,
      (arguments, owner, _, checkCurrent, invocation) async {
        if (owner == null || invocation == null) {
          throw const OxToolExecutionError('请在所属 Agent 的会话中使用账号。');
        }
        try {
          final output = await OxAgentAccountsTool.run(
            agentAccounts,
            arguments,
            agentId: owner.agentId,
            sessionId: owner.sessionId,
            workflow: invocation.workflow,
            draftId: OxAgentAccountsTool.draftId(
              agent: owner.agentId,
              session: owner.sessionId,
              turn: invocation.turnId,
              call: invocation.replayId ?? invocation.callId,
              sourceDigest: invocation.sourceMessageDigest,
            ),
            checkCurrent: checkCurrent,
          );
          return (text: output, memorySources: null, image: null);
        } on OxAgentAccountException catch (error) {
          throw OxToolExecutionError(error.message);
        }
      },
    );
    toolExecutor.registerCancellableLocalHandler(
      OxAgentDiaryTool.readName,
      (arguments, owner, _, checkCurrent, invocation) async {
        final share = invocation?.sharedDiary;
        if (owner == null || share == null || invocation?.workflow == true ||
            share.scope.agentId != owner.agentId || share.scope.sessionId != owner.sessionId) {
          throw const OxToolExecutionError('请在日记已分享的对话中读取。');
        }
        try {
          final output = await OxAgentDiaryTool.readShared(
            agentDiaryStore,
            share.scope,
            arguments,
            checkCurrent: checkCurrent,
            record: share.record,
          );
          return (text: output, memorySources: null, image: null);
        } on OxAgentDiaryException catch (error) {
          throw OxToolExecutionError(error.message);
        } on FormatException catch (error) {
          throw OxToolExecutionError(error.message);
        }
      },
    );
    toolExecutor.registerCancellableLocalHandler(
      OxAgentDiaryTool.visibilityName,
      (arguments, owner, _, checkCurrent, invocation) async {
        if (owner == null || invocation == null || invocation.workflow ||
            activeAgentById(owner.agentId) == null) {
          throw const OxToolExecutionError('请在所属 Agent 的会话中管理日记。');
        }
        try {
          final output = await OxAgentDiaryTool.updateVisibility(
            agentDiaryStore, owner.agentId, arguments, checkCurrent: checkCurrent,
          );
          return (text: output, memorySources: null, image: null);
        } on OxAgentDiaryException catch (error) {
          throw OxToolExecutionError(error.message);
        } on FormatException catch (error) {
          throw OxToolExecutionError(error.message);
        }
      },
    );
    toolExecutor.registerCancellableLocalHandler(
      OxAgentDiaryTool.name,
      (arguments, owner, _, checkCurrent, invocation) async {
        if (owner == null || invocation == null) {
          throw const OxToolExecutionError('请在所属 Agent 的会话中写日记。');
        }
        try {
          final note = OxAgentDiaryTool.parse(arguments);
          final receipt = await agentDiaryStore.append(
            agentId: owner.agentId,
            id: OxAgentDiaryTool.entryId(
              agent: owner.agentId,
              session: owner.sessionId,
              turn: invocation.turnId,
              call: invocation.replayId ?? invocation.callId,
              sourceDigest: invocation.sourceMessageDigest,
            ),
            title: note.title,
            markdown: note.markdown,
            isPrivate: note.isPrivate,
            checkCurrent: checkCurrent,
          );
          return (
            text: jsonEncode({
              'id': receipt.id,
              'createdAtMs': receipt.createdAtMs,
              'status': receipt.removed ? 'removed' : 'saved',
              if (receipt.isPrivate) 'private': true,
            }),
            memorySources: null,
            image: null,
          );
        } on OxAgentDiaryException catch (error) {
          throw OxToolExecutionError(error.message);
        } on FormatException catch (error) {
          throw OxToolExecutionError(error.message);
        }
      },
    );
    for (final tool in [OxAgentActivityTool.name, OxAgentActivityTool.shareName]) {
      toolExecutor.registerCancellableLocalHandler(
        tool,
        (arguments, owner, _, checkCurrent, invocation) async {
          if (owner == null || invocation == null) {
            throw const OxToolExecutionError('请在所属 Agent 的会话中查看个人空间。');
          }
          try {
            checkCurrent();
            final result = tool == OxAgentActivityTool.name
                ? await OxAgentActivityTool.read(
                    workspaceStore,
                    agentAccounts,
                    arguments,
                    agentId: owner.agentId,
                    checkCurrent: checkCurrent,
                    reading: agentReading,
                  )
                : jsonEncode(OxAgentActivityTool.share(
                    workspaceStore,
                    arguments,
                    agentId: owner.agentId,
                    checkCurrent: checkCurrent,
                  ).toJson());
            checkCurrent();
            return (text: result, memorySources: null, image: null);
          } on FormatException catch (error) {
            throw OxToolExecutionError(error.message);
          } on StateError catch (error) {
            throw OxToolExecutionError(error.message);
          }
        },
      );
    }
    toolExecutor.registerCancellableLocalHandler(
      OxAgentReadingTool.name,
      (arguments, owner, _, checkCurrent, invocation) async {
        final record = invocation?.onReadingPage;
        if (owner == null || record == null) {
          throw const OxToolExecutionError('请在所属 Agent 的会话中使用阅读资料。');
        }
        try {
          final result = await OxAgentReadingTool.execute(
            agentReading,
            workspaceStore,
            arguments,
            agentId: owner.agentId,
            checkCurrent: checkCurrent,
          );
          if (result.page case final page?) record(page);
          return (text: result.output, memorySources: null, image: null);
        } on OxAgentReadingException catch (error) {
          throw OxToolExecutionError(error.message);
        } on FormatException catch (error) {
          throw OxToolExecutionError(error.message);
        } on StateError catch (error) {
          throw OxToolExecutionError(error.message);
        }
      },
    );
    toolExecutor.registerCancellableLocalHandler(
      OxWorkspacePublish.name,
      (arguments, owner, _, checkCurrent, invocation) async {
        if (owner == null || invocation == null) {
          throw const OxToolExecutionError('请在所属的对话中发布作品。');
        }
        try {
          final candidate = OxWorkspacePublish.prepare(
            arguments,
            agentId: owner.agentId,
            sessionId: owner.sessionId,
            messageId: invocation.messageId,
            turnId: invocation.turnId,
            sourceMessageDigest: invocation.sourceMessageDigest,
            callId: invocation.replayId ?? invocation.callId,
          );
          final file = await saveWorkspaceFile(
            candidate,
            newCopy: true,
            reuseArtifactSource: true,
            checkCurrent: checkCurrent,
          );
          final link = OxWorkspaceArtifactLink(id: file.publication!.id, path: file.path);
          return (text: jsonEncode(link.toJson()), memorySources: null, image: null);
        } on FormatException catch (error) {
          throw OxToolExecutionError(error.message);
        } on FileSystemException {
          throw const OxToolExecutionError('作品未保存，请检查文件权限与存储空间。');
        }
      },
    );
    if (OxPhoneDisplayTools.isAndroid) {
      const spec = OxPhoneDisplayTools.spec;
      final saved = toolRegistry.byName(spec.name);
      if (saved == null) {
        toolRegistry.upsert(spec);
      } else if (saved.source == OxToolSource.builtin &&
          !identical(saved.inputSchema, spec.inputSchema)) {
        toolRegistry.upsert(saved.copyWith(
          description: spec.description,
          inputSchema: spec.inputSchema,
        ));
      }
      OxPhoneDisplayTools.bind(toolExecutor, captureStore: phoneDisplayCaptures);
    }
    if (Platform.isAndroid) {
      final files = OxPhoneFilesTool.spec;
      if (toolRegistry.byName(files.name) == null) toolRegistry.upsert(files);
      OxPhoneFilesTool.bind(toolExecutor);
    }
    for (final spec in OxProviderWebTool.specs) {
      if (toolRegistry.byName(spec.name) == null) toolRegistry.upsert(spec);
    }
    OxProviderWebTool.bind(toolExecutor, _providerWebServices);
    if (toolRegistry.byName(OxDeepSeekOcrTool.name) == null) {
      toolRegistry.upsert(OxDeepSeekOcrTool.spec);
    }
    OxDeepSeekOcrTool.bind(
      toolExecutor,
      findProvider: _sharedOcrProvider,
      workspaceStore: workspaceStore,
      originalFiles: workspaceOriginalFiles,
    );
    if (desktopBrowser case final browser?) {
      if (toolRegistry.byName(OxBrowserTool.name) == null) {
        toolRegistry.upsert(OxBrowserTool.spec);
      }
      OxBrowserTool.bind(toolExecutor, browser);
    }
    if (desktopWindowControl case final control?) {
      if (toolRegistry.byName(OxDesktopWindowTool.name) == null) toolRegistry.upsert(OxDesktopWindowTool.spec);
      OxDesktopWindowTool.bind(toolExecutor, control);
    }
    _builtinToolsEnabled = true;
  }

  OxProviderConfig? _sharedOcrProvider(String agentId) {
    if (!permNetAccess) return null;
    final agent = activeAgentById(agentId);
    if (agent == null ||
        agentUsesHarness(agent) ||
        agent.disabledTools.contains(OxDeepSeekOcrTool.name) ||
        toolRegistry.denyReason(OxDeepSeekOcrTool.name) != null) {
      return null;
    }
    return sharedToolProviderFor('ocr');
  }

  OxProviderConfig? _providerWebServices(
    String tool,
    String agentId,
    String? providerId,
  ) {
    if (!permNetAccess) return null;
    final agent = activeAgentById(agentId);
    if (agent == null ||
        agentUsesHarness(agent) ||
        agent.disabledTools.contains(OxProviderWebTool.name) ||
        agent.disabledTools.contains(tool) ||
        toolRegistry.denyReason(OxProviderWebTool.name) != null ||
        toolRegistry.denyReason(tool) != null) {
      return null;
    }
    final own = providerId == null
        ? resolveProviderForAgent(agent)
        : _providers.where((p) => p.id == providerId).firstOrNull;
    if (tool == OxProviderWebTool.search || tool == OxProviderWebTool.fetch) {
      final shared = sharedToolProviderFor(tool);
      final isSearch = tool == OxProviderWebTool.search;
      final ownEngine = own == null || !own.hasConfiguredEndpoint
          ? OxWebEngine.off
          : (isSearch ? own.web.search : own.web.fetch);
      final ownExplicitCustom =
          own != null &&
          own.hasConfiguredEndpoint &&
          own.webSettings != null &&
          (isSearch ? own.webSettings!.search : own.webSettings!.fetch) !=
              OxWebEngine.auto &&
          (isSearch ? own.webSettings!.search : own.webSettings!.fetch) !=
              OxWebEngine.off;
      final ownOfficialActive =
          own != null &&
          OxDeepSeekAppApi.isOfficial(own) &&
          own.web != oxNoWeb &&
          ownEngine != OxWebEngine.off;
      if (shared != null && !ownExplicitCustom && !ownOfficialActive) {
        return shared.copyWith(
          webSettings: (
            search: sharedToolProviderFor('web_search') != null
                ? OxWebEngine.provider
                : OxWebEngine.off,
            fetch: sharedToolProviderFor('web_fetch') != null
                ? OxWebEngine.provider
                : OxWebEngine.off,
            instance: '',
          ),
        );
      }
    }
    final provider = own;
    if (provider == null ||
        !provider.hasConfiguredEndpoint ||
        provider.web == oxNoWeb) {
      return null;
    }
    if (provider.web.search == OxWebEngine.brave &&
        provider.braveSearchKey.isNotEmpty &&
        _providers.any((p) => p.apiKey.trim() == provider.braveSearchKey)) {
      return provider.copyWith(braveSearchKey: '');
    }
    return provider;
  }

  late final OxToolExecutor toolExecutor = OxToolExecutor(
    registry: toolRegistry,
    mcpTools: mcpChatTools,
    operitHandler: operitChatTools?.execute,
    agentPresence: agentPresence,
    phoneSystemApproval: phoneSystemApprovalFor,
    autoApproveTool: hasFullToolGrant,
    mcpToolApproval: mcpToolApprovalFor,
    agentDenyReason: (name, context) {
      final id = context?.agentId ?? currentAgentId;
      final agent = _agents.where((a) => a.id == id).firstOrNull;
      if (agent == null) {
        // 旧版记忆可独立于 Agent 档案存在，迁移时仍需按原归属读写。
        final legacyMemory = (name == 'memory_search' || name == 'memory_add') &&
            toolRegistry.byName(name)?.source == OxToolSource.builtin &&
            memoryStore.recordsOf(id).isNotEmpty;
        return legacyMemory ? null : '发起调用的 Agent 已不可用';
      }
      if (agent.archived) return 'Agent 已归档，无法调用工具';
      if (!agent.allowsAppToolCalls) return '此 Agent 的工具策略为「从不调用」';
      if ((OxProviderWebTool.names.contains(name) ||
              name == OxDeepSeekOcrTool.name) &&
          toolRegistry.byName(name)?.source == OxToolSource.builtin &&
          !permNetAccess) {
        return '网络访问已关闭。';
      }
      final offered = toolRegistry.byName(name);
      if (offered != null && !_canUseTool(offered, context?.sessionId)) {
        return '当前会话的工具权限不允许这项操作。';
      }
      if (name == oxDeviceUsageToolName &&
          toolRegistry.byName(name)?.source == OxToolSource.builtin &&
          !deviceUsage.hasSelection(id)) {
        return '此 Agent 暂无设备使用分享。';
      }
      if (toolRegistry.byName(name)?.source == OxToolSource.builtin &&
          ((name == OxScheduleReminderTool.name && onScheduleReminder == null) ||
              (name == OxScheduleFollowUpTool.name && onScheduleFollowUp == null))) {
        return '工作流调度暂不可用。';
      }
      return toolRegistry.byName(name)?.disabledFor(agent.disabledTools) == true
          ? '此 Agent 已停用工具：$name'
          : null;
    },
  );

  late final mcpChatTools = OxMcpChatTools(toolRegistry, configs: () => mcpServers,
    onChanged: () { if (!_disposed) notifyListeners(); },
    blockReason: _mcpBlockReason);
  Future<void>? _unlockingCredentials;
  final _mcpOAuthRenewals = <String, ({
    OxMcpServerConfig config,
    OxMcpOAuthOperation operation,
    Future<bool> result,
  })>{};
  final _mcpOAuthFailures = <String, ({
    OxMcpOAuthGrant oauth,
    OxMcpOAuthError error,
  })>{};

  Iterable<OxToolSpec> registeredForAgent(String id) =>
      toolRegistry.tools.where((t) => mcpChatTools.available(t, id));

  OxToolPolicy mcpToolApprovalFor(String agentId, OxToolSpec tool, {String? sessionId}) {
    final agent = activeAgentById(agentId);
    if (agent == null || tool.disabledFor(agent.disabledTools)) {
      return OxToolPolicy.deny;
    }
    if (!_canUseTool(tool, sessionId)) return OxToolPolicy.deny;
    if (hasFullToolGrant(agentId, tool, sessionId: sessionId)) return OxToolPolicy.auto;
    final saved = agent.mcpAutoApprovals[tool.agentPreferenceKey];
    return saved != null &&
            saved == mcpChatTools.approvalFingerprint(tool, agentId)
        ? OxToolPolicy.auto
        : OxToolPolicy.ask;
  }

  void setMcpToolEnabled(OxToolSpec tool, bool enabled) {
    if (tool.source != OxToolSource.mcp ||
        !identical(toolRegistry.byName(tool.name), tool)) {
      return;
    }
    toolRegistry.upsert(
      tool.copyWith(
        enabled: enabled,
        policy: enabled ? OxToolPolicy.ask : OxToolPolicy.deny,
      ),
    );
    persistNow();
    notifyListeners();
  }

  Future<bool> setMcpToolApproval(
    String agentId,
    OxToolSpec tool,
    OxToolPolicy policy,
  ) => _enqueueConfirmedMutation(
    () => _saveAgentLocked(agentId, (agent) {
      if (_disposed ||
          agent == null ||
          agent.archived ||
          tool.source != OxToolSource.mcp ||
          toolRegistry.byName(tool.name)?.registration != tool.registration ||
          toolRegistry.denyReason(tool.name) != null ||
          !mcpChatTools.available(tool, agentId)) {
        return null;
      }
      final key = tool.agentPreferenceKey;
      final disabled = Set<String>.of(agent.disabledTools)
        ..remove(tool.name)
        ..remove(key);
      final approved = Map<String, String>.of(agent.mcpAutoApprovals)
        ..remove(key);
      if (policy != OxToolPolicy.auto) {
        _fullToolGrants[agentId]?.remove(tool.name);
        for (final access in _sessionToolAccess.values) {
          if (access.agentId == agentId) access.grants?.remove(tool.name);
        }
      }
      if (policy == OxToolPolicy.deny) disabled.add(key);
      if (policy == OxToolPolicy.auto) {
        final fingerprint = mcpChatTools.approvalFingerprint(tool, agentId);
        if (fingerprint == null) return null;
        approved[key] = fingerprint;
      }
      return agent.copyWith(
        disabledTools: Set.unmodifiable(disabled),
        mcpAutoApprovals: Map.unmodifiable(approved),
      );
    }),
  );

  Iterable<OxToolSpec> toolsForAgent(
    OxAgentSummary agent, {String? sessionId, String? webProviderId}
  ) {
    final tools = toolRegistry.availableTo(agent.disabledTools).where((t) =>
        _canUseTool(t, sessionId) && mcpChatTools.available(t, agent.id) &&
        (t.name != oxDeviceUsageToolName || t.source != OxToolSource.builtin ||
            deviceUsage.hasSelection(agent.id)) &&
        (t.name != OxAgentContactTool.name || t.source != OxToolSource.builtin ||
            sessionId != null && agentContact?.available(agent.id, sessionId) == true) &&
        (t.name != OxScheduleReminderTool.name ||
            t.source != OxToolSource.builtin || onScheduleReminder != null) &&
        (t.name != OxScheduleFollowUpTool.name ||
            t.source != OxToolSource.builtin || onScheduleFollowUp != null) &&
        (!OxProviderWebTool.names.contains(t.name) ||
            t.source != OxToolSource.builtin ||
            OxProviderWebTool.available(t.name, _providerWebServices(t.name, agent.id, webProviderId))) &&
        (t.name != OxDeepSeekOcrTool.name ||
            t.source != OxToolSource.builtin ||
            (sessionId != null && _sharedOcrProvider(agent.id) != null)) &&
        (t.name != OxPhoneDisplayTools.spec.name || OxPhoneDisplayTools.isAndroid) &&
        (t.name != OxDesktopWindowTool.name || t.source != OxToolSource.builtin ||
            _desktopWindowControl?.availableTo(agent.id, sessionId) == true) &&
        (t.name != OxBrowserTool.name || t.source != OxToolSource.builtin ||
            _desktopBrowser?.availableTo(agent.id, sessionId) == true) &&
        (t.name != OxMusicPlaybackTool.name ||
            t.source != OxToolSource.builtin || Platform.isAndroid) &&
        (t.name != OxPhoneSystemTool.name ||
            t.source != OxToolSource.builtin || Platform.isAndroid) &&
        (t.name != OxPhoneFilesTool.spec.name ||
            t.source != OxToolSource.builtin || Platform.isAndroid));
    return operitChatTools?.configured(tools) ?? tools;
  }

  Future<void>? prepareMcpTools(String owner) {
    if (!_mayPrepareMcp(owner)) return null;
    final unlocking = _unlockingCredentials;
    final owned = unlocking == null
        ? mcpChatTools.hasOwner(owner)
        : _mcpServers.any((server) => server.enabled &&
            server.launchGrant.isNotEmpty && server.agentIds.contains(owner));
    if (!owned) return null;
    if (unlocking == null && !_mcpServers.any((server) =>
        server.usesOAuth && server.approved && server.agentIds.contains(owner))) {
      return mcpChatTools.prepare(owner);
    }
    return _prepareMcpOwner(owner, unlocking);
  }

  bool _mayPrepareMcp(String owner) =>
      !_disposed && activeAgentById(owner)?.allowsAppToolCalls == true;

  Future<void> _prepareMcpOwner(String owner, Future<void>? unlocking) async {
    if (unlocking != null) await unlocking;
    if (!_mayPrepareMcp(owner)) return;
    final accounts = {
      for (final server in _mcpServers)
        if (server.usesOAuth && server.approved && server.agentIds.contains(owner))
          server.id,
    };
    await Future.wait([
      if (mcpChatTools.prepare(owner, skip: accounts) case final loading?) loading,
      for (final id in accounts)
        connectMcpServer(id, retry: false, stillCurrent: () => _mayPrepareMcp(owner)),
    ]);
  }

  OxMcpServerConfig? _mcpServer(String id) =>
      _mcpServers.where((server) => server.id == id).firstOrNull;

  OxMcpOAuthError? mcpOAuthFailure(String id) {
    final failure = _mcpOAuthFailures[id];
    return failure != null && identical(_mcpServer(id)?.oauth, failure.oauth)
        ? failure.error
        : null;
  }

  String? _mcpBlockReason(String id) {
    if (OxStateSecretCodec.slotsForMcpServer(id).any(corruptedCredentialSlots.containsKey)) {
      return '此服务器的凭据无法读取，请编辑配置后重试';
    }
    if (persistence?.hasPendingUnlock == true) return '正在读取已保存的凭据';
    final config = _mcpServer(id);
    if (!permNetAccess && config?.usesHttp == true) return '网络访问已关闭。';
    if (config?.usesOAuth != true) return null;
    if (config?.oauth == null) return '此连接需要重新授权';
    final failure = mcpOAuthFailure(id);
    if (failure?.reauthorize == true ||
        config!.oauth!.expiresAt?.isAfter(DateTime.now()) == false) {
      return failure?.message ?? '此连接的账号授权已到期';
    }
    return null;
  }

  /// 续期前核对本机权限。401 只重试目录协商，已经发出的工具动作仍按原回执处理。
  Future<bool> connectMcpServer(
    String id, {
    bool Function()? stillCurrent,
    bool retry = true,
  }) async {
    final unlocking = _unlockingCredentials;
    if (unlocking != null) await unlocking;
    final original = _mcpServer(id);
    if (_disposed || original?.approved != true ||
        (!permNetAccess && original?.usesHttp == true)) return false;
    final source = original!;
    bool current() {
      final target = _mcpServer(id);
      return !_disposed && stillCurrent?.call() != false && target?.approved == true &&
          target!.launchGrant == source.launchGrant && target.sameTarget(source) &&
          setEquals(target.agentIds, source.agentIds);
    }

    bool needsRenewal() => mcpChatTools.catalog(id)?.process.authorizationRequired == true;
    final force = needsRenewal();
    if (!current() || !await _renewMcpOAuth(source, force: force) || !current()) return false;
    final active = _mcpServer(id)!;
    final ready = await mcpChatTools.connect(id, retry: retry);
    if (!current()) return false;
    if (ready || force || !identical(source.oauth, active.oauth) ||
        active.oauth == null || !needsRenewal() || !identical(_mcpServer(id), active)) {
      return ready;
    }
    if (!await _renewMcpOAuth(active, force: true) || !current()) return false;
    return await mcpChatTools.connect(id, retry: true) && current();
  }

  Future<bool> _renewMcpOAuth(OxMcpServerConfig config, {required bool force}) {
    final grant = config.oauth;
    if (grant == null) return Future.value(!config.usesOAuth);
    if (mcpOAuthFailure(config.id)?.reauthorize == true) return Future.value(false);
    final inProgress = _mcpOAuthRenewals[config.id];
    if (inProgress != null && identical(inProgress.config, config)) return inProgress.result;
    if (!force && grant.expiresAt?.isAfter(DateTime.now().add(const Duration(minutes: 1))) != false) {
      return Future.value(true);
    }
    inProgress?.operation.cancel();
    final operation = OxMcpOAuthOperation(stillCurrent: () =>
        !_disposed && identical(_mcpServer(config.id), config));
    final result = _commitMcpRenewal(config, grant, operation, force: force).whenComplete(() {
      if (identical(_mcpOAuthRenewals[config.id]?.operation, operation)) {
        _mcpOAuthRenewals.remove(config.id);
      }
    });
    _mcpOAuthRenewals[config.id] = (config: config, operation: operation, result: result);
    return result;
  }

  Future<bool> _commitMcpRenewal(
    OxMcpServerConfig config,
    OxMcpOAuthGrant grant,
    OxMcpOAuthOperation operation, {
    required bool force,
  }) async {
    try {
      final renewed = await mcpOAuth.refresh(grant, operation: operation);
      operation.check();
      if (force && renewed.accessToken == grant.accessToken) {
        throw const OxMcpOAuthError('账号授权仍不可用，请重新授权。', reauthorize: true);
      }
      if (await saveMcpServer(
        config.copyWith(oauth: renewed),
        expected: config,
        renewOAuth: true,
        stillCurrent: () => !operation.isCancelled,
      )) return true;
      throw const OxMcpOAuthError('无法保存续期凭据，请重新连接。');
    } catch (error) {
      if (operation.isCancelled) return false;
      final failure = error is OxMcpOAuthError
          ? error
          : const OxMcpOAuthError('账号续期失败，请重试。');
      _mcpOAuthFailures[config.id] = (oauth: grant, error: failure);
      if (!_disposed) notifyListeners();
      return !force && !failure.reauthorize && grant.expiresAt?.isAfter(DateTime.now()) == true;
    }
  }

  /// 技能存储：已安装技能包与启用状态。
  final OxSkillStore skillStore = OxSkillStore();

  /// 在写盘时核对预览的同名记录，成功后发布导入、开关或删除结果。
  Future<void> replaceSkill(OxSkillEntry? expected, OxSkillEntry? next) =>
      _enqueueConfirmedMutation(() async {
        final name = next?.name ?? expected?.name;
        if (name == null ||
            name.trim().isEmpty ||
            (expected != null && expected.name != name)) {
          throw const FormatException('技能名称无效');
        }
        Map<String, dynamic> stage() {
          if (_disposed || !identical(skillStore.byName(name), expected)) {
            throw const FormatException('技能记录已变更，请重新查看');
          }
          return skillStore.toJson(
            replacing: next,
            removing: next == null ? name : null,
          );
        }

        void publish() {
          if (next == null) {
            skillStore.remove(name);
          } else {
            skillStore.upsert(next);
          }
        }

        final disk = persistence;
        if (disk == null) {
          stage();
          publish();
        } else {
          await disk.saveSkillsConfirmed(
            _composeStateMap(),
            skillsAtCommit: stage,
            publish: publish,
          );
        }
        if (!_disposed) notifyListeners();
      });

  /// 记忆存储：Markdown 事实源 + 可重建 FTS 索引，按 Agent 隔离。
  late final OxMemoryStore memoryStore = _openMemoryStore();

  OxMemoryStore _openMemoryStore() {
    final svc = persistence;
    return svc == null
        ? OxMemoryStore()
        : OxMemoryStore.withStateFile(
            svc.filePath,
            svc.loadForBackupExportSync,
          );
  }

  void notifyMemoryChanged() {
    if (!_disposed) notifyListeners();
  }

  /// 容器服务：安装、启停与诊断。
  ///
  /// 走平台通道（`orionekox/container`）；非 Android 平台或通道未注册时，
  /// 每次调用抛 `MissingPluginException`，由服务层落 error 并保留原因，
  /// 不静默假装可用。
  final OxContainerService containerService = OxContainerService(
    channel: OxPlatformContainerChannel(),
  );

  /// Agent 统计服务：从会话与消息聚合使用情况。
  ///
  /// 由调用方注入会话与消息来源（聊天运行时），避免 providers 反向依赖。
  OxAgentStatsService? agentStatsService;

  /// 诊断服务：收集真实运行状态。
  late final OxDiagnosticsService diagnosticsService = OxDiagnosticsService(
    containerService: containerService,
    harnessService: harnessService,
    harnessConfig: () {
      final agent = resolveAgent(_currentAgentId);
      if (!agentUsesHarness(agent)) return null;
      return resolveHarnessConfig(agent);
    },
    memoryStore: memoryStore,
    toolRegistry: toolRegistry,
    agentId: () => _currentAgentId,
    persistencePath: persistence?.filePath,
    appVersion: oxAppVersion,
  );

  /// 语音链路服务：录音、识别、思考、切句、合成与播放阶段。
  final OxVoiceChainService voiceChain = OxVoiceChainService();

  /// 通知同步服务：后台任务通知的摘要与派发记录。
  final OxNotificationSyncService notificationSync =
      OxNotificationSyncService();

  /// 工作区存储：文件对象、来源状态与选中摘录。
  final OxWorkspaceStore workspaceStore = OxWorkspaceStore();
  late final OxWorkspaceOriginalFiles? workspaceOriginalFiles = persistence == null
      ? null
      : OxWorkspaceOriginalFiles(persistence!.filePath);
  late final OxWorkspaceDocumentIndex? workspaceDocumentIndex = workspaceOriginalFiles == null
      ? null
      : OxWorkspaceDocumentIndex(workspaceOriginalFiles!);
  late final OxWorkspaceVisionIndex? workspaceVisionIndex =
      workspaceOriginalFiles == null || !OxWorkspaceVisionIndex.supported
      ? null
      : OxWorkspaceVisionIndex(
          workspaceStore, workspaceOriginalFiles!,
          onRemoveModel: () async => await workspaceVideoFrames?.clearVisual(),
        );
  late final OxWorkspaceVideoFrameIndex? workspaceVideoFrames =
      workspaceVisionIndex == null ? null : OxWorkspaceVideoFrameIndex(
        workspaceStore, workspaceOriginalFiles!, workspaceVisionIndex!,
      );
  OxAgentSummary? workspaceAgent(String id) =>
      _agents.where((agent) => agent.id == id).firstOrNull;
  late final OxPhoneDisplayCaptureStore? phoneDisplayCaptures =
      persistence == null || !OxPhoneDisplayTools.isAndroid
      ? null
      : OxPhoneDisplayCaptureStore.fromStatePath(persistence!.filePath);

  Future<OxWorkspaceFile> saveWorkspaceFile(
    OxWorkspaceFile file, {
    OxWorkspaceFile? expected,
    bool newCopy = false,
    bool reuseArtifactSource = false,
    void Function()? checkCurrent,
  }) => _enqueueConfirmedMutation(() async {
    checkCurrent?.call();
    final owner = file.ownerId;
    if ((expected != null && expected.ownerId != owner) ||
        (owner.isNotEmpty && workspaceAgent(owner) == null) ||
        file.original != null ||
        expected?.original != null) {
      throw const OxWorkspaceConflict();
    }
    final publication = file.publication;
    final source = file.artifactSource;
    if (reuseArtifactSource && source != null) {
      final existing = publication == null
          ? workspaceStore.findArtifactBySource(
              source, file.content, ownerId: owner,
            )
          : workspaceStore.filesForOwner(owner).where(
              (candidate) => candidate.publication?.id == publication.id,
            ).firstOrNull;
      if (existing != null) {
        if (!existing.status.usable) throw const FormatException('此作品当前不可用。');
        if (publication != null &&
            (existing.publication!.versionDigest != publication.versionDigest ||
                existing.sourceName != file.sourceName)) {
          throw const FormatException('这次发布已有回执，请使用新的调用创建另一份作品。');
        }
        return existing;
      }
    }
    late OxWorkspaceFile next;
    Map<String, dynamic> stage() {
      if (_disposed) throw StateError('工作区已关闭');
      checkCurrent?.call();
      if ((owner.isNotEmpty && workspaceAgent(owner) == null) ||
          (!newCopy &&
              !identical(
                workspaceStore.byPath(file.path, ownerId: owner),
                expected,
              ))) {
        throw const OxWorkspaceConflict();
      }
      next = file;
      if (newCopy) {
        next = file.copyWith(
          path: workspaceStore.availablePath(file.path, ownerId: owner),
          clearPublication: !reuseArtifactSource,
          publication: publication != null && reuseArtifactSource
              ? OxWorkspacePublication(
                  id: publication.id,
                  publishedAtMs: DateTime.now().millisecondsSinceEpoch,
                  versionDigest: publication.versionDigest,
                )
              : null,
        );
      }
      return workspaceStore.toJson(replacing: next);
    }

    void publish() => workspaceStore.upsert(next);
    final disk = persistence;
    if (disk == null) {
      stage();
      publish();
    } else {
      await disk.saveWorkspaceConfirmed(_composeStateMap(), workspaceAtCommit: stage, publish: publish);
    }
    if (!_disposed) notifyListeners();
    return next;
  });

  Future<void> removeWorkspaceFile(
    OxWorkspaceFile expected, {
    void Function()? checkCurrent,
  }) => _enqueueConfirmedMutation(() async {
    final owner = expected.ownerId;
    Map<String, dynamic> stage() {
      checkCurrent?.call();
      if (_disposed ||
          (owner.isNotEmpty && workspaceAgent(owner) == null) ||
          !identical(
            workspaceStore.byPath(expected.path, ownerId: owner),
            expected,
          )) {
        throw const OxWorkspaceConflict();
      }
      return {
        'files': [
          for (final file in workspaceStore.allFiles)
            if (!identical(file, expected)) file.toJson(),
        ],
      };
    }

    void publish() => workspaceStore.remove(expected.path, ownerId: owner);
    final disk = persistence;
    if (disk == null) {
      stage();
      publish();
    } else {
      await disk.saveWorkspaceConfirmed(
        _composeStateMap(),
        workspaceAtCommit: stage,
        publish: publish,
      );
    }
    if (expected.original case final original? when original.imported) {
      if (expected.displayKind.isTimedMedia) {
        await workspaceDocumentIndex?.forgetAudio(expected);
      }
      await _discardUnreferencedWorkspaceOriginal(original);
    }
    if (!_disposed) notifyListeners();
  });

  Future<OxWorkspaceFile> importWorkspaceOriginal({
    required String path,
    required String name,
    required String ownerId,
    void Function()? checkCurrent,
  }) => _enqueueConfirmedMutation(() async {
    checkCurrent?.call();
    final disk = persistence;
    final originals = workspaceOriginalFiles;
    if (disk == null || originals == null) {
      throw const FormatException('打开本机工作区后可导入文档原件。');
    }
    final filename = OxWorkspaceDocuments.filename(name);
    final kind = OxWorkspaceFileKind.fromPath(filename);
    if (kind.isText || (ownerId.isNotEmpty && workspaceAgent(ownerId) == null)) {
      throw const OxWorkspaceConflict();
    }
    final original = await originals.importFile(path, ownerId);
    var saved = false;
    try {
      late OxWorkspaceFile next;
      await disk.saveWorkspaceConfirmed(
        _composeStateMap(),
        workspaceAtCommit: () {
          checkCurrent?.call();
          if (_disposed || (ownerId.isNotEmpty && workspaceAgent(ownerId) == null)) {
            throw const OxWorkspaceConflict();
          }
          next = OxWorkspaceFile(
            path: workspaceStore.availablePath(filename, ownerId: ownerId),
            ownerId: ownerId,
            sourceName: filename,
            original: original,
            kind: kind,
          );
          return workspaceStore.toJson(replacing: next);
        },
        publish: () => workspaceStore.upsert(next),
      );
      saved = true;
      workspaceDocumentIndex?.prepare(next).ignore();
      if (!_disposed) notifyListeners();
      return next;
    } finally {
      if (!saved) await _discardUnreferencedWorkspaceOriginal(original);
    }
  });

  Future<void> _discardUnreferencedWorkspaceOriginal(OxWorkspaceOriginal original) async {
    if (workspaceStore.allFiles.any((file) =>
      file.original?.imported == true && file.original?.sha256 == original.sha256,
    )) {
      return;
    }
    try {
      await workspaceOriginalFiles?.discard(original);
    } on FileSystemException {
      // 原件清单已经提交，可在之后清理残留文件。
    } on FormatException {
      // 目录异常时保留待清理原件。
    }
    workspaceDocumentIndex?.forget(original).ignore();
    workspaceVisionIndex?.forget(original).ignore();
    workspaceVideoFrames?.forget(original).ignore();
  }

  bool isCurrentWorkspaceFile(OxWorkspaceFile file) =>
      !_disposed &&
      (file.ownerId.isEmpty || workspaceAgent(file.ownerId) != null) &&
      identical(workspaceStore.byPath(file.path, ownerId: file.ownerId), file);

  Future<File?> resolveImportedWorkspaceOriginal(OxWorkspaceFile file) async {
    if (file.original case final source? when source.imported && isCurrentWorkspaceFile(file)) {
      final original = await workspaceOriginalFiles?.resolve(source);
      if (isCurrentWorkspaceFile(file)) return original;
    }
    return null;
  }

  Future<bool> exportWorkspaceOriginal(OxWorkspaceFile file) async {
    final source = file.original;
    final disk = persistence;
    if (source == null || disk == null || !isCurrentWorkspaceFile(file)) {
      throw const OxWorkspaceConflict();
    }
    if (source.imported) {
      final verified = await resolveImportedWorkspaceOriginal(file);
      if (verified == null) throw const FormatException('原件已更改或无法读取。');
      final suggestedName = OxWorkspaceDocuments.basename(file.path) ?? file.name;
      return OxWorkspaceDocuments.exportOriginal(suggestedName, source, verified);
    }
    final root = source.fromArchive
        ? File(disk.filePath).absolute.parent.path
        : await OxPersistenceService.queryNativeFilesDir();
    if (root == null) throw const FormatException('无法定位旧版工作区。');
    final aliases = source.fromArchive
        ? const <String, String>{}
        : OxPersistenceService.legacyAndroidAgentIds(
          disk.loadSync()[OxPersistenceService.legacyAndroidImportKey],
        );
    final verified = await oxResolveLegacyWorkspaceOriginal(
      files: Directory(root),
      document: file,
      agentIds: aliases,
    );
    if (verified == null) {
      throw const FormatException('原件已更改或无法读取。');
    }
    if (!isCurrentWorkspaceFile(file)) throw const OxWorkspaceConflict();
    return OxWorkspaceDocuments.exportOriginal(file.name, source, verified);
  }


  /// 收藏存储：卡片、引用、文件与项目。
  final OxCollectionStore collectionStore = OxCollectionStore();

  /// 生活条目存储：待办、日历、天气与倒数日。
  final OxLifeStore lifeStore = OxLifeStore();

  /// 桌面挂件与微应用存储：日历、倒数日、便笺、待办等真实用户卡片。
  final OxHomeAppsStore homeAppsStore = OxHomeAppsStore();

  final OxTerminalHistoryStore terminalHistory = OxTerminalHistoryStore();

  Future<void> saveTerminalScreen({required String sessionId, required String title, required String text}) {
    if (text.trim().isEmpty) throw const FormatException('当前画面为空');
    final now = DateTime.now().toUtc();
    final entry = OxTerminalHistoryEntry(
      id: 'screen_${sessionId}_${now.microsecondsSinceEpoch}',
      sessionId: sessionId,
      screenTitle: title.trim().isEmpty ? '终端' : title,
      command: '',
      output: text,
      exitCode: -1,
      at: now.toIso8601String(),
    );
    return _changeTerminalHistory((store) => store.add(entry));
  }

  Future<OxTerminalHistoryEntry?> removeTerminalHistory(String id) =>
      _changeTerminalHistory((store) => store.remove(id));

  Future<void> restoreTerminalHistory(OxTerminalHistoryEntry entry) =>
      _changeTerminalHistory((store) => store.restoreRemoved(entry));

  Future<void> rememberTerminalSessions(Iterable<OxTerminalHistoryEntry> snapshots) {
    final incoming = snapshots.toList(growable: false);
    if (!incoming.any(terminalHistory.shouldRemember)) {
      return Future<void>.value();
    }
    return _changeTerminalHistory((store) {
      for (final item in incoming) {
        store.remember(item);
      }
    });
  }

  Future<T> _changeTerminalHistory<T>(T Function(OxTerminalHistoryStore) change) =>
      _enqueueConfirmedMutation(() async {
        late Map<String, dynamic> next;
        late T result;
        Map<String, dynamic> stage() {
          if (_disposed) throw StateError('终端历史已关闭');
          final store = OxTerminalHistoryStore(maxEntries: terminalHistory.maxEntries)
            ..restore(terminalHistory.toJson());
          result = change(store);
          return next = store.toJson();
        }
        void publish() => terminalHistory.restore(next);
        final disk = persistence;
        if (disk == null) {
          stage();
          publish();
        } else {
          await disk.saveTerminalHistoryConfirmed(_composeStateMap(), historyAtCommit: stage, publish: publish);
        }
        if (!_disposed) notifyListeners();
        return result;
      });


  /// 备份服务：导出快照、预检导入、合并导入。
  ///
  /// 导出读取磁盘密文状态并剥离未封装明文，绝不将设备绑定密文解封为明文导出。
  late final OxBackupService backupService = OxBackupService(
    statePath: persistence?.filePath,
    waifuStore: waifuStore,
    readState: () {
      final state = persistence?.loadForBackupExportSync() ??
          OxStateSecretCodec.sanitizeForBackupExport(_composeStateMap());
      if (themeController.hasCommittedSkin) state['motion'] = _motionState(_motion);
      OxMemoryStore.removeInternalStateFromBackup(state);
      state..remove(OxWorkflowBackup.pendingKey)..remove(OxBackupWaifu.pendingKey);
      return state;
    },
    readMemory: memoryStore.backupSnapshot,
    readLegacyAppearance: themeSkinService.snapshotLegacyPresets,
    ensureWorkflows: ensureWorkflowBackupRestored,
  );

  OxDesktopHarnessHost? get desktopHarnessHost {
    final statePath = persistence?.filePath ?? '';
    if (statePath.isEmpty || !const {TargetPlatform.linux, TargetPlatform.windows}
        .contains(defaultTargetPlatform)) return null;
    return _desktopHost ??= OxDesktopHarnessHost.fromStatePath(statePath);
  }

  OxDesktopWindowControl? _desktopWindowControl;
  OxDesktopWindowControl? get desktopWindowControl {
    if (!OxDesktopBrowser.supported || persistence == null) return null;
    return _desktopWindowControl ??= OxDesktopWindowControl();
  }
  OxDesktopBrowser? _desktopBrowser;
  bool _desktopBrowserExiting = false;

  OxDesktopBrowser? get desktopBrowser {
    if (_desktopBrowserExiting) return null;
    final state = persistence?.filePath;
    if (state == null || state.isEmpty || !OxDesktopBrowser.supported) return null;
    return _desktopBrowser ??= OxDesktopBrowser(
      Directory('${File(state).absolute.parent.path}/browser-profiles'),
    );
  }

  Future<void> shutdownDesktopBrowser() async {
    _desktopBrowserExiting = true;
    await _desktopBrowser?.shutdown();
  }

  Future<String> desktopHarnessProject(OxAgentSummary agent) async {
    final host = desktopHarnessHost;
    if (host == null || !agentUsesHarness(agent) || agent.harnessEndpoint != oxDesktopHarnessEndpoint) {
      throw OxHarnessException('请选择使用本机 Harness 的 Agent。');
    }
    return host.projectDirectory(agent.harnessCwd);
  }

  /// Harness 服务。
  ///
  /// 首次访问时按持久化状态文件所在目录建立，之后复用同一实例：
  /// 运行时重复 build 不会创建多个服务，也不会重复清理暂存目录。
  /// 外部注入的实例由注入方负责生命周期，这里不关闭。
  OxHarnessService get harnessService {
    final existing = _harnessService;
    if (existing != null) return existing;
    final created = OxHarnessService.fromStatePath(
      persistence?.filePath ?? '',
      transport: OxHarnessTransport(
        resolveDesktop: desktopHarnessHost?.resolve,
        resolveContainer: defaultTargetPlatform == TargetPlatform.android
            ? OxPlatformContainerChannel().ensureHarnessBridge
            : null,
      ),
    );
    _harnessService = created;
    _ownsHarnessService = true;
    return created;
  }

  /// 是否已经建立 Harness 服务（用于判断是否需要启动清理）。
  bool get hasHarnessService => _harnessService != null;

  /// 启动时清理上次运行遗留的附件暂存副本。
  ///
  /// 清理服务暂存目录下的上传文件和过期预览。清理失败时继续启动。
  Future<int> cleanHarnessStaging() async {
    try {
      return await harnessService.cleanStagingDirectory();
    } catch (_) {
      return 0;
    }
  }

  String _currentAgentId = 'ox';
  String _currentSessionId = 's_main';
  static const _systemAssistantBindingKey = 'systemAssistantBinding';
  OxSystemAssistantBinding? _systemAssistantBinding;
  static const _phoneSystemApprovalsKey = 'phoneSystemApprovals';
  Map<String, Map<OxPhoneSystemApproval, OxToolPolicy>> _phoneSystemApprovals = {};
  static const sharedDeepSeekCapabilities = {
    'web_search',
    'web_fetch',
    'ocr',
    'stt',
    'tts',
  };

  String _sharedToolProviderId = '';
  Set<String> _sharedToolCapabilities = <String>{};

  String get sharedToolProviderId => _sharedToolProviderId;
  Set<String> get sharedToolCapabilities =>
      Set.unmodifiable(_sharedToolCapabilities);

  List<OxProviderConfig> get officialDeepSeekProviders => _providers
      .where((p) => OxDeepSeekAppApi.isOfficial(p) && p.apiKey.trim().isNotEmpty)
      .toList(growable: false);

  OxProviderConfig? get sharedToolProvider {
    if (_sharedToolProviderId.isEmpty) return null;
    return _providers
        .where(
          (p) =>
              p.id == _sharedToolProviderId &&
              OxDeepSeekAppApi.isOfficial(p) &&
              p.apiKey.trim().isNotEmpty,
        )
        .firstOrNull;
  }

  OxProviderConfig? sharedToolProviderFor(String capability) =>
      _sharedToolCapabilities.contains(capability) ? sharedToolProvider : null;

  void setSharedToolProvider({
    required String providerId,
    required Set<String> capabilities,
  }) {
    final normalizedId = providerId.trim();
    final valid = normalizedId.isNotEmpty &&
        _providers.any(
          (p) =>
              p.id == normalizedId &&
              OxDeepSeekAppApi.isOfficial(p) &&
              p.apiKey.trim().isNotEmpty,
        );
    final nextId = valid ? normalizedId : '';
    final nextCaps = valid
        ? capabilities.where(sharedDeepSeekCapabilities.contains).toSet()
        : <String>{};
    if (_sharedToolProviderId == nextId &&
        setEquals(_sharedToolCapabilities, nextCaps)) {
      return;
    }
    _sharedToolProviderId = nextId;
    _sharedToolCapabilities = nextCaps;
    persistNow();
    notifyListeners();
  }

  String _defaultStartupRoot = 'chat';
  String _activeProviderId = 'openai_compatible';
  OxConnectionSummary _connections = const OxConnectionSummary();
  OxMotionConfig _motion = const OxMotionConfig();
  double? _fontScaleOverride;
  double? _bodyLineHeightOverride;
  bool _highContrast = false;
  double _backgroundIntensity = 1.0;
  bool _semanticLabels = false;
  String _wallpaperPreset = 'warmPaper';
  String _customWallpaperPath = '';
  double _wallpaperBlurRadius = 0.0;
  String _wallpaperScope = 'global';
  int _preferredRefreshRate = 0;
  String _embeddingModel = OxLocalLsa.model;
  final Map<String, int> _coreMemoryBudgets = {};
  String _userNickname = '我';
  String _userAvatar = '';
  OxChatStyleSettings _chatStyle = const OxChatStyleSettings();
  String? _chatStyleCommit;
  final Map<String, double> _pageBackgroundIntensities = <String, double>{
    'chat': 1.0,
    'apps': 1.0,
    'terminal': 1.0,
    'devices': 1.0,
    'settings': 1.0,
  };

  int? coreMemoryBudget(String agentId) => _coreMemoryBudgets[agentId];

  Future<bool> saveCoreMemoryBudget(String agentId, int? tokens) =>
      _enqueueConfirmedMutation(() async {
        if (_disposed || activeAgentById(agentId) == null ||
            (tokens != null && tokens <= 0)) {
          return false;
        }
        final next = Map<String, int>.of(_coreMemoryBudgets);
        if (tokens == null) {
          next.remove(agentId);
        } else {
          next[agentId] = tokens;
        }
        try {
          await persistence?.saveConfirmed(_composeStateMap(coreBudgetsOverride: next));
        } catch (_) {
          return false;
        }
        if (_disposed) return false;
        _coreMemoryBudgets
          ..clear()
          ..addAll(next);
        notifyListeners();
        return true;
      });

  double _cardRadius = 20.0;
  bool _permFsWrite = false;
  bool _permNetAccess = true;
  bool _permExecCmd = false;
  bool _telemetry = false;
  bool _redactLogs = true;
  double _terminalFontSize = 13.0;
  String _terminalCursor = 'block';
  int _terminalScrollback = 5000;
  OxWirelessPairingRecord _wirelessPairing = const OxWirelessPairingRecord();
  String _terminalDraft = '';
  int _compactKeepRecent = 6;
  OxToolPermissionMode _toolPermissionMode = OxToolPermissionMode.workspaceFull;
  String _activeCustomPermissionProfileId = '';
  final List<OxCustomPermissionProfile> _customPermissionProfiles =
      <OxCustomPermissionProfile>[];
  final _dictionaries = Expando<OxCasualDictionary>();

  final List<OxPromptModule> _promptModules =
      List<OxPromptModule>.of(OxPromptModule.defaultModules());
  final Set<String> _enabledNetworkResources = <String>{};
  final List<OxTerminalShortcutItem> _terminalShortcuts =
      List<OxTerminalShortcutItem>.of(OxTerminalShortcutItem.defaults());
  final List<OxCustomVaultEntry> _customVaultEntries = <OxCustomVaultEntry>[];
  final _vaultEntriesBeforeUnlock = Expando<OxCustomVaultEntry>();
  String _appLanguage = 'system';
  bool _notificationsEnabled = true;
  bool _notifyTaskComplete = true;
  bool _notifyToolApproval = true;
  bool _notifyQuietHours = false;
  bool _doubleBackToExit = false;

  int get compactKeepRecent => _compactKeepRecent;
  OxToolPermissionMode get toolPermissionMode => _toolPermissionMode;
  String get activeCustomPermissionProfileId => _activeCustomPermissionProfileId;
  List<OxCustomPermissionProfile> get customPermissionProfiles =>
      List<OxCustomPermissionProfile>.unmodifiable(_customPermissionProfiles);
  List<OxPromptModule> get promptModules =>
      List<OxPromptModule>.unmodifiable(_promptModules);
  Set<String> get enabledNetworkResources =>
      Set<String>.unmodifiable(_enabledNetworkResources);

  bool isNetworkResourceEnabled(String id) {
    if (id == OxNetworkResources.casualSlangId) {
      final casual = _promptModules
          .where((m) => m.id == OxPromptModule.casualChat.id)
          .firstOrNull;
      if (casual != null && casual.enabled) return true;
    }
    return _enabledNetworkResources.contains(id);
  }

  Future<void> setNetworkResourceEnabled(String id, bool enabled) async {
    if (OxNetworkResources.byId(id) == null) return;
    var changed = enabled
        ? _enabledNetworkResources.add(id)
        : _enabledNetworkResources.remove(id);
    if (id == OxNetworkResources.casualSlangId) {
      final idx = _promptModules
          .indexWhere((m) => m.id == OxPromptModule.casualChat.id);
      if (idx >= 0 && _promptModules[idx].enabled != enabled) {
        _promptModules[idx] = _promptModules[idx].copyWith(enabled: enabled);
        changed = true;
      }
    }
    if (!changed) return;
    persistNow();
    notifyListeners();
  }
  List<OxTerminalShortcutItem> get terminalShortcuts =>
      List<OxTerminalShortcutItem>.unmodifiable(_terminalShortcuts);
  List<OxCustomVaultEntry> get customVaultEntries =>
      List<OxCustomVaultEntry>.unmodifiable(_customVaultEntries);

  OxCustomVaultEntry? currentCustomVaultEntry(OxCustomVaultEntry expected) {
    final current = _customVaultEntries
        .where((entry) => entry.id == expected.id)
        .firstOrNull;
    if (current == null) return null;
    return identical(current, expected) ||
            identical(_vaultEntriesBeforeUnlock[current], expected)
        ? current
        : null;
  }

  String get appLanguage => _appLanguage;
  bool get notificationsEnabled => _notificationsEnabled;
  bool get notifyTaskComplete => _notifyTaskComplete;
  bool get notifyToolApproval => _notifyToolApproval;
  bool get notifyQuietHours => _notifyQuietHours;
  bool get doubleBackToExit => _doubleBackToExit;

  void updateDoubleBackToExit(bool value) {
    if (_doubleBackToExit == value) return;
    _doubleBackToExit = value;
    persistNow();
    notifyListeners();
  }

  /// 用户实际添加或已配置的 Provider 列表（新装未添加时不堆积多余默认项）。
  List<OxProviderConfig> get visibleProviders => _providers
      .where((p) => p.userAdded || (p.isConfigured && !p.isLocalEndpoint))
      .toList(growable: false);

  void updateCompactKeepRecent(int count) {
    final clamped = count.clamp(2, 30);
    if (_compactKeepRecent == clamped) return;
    _compactKeepRecent = clamped;
    persistNow();
    notifyListeners();
  }

  // 记录授权时的工具范围。第三方工具同时绑定连接或安装版本。
  final _fullToolGrants = <String, Map<String, String>>{};

  final _sessionToolAccess = <String, OxSessionToolAccess>{};

  OxToolPermissionMode? sessionToolMode(String? sessionId) =>
      _sessionToolAccess[sessionId]?.mode;

  OxCustomPermissionProfile? sessionToolProfile(String? sessionId) =>
      _sessionToolAccess[sessionId]?.profile;

  Map<String, String>? _automaticGrants(String agentId, String? sessionId) {
    final rule = _sessionToolAccess[sessionId];
    if (rule == null) {
      return _toolPermissionMode == OxToolPermissionMode.full
          ? _fullToolGrants[agentId] : null;
    }
    return rule.mode == OxToolPermissionMode.full && rule.agentId == agentId
        ? rule.grants : null;
  }

  bool automaticToolsFor(String agentId, {String? sessionId}) =>
      _automaticGrants(agentId, sessionId) != null;

  final _manualToolBlocks = <String>{};

  List<String> toolBlocksFor(String sessionId) {
    final mode = sessionToolMode(sessionId) ?? toolPermissionMode;
    if (mode == OxToolPermissionMode.readOnly) return const [];
    final selected = sessionToolProfile(sessionId)?.allowedPermissions;
    bool relevant(String key) => selected == null || selected.contains(key);
    return [
      if (!permNetAccess && relevant('net_access')) '外部网络',
      if (_manualToolBlocks.contains('fs_write') &&
          (relevant('fs_write_workspace') || relevant('fs_write_all'))) '工作区写入',
      if (_manualToolBlocks.contains('exec_cmd') && relevant('exec_cmd')) '终端命令',
    ];
  }

  bool canOfferContactTool(OxAgentSummary agent, String sessionId) =>
      agent.allowsAppToolCalls && builtinToolsEnabled &&
      toolRegistry.availableTo(agent.disabledTools).any(
        (tool) => tool.name == OxAgentContactTool.name &&
            tool.source == OxToolSource.builtin && _canUseTool(tool, sessionId),
      );

  bool _canUseTool(OxToolSpec tool, String? sessionId) {
    if (_manualToolBlocks.contains('fs_write') &&
        (tool.name == 'workspace_write' || tool.name == 'workspace_publish')) return false;
    if (_manualToolBlocks.contains('exec_cmd') && tool.name == 'shell_exec') return false;

    final access = _sessionToolAccess[sessionId];
    final mode = access?.mode ?? _toolPermissionMode;
    if (!permNetAccess && (OxProviderWebTool.names.contains(tool.name) ||
        tool.name == OxDeepSeekOcrTool.name ||
        tool.name == OxMusicLyricsTool.name || tool.name == OxMusicPlaybackTool.name ||
        tool.name == OxMcpConnectTool.name ||
        (tool.source == OxToolSource.mcp && _mcpServer(tool.server)?.usesHttp == true) ||
        tool.name == OxBrowserTool.name || tool.name == OxScheduleFollowUpTool.name)) {
      return false;
    }
    final profile = access?.profile ??
        (access == null && mode == OxToolPermissionMode.custom
            ? _customPermissionProfiles.where(
                (p) => p.id == _activeCustomPermissionProfileId).firstOrNull
            : null);
    return OxSessionToolAccess.allows(tool, mode, profile);
  }

  bool setSessionToolMode(
    String sessionId, String agentId, OxToolPermissionMode? mode, {
    OxCustomPermissionProfile? profile,
    bool automatic = true,
  }) {
    if (sessionId.isEmpty || activeAgentById(agentId) == null ||
        mode == OxToolPermissionMode.custom && profile == null) return false;
    final old = _sessionToolAccess[sessionId];
    if (mode == null) {
      _sessionToolAccess.remove(sessionId);
    } else {
      _sessionToolAccess[sessionId] = OxSessionToolAccess(
        mode,
        mode == OxToolPermissionMode.custom && profile != null
            ? OxCustomPermissionProfile(
                id: profile.id, name: profile.name,
                allowedPermissions: List.unmodifiable(profile.allowedPermissions),
              )
            : null,
        agentId,
        mode == OxToolPermissionMode.full && automatic
            ? _enabledToolGrants(agentId) : null,
      );
    }
    try {
      persistence?.saveSync(_composeStateMap());
    } catch (_) {
      if (old == null) {
        _sessionToolAccess.remove(sessionId);
      } else {
        _sessionToolAccess[sessionId] = old;
      }
      return false;
    }
    notifyListeners();
    return true;
  }

  void forgetSessionToolModes(Iterable<String> ids) {
    var changed = false;
    for (final id in ids) {
      if (_sessionToolAccess.remove(id) != null) changed = true;
    }
    if (changed) persistNow();
  }

  String? _grantKey(String agentId, OxToolSpec tool) {
    if (tool.source == OxToolSource.mcp) {
      return mcpChatTools.approvalFingerprint(tool, agentId);
    }
    return jsonEncode([
      tool.source.name, tool.name, tool.server, tool.remoteName,
      tool.permissions, tool.policy.key,
    ]);
  }

  bool hasFullToolGrant(String agentId, OxToolSpec tool, {String? sessionId}) {
    final saved = _automaticGrants(agentId, sessionId)?[tool.name];
    if (saved == null || !_canUseTool(tool, sessionId)) return false;
    final agent = activeAgentById(agentId);
    final live = toolRegistry.byName(tool.name);
    return agent != null && agent.allowsAppToolCalls &&
        live != null && live.registration == tool.registration &&
        !live.disabledFor(agent.disabledTools) &&
        toolRegistry.denyReason(live.name) == null &&
        saved == _grantKey(agentId, live);
  }

  bool toolNeedsConfirmation(String agentId, String name, {String? sessionId}) {
    final spec = toolRegistry.byName(name);
    if (spec == null || !_canUseTool(spec, sessionId)) return true;
    if (spec.source == OxToolSource.mcp) {
      return mcpToolApprovalFor(agentId, spec, sessionId: sessionId) != OxToolPolicy.auto;
    }
    return toolRegistry.needsConfirmation(name) &&
        !hasFullToolGrant(agentId, spec, sessionId: sessionId);
  }

  Map<String, String> _enabledToolGrants(String id) {
    final agent = activeAgentById(id);
    if (agent == null) return {};
    return {
      for (final tool in registeredForAgent(id))
        if (toolRegistry.denyReason(tool.name) == null &&
            !tool.disabledFor(agent.disabledTools))
          if (_grantKey(id, tool) case final key?) tool.name: key,
    };
  }

  void setAutomaticTools(String id, bool enabled) {
    if (_toolPermissionMode != OxToolPermissionMode.full) return;
    if (enabled) {
      _fullToolGrants[id] = _enabledToolGrants(id);
    } else {
      _fullToolGrants.remove(id);
    }
    persistNow();
    notifyListeners();
  }

  void revokeToolGrants(String name) {
    for (final access in _sessionToolAccess.values) {
      access.grants?.remove(name);
    }
    for (final tools in _fullToolGrants.values) {
      tools.remove(name);
    }
  }

  void setToolPermissionMode(
    OxToolPermissionMode mode, {
    String? customProfileId,
    String? agentId,
  }) {
    _toolPermissionMode = mode;
    if (mode == OxToolPermissionMode.full) {
      final id = agentId ?? currentAgentId;
      _fullToolGrants[id] = _enabledToolGrants(id);
    } else {
      _fullToolGrants.clear();
    }
    if (customProfileId != null) {
      _activeCustomPermissionProfileId = customProfileId;
    }
    switch (mode) {
      case OxToolPermissionMode.readOnly:
        _permFsWrite = false;
        _permExecCmd = false;
        _permNetAccess = false;
      case OxToolPermissionMode.workspaceFull:
        _permFsWrite = true;
        _permExecCmd = false;
        _permNetAccess = true;
      case OxToolPermissionMode.full:
        _permFsWrite = true;
        _permExecCmd = true;
        _permNetAccess = true;
      case OxToolPermissionMode.custom:
        final profile = _customPermissionProfiles
            .where((p) => p.id == _activeCustomPermissionProfileId)
            .firstOrNull;
        if (profile != null) {
          _permFsWrite =
              profile.allowedPermissions.contains('fs_write_workspace') ||
              profile.allowedPermissions.contains('fs_write_all');
          _permNetAccess = profile.allowedPermissions.contains('net_access');
          _permExecCmd = profile.allowedPermissions.contains('exec_cmd');
        }
    }
    if (_manualToolBlocks.contains('fs_write')) _permFsWrite = false;
    if (_manualToolBlocks.contains('exec_cmd')) _permExecCmd = false;
    if (_manualToolBlocks.contains('net_access')) _permNetAccess = false;
    persistNow();
    notifyListeners();
  }

  void upsertCustomPermissionProfile(OxCustomPermissionProfile profile) {
    final idx = _customPermissionProfiles.indexWhere((p) => p.id == profile.id);
    if (idx >= 0) {
      _customPermissionProfiles[idx] = profile;
    } else {
      _customPermissionProfiles.add(profile);
    }
    setToolPermissionMode(
      OxToolPermissionMode.custom,
      customProfileId: profile.id,
    );
  }

  void deleteCustomPermissionProfile(String id) {
    _customPermissionProfiles.removeWhere((p) => p.id == id);
    if (_activeCustomPermissionProfileId == id) {
      _activeCustomPermissionProfileId = '';
      if (_toolPermissionMode == OxToolPermissionMode.custom) {
        _toolPermissionMode = OxToolPermissionMode.workspaceFull;
      }
    }
    persistNow();
    notifyListeners();
  }

  /// 当前 Agent 的模块变量。工作目录采用已配置的 Harness 路径。
  Map<String, String> promptVariablesForAgent(OxAgentSummary agent) {
    final language = _appLanguage == 'system'
        ? PlatformDispatcher.instance.locale.toLanguageTag()
        : _appLanguage.replaceAll('_', '-');
    return <String, String>{
      '{{assistant_name}}': agent.name,
      '{{user_nickname}}': _userNickname,
      '{{current_date}}': DateTime.now().toIso8601String().split('T').first,
      '{{user_locale}}': language,
      if (agentUsesHarness(agent) && agent.harnessCwd.trim().isNotEmpty)
        '{{workspace_root}}': agent.harnessCwd.trim(),
    };
  }

  String buildAgentOxMdContext(
    OxAgentSummary agent, {
    Iterable<OxToolSpec>? offeredTools,
    bool includeWorkspaceCounts = false,
  }) {
    if (!agent.allowsAppToolCalls || agentUsesHarness(agent)) {
      return '';
    }
    final tools = offeredTools ?? toolsForAgent(agent);
    return OxBuiltinTools.buildOxMdContext(
      registry: toolRegistry,
      disabledTools: agent.disabledTools,
      memoryCount: includeWorkspaceCounts && tools.any((tool) => tool.name == 'memory_search')
          ? memoryStore.recordsOf(agent.id).length : null,
      deskAppCount: includeWorkspaceCounts ? homeAppsStore.apps.length : null,
      offeredTools: tools,
    );
  }

  /// 生成对话发送与人设预览共用的系统提示词。
  String composeModularSystemPrompt(
    OxAgentSummary agent, {
    bool keepDateVariable = false,
    String source = 'chat',
    bool Function(OxMemoryRecord)? sourceAvailable,
  }) => captureSystemPrompt(
    agent,
    source: source,
    keepDateVariable: keepDateVariable,
    sourceAvailable: sourceAvailable,
  )(agent);

  /// 人设和变量取发起时的值；每次请求前核对可用工具和常驻记忆。
  String Function(OxAgentSummary) captureSystemPrompt(
    OxAgentSummary agent, {
    bool keepDateVariable = false,
    String source = 'chat',
    bool Function(OxMemoryRecord)? sourceAvailable,
  }) {
    final prepare = captureTurnPrompt(
      agent,
      keepDateVariable: keepDateVariable,
      sourceAvailable: sourceAvailable,
    );
    return (current) => prepare(current, source, const []).hostText;
  }

  OxPromptPreview previewSystemPrompt(
    OxAgentSummary agent, {
    bool Function(OxMemoryRecord)? sourceAvailable,
    String source = 'chat',
    List<Map<String, dynamic>> history = const [],
    String? model,
  }) => captureTurnPrompt(
    agent,
    sourceAvailable: sourceAvailable,
    model: model,
  )(agent, source, history).preview;

  bool canReadCoreMemory(OxAgentSummary owner) {
    final tool = toolRegistry.byName('memory_search');
    return _promptModules.any((m) => m.id == 'mod_memory' && m.builtIn && m.enabled && m.appliesTo(owner.id)) &&
        _builtinToolsEnabled && !agentUsesHarness(owner) && owner.allowsAppToolCalls &&
        tool != null && tool.source == OxToolSource.builtin && tool.enabled &&
        tool.policy == OxToolPolicy.auto && !tool.disabledFor(owner.disabledTools);
  }

  OxTurnPromptBuilder captureTurnPrompt(
    OxAgentSummary agent, {
    bool keepDateVariable = false,
    bool Function(OxMemoryRecord)? sourceAvailable,
    String? model,
    String? recallQuery,
    String? recallSessionId,
    bool workflowTools = false,
    bool desktopPet = false,
    bool groupConversation = false,
    List<String>? characterBookConversation,
    OxProviderConfig? Function(OxAgentSummary)? resolveTurnProvider,
  }) {
    final usesLocalTools = !agentUsesHarness(agent);
    final book = agent.activeBookEnabled && !desktopPet && !workflowTools
        ? agent.characterBook
        : null;
    final resolveProvider = resolveTurnProvider ?? resolveProviderForAgent;
    final initialProvider = resolveProvider(agent);
    final startContext = promptProfileContext(agent, model: model, apiProvider: initialProvider);
    final activeProfiles = agent.promptProfiles;
    final variables = promptVariablesForAgent(agent);
    variables.addAll({
      '{{char}}': agent.name.isEmpty ? '助手' : agent.name,
      '{{user}}': _userNickname.isEmpty ? '用户' : _userNickname,
      '{{date}}': variables['{{current_date}}']!,
    });
    late final capturedBook = book != null && characterBookConversation != null
        ? book.match(
            characterBookConversation,
            variables,
            pausedEntries: agent.pausedBookEntries,
            reserveConstantBudget: usesLocalTools,
          )
        : null;
    final environment = _promptEnvironment(agent);
    final modules = <({String text, List<String> notes, bool desktop})>[];
    final shared = _promptModules.where((m) => m.appliesTo(agent.id)).toList();
    OxPromptModule? casual;
    for (final mod in [...shared, ...agent.promptModules]) {
      if (mod.writingStyle != null ||
          mod.isLegacyDefaultPersona ||
          !mod.enabled ||
          (mod.environment != OxPromptEnvironment.any && mod.environment != environment) ||
          mod.content.trim().isEmpty) {
        continue;
      }
      final block = OxPromptBlock.expand(
        title: mod.title,
        source: mod.content,
        values: variables,
        keepDate: keepDateVariable,
        syntax: OxOperitRoleImporter.isImportedModule(mod.id)
            ? OxPromptSyntax.roleCard
            : OxPromptSyntax.module,
        tokenBudget: mod.tokenBudget,
      );
      if (mod.builtIn && mod.id == OxPromptModule.casualChat.id &&
          block.text.isNotEmpty) casual = mod;
      final skipDuplicateCasual = mod.builtIn &&
          mod.id == OxPromptModule.casualChat.id &&
          _enabledNetworkResources.contains(OxNetworkResources.casualSlangId);
      if (!skipDuplicateCasual) {
        modules.add((
          text: block.text.isEmpty ? '' : '## ${mod.title}\n${block.text}',
          notes: block.notes,
          desktop: mod.isOxMd,
        ));
      }
    }
    final writing = OxWritingStyle.resolve(
      OxPromptModule.writingLevels(shared),
      OxPromptModule.writingLevels(agent.promptModules),
      globalTexts: OxPromptModule.writingTexts(shared),
      localTexts: OxPromptModule.writingTexts(agent.promptModules),
    );
    final agentPrompt = OxPromptBlock.expand(
      title: '人物设定',
      source: agent.systemPrompt,
      values: variables,
      keepDate: keepDateVariable,
      syntax: OxOperitRoleImporter.isImportedCard(agent.id)
          ? OxPromptSyntax.roleCard
          : OxPromptSyntax.persona,
    );
    final includeCore =
        !desktopPet && !groupConversation && canReadCoreMemory(agent);

    bool sameDestination(OxAgentSummary current) {
      final destination = resolveProvider(current);
      return initialProvider?.hasSameChatDestination(destination) ??
          destination == null;
    }

    OxProfileSelection? selectForRequest(
      OxPromptProfiles profiles,
      String source,
      String? initialSource,
    ) {
      OxProfileSelection? select(String requestedSource) => profiles.selectRule((
        provider: startContext.provider,
        model: startContext.model,
        reasoning: startContext.reasoning,
        source: requestedSource,
      ));
      final selected = select(source);
      return source == 'tool' &&
              initialSource != null &&
              selected?.rule.source != 'tool'
          ? select(initialSource)
          : selected;
    }

    String? startingSource;
    return (current, source, history, {excludedTools, onRecallAuthorization}) {
      if (source != 'tool') startingSource = source;
      final initialSource = startingSource;
      final selected = selectForRequest(activeProfiles, source, initialSource);
      final match = selected?.match;
      if (selected != null && onRecallAuthorization != null) {
        // 出站时用本轮的匹配参数核对当前规则，组装正文继续沿用发起时的配置。
        onRecallAuthorization((liveAgent) {
          final profiles = liveAgent.promptProfiles;
          if (!profiles.includeRecall) return false;
          final live = selectForRequest(profiles, source, initialSource);
          if (live == null ||
              live.match.level != selected.match.level ||
              live.rule.source != selected.rule.source) {
            return false;
          }
          final profile = live.match.profile;
          return profile.id == selected.match.profile.id &&
              profile.memoryBinding == 'query' &&
              profile.blocks.any(
                (block) => block.key == 'memory_top' && block.enabled,
              );
        });
      }

      if (current.id != agent.id) throw StateError('系统提示词的 Agent 已变更');
      late final memoryRecords = memoryStore.readCurrentRecords(current.id);
      late final checkProvenance = OxDreamingEvidence.recallCheck(
        memoryRecords,
        chatSource: _chatMemory?.evidence(current.id),
      );
      bool available(OxMemoryRecord record) => record.requiresSourceReview
          ? checkProvenance(record)
          : sourceAvailable?.call(record) ?? OxCoreMemory.hasSource(record, null);

      final tools =
          _builtinToolsEnabled && usesLocalTools && current.allowsAppToolCalls
          ? toolsForAgent(current, sessionId: recallSessionId, webProviderId: resolveProvider(current)?.id).where(
                (tool) => excludedTools?.contains(tool.name) != true && (desktopPet
                    ? tool.availableToDesktopPet
                    : groupConversation
                        ? tool.availableToGroupChat
                        : (!workflowTools && source != 'workflow') || tool.availableToWorkflow),
              )
          : const <OxToolSpec>[];
      final hasDesktopTools = tools.any(
        (tool) =>
            tool.source == OxToolSource.builtin &&
            tool.name.startsWith('desk_'),
      );
      OxCoreMemory? core;
      if (includeCore &&
          canReadCoreMemory(current) &&
          sameDestination(current)) {
        try {
          core = OxCoreMemory.select(
            current.id,
            memoryRecords,
            sourceAvailable: available,
            tokenBudget: coreMemoryBudget(current.id),
          );
        } on OxMemoryStorageException {
          // 事实源尚不可读时，本轮仍可使用人设与普通对话。
        }
      }
      final visible = modules
          .where((m) => !m.desktop || (hasDesktopTools && !desktopPet))
          .toList();
      final useBook =
          book != null &&
          current.activeBookEnabled &&
          current.sameBookSource(agent) &&
          const {'chat', 'voice', 'tool'}.contains(source);
      var lore = const OxCharacterBookMatch([], 0);
      if (useBook) {
        final paused = current.pausedBookEntries;
        final sameSelection = setEquals(
          paused,
          agent.pausedBookEntries,
        );
        // 工具跟进沿用发起时的扫描正文；期间暂停的条目立即退出，恢复从下一轮起生效。
        lore =
            (sameSelection ? capturedBook : null) ??
            book.match(
              characterBookConversation ??
                  OxCharacterBook.previewConversation(history),
              variables,
              pausedEntries: sameSelection
                  ? paused
                  : {...agent.pausedBookEntries, ...paused},
              reserveConstantBudget: usesLocalTools,
            );
      }
      final bookSources = lore.sources;
      final pinned = usesLocalTools
          ? lore.hits.where((hit) => hit.entry.constant)
          : lore.hits;
      final turnSections = <String>[];
      if (usesLocalTools) {
        for (final after in [false, true]) {
          final text = lore.hits.where((hit) =>
              !hit.entry.constant && hit.entry.afterCharacter == after)
              .map((hit) => hit.text).join('\n\n');
          if (text.isNotEmpty) {
            turnSections.add('## 本轮角色书 · ${after ? '人设后' : '人设前'}\n$text');
          }
        }
      }
      String? casualHints;
      final expression = casual ??
          (_enabledNetworkResources.contains(OxNetworkResources.casualSlangId)
              ? OxPromptModule.casualChat
              : null);
      if (expression != null &&
          const {'chat', 'voice', 'tool'}.contains(source)) {
        final input = characterBookConversation == null
            ? OxCharacterBook.previewConversation(
                history.where((row) => row['role'] == 'user').toList(),
              ).firstOrNull
            : characterBookConversation.firstOrNull;
        if (input != null && input.isNotEmpty) {
          try {
            final dictionary = _dictionaries[expression] ??=
                OxCasualDictionary.read(expression.dictionary);
            final hints = dictionary.match(input);
            if (hints.isNotEmpty) {
              casualHints = hints;
              if (!_enabledNetworkResources
                  .contains(OxNetworkResources.casualSlangId)) {
                turnSections.add('## 日常聊天词例\n$hints');
              }
            }
          } on FormatException {
            // 词库损坏时，保留其他插件和角色书。
          }
        }
      }
      final activeNetworkIds = <String>{
        ..._enabledNetworkResources,
        if (casual != null) OxNetworkResources.casualSlangId,
      };
      final supportsNetworkIndex =
          tools.any((tool) => tool.name == OxSkillReadTool.name);
      final networkInjection = OxNetworkResources.buildPromptInjection(
        activeNetworkIds,
        supportsIndex: supportsNetworkIndex,
        casualHints: casualHints,
      );
      final turnLore = turnSections.join('\n\n');
      final base = [
        for (final module in visible)
          if (module.text.isNotEmpty) module.text,
        for (final hit in pinned)
          if (!hit.entry.afterCharacter) hit.text,
        if (agentPrompt.text.isNotEmpty) agentPrompt.text,
        for (final hit in pinned)
          if (hit.entry.afterCharacter) hit.text,
        if (writing.text.isNotEmpty) writing.text,
        if (networkInjection.isNotEmpty) networkInjection,
        '## 你在应用中的当前资料\n'
            '${OxAgentIdentityTool.describe((name: current.name, avatar: current.avatar))}',
        if (groupConversation)
          '## 群聊\n以自己的 Agent 身份发言。带署名的历史内容是群成员的发言。'
          '当前用户消息由本轮选中的成员分别回答。',
      ].join('\n\n');
      List<OxMemoryRecord> recall() {
        if (!activeProfiles.includeRecall ||
            !current.promptProfiles.includeRecall ||
            !current.promptProfiles.enabled ||
            match?.profile.memoryBinding != 'query' ||
            !includeCore ||
            !canReadCoreMemory(current) ||
            !sameDestination(current)) {
          return const [];
        }
        final query =
            recallQuery ??
            history.where((m) => m['role'] == 'user').lastOrNull?['content'];
        if (query is! String || query.trim().isEmpty) return const [];
        try {
          final records = {
            for (final r in memoryRecords) (r.layer.key, r.id): r,
          };
          const limit = 3;
          final hits = memoryStore.search(
            current.id,
            query,
            limit: limit,
            includePaused: false,
            includeRecord: (id, layer) {
              final record = records[(layer, id)];
              return record != null &&
                  record.canRecall &&
                  (record.layer == OxMemoryLayer.l2 ||
                      (record.layer == OxMemoryLayer.l1 &&
                          record.sourceSession != recallSessionId)) &&
                  record.content.trim().isNotEmpty &&
                  OxCoreMemory.hasSource(record, available);
            },
          );
          final rows = [for (final hit in hits) records[(hit.layer, hit.id)]!];
          if (rows.length < limit) {
            final term = OxSearchText.literal(query.trim());
            for (final record in memorySessionSummaries(current.id)) {
              if (record.sourceSession == recallSessionId ||
                  records.containsKey((record.layer.key, record.id)) ||
                  !term.hasMatch(record.content) ||
                  !OxCoreMemory.hasSource(record, available)) {
                continue;
              }
              rows.add(record);
              if (rows.length == limit) break;
            }
          }
          return rows;
        } on OxMemoryStorageException {
          return const [];
        }
      }

      bool modelAllowsTools(OxProviderConfig? provider) =>
          provider?.capabilitiesForModel(startContext.model).supportsTools ?? true;
      final supportsTools = match == null ||
          (modelAllowsTools(initialProvider) && modelAllowsTools(resolveProvider(current)));
      return OxProfileDelivery.compose(
        match: match,
        protocol: usesLocalTools
            ? initialProvider?.protocol ?? 'openai'
            : 'harness',
        base: base,
        coreSelection: core,
        toolText: tools.isEmpty ? '' : buildAgentOxMdContext(current, offeredTools: tools),
        toolsAvailable: tools.isNotEmpty,
        endpointSupportsTools: supportsTools,
        recallRecords: recall,
        characterBookSources: bookSources,
        turnLore: turnLore,
        values: variables,
        keepDate: keepDateVariable,
        history: history,
        notes: [
          for (final module in visible) ...module.notes,
          ...agentPrompt.notes,
          ...bookSources,
          if (turnLore.isNotEmpty) '本轮命中的词条放在当前输入前。',
          if (lore.omitted > 0) '角色书预算略去了 ${lore.omitted} 个条目。',
          ...writing.notes,
          if (activeProfiles.enabled &&
              !activeProfiles.isEmpty &&
              match == null)
            '当前服务商、模型、思考等级和来源没有匹配配置，沿用此 Agent 的人设。',
        ],
      );
    };
  }

  void updateTerminalShortcuts(List<OxTerminalShortcutItem> items) {
    _terminalShortcuts
      ..clear()
      ..addAll(items);
    persistNow();
    notifyListeners();
  }

  void addCustomVaultEntry(OxCustomVaultEntry entry) {
    final idx = _customVaultEntries.indexWhere((e) => e.id == entry.id);
    if (idx >= 0) {
      _customVaultEntries[idx] = entry;
    } else {
      _customVaultEntries.insert(0, entry);
    }
    persistNow();
    notifyListeners();
  }

  void removeCustomVaultEntry(String id) {
    _customVaultEntries.removeWhere((e) => e.id == id);
    persistNow(deletedSlots: {OxStateSecretCodec.customVaultSlot(id)});
    notifyListeners();
  }

  Future<bool> saveCustomVaultEntry(
    OxCustomVaultEntry entry, {
    OxCustomVaultEntry? expected,
    ValueChanged<String>? onFailure,
  }) async {
    final error = await _commitCustomVaultEntry(entry.id, entry, expected);
    if (error == null) return true;
    onFailure?.call(error);
    return false;
  }

  Future<bool> deleteCustomVaultEntry(OxCustomVaultEntry entry) async =>
      await _commitCustomVaultEntry(entry.id, null, entry) == null;

  Future<String?> _commitCustomVaultEntry(
    String id,
    OxCustomVaultEntry? replacement,
    OxCustomVaultEntry? expected,
  ) => _enqueueConfirmedMutation(() async {
    bool isCurrent() => !_disposed && (expected == null
        ? !_customVaultEntries.any((entry) => entry.id == id)
        : currentCustomVaultEntry(expected) != null);
    const entryChanged = '凭据已变更，请重新打开后编辑。';
    if (!isCurrent()) return entryChanged;
    if (replacement != null && (replacement.name.trim().isEmpty ||
        (replacement.secret.trim().isEmpty && expected == null))) {
      return '请填写名称和凭据。';
    }
    List<OxCustomVaultEntry> snapshot() {
      var nextEntry = replacement;
      if (nextEntry != null && nextEntry.secret.isEmpty && expected != null) {
        final current = currentCustomVaultEntry(expected);
        if (current != null && current.secret.isNotEmpty) {
          nextEntry = nextEntry.withSecret(current.secret);
        }
      }
      return [
        if (expected == null && nextEntry != null) nextEntry,
        for (final entry in _customVaultEntries)
          if (entry.id != id) entry else if (nextEntry != null) nextEntry,
      ];
    }
    var next = snapshot();
    void publish() {
      _customVaultEntries
        ..clear()
        ..addAll(next);
      _lastCredentialError = persistence?.lastVaultError;
      if (!_disposed) notifyListeners();
    }
    final svc = persistence;
    if (svc == null) {
      publish();
      return null;
    }
    final changed = StateError('凭据已变更');
    try {
      await svc.saveCustomVaultConfirmed(
        _composeStateMap(vaultEntriesOverride: next),
        deletedSlots: replacement == null ? {OxStateSecretCodec.customVaultSlot(id)} : {},
        entriesAtCommit: () {
          if (!isCurrent()) throw changed;
          next = snapshot();
          return next.map((entry) => entry.toJson()).toList();
        },
        publish: publish,
      );
      return null;
    } catch (error) {
      if (identical(error, changed)) return entryChanged;
      final message = error is OxVaultException
          ? error.message
          : '无法保存凭据，请检查存储空间和写入权限。';
      _lastCredentialError = message;
      if (!_disposed) notifyListeners();
      return message;
    }
  });

  void updateAppLanguage(String lang) {
    if (_appLanguage == lang) return;
    _appLanguage = lang;
    persistNow();
    notifyListeners();
  }

  void updateNotificationPrefs({
    bool? enabled,
    bool? taskComplete,
    bool? toolApproval,
    bool? quietHours,
  }) {
    if (enabled != null) _notificationsEnabled = enabled;
    if (taskComplete != null) _notifyTaskComplete = taskComplete;
    if (toolApproval != null) _notifyToolApproval = toolApproval;
    if (quietHours != null) _notifyQuietHours = quietHours;
    persistNow();
    notifyListeners();
  }

  /// 首用引导是否已完成。
  bool _onboardingCompleted = false;
  bool _firstSetupPending = false;
  OxFirstSetupProgress? _firstSetupProgress;

  OxFirstSetupProgress? get firstSetupProgress =>
      firstSetupPending ? _firstSetupProgress : null;

  bool saveFirstSetupProgress(OxFirstSetupProgress? value) {
    if (!firstSetupPending) return false;
    final previous = _firstSetupProgress;
    _firstSetupProgress = value;
    try {
      persistence?.saveSync(_composeStateMap());
      return true;
    } on FileSystemException {
      _firstSetupProgress = previous;
      return false;
    } on OxVaultException {
      _firstSetupProgress = previous;
      return false;
    }
  }

  bool get firstSetupPending => _firstSetupPending && !_onboardingCompleted;

  /// 仅在普通启动确认数据目录为空后开启，随后和用户的配置一起保存。
  void beginFirstSetup() => _firstSetupPending = true;

  final List<OxMcpServerConfig> _mcpServers = <OxMcpServerConfig>[];

  final List<OxProviderConfig> _providers = <OxProviderConfig>[];
  final List<OxAgentSummary> _agents = <OxAgentSummary>[];
  OxNetworkProxyConfig _networkProxy = const OxNetworkProxyConfig();

  OxNetworkProxyConfig get networkProxy => _networkProxy;

  String get currentAgentId => _currentAgentId;
  String get currentSessionId => _currentSessionId;
  OxSystemAssistantBinding? get systemAssistantBinding => _systemAssistantBinding;
  String get defaultStartupRoot => _defaultStartupRoot;
  String get activeProviderId => _activeProviderId;
  OxConnectionSummary get connections => _connections;
  OxMotionConfig get motion => _motion;
  double get themeFontScale => OxAppearanceConfig.normalizeFontScale(
    themeController.committedConfig?.fontScale ?? 1.0,
  );
  double? get fontScaleOverride => _fontScaleOverride;
  double get fontScale => _fontScaleOverride ?? themeFontScale;
  double? get bodyLineHeightOverride => _bodyLineHeightOverride;
  bool get highContrast => _highContrast;
  double get backgroundIntensity => _backgroundIntensity;

  /// 语义标签增强是否开启。
  bool get semanticLabels => _semanticLabels;

  /// 当前壁纸预设标识。
  String get wallpaperPreset => _wallpaperPreset;

  /// 用户上传的全局壁纸本地路径；为空表示使用主题预设纹理。
  String get customWallpaperPath => _customWallpaperPath;

  /// 壁纸模糊半径，单位像素。
  double get wallpaperBlurRadius => _wallpaperBlurRadius;

  /// 壁纸作用范围：`global`（全局生效）或 `chat`（仅对话页）。
  String get wallpaperScope => _wallpaperScope;

  /// 目标屏幕刷新率（Hz），`0` 表示跟随系统自动。
  int get preferredRefreshRate => _preferredRefreshRate;

  /// 本地向量检索模型标识。
  String get embeddingModel => _embeddingModel;

  /// 用户在对话中的显示昵称。
  String get userNickname => _userNickname;

  /// 用户头像规格：空串为自动首字头像，`emoji:<字符>`、`color:#RRGGBB` 或 `image:<本地路径>`。
  String get userAvatar => _userAvatar;

  OxChatStyleSettings get chatStyleSettings => _chatStyle;

  /// 对话流中是否显示用户与智能体头像及昵称。
  bool get showChatAvatars => _chatStyle.showAvatars;

  int get chatAvatarSize => _chatStyle.avatarSize;

  bool get chatAvatarsCircular => _chatStyle.avatarRoundness == 1;
  double get chatAvatarRoundness => _chatStyle.avatarRoundness;
  bool get showChatHeaderModel => _chatStyle.showHeaderModel;
  bool get showChatAgentModel => _chatStyle.showAgentModel;

  /// 对话流中是否显示消息时间戳。
  bool get showChatTimestamps => _chatStyle.showTimestamps;

  /// 助手回复底部是否显示耗时与 Token 用量摘要。
  bool get showChatTokenStats => _chatStyle.showTokenStats;

  /// 对话气泡风格：`paper`（纸墨卡片）、`minimal`（极简通栏）、`bubble`（圆角气泡）。
  String get chatBubbleStyle => _chatStyle.bubbleStyle;

  /// 对话消息排版密度：`compact`（紧凑）、`standard`（标准）、`relaxed`（舒展）。
  String get chatDensity => _chatStyle.density;

  Future<bool> saveUserProfile({String? nickname, String? avatar}) {
    return _enqueueConfirmedMutation(() async {
      while (!_disposed) {
        final oldName = _userNickname;
        final oldAvatar = _userAvatar;
        final name = nickname == null ? oldName : _profileName(nickname);
        final photo = avatar?.trim() ?? oldAvatar;
        if (name == oldName && photo == oldAvatar) return true;
        try {
          await persistence?.saveConfirmed(
            _composeStateMap()
              ..['userNickname'] = name
              ..['userAvatar'] = photo,
          );
        } catch (_) {
          return false;
        }
        if (oldName != _userNickname || oldAvatar != _userAvatar) continue;
        _userNickname = name;
        _userAvatar = photo;
        if (!_disposed) notifyListeners();
        return true;
      }
      return false;
    });
  }

  String _profileName(String nickname) {
    final trimmed = nickname.trim();
    return trimmed.isEmpty
        ? '我'
        : trimmed.characters.take(maxNicknameLength).toString();
  }

  void updateUserNickname(String nickname) {
    final normalized = _profileName(nickname);
    if (_userNickname == normalized) return;
    _userNickname = normalized;
    persistNow();
    notifyListeners();
  }

  void updateUserAvatar(String avatarSpec) {
    final normalized = avatarSpec.trim();
    if (_userAvatar == normalized) return;
    _userAvatar = normalized;
    persistNow();
    notifyListeners();
  }

  void updateChatStyleSettings(OxChatStyleSettings next) {
    if (_chatStyle == next) return;
    _chatStyle = next;
    persistNow();
    notifyListeners();
  }

  void updateShowChatAvatars(bool visible) =>
      updateChatStyleSettings(_chatStyle.copyWith(showAvatars: visible));

  void updateChatAvatarSize(int size) {
    if (size < 18 || size > 48) return;
    updateChatStyleSettings(_chatStyle.copyWith(avatarSize: size));
  }

  void updateChatAvatarsCircular(bool circular) =>
      updateChatAvatarRoundness(circular ? 1 : 0.6);

  void updateChatAvatarRoundness(double fraction) {
    if (!fraction.isFinite || fraction < 0 || fraction > 1) return;
    updateChatStyleSettings(_chatStyle.copyWith(avatarRoundness: fraction));
  }

  void updateShowChatHeaderModel(bool value) =>
      updateChatStyleSettings(_chatStyle.copyWith(showHeaderModel: value));

  void updateShowChatAgentModel(bool value) =>
      updateChatStyleSettings(_chatStyle.copyWith(showAgentModel: value));

  void updateShowChatTimestamps(bool visible) =>
      updateChatStyleSettings(_chatStyle.copyWith(showTimestamps: visible));

  void updateShowChatTokenStats(bool visible) =>
      updateChatStyleSettings(_chatStyle.copyWith(showTokenStats: visible));

  void updateChatBubbleStyle(String style) {
    final normalized = OxChatStyleSettings.bubbleStyles.contains(style)
        ? style
        : 'paper';
    updateChatStyleSettings(_chatStyle.copyWith(bubbleStyle: normalized));
  }

  void updateChatDensity(String density) {
    final normalized = OxChatStyleSettings.densities.contains(density)
        ? density
        : 'standard';
    updateChatStyleSettings(_chatStyle.copyWith(density: normalized));
  }

  static bool _skinWallpaperIsChatOnly(String scope) =>
      scope == 'chat' || scope == '仅对话页' || scope == '仅首页与对话';

  OxAppearanceConfig withActiveWallpaper(OxAppearanceConfig skin) =>
      skin.copyWith(
        wallpaperPreset: _wallpaperPreset,
        customWallpaperPath: _customWallpaperPath,
        clearCustomWallpaperPath: _customWallpaperPath.isEmpty,
        wallpaperBlur: _wallpaperBlurRadius,
        backgroundIntensity: _backgroundIntensity,
        wallpaperPageOverride: _wallpaperScope == 'chat' ? '仅对话页' : '全局生效',
      );

  void applySkinWallpaper(OxAppearanceConfig skin) {
    _wallpaperPreset = skin.wallpaperPreset;
    _customWallpaperPath = skin.customWallpaperPath ?? '';
    _wallpaperBlurRadius = skin.wallpaperBlur.clamp(0.0, 40.0);
    _backgroundIntensity = skin.backgroundIntensity.clamp(0.0, 1.0);
    _wallpaperScope = _skinWallpaperIsChatOnly(skin.wallpaperPageOverride)
        ? 'chat'
        : 'global';
    persistNow();
    notifyListeners();
  }

  void setWallpaperScope(String scope) {
    final normalized = scope == 'chat' ? 'chat' : 'global';
    if (_wallpaperScope == normalized) return;
    _wallpaperScope = normalized;
    persistNow();
    notifyListeners();
  }

  void setPreferredRefreshRate(int hz) {
    final normalized = hz >= 0 ? hz : 0;
    if (_preferredRefreshRate == normalized) return;
    _preferredRefreshRate = normalized;
    persistNow();
    notifyListeners();
  }

  void setEmbeddingModel(String model) {
    final trimmed = model.trim();
    if (trimmed.isEmpty || _embeddingModel == trimmed) return;
    _embeddingModel = trimmed;
    persistNow();
    notifyListeners();
  }

  /// 各页面独立背景强度快照（键：chat / apps / terminal / devices / settings，默认均 1.0）。
  Map<String, double> get pageBackgroundIntensities =>
      Map<String, double>.unmodifiable(_pageBackgroundIntensities);

  /// 读取指定页面的独立背景强度（缺省为 1.0）。
  double pageBackgroundIntensity(String pageKey) =>
      (_pageBackgroundIntensities[pageKey] ?? 1.0).clamp(0.0, 1.0);

  /// 计算指定页面最终生效的背景强度（全局强度 × 页面强度）。
  double effectiveBackgroundIntensity(String pageKey) =>
      (_backgroundIntensity * pageBackgroundIntensity(pageKey)).clamp(0.0, 1.0);

  /// 卡片圆角半径，单位像素。
  double get cardRadius => _cardRadius;

  /// Agent 是否可写入工作区文件。
  bool get permFsWrite => _permFsWrite;

  /// Agent 是否可访问外部网络。
  bool get permNetAccess => _permNetAccess;

  /// Agent 是否可执行终端命令。
  bool get permExecCmd => _permExecCmd;

  /// 是否开启匿名诊断遥测。
  bool get telemetry => _telemetry;

  /// 导出日志前是否自动脱敏。
  bool get redactLogs => _redactLogs;

  /// 终端字号，单位 sp。
  double get terminalFontSize => _terminalFontSize;

  /// 终端光标样式：block / underline / bar。
  String get terminalCursor => _terminalCursor;

  /// 终端滚动缓冲区行数。
  int get terminalScrollback => _terminalScrollback;

  /// 无线调试配对记录。
  OxWirelessPairingRecord get wirelessPairing => _wirelessPairing;

  String get terminalDraft => _terminalDraft;

  /// 串行化所有异步确认写入，防止并发调用在加密等待期间基于过期集合覆盖彼此记录。
  Future<void>? _saveQueueTail;

  Future<T> _enqueueConfirmedMutation<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    final prev = _saveQueueTail;
    late final Future<void> current;
    Future<void> run() async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      } finally {
        if (identical(_saveQueueTail, current)) {
          _saveQueueTail = null;
        }
      }
    }

    current = prev == null ? run() : prev.then((_) => run());
    _saveQueueTail = current;
    return completer.future;
  }

  /// 首用引导是否已完成。
  bool get onboardingCompleted => _onboardingCompleted;

  /// 标记引导完成并持久化。
  void completeOnboarding() {
    if (_onboardingCompleted) return;
    _onboardingCompleted = true;
    persistNow();
    notifyListeners();
  }

  /// 异步确认标记引导完成并等待串行持久化队列排空。
  Future<bool> completeOnboardingAsync() {
    return _enqueueConfirmedMutation<bool>(() async {
      final svc = persistence;
      if (svc != null) {
        try {
          await svc.saveConfirmed(
            _composeStateMap(onboardingCompletedOverride: true),
          );
        } catch (e) {
          _lastCredentialError = _describeVaultError(e);
          if (!_disposed) notifyListeners();
          return false;
        }
      }
      _onboardingCompleted = true;
      _lastCredentialError = persistence?.lastVaultError;
      if (!_disposed) notifyListeners();
      return true;
    });
  }

  /// 已配置的 MCP 服务器，按添加顺序。
  List<OxMcpServerConfig> get mcpServers =>
      List<OxMcpServerConfig>.unmodifiable(_mcpServers);

  /// 新增或更新一条 MCP 服务器配置。
  void upsertMcpServer(OxMcpServerConfig config) {
    final index = _mcpServers.indexWhere((s) => s.id == config.id);
    final old = index >= 0 ? _mcpServers[index] : null;
    config = _mcpDraft(config, old);
    final deleted = _deletedMcpSlots(old, config);
    if (index >= 0) {
      _mcpServers[index] = config;
    } else {
      _mcpServers.add(config);
    }
    _mcpOAuthRenewals.remove(config.id)?.operation.cancel();
    _mcpOAuthFailures.remove(config.id);
    mcpChatTools.configurationChanged();
    persistNow(deletedSlots: deleted);
    notifyListeners();
  }

  /// 异步确认保存 MCP 服务器配置：原生加密与原子落盘成功前不提交新凭据。
  OxMcpServerConfig _mcpDraft(OxMcpServerConfig draft, OxMcpServerConfig? old) {
    final retain = old != null && old.approved && draft.enabled && old.sameProgram(draft) && setEquals(old.agentIds, draft.agentIds);
    return draft.copyWith(launchGrant: retain ? old.launchGrant : '');
  }

  Future<bool> saveMcpServer(
    OxMcpServerConfig draft, {
    OxMcpServerConfig? expected,
    bool approveLaunch = false,
    bool createOnly = false,
    bool Function()? stillCurrent,
    bool renewOAuth = false,
  }) {
    return _enqueueConfirmedMutation<bool>(() async {
      if (_disposed || stillCurrent?.call() == false) return false;
      final index = _mcpServers.indexWhere((s) => s.id == draft.id);
      final old = index >= 0 ? _mcpServers[index] : null;
      if ((createOnly && old != null) || (expected != null && !identical(expected, old))) return false;
      if (draft.usesHttp && !draft.hasTarget) {
        final restrictExisting = old != null && !approveLaunch &&
            old.sameProgram(draft) && old.agentIds.containsAll(draft.agentIds) &&
            (!draft.enabled || old.enabled);
        if (!restrictExisting) return false;
      }
      if (renewOAuth &&
          (expected == null || old == null || !old.approved || !draft.enabled ||
              !old.sameTarget(draft) || !setEquals(old.agentIds, draft.agentIds) ||
              !mapEquals(old.headers, draft.headers) || !mapEquals(old.env, draft.env) ||
              draft.oauth == null || old.oauth?.sameAccount(draft.oauth!) != true ||
              old.oauth?.sameRegistration(draft.oauth!) != true ||
              old.oauth?.scopes.toSet().containsAll(draft.oauth!.scopes) != true)) return false;
      if (approveLaunch && (!draft.enabled || !draft.hasTarget || draft.agentIds.isEmpty ||
          draft.agentIds.any((id) => activeAgentById(id) == null))) {
        return false;
      }
      final config = renewOAuth
          ? draft.copyWith(launchGrant: old!.launchGrant)
          : approveLaunch
          ? draft.copyWith(launchGrant: OxMcpServerConfig.newGrant())
          : _mcpDraft(draft, old);
      final deleted = _deletedMcpSlots(old, config);
      List<OxMcpServerConfig> replace() => [
        for (final server in _mcpServers) server.id == draft.id ? config : server,
        if (old == null) config,
      ];
      var nextList = replace();
      bool current() => !_disposed && stillCurrent?.call() != false &&
          identical(old, _mcpServers.where((row) => row.id == draft.id).firstOrNull) &&
          (!approveLaunch || draft.agentIds.every((id) => activeAgentById(id) != null)) &&
          (!renewOAuth || draft.agentIds.any((id) => activeAgentById(id) != null));

      void publish() {
        _mcpServers
          ..clear()
          ..addAll(nextList);
        _mcpOAuthFailures.remove(config.id);
        if (!renewOAuth) _mcpOAuthRenewals.remove(config.id)?.operation.cancel();
        mcpChatTools.configurationChanged();
        _lastCredentialError = persistence?.lastVaultError;
        notifyListeners();
      }

      final svc = persistence;
      if (svc == null) {
        if (!current()) return false;
        publish();
        return true;
      }
      final expired = StateError('连接授权已失效');
      try {
        await svc.saveMcpServersConfirmed(
          _composeStateMap(mcpServersOverride: nextList),
          deletedSlots: deleted,
          serversAtCommit: () {
            if (!current()) throw expired;
            nextList = replace();
            return nextList.map((server) => server.toJson()).toList();
          },
          publish: publish,
        );
        return true;
      } catch (error) {
        if (identical(error, expired)) return false;
        _lastCredentialError = _describeVaultError(error);
        if (!_disposed) notifyListeners();
        return false;
      }
    });
  }

  /// 删除一条 MCP 服务器配置。
  void removeMcpServer(String id) {
    final before = _mcpServers.length;
    _mcpServers.removeWhere((s) => s.id == id);
    if (_mcpServers.length == before) return;
    _mcpOAuthRenewals.remove(id)?.operation.cancel();
    _mcpOAuthFailures.remove(id);
    mcpChatTools.configurationChanged();
    persistNow(deletedSlots: OxStateSecretCodec.slotsForMcpServer(id));
    notifyListeners();
  }

  /// 异步确认删除一条 MCP 服务器配置及其关联凭据槽位。
  Future<bool> removeMcpServerAsync(String id, {OxMcpServerConfig? expected}) {
    return _enqueueConfirmedMutation<bool>(() async {
      if (expected != null && !_mcpServers.any((v) => identical(expected, v))) return false;
      final nextList = _mcpServers.where((s) => s.id != id).toList();
      if (nextList.length == _mcpServers.length) return true;
      final deleted = OxStateSecretCodec.slotsForMcpServer(id);
      final svc = persistence;
      if (svc != null) {
        try {
          await svc.saveConfirmed(
            _composeStateMap(mcpServersOverride: nextList),
            deletedSlots: deleted,
          );
        } catch (e) {
          _lastCredentialError = _describeVaultError(e);
          if (!_disposed) notifyListeners();
          return false;
        }
      }
      _mcpServers.removeWhere((s) => s.id == id);
      _mcpOAuthRenewals.remove(id)?.operation.cancel();
      _mcpOAuthFailures.remove(id);
      mcpChatTools.configurationChanged();
      _lastCredentialError = persistence?.lastVaultError;
      if (!_disposed) notifyListeners();
      return true;
    });
  }

  /// 切换启用状态。
  void setMcpServerEnabled(String id, bool enabled) {
    final index = _mcpServers.indexWhere((s) => s.id == id);
    if (index < 0) return;
    if (_mcpServers[index].enabled == enabled) return;
    _mcpServers[index] = _mcpServers[index].copyWith(enabled: enabled, launchGrant: '');
    _mcpOAuthRenewals.remove(id)?.operation.cancel();
    _mcpOAuthFailures.remove(id);
    mcpChatTools.configurationChanged();
    persistNow();
    notifyListeners();
  }

  Future<void> updateNetworkProxy(OxNetworkProxyConfig next) async {
    _networkProxy = next;
    persistNow();
    notifyListeners();
    await _syncNetworkProxyRuntime();
  }

  Future<void> _syncNetworkProxyRuntime() async {
    try {
      final p = persistence;
      final rootDir = p != null
          ? Directory('${File(p.filePath).parent.path}/network')
          : null;
      String? nativeLibDir;
      final channel = OxPlatformContainerChannel();
      if (Platform.isAndroid) {
        try {
          nativeLibDir = await channel.nativeLibraryDir();
        } catch (_) {}
      }
      OxAppProxyRuntime.instance.attachTailscaleBackend(
        OxTailscaleService.instance,
      );
      OxAppProxyRuntime.instance.configureEnvironment(
        workRootDir: rootDir,
        androidNativeLibDir: nativeLibDir,
        syncContainerEnv: Platform.isAndroid
            ? (env) async {
                try {
                  await channel.setProxyEnv(env);
                } catch (_) {}
              }
            : null,
      );
      await OxAppProxyRuntime.instance.applyConfig(_networkProxy);
    } catch (_) {}
  }

  List<OxProviderConfig> get providers =>
      List<OxProviderConfig>.unmodifiable(_providers);
  List<OxAgentSummary> get agents =>
      List<OxAgentSummary>.unmodifiable(_agents.where((a) => !a.archived));
  List<OxAgentSummary> get archivedAgents =>
      List<OxAgentSummary>.unmodifiable(_agents.where((a) => a.archived));

  /// 当前是否存在用户实际配置完成的服务商（排除默认未主动选中的本地 Ollama 占位项）。
  bool get hasConfiguredProvider {
    if (_providers.isEmpty) return false;
    final current = activeProvider;
    if (current != null &&
        current.isConfigured &&
        (current.id != 'ollama_local' || _activeProviderId == 'ollama_local')) {
      return true;
    }
    return _providers.any((p) => p.id != 'ollama_local' && p.isConfigured);
  }

  OxProviderConfig? get activeProvider => _defaultProvider();

  String providerRemovalMessage(OxProviderConfig target) {
    final names = _agents.where((a) => a.providerId == target.id).map((a) => a.name);
    final next = _defaultProvider(excluding: target.id);
    return [
      '删除「${target.name}」及其本机密钥？',
      if (names.isNotEmpty)
        '${names.take(3).join('、')}${names.length > 3 ? ' 等 ${names.length} 位 Agent' : ''}需要重新选择 Provider。',
      if (activeProvider?.id == target.id)
        next == null || !next.isConfigured
            ? '请重新设置默认 Provider。'
            : '跟随默认的会话将使用「${next.name}」。',
    ].join('\n');
  }

  OxProviderConfig? _defaultProvider({String? excluding}) {
    final entries = _providers.where((p) => p.id != excluding);
    final available = entries.where(
      (p) => !p.id.startsWith(oxLegacyProviderPrefix),
    );
    final selected = entries.where((p) => p.id == _activeProviderId)
        .firstOrNull ?? available.firstOrNull;
    if (selected == null || selected.isConfigured ||
        selected.id.startsWith(oxLegacyProviderPrefix)) {
      return selected;
    }
    final configured = available.where(
      (p) => p.id != 'ollama_local' && p.isConfigured,
    );
    if (configured.isNotEmpty) return configured.first;
    return selected;
  }

  OxAgentSummary get currentAgent => resolveAgent(_currentAgentId);

  OxAgentSummary? agentById(String id) =>
      _agents.where((agent) => agent.id == id).firstOrNull;

  OxAgentSummary? activeAgentById(String id) =>
      _agents.where((agent) => agent.id == id && !agent.archived).firstOrNull;

  /// 旧记忆库可缺少档案；已归档或在编辑期间移除的档案保持只读。
  bool canEditAgentMemory(String agentId, {bool requireProfile = false}) {
    final profile = _agents.where((agent) => agent.id == agentId).firstOrNull;
    return profile == null ? !requireProfile : !profile.archived;
  }

  OxAgentSummary resolveAgent(String agentId) {
    if (_agents.isEmpty) {
      return const OxAgentSummary(id: 'ox', name: 'Ox 助手', builtIn: true);
    }
    return _agents.firstWhere(
      (a) => a.id == agentId && !a.archived,
      orElse: () =>
          _agents.firstWhere((a) => !a.archived, orElse: () => _agents.first),
    );
  }

  OxProviderConfig? resolveProviderForAgent(OxAgentSummary agent) {
    if (_providers.isEmpty) return null;
    if (agent.providerId.isNotEmpty) {
      if (agent.providerId == oxLegacyOfflineProviderId) return null;
      return _providers.where((p) => p.id == agent.providerId).firstOrNull;
    }
    return activeProvider;
  }

  OxProviderConfig? companionProvider(OxAgentSummary agent) {
    if (agent.archived || agentUsesHarness(agent)) return null;
    final provider = resolveProviderForAgent(agent);
    if (provider == null || !provider.isConfigured ||
        (agent.providerId.isNotEmpty && agent.providerId != provider.id)) return null;
    return provider;
  }

  String companionRecipient(OxProviderConfig provider) =>
      OxHarnessDigest.sha256Hex(jsonEncode([provider.id, provider.protocol, provider.endpoint.trim()]));

  OxAgentDiaryShareScope? diaryShareScope(
    String agentId,
    String sessionId, {
    String modelOverride = '',
  }) {
    final agent = activeAgentById(agentId);
    if (sessionId.isEmpty || agent == null || agentUsesHarness(agent) ||
        !agent.allowsAppToolCalls ||
        !toolsForAgent(agent).any((tool) => tool.source == OxToolSource.builtin &&
            tool.name == OxAgentDiaryTool.readName)) {
      return null;
    }
    final provider = resolveProviderForAgent(agent);
    final model = resolveEffectiveModel(agentId: agentId, modelOverride: modelOverride);
    if (provider == null || provider.endpoint.trim().isEmpty || model.isEmpty ||
        !provider.capabilitiesForModel(model).supportsTools) {
      return null;
    }
    final headerNames = provider.customHeaders.keys.toList()..sort();
    // 连到同一地址的不同账号各自拥有会话授权。
    final recipient = OxHarnessDigest.sha256Hex(jsonEncode([
      provider.id,
      provider.endpoint,
      provider.protocol,
      provider.authType,
      provider.authHeaderName,
      provider.apiKey,
      for (final name in headerNames) [name, provider.customHeaders[name]],
    ]));
    return (agentId: agentId, sessionId: sessionId, recipient: recipient);
  }

  String resolveEffectiveModel({
    required String agentId,
    String modelOverride = '',
  }) {
    if (modelOverride.trim().isNotEmpty) return modelOverride.trim();
    final agent = resolveAgent(agentId);
    if (agent.model.trim().isNotEmpty) return agent.model.trim();
    final provider = resolveProviderForAgent(agent);
    return provider?.selectedModel.trim() ?? '';
  }

  /// 该 Agent 是否走宿主桥接。
  ///
  /// 后端标识为空或 `api` 时走本地 Provider；其余标识只有在后端确实支持
  /// 桥接时才算数，避免把 `oxlinux`、`lan`、`device` 误判成桥接后端。
  bool agentUsesHarness(OxAgentSummary agent) =>
      oxHarnessSupports(agent.harness);

  /// 解析该 Agent 的有效 Harness 连接配置。
  ///
  /// 所有入口（发送、测试连接、上下文、compact）都从这里取配置，保证
  /// 会话、Agent 与后端三者的继承关系只有一处定义。未配置桥接地址时
  /// 返回的配置 [OxHarnessConnectionConfig.isConfigured] 为 false。
  OxHarnessConnectionConfig resolveHarnessConfig(OxAgentSummary agent) {
    final local = agent.harnessEndpoint == oxContainerHarnessEndpoint ||
        agent.harnessEndpoint == oxDesktopHarnessEndpoint;
    return OxHarnessConnectionConfig(
      harness: agent.harness.trim().isEmpty
          ? oxHarnessApiBackend
          : agent.harness.trim(),
      endpoint: agent.harnessEndpoint,
      openCodeApprovalOwner: local && agent.harness == 'opencode' &&
              agent.harnessPermissionMode == oxOpenCodeApprovalMode
          ? agent.id
          : '',
      token: local ? '' : agent.harnessToken,
      authType: local ? 'bearer' : agent.harnessAuthType,
      headerName: agent.harnessHeaderName,
      customHeaders: _parseCustomHeaders(agent.harnessCustomHeaders),
      keyPool: _parseKeyPool(agent.harnessKeyPool),
      cwd: agent.harnessCwd,
      model: agent.harnessModel,
      agent: agent.harnessAgent,
      compactCommand: agent.harnessCompactCommand,
    );
  }

  OxPromptEnvironment? _promptEnvironment(OxAgentSummary agent) {
    if (agentUsesHarness(agent)) {
      if (agent.harnessEndpoint == oxContainerHarnessEndpoint) {
        return OxPromptEnvironment.linux;
      }
      if (agent.harnessEndpoint != oxDesktopHarnessEndpoint) {
        return OxPromptEnvironment.parse(
          harnessService.capabilityOf(resolveHarnessConfig(agent)).hostPlatform,
        );
      }
    }
    return switch (defaultTargetPlatform) {
      TargetPlatform.windows => OxPromptEnvironment.windows,
      TargetPlatform.linux => OxPromptEnvironment.linux,
      TargetPlatform.android => OxPromptEnvironment.android,
      _ => null,
    };
  }

  /// 解析 custom 鉴权的请求头。JSON 损坏时按空处理，由校验报出。
  static Map<String, String> _parseCustomHeaders(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return const <String, String>{};
    try {
      final decoded = jsonDecode(text);
      if (decoded is! Map) return const <String, String>{};
      return <String, String>{
        for (final entry in decoded.entries)
          entry.key.toString(): entry.value?.toString() ?? '',
      };
    } catch (_) {
      return const <String, String>{};
    }
  }

  /// 解析多 key 池：逗号或换行分隔，忽略空项。
  static List<String> _parseKeyPool(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return const <String>[];
    return <String>[
      for (final part in text.split(RegExp(r'[,\n\r]+')))
        if (part.trim().isNotEmpty) part.trim(),
    ];
  }

  void _seedDefaultsIfEmpty() {
    if (_providers.isEmpty) {
      _providers.addAll(const <OxProviderConfig>[
        OxProviderConfig(
          id: 'openai_compatible',
          name: 'OpenAI 兼容接口',
          endpoint: 'https://api.openai.com/v1',
          models: [],
          selectedModel: '',
          protocol: 'openai',
          supportsTools: true,
          supportsVision: true,
          supportsThinking: true,
          supportsLongContext: true,
        ),
        OxProviderConfig(
          id: 'openai_responses',
          name: 'OpenAI Responses',
          endpoint: 'https://api.openai.com/v1',
          models: [],
          selectedModel: '',
          protocol: 'openai-responses',
          supportsTools: true,
          supportsVision: true,
          supportsThinking: true,
          supportsLongContext: true,
        ),
        OxProviderConfig(
          id: 'anthropic',
          name: 'Anthropic Claude',
          endpoint: 'https://api.anthropic.com/v1',
          models: [],
          selectedModel: '',
          protocol: 'anthropic',
          supportsTools: true,
          supportsVision: true,
          supportsThinking: true,
          supportsLongContext: true,
        ),
        OxProviderConfig(
          id: 'gemini',
          name: 'Google Gemini',
          endpoint: 'https://generativelanguage.googleapis.com/v1beta',
          models: [],
          selectedModel: '',
          protocol: 'gemini',
          supportsTools: true,
          supportsVision: true,
          supportsThinking: true,
          supportsLongContext: true,
        ),
        OxProviderConfig(
          id: 'deepseek',
          name: 'DeepSeek',
          endpoint: 'https://api.deepseek.com/v1',
          models: [],
          selectedModel: '',
          protocol: 'openai',
          supportsTools: true,
          supportsVision: true,
          supportsThinking: true,
          supportsLongContext: true,
        ),
        OxProviderConfig(
          id: 'openrouter',
          name: 'OpenRouter',
          endpoint: 'https://openrouter.ai/api/v1',
          models: [],
          selectedModel: '',
          protocol: 'openai',
          supportsTools: true,
          supportsVision: true,
          supportsThinking: true,
          supportsLongContext: true,
        ),
        OxProviderConfig(
          id: 'ollama_local',
          name: '本地 Ollama',
          endpoint: 'http://127.0.0.1:11434/v1',
          models: [],
          selectedModel: '',
          protocol: 'openai',
          supportsTools: true,
          supportsVision: false,
          supportsThinking: true,
          supportsLongContext: true,
          isCustom: true,
        ),
      ]);
    }
    if (_agents.isEmpty) {
      _agents.addAll(const <OxAgentSummary>[
        OxAgentSummary(
          id: 'ox',
          name: 'Ox 助手',
          pinned: true,
          builtIn: true,
        ),
      ]);
    }
  }

  void _handleThemeChanged() {
    final skin = themeController.committedConfig;
    if (skin != null) {
      _motion = skin.motionConfig(hapticsEnabled: _motion.hapticsEnabled);
    }
    if (_suppressThemeSave) return;
    _restoreCommittedChatStyle();
    persistNow();
    notifyListeners();
  }

  /// 应用内置预设，或在未指定预设时切回已保存的自定义方案。
  bool applyThemePreset(OxThemeVariant? variant) {
    final service = themeSkinService;
    final target = variant ?? service.savedSnapshot?.baseVariant;
    if (target == null) return false;
    try {
      persistence?.saveThemePreferenceSync(
        target.name,
        parkedSkinFingerprint: variant == null
            ? null
            : service.savedFingerprint,
      );
    } on OxVaultException catch (e) {
      _handleVaultErrorChanged(e.message);
      return false;
    } on FileSystemException {
      return false;
    } on FormatException {
      return false;
    } on StateError {
      return false;
    }

    _suppressThemeSave = true;
    try {
      if (variant == null) {
        service.activateSavedCustomSkin(controller: themeController);
      } else {
        service.activateBuiltInPreset(variant, controller: themeController);
      }
    } finally {
      _suppressThemeSave = false;
    }
    _restoreCommittedChatStyle();
    notifyListeners();
    return true;
  }

  void _restoreCommittedChatStyle() {
    if (!themeController.hasCommittedSkin) return;
    final snapshot = OxThemeSkinService.ofController(themeController)?.savedSnapshot;
    if (snapshot == null) return;
    final selected = snapshot.chatStyle;
    if (selected == null || selected.commit == _chatStyleCommit) return;
    // 当前皮肤已写入时，用其中的方案补齐尚未写入的偏好镜像。
    _chatStyle = selected.settings;
    _chatStyleCommit = selected.commit;
  }

  void restoreFromDisk() {
    final svc = persistence;
    final data = svc?.loadSync();
    memoryStore.loadFromDisk(state: data);
    _restoreSettings(data);
    _recoverWaifuRules(data);
    _restoreWorkflowBackup(data);
    _lastCredentialError = svc?.lastVaultError;
    if (!_disposed) notifyListeners();
    if (svc != null && svc.hasPendingUnlock) {
      _unlockingCredentials = _unlockPendingCredentialsAndRefresh().whenComplete(() { _unlockingCredentials = null; });
    }
  }

  /// 异步恢复磁盘状态并完成 Keystore 密文解封与旧明文迁移。
  Future<void> restoreFromDiskAsync({bool restoreWorkflows = true, bool restoreWorkspace = true}) async {
    final svc = persistence;
    if (svc == null) return;
    final data = await svc.load();
    if (!restoreWorkspace) data.remove('workspaceStore');
    memoryStore.loadFromDisk(state: data);
    _restoreSettings(data);
    _recoverWaifuRules(data);
    if (restoreWorkflows) _restoreWorkflowBackup(data);
    _lastCredentialError = svc.lastVaultError;
    if (!_disposed) notifyListeners();
  }

  Future<void> _unlockPendingCredentialsAndRefresh() async {
    final svc = persistence;
    if (svc == null || _disposed) return;
    await svc.initializeVault();
    if (_disposed) return;
    final refreshed = svc.loadSync();
    if (refreshed.isNotEmpty) {
      _refreshUnlockedCredentialsFromData(refreshed);
    }
    _lastCredentialError = svc.lastVaultError;
    if (!_disposed) notifyListeners();
  }

  void _refreshUnlockedCredentialsFromData(Map<String, dynamic> data) {
    if (data['customVaultEntries'] case final List entries) {
      final unlocked = {
        for (final entry in entries.whereType<Map<String, dynamic>>())
          if (entry['id'] case final String id) id: OxCustomVaultEntry.fromJson(entry),
      };
      for (var index = 0; index < _customVaultEntries.length; index++) {
        final current = _customVaultEntries[index];
        final stored = unlocked[current.id];
        if (stored == null || stored.secret.isEmpty || current.secret.isNotEmpty ||
            stored.name != current.name || stored.scope != current.scope ||
            stored.updatedAt != current.updatedAt) {
          continue;
        }
        final hydrated = current.withSecret(stored.secret);
        _vaultEntriesBeforeUnlock[hydrated] = current;
        _customVaultEntries[index] = hydrated;
      }
    }
    final rawProviders = data['providers'];
    if (rawProviders is List) {
      for (final raw in rawProviders) {
        if (raw is! Map) continue;
        final id = raw['id']?.toString() ?? '';
        final unlockedKey = raw['apiKey']?.toString() ?? '';
        if (id.isEmpty) continue;
        final idx = _providers.indexWhere((p) => p.id == id);
        if (idx < 0) continue;
        final current = _providers[idx];
        final headers = OxStateSecretCodec.decodeSecretMap(
          raw['customHeaders'],
        );
        _providers[idx] = current.copyWith(
          braveSearchKey: current.braveSearchKey.isEmpty
              ? raw['braveSearchKey'] as String? : null,
          apiKey: current.apiKey.isEmpty && unlockedKey.isNotEmpty
              ? unlockedKey
              : null,
          customHeaders: current.customHeaders.isEmpty && headers.isNotEmpty
              ? headers
              : null,
        );
      }
    }
    final rawAgents = data['agents'];
    if (rawAgents is List) {
      for (final raw in rawAgents) {
        if (raw is! Map) continue;
        final id = raw['id']?.toString() ?? '';
        if (id.isEmpty) continue;
        final idx = _agents.indexWhere((a) => a.id == id);
        if (idx < 0) continue;
        final cur = _agents[idx];
        final tok = raw['harnessToken']?.toString() ?? '';
        final hdr = raw['harnessCustomHeaders']?.toString() ?? '';
        final pool = raw['harnessKeyPool']?.toString() ?? '';
        _agents[idx] = cur.copyWith(
          harnessToken: cur.harnessToken.isEmpty && tok.isNotEmpty ? tok : null,
          harnessCustomHeaders:
              cur.harnessCustomHeaders.isEmpty && hdr.isNotEmpty ? hdr : null,
          harnessKeyPool: cur.harnessKeyPool.isEmpty && pool.isNotEmpty
              ? pool
              : null,
        );
      }
    }
    final rawMcp = data['mcpServers'];
    if (rawMcp is List) {
      for (final raw in rawMcp) {
        if (raw is! Map<String, dynamic>) continue;
        final parsed = OxMcpServerConfig.fromJson(raw);
        final idx = _mcpServers.indexWhere((s) => s.id == parsed.id);
        if (idx < 0) continue;
        final cur = _mcpServers[idx];
        if (cur.launchGrant != parsed.launchGrant || !cur.sameTarget(parsed)) continue;
        _mcpServers[idx] = cur.copyWith(
          headers: cur.headers.isEmpty && parsed.headers.isNotEmpty
              ? parsed.headers
              : null,
          env: cur.env.isEmpty && parsed.env.isNotEmpty ? parsed.env : null,
          oauth: cur.usesOAuth && cur.oauth == null &&
                  cur.connectorPreset == parsed.connectorPreset &&
                  setEquals(cur.agentIds, parsed.agentIds)
              ? parsed.oauth
              : null,
        );
      }
    }
  }

  void _restoreSettings(Map<String, dynamic>? data, {bool motionOnly = false}) {
    _suppressThemeSave = true;
    try {
      if (!motionOnly) {
        _legacyGroupHistory = OxLegacyGroupHistory.readAll(
          data?[oxLegacyGroupHistoryKey],
        );
      }
      if (!motionOnly && data != null && data.isNotEmpty) _applyLoadedData(data);
      final motion = data?['motion'];
      if (motion is Map<String, dynamic>) {
        final scale = motion['durationScale'];
        _motion = OxMotionConfig(
          enabled: motion['enabled'] != false,
          reduceMotion: motion['reduceMotion'] == true,
          durationScale: scale is num && scale.isFinite && scale >= 0
              ? scale.toDouble()
              : 1.0,
          hapticsEnabled: motion['hapticsEnabled'] != false,
        );
      }
      themeSkinService.restore(
        controller: themeController,
        legacyPresets: data?[OxLegacySkinPresets.stateKey],
        parkedSkinFingerprint: data?[OxPersistenceService.parkedCustomSkinKey]
            ?.toString(),
      );
      if (!motionOnly && data != null) _restoreFontScale(data);
      if (!motionOnly) {
        final height = data?['bodyLineHeightOverride'];
        _bodyLineHeightOverride = height is num && height.isFinite
            ? OxAppearanceConfig.normalizeBodyLineHeight(height.toDouble())
            : null;
      }
      final skin = themeController.committedConfig;
      if (!motionOnly && skin != null) {
        _restoreCommittedChatStyle();
        // 旧存档可能只在皮肤文件中保存壁纸。用户主动清除的空路径仍然有效。
        if (data?['wallpaperPreset'] is! String) {
          _wallpaperPreset = skin.wallpaperPreset;
        }
        if (data?['customWallpaperPath'] is! String) {
          _customWallpaperPath = skin.customWallpaperPath ?? '';
        }
        if (data?['wallpaperBlurRadius'] is! num) {
          _wallpaperBlurRadius = skin.wallpaperBlur;
        }
        if (data?['backgroundIntensity'] is! num) {
          _backgroundIntensity = skin.backgroundIntensity;
        }
        if (data?['wallpaperScope'] is! String) {
          _wallpaperScope = _skinWallpaperIsChatOnly(skin.wallpaperPageOverride)
              ? 'chat'
              : 'global';
        }
      }
    } finally {
      _suppressThemeSave = false;
    }
  }

  void _restoreFontScale(Map<String, dynamic> data) {
    final followsTheme = data['fontScaleFollowsTheme'];
    if (followsTheme == true) {
      _fontScaleOverride = null;
      return;
    }
    final raw = data['fontScale'];
    if (raw is! num || !raw.isFinite) return;
    final scale = OxAppearanceConfig.normalizeFontScale(raw.toDouble());
    // 旧状态用接近 1.00 的值继承皮肤，也会把皮肤字号镜像到主状态。
    final inherited = (scale - 1.0).abs() <= 0.005 || scale == themeFontScale;
    _fontScaleOverride = followsTheme == false || !inherited ? scale : null;
  }

  void _applyLoadedData(Map<String, dynamic> data) {
    // 工具注册表随其他状态一起恢复。
    final rawMcp = data['mcpServers'];
    if (rawMcp is List) {
      _mcpServers
        ..clear()
        ..addAll(
          rawMcp.whereType<Map<String, dynamic>>().map(
            OxMcpServerConfig.fromJson,
          ),
        );
    }
    final rawTools = data['toolRegistry'];
    if (rawTools is Map<String, dynamic>) {
      toolRegistry.restore(rawTools);
    } else if (rawTools is String) {
      toolRegistry.restoreFromString(rawTools);
    }

    mcpChatTools.configurationChanged();
    _onboardingCompleted = data['onboardingCompleted'] == true;
    _firstSetupPending = data['firstSetupPending'] == true;
    _firstSetupProgress = OxFirstSetupProgress.fromJson(data['firstSetupProgress']);

    // 技能随其他状态一起恢复。
    final rawSkills = data['skillStore'];
    if (rawSkills is Map<String, dynamic>) {
      skillStore.restore(rawSkills);
    }

    // 工作区文件随其他状态一起恢复。
    final rawWorkspace = data['workspaceStore'];
    if (rawWorkspace is Map<String, dynamic>) {
      workspaceStore.restore(rawWorkspace);
    }

    final rawNetProxy = data['networkProxy'];
    if (rawNetProxy is Map) {
      _networkProxy = OxNetworkProxyConfig.fromJson(
        Map<String, dynamic>.from(rawNetProxy),
      );
    } else {
      _networkProxy = const OxNetworkProxyConfig();
    }
    unawaited(_syncNetworkProxyRuntime());

    // 收藏随其他状态一起恢复。
    final rawCollection = data['collectionStore'];
    if (rawCollection is Map<String, dynamic>) {
      collectionStore.restore(rawCollection);
    }

    // 生活条目与桌面挂件随其他状态一起恢复。
    final rawLife = data['lifeStore'];
    if (rawLife is Map<String, dynamic>) {
      lifeStore.restore(rawLife);
    }
    final rawHomeApps = data['homeAppsStore'];
    if (rawHomeApps is Map<String, dynamic>) {
      homeAppsStore.restore(rawHomeApps);
    }

    final rawHistory = data['terminalHistory'];
    if (rawHistory is Map<String, dynamic>) {
      terminalHistory.restore(rawHistory);
    }

    final themeName = data['theme'] as String?;
    if (themeName != null) {
      final matched = OxThemeVariant.values.firstWhere(
        (v) => v.name == themeName,
        orElse: () => themeController.value,
      );
      themeController.select(matched);
    }
    if (data['defaultStartupRoot'] is String) {
      _defaultStartupRoot = data['defaultStartupRoot'] as String;
    }
    if (data['activeProviderId'] is String) {
      _activeProviderId = data['activeProviderId'] as String;
    }
    if (data['sharedToolProviderId'] is String) {
      _sharedToolProviderId = (data['sharedToolProviderId'] as String).trim();
    } else {
      _sharedToolProviderId = '';
    }
    if (data['sharedToolCapabilities'] is List<dynamic>) {
      _sharedToolCapabilities = (data['sharedToolCapabilities'] as List<dynamic>)
          .whereType<String>()
          .where(sharedDeepSeekCapabilities.contains)
          .toSet();
    } else {
      _sharedToolCapabilities = <String>{};
    }
    if (data['providers'] is List<dynamic>) {
      final loaded = (data['providers'] as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(OxProviderConfig.fromJson)
          .toList();
      if (loaded.isNotEmpty) {
        _providers
          ..clear()
          ..addAll(loaded);
      }
    }
    if (data['agents'] is List<dynamic>) {
      final loaded = (data['agents'] as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(OxAgentSummary.fromJson)
          .map(_normalizeAgentToolPreferences)
          .toList();
      if (loaded.isNotEmpty) {
        _agents
          ..clear()
          ..addAll(loaded);
      }
    }
    // 先用已保存的注册信息迁移偏好，再撤下旧版本的工具。
    operitChatTools?.prune();
    if (data['agentId'] is String) {
      _currentAgentId = data['agentId'] as String;
    }
    if (data['sessionId'] is String) {
      _currentSessionId = data['sessionId'] as String;
    }
    _systemAssistantBinding = switch (data[_systemAssistantBindingKey]) {
      {'agent': final String agent, 'session': final String? session}
          when agent.isNotEmpty => (agent: agent, session: session),
      _ => null,
    };
    _phoneSystemApprovals.clear();
    if (data[_phoneSystemApprovalsKey] case final Map approvals) {
      for (final agent in _agents) {
        if (approvals[agent.id] case final Map groups) {
          final rules = <OxPhoneSystemApproval, OxToolPolicy>{
            for (final group in OxPhoneSystemApproval.values)
              if (groups[group.name] case final String key)
                group: OxToolPolicy.fromKey(key),
          };
          if (rules.isNotEmpty) _phoneSystemApprovals[agent.id] = rules;
        }
      }
    }
    if (data['semanticLabels'] is bool) {
      _semanticLabels = data['semanticLabels'] as bool;
    }
    if (data['wallpaperPreset'] is String &&
        (data['wallpaperPreset'] as String).trim().isNotEmpty) {
      _wallpaperPreset = data['wallpaperPreset'] as String;
    }
    if (data['customWallpaperPath'] is String) {
      _customWallpaperPath = (data['customWallpaperPath'] as String).trim();
    }
    if (data['wallpaperBlurRadius'] is num) {
      _wallpaperBlurRadius = (data['wallpaperBlurRadius'] as num)
          .toDouble()
          .clamp(0.0, 40.0);
    }
    if (data['wallpaperScope'] is String) {
      _wallpaperScope = (data['wallpaperScope'] as String) == 'chat'
          ? 'chat'
          : 'global';
    }
    if (data['preferredRefreshRate'] is num) {
      final hz = (data['preferredRefreshRate'] as num).toInt();
      if (hz >= 0) {
        _preferredRefreshRate = hz;
      }
    }
    if (data['embeddingModel'] is String &&
        (data['embeddingModel'] as String).trim().isNotEmpty) {
      _embeddingModel = (data['embeddingModel'] as String).trim();
    }
    if (data['coreMemoryTokenBudgets'] case final Map budgets) {
      _coreMemoryBudgets
        ..clear()
        ..addEntries([
          for (final MapEntry(:key, :value) in budgets.entries)
            if (key is String && key.isNotEmpty && value is int && value > 0)
              MapEntry(key, value),
        ]);
    }
    if (data['userNickname'] is String &&
        (data['userNickname'] as String).trim().isNotEmpty) {
      _userNickname = _profileName(data['userNickname'] as String);
    }
    if (data['userAvatar'] is String) {
      _userAvatar = (data['userAvatar'] as String).trim();
    }
    _replyMode = OxReplyMode.fromName(data['chatSplitMode']);
    _chatStyle = _chatStyle.readPreferences(data);
    final styleCommit = data['chatStyleCommit'];
    _chatStyleCommit = styleCommit is String ? styleCommit : null;
    final rawPageBg = data['pageBackgroundIntensities'];
    if (rawPageBg is Map) {
      for (final entry in rawPageBg.entries) {
        final v = entry.value;
        if (v is num) {
          _pageBackgroundIntensities[entry.key.toString()] =
              v.toDouble().clamp(0.0, 1.0);
        }
      }
    }
    notificationSync.restoreInAppTasks(
      data['recentInAppTasks'] is List ? data['recentInAppTasks'] as List : null,
    );
    final rawPairing = data['wirelessPairing'];
    if (rawPairing is Map<String, dynamic>) {
      _wirelessPairing = OxWirelessPairingRecord.fromJson(rawPairing);
    }
    if (data.containsKey('guiActivitySubscriptions')) {
      guiActivity.restore(data['guiActivitySubscriptions']);
    }
    if (data['terminalFontSize'] is num) {
      _terminalFontSize = (data['terminalFontSize'] as num).toDouble().clamp(
        10.0,
        22.0,
      );
    }
    if (data['terminalCursor'] is String) {
      final c = (data['terminalCursor'] as String).trim().toLowerCase();
      if (c == 'block' || c == 'bar') {
        _terminalCursor = c;
      }
    }
    if (data['terminalScrollback'] is num) {
      _terminalScrollback = (data['terminalScrollback'] as num).toInt().clamp(
        1000,
        100000,
      );
    }
    if (data['telemetry'] is bool) {
      _telemetry = data['telemetry'] as bool;
    }
    if (data['redactLogs'] is bool) {
      _redactLogs = data['redactLogs'] as bool;
    }
    if (data['permFsWrite'] is bool) {
      _permFsWrite = data['permFsWrite'] as bool;
    }
    if (data['permNetAccess'] is bool) {
      _permNetAccess = data['permNetAccess'] as bool;
    }
    if (data['permExecCmd'] is bool) {
      _permExecCmd = data['permExecCmd'] as bool;
    }
    if (data['cardRadius'] is num) {
      _cardRadius = (data['cardRadius'] as num).toDouble().clamp(0.0, 32.0);
    }
    if (data['highContrast'] is bool) {
      _highContrast = data['highContrast'] as bool;
    }
    if (data['backgroundIntensity'] is num) {
      _backgroundIntensity = (data['backgroundIntensity'] as num)
          .toDouble()
          .clamp(0.0, 1.0);
    }
    if (data['terminalDraft'] is String) {
      _terminalDraft = data['terminalDraft'] as String;
    }
    if (data['compactKeepRecent'] is num) {
      _compactKeepRecent = (data['compactKeepRecent'] as num).toInt().clamp(2, 30);
    }
    if (data['themeBrightnessMode'] is String) {
      final modeName = data['themeBrightnessMode'] as String;
      final matchedMode = OxBrightnessMode.values.firstWhere(
        (m) => m.name == modeName,
        orElse: () => OxBrightnessMode.system,
      );
      themeController.setBrightnessMode(matchedMode);
    }
    if (data['sunLatitude'] is num && data['sunLongitude'] is num) {
      themeController.setSunLocation(
        latitude: (data['sunLatitude'] as num).toDouble(),
        longitude: (data['sunLongitude'] as num).toDouble(),
        label: data['sunLocationLabel'] as String?,
      );
    }
    if (data['toolPermissionMode'] is String) {
      final modeName = data['toolPermissionMode'] as String;
      _toolPermissionMode = OxToolPermissionMode.values.firstWhere(
        (m) => m.name == modeName,
        orElse: () => OxToolPermissionMode.workspaceFull,
      );
    }
    _fullToolGrants.clear();
    if (_toolPermissionMode == OxToolPermissionMode.full &&
        data['fullToolGrants'] is Map) {
      final saved = data['fullToolGrants'] as Map;
      for (final agent in _agents.where((a) => !a.archived)) {
        if (saved[agent.id] case final Map grants) {
          _fullToolGrants[agent.id] = {
            for (final row in grants.entries)
              if (row.key is String && row.value is String)
                row.key as String: row.value as String,
          };
        }
      }
    }
    _manualToolBlocks.clear();
    if (data['manualToolBlocks'] case final List items) {
      _manualToolBlocks.addAll(items.whereType<String>());
    } else {
      if ((_toolPermissionMode == OxToolPermissionMode.full ||
          _toolPermissionMode == OxToolPermissionMode.workspaceFull) &&
          data['permNetAccess'] == false) _manualToolBlocks.add('net_access');
      if (_toolPermissionMode == OxToolPermissionMode.full) {
        if (data['permFsWrite'] == false) _manualToolBlocks.add('fs_write');
        if (data['permExecCmd'] == false) _manualToolBlocks.add('exec_cmd');
      }
    }
    if (_manualToolBlocks.contains('fs_write')) _permFsWrite = false;
    if (_manualToolBlocks.contains('exec_cmd')) _permExecCmd = false;
    if (_manualToolBlocks.contains('net_access')) _permNetAccess = false;
    _sessionToolAccess.clear();
    if (data['sessionToolAccess'] case final Map stored) {
      for (final row in stored.entries) {
        if (row.key is String && row.value is Map) {
          _sessionToolAccess[row.key as String] = OxSessionToolAccess.fromJson(row.value as Map);
        }
      }
    }
    if (data['activeCustomPermissionProfileId'] is String) {
      _activeCustomPermissionProfileId =
          data['activeCustomPermissionProfileId'] as String;
    }
    if (data['customPermissionProfiles'] is List) {
      _customPermissionProfiles
        ..clear()
        ..addAll(
          (data['customPermissionProfiles'] as List)
              .whereType<Map>()
              .map(
                (m) => OxCustomPermissionProfile.fromJson(
                  Map<String, dynamic>.from(m),
                ),
              ),
        );
    }
    if (data['promptModules'] is List) {
      final parsed = (data['promptModules'] as List)
          .whereType<Map>()
          .map((m) => OxPromptModule.fromJson(Map<String, dynamic>.from(m)))
          .where((module) => !module.isLegacyDefaultPersona)
          .toList();
      if (parsed.isNotEmpty) {
        final moduleIds = parsed.map((module) => module.id).toSet();
        _promptModules
          ..clear()
          ..addAll([
            for (final module in OxPromptModule.runtimeModules)
              if (!moduleIds.contains(module.id)) module,
            ...parsed,
            if (!moduleIds.contains(OxPromptModule.casualChat.id))
              OxPromptModule.casualChat,
          ]);
      }
    }
    if (data['doubleBackToExit'] is bool) {
      _doubleBackToExit = data['doubleBackToExit'] as bool;
    }
    if (data['enabledNetworkResources'] is List) {
      _enabledNetworkResources
        ..clear()
        ..addAll(
          (data['enabledNetworkResources'] as List)
              .whereType<String>()
              .where((id) => OxNetworkResources.byId(id) != null),
        );
    }
    if (data['terminalShortcuts'] is List) {
      final parsed = (data['terminalShortcuts'] as List)
          .whereType<Map>()
          .map(
            (m) =>
                OxTerminalShortcutItem.fromJson(Map<String, dynamic>.from(m)),
          )
          .toList();
      if (parsed.isNotEmpty) {
        _terminalShortcuts
          ..clear()
          ..addAll(parsed);
      }
    }
    if (data['customVaultEntries'] is List) {
      _customVaultEntries
        ..clear()
        ..addAll(
          (data['customVaultEntries'] as List)
              .whereType<Map>()
              .map(
                (m) =>
                    OxCustomVaultEntry.fromJson(Map<String, dynamic>.from(m)),
              ),
        );
    }
    if (data['appLanguage'] is String) {
      _appLanguage = data['appLanguage'] as String;
    }
    if (data['notificationsEnabled'] is bool) {
      _notificationsEnabled = data['notificationsEnabled'] as bool;
    }
    if (data['notifyTaskComplete'] is bool) {
      _notifyTaskComplete = data['notifyTaskComplete'] as bool;
    }
    if (data['notifyToolApproval'] is bool) {
      _notifyToolApproval = data['notifyToolApproval'] as bool;
    }
    if (data['notifyQuietHours'] is bool) {
      _notifyQuietHours = data['notifyQuietHours'] as bool;
    }
  }

  Map<String, dynamic> _composeStateMap({
    List<OxProviderConfig>? providersOverride,
    String? activeProviderOverride,
    String? sharedToolProviderIdOverride,
    Set<String>? sharedToolCapabilitiesOverride,
    List<OxAgentSummary>? agentsOverride,
    String? currentAgentOverride,
    List<OxMcpServerConfig>? mcpServersOverride,
    List<OxCustomVaultEntry>? vaultEntriesOverride,
    List<OxPromptModule>? promptModulesOverride,
    Map<String, int>? coreBudgetsOverride,
    bool? onboardingCompletedOverride,
  }) {
    final existing = persistence?.loadSync() ?? <String, dynamic>{};
    if (existing[OxWorkflowBackup.pendingKey] case final Map pending) {
      if (pending['id'] == _appliedWorkflowImport) existing.remove(OxWorkflowBackup.pendingKey);
    }
    if (themeController.hasCommittedSkin) {
      existing.remove(OxPersistenceService.parkedCustomSkinKey);
    }
    final effectiveProviders = providersOverride ?? _providers;
    final effectiveAgents = agentsOverride ?? _agents;
    final effectiveMcp = mcpServersOverride ?? _mcpServers;
    final progress = firstSetupProgress;
    if (progress == null || (onboardingCompletedOverride ?? _onboardingCompleted)) {
      existing.remove('firstSetupProgress');
    } else {
      existing['firstSetupProgress'] = progress.toJson();
    }
    existing.addAll(<String, dynamic>{
      'theme': themeController.value.name,
      'defaultStartupRoot': _defaultStartupRoot,
      'activeProviderId': activeProviderOverride ?? _activeProviderId,
      'sharedToolProviderId':
          sharedToolProviderIdOverride ?? _sharedToolProviderId,
      'sharedToolCapabilities':
          (sharedToolCapabilitiesOverride ?? _sharedToolCapabilities).toList()
            ..sort(),
      'providers': [
        for (final provider in effectiveProviders)
          {
            ...provider.toJson(),
            if (provider.braveSearchKey.isNotEmpty)
              'braveSearchKey': provider.braveSearchKey,
          },
      ],
      'agents': effectiveAgents.map((a) => a.toJson()).toList(),
      'agentId': currentAgentOverride ?? _currentAgentId,
      'sessionId': _currentSessionId,
      'fontScale': fontScale,
      'fontScaleFollowsTheme': _fontScaleOverride == null,
      'bodyLineHeightOverride': _bodyLineHeightOverride,
      'motion': _motionState(_motion),
      'highContrast': _highContrast,
      'semanticLabels': _semanticLabels,
      'wallpaperPreset': _wallpaperPreset,
      'customWallpaperPath': _customWallpaperPath,
      'wallpaperBlurRadius': _wallpaperBlurRadius,
      'wallpaperScope': _wallpaperScope,
      'preferredRefreshRate': _preferredRefreshRate,
      'embeddingModel': _embeddingModel,
      'userNickname': _userNickname,
      'userAvatar': _userAvatar,
      'chatSplitMode': _replyMode.name,
      ..._chatStyle.toPreferences(),
      if (_chatStyleCommit != null) 'chatStyleCommit': _chatStyleCommit,
      'pageBackgroundIntensities': Map<String, double>.from(
        _pageBackgroundIntensities,
      ),
      'cardRadius': _cardRadius,
      'permFsWrite': _permFsWrite,
      'permNetAccess': _permNetAccess,
      'permExecCmd': _permExecCmd,
      'telemetry': _telemetry,
      'redactLogs': _redactLogs,
      'terminalFontSize': _terminalFontSize,
      'terminalCursor': _terminalCursor,
      'terminalScrollback': _terminalScrollback,
      'wirelessPairing': _wirelessPairing.toJson(),
      'guiActivitySubscriptions': guiActivity.toJson(),
      'recentInAppTasks': notificationSync.exportInAppTasks(),
      'backgroundIntensity': _backgroundIntensity,
      'mcpServers': effectiveMcp.map((s) => s.toJson()).toList(),
      'networkProxy': _networkProxy.toJson(),
      'toolRegistry': toolRegistry.toJson(),
      if (_firstSetupPending)
        'firstSetupPending':
            !(onboardingCompletedOverride ?? _onboardingCompleted),
      'onboardingCompleted':
          onboardingCompletedOverride ?? _onboardingCompleted,
      'skillStore': skillStore.toJson(),
      'workspaceStore': workspaceStore.toJson(),
      'collectionStore': collectionStore.toJson(),
      'lifeStore': lifeStore.toJson(),
      'homeAppsStore': homeAppsStore.toJson(),
      'terminalHistory': terminalHistory.toJson(),
      'terminalDraft': _terminalDraft,
      'compactKeepRecent': _compactKeepRecent,
      'themeBrightnessMode': themeController.brightnessMode.name,
      'coreMemoryTokenBudgets': Map<String, int>.of(coreBudgetsOverride ?? _coreMemoryBudgets),
      'sunLatitude': themeController.sunLatitude,
      'sunLongitude': themeController.sunLongitude,
      'sunLocationLabel': themeController.sunLocationLabel,
      'toolPermissionMode': _toolPermissionMode.name,
      'manualToolBlocks': _manualToolBlocks.toList(),
      'sessionToolAccess': {
        for (final row in _sessionToolAccess.entries)
          row.key: row.value.toJson(activeOwner: effectiveAgents.any(
            (a) => a.id == row.value.agentId && !a.archived,
          )),
      },
      'fullToolGrants': {
        for (final agent in agentsOverride ?? _agents)
          if (!agent.archived && _fullToolGrants.containsKey(agent.id))
            agent.id: Map<String, String>.of(_fullToolGrants[agent.id]!),
      },
      'activeCustomPermissionProfileId': _activeCustomPermissionProfileId,
      'customPermissionProfiles':
          _customPermissionProfiles.map((p) => p.toJson()).toList(),
      'promptModules': (promptModulesOverride ?? _promptModules)
          .map((m) => m.toJson())
          .toList(),
      'enabledNetworkResources': _enabledNetworkResources.toList()..sort(),
      'terminalShortcuts': _terminalShortcuts.map((k) => k.toJson()).toList(),
      'customVaultEntries': (vaultEntriesOverride ?? _customVaultEntries)
          .map((entry) => entry.toJson()).toList(),
      'appLanguage': _appLanguage,
      'notificationsEnabled': _notificationsEnabled,
      'notifyTaskComplete': _notifyTaskComplete,
      'notifyToolApproval': _notifyToolApproval,
      'notifyQuietHours': _notifyQuietHours,
      'doubleBackToExit': _doubleBackToExit,
    });
    memoryStore.updateStateReferences(existing);
    return existing;
  }

  void persistNow({Set<String> deletedSlots = const <String>{}}) {
    final svc = persistence;
    if (svc == null) return;
    final nextState = _composeStateMap();
    try {
      if (deletedSlots.isEmpty) {
        svc.saveSync(nextState);
      } else {
        svc.deleteSlotsSync(deletedSlots, nextState);
      }
      for (final path in homeAppsStore.takeUnusedPhotos()) {
        final owned = OxWallpaperPhoto.managedLocation(svc.filePath, path, companion: true);
        if (owned == null) continue;
        try {
          if (FileSystemEntity.typeSync(owned.root, followLinks: false) == FileSystemEntityType.directory &&
              FileSystemEntity.typeSync(path, followLinks: false) == FileSystemEntityType.file) {
            File(path).deleteSync();
          }
        } on FileSystemException {
          // 正在被系统预览器占用的形象可以继续读取。
        }
      }
    } on OxVaultException catch (e) {
      _lastCredentialError = e.message;
      if (!_disposed) notifyListeners();
    }
  }

  /// 等待持久化串行队列中所有加密与写盘操作排空。
  Future<void> flushPersistence({bool throwOnError = false}) async {
    while (_saveQueueTail != null) {
      await _saveQueueTail;
    }
    await persistence?.flush(throwOnError: throwOnError);
  }

  /// 导入备份 JSON：校验并加密凭据后再原子落盘，不让明文或他机损坏密文破坏本机数据。
  Future<OxVaultImportResult> importBackupJson(
    String rawJson, {
    bool completeFirstSetup = false,
    OxStagedLegacyLocalBackup? stagedBackup,
    OxWorkspaceBackupCounts? reviewedWorkspace,
    OxWaifuBackupReview? reviewedWaifu,
    Map<String, String>? reviewedChatSources,
    OxBackupChatChanges? reviewedChatChanges,
    OxBackupMemoryDeletionImpact? reviewedMemoryDeletion,
  }) {
    Future<OxVaultImportResult> commitBackup() =>
        _enqueueConfirmedMutation<OxVaultImportResult>(() async {
      if (completeFirstSetup && !firstSetupPending) {
        throw const FormatException('首次配置已完成，请从设置导入备份。');
      }
      final plan = await backupService.prepareDocument(
        rawJson,
        stagedBackup: stagedBackup,
      );
      if (reviewedChatChanges != null && !reviewedChatChanges.matches(plan.chatChanges)) {
        throw const OxBackupChatChanged();
      }
      if (reviewedChatSources != null && !mapEquals(reviewedChatSources, plan.chatSourceCopies)) {
        throw const OxBackupChatSourcesChanged();
      }
      if (reviewedMemoryDeletion != null &&
          !reviewedMemoryDeletion.matches(plan.memoryDeletion)) {
        throw const OxBackupMemoryDeletionChanged();
      }
      final reviewMemoryDeletion = reviewedMemoryDeletion == null || plan.incomingMemory == null
          ? null
          : () => backupService.verifyMemoryDeletionReview(
                plan.incomingMemory,
                reviewedMemoryDeletion,
              );
      if (plan.workflows != null) ensureWorkflowBackupRestored();
      final merged = plan.state;
      if (completeFirstSetup) {
        merged
          ..['onboardingCompleted'] = true
          ..['firstSetupPending'] = false
          ..remove('firstSetupProgress');
      }
      void reconcilePreferences(Map<String, dynamic> proposed, Map<String, dynamic> latest) {
        if (themeController.hasCommittedSkin && !latest.containsKey('motion')) {
          latest['motion'] = _motionState(_motion);
        }
        plan.reconcilePreferences(proposed, latest);
      }
      final waifu = plan.waifu;
      final workspace = plan.workspace;
      final importsWorkspace = workspace != null && workspace.files.isNotEmpty;
      if (!importsWorkspace) merged.remove(OxBackupWorkspace.localKey);
      Map<String, dynamic> applyWorkspace(Object? local) {
        final result = workspace!.merge(local);
        if (reviewedWorkspace != null && !reviewedWorkspace.matches(result.counts)) {
          throw const OxWorkspaceBackupChanged();
        }
        return result.state;
      }
      var saved = false;
      final newImportImages = <String, FileStat>{};
      void trackImportImage(File file) => newImportImages[file.path] = file.statSync();
      OxLegacySkinPresetStage? appearanceStage;
      try {
        if (plan.avatars.count > 0) await plan.avatars.write(merged);
        await plan.wallpaper.write(persistence?.filePath, merged, onCreated: trackImportImage);
        await plan.companions.write(persistence?.filePath, merged, onCreated: trackImportImage);
        await plan.chatAssets.write(persistence?.filePath, merged);
        await plan.workspaceOriginals?.write(persistence?.filePath);
        appearanceStage = await plan.appearance?.stage(
          statePath: persistence?.filePath,
          merged: merged,
        );
        final unavailableAppearanceAssets = appearanceStage?.unavailableAssets ?? 0;
        final appearanceWarning = unavailableAppearanceAssets > 0
            ? '$unavailableAppearanceAssets 项外观素材缺少可用原件。'
            : null;
        final svc = persistence;
        if (svc != null) {
          final current = svc.loadSync();
          if (current[OxBackupWaifu.pendingKey] case final Map pendingRules) {
            if (waifu != null) {
              _recoverWaifuRules(current, failOnError: true);
            } else {
              merged[OxBackupWaifu.pendingKey] = pendingRules;
            }
          }
          final workflowId = plan.workflows?.stage(merged, restoresChatSessions: plan.restoresChatSessions);
          // 设置专项与旧归档保留上次尚待完成的 SQLite 恢复内容。
          final pending = current[OxWorkflowBackup.pendingKey];
          if (workflowId == null && pending is Map && pending['id'] != _appliedWorkflowImport) {
            merged[OxWorkflowBackup.pendingKey] = pending;
          }
          final importId = memoryStore.stageBackupImport(
            merged,
            currentState: current,
            incomingMemory: plan.incomingMemory,
            reviewAtStage: reviewMemoryDeletion,
          );
          final OxVaultImportResult res;
          if (waifu != null) {
            res = await svc.importWithWaifuRules(
              merged,
              stageRules: (state) => waifu.stage(state, waifuStore, reviewedWaifu),
              workspaceAtCommit: importsWorkspace ? applyWorkspace : null,
              publishWorkspace: importsWorkspace ? workspaceStore.restore : null,
              reviewAtCommit: reviewMemoryDeletion,
              reconcilePreferences: reconcilePreferences,
            );
          } else if (importsWorkspace) {
            res = await svc.importWithWorkspace(
              merged, workspaceAtCommit: applyWorkspace,
              publishWorkspace: workspaceStore.restore,
              reviewAtCommit: reviewMemoryDeletion,
              reconcilePreferences: reconcilePreferences,
            );
          } else {
            res = await svc.importMergedState(
              merged, reviewAtCommit: reviewMemoryDeletion,
              reconcilePreferences: reconcilePreferences,
            );
          }
          saved = true;
          await restoreFromDiskAsync(restoreWorkflows: workflowId != null, restoreWorkspace: false);
          if (workflowId == null && plan.restoresChatSessions) {
            onWorkflowBackupRestored?.call(svc.loadSync());
          }
          if (waifu != null && _waifuRestoreError != null) throw FormatException(_waifuRestoreError!);
          if (workflowId != null && workflowId != _appliedWorkflowImport) {
            throw OxWorkflowBackupPending(
              workflowId,
              workflowRestoreError ?? '备份已保存，工作流待恢复。',
              warning: res.warningMessage,
            );
          }
          if (importId != null && !memoryStore.hasAppliedImport(importId)) {
            throw OxMemoryStorageException(
              '备份已保存，记忆待恢复。'
              '${memoryStore.storageError ?? '请重新打开应用后重试。'}',
            );
          }
          if (importId != null) {
            await OxDreamingScheduler.restore(memoryStore);
          }
          if (res.warningMessage != null) {
            _lastCredentialError = res.warningMessage;
            if (!_disposed) notifyListeners();
          }
          final retainedWaifu = waifu != null && _waifuRetained > 0;
          if (retainedWaifu || appearanceWarning != null) {
            return OxVaultImportResult(
              skippedUnreadableSecrets: res.skippedUnreadableSecrets,
              missingCredentialSlots: res.missingCredentialSlots,
              warningMessage: [
                if (res.warningMessage != null) res.warningMessage!,
                if (retainedWaifu)
                  '切句规则写入时已变更，保留了 $_waifuRetained 份本机原件。',
                ?appearanceWarning,
              ].join('\n'),
            );
          }
          return res;
        }
        if (plan.workflows != null) throw const FormatException('请打开本机资料目录后恢复工作流。');
        reviewMemoryDeletion?.call();
        if (importsWorkspace) merged[OxBackupWorkspace.localKey] = applyWorkspace(workspaceStore.toJson());
        waifu?.stage(merged, waifuStore, reviewedWaifu);
        if (waifu != null) {
          OxBackupWaifu.recover(merged, waifuStore);
          merged.remove(OxBackupWaifu.pendingKey);
        }
        final hydrated = OxStateSecretCodec.hydrateLogicalState(
          merged,
          resolveMemoryValue: (_, rawVal) =>
              isOxVaultWrapped(rawVal) ? '' : rawVal,
        );
        final rawMemory = plan.incomingMemory;
        if (rawMemory != null) {
          memoryStore.mergeBackupSnapshot(rawMemory);
        }
        _restoreSettings(hydrated);
        saved = true;
        if (plan.restoresChatSessions) onWorkflowBackupRestored?.call(hydrated);
        if (!_disposed) notifyListeners();
        return OxVaultImportResult(
          skippedUnreadableSecrets: 0,
          warningMessage: appearanceWarning,
        );
      } finally {
        if (!saved) {
          persistence?.discardUnreferencedBackupImages(newImportImages, [
            _customWallpaperPath,
            for (final card in homeAppsStore.apps)
              if (card.content.startsWith('image:')) card.content.substring(6),
          ]);
          try {
            await plan.avatars.rollback();
          } finally {
            try {
              await plan.chatAssets.rollback();
            } finally {
              try {
                await plan.workspaceOriginals?.rollback();
              } finally {
                await appearanceStage?.rollback();
              }
            }
          }
        }
      }
    });
    return stagedBackup?.use(commitBackup) ?? commitBackup();
  }

  /// 在已确认的写入队列中新增资料。已有同标识的在用或归档 Agent 均保留。
  Future<bool> addCharacterCardAgent(OxAgentSummary agent) =>
      _enqueueConfirmedMutation(
        () => _saveAgentLocked(agent.id, (existing) => existing == null ? agent : null),
      );

  Future<bool> createAgent(OxAgentSummary agent, {String? archiveAfterCreation}) =>
      _enqueueConfirmedMutation(() => _saveAgentLocked(
        agent.id,
        (existing) => existing == null && !agent.archived ? agent : null,
        selectAfterSave: true,
        archiveAfterCreation: archiveAfterCreation,
      ));

  bool hasStoredAgent(String id) => _agents.any((a) => a.id == id);

  /// 追加角色卡并跳过已存在的 Agent，一次提交整批新增记录。
  Future<({int added, int skipped})> importOperitRoleCards(
    OxOperitRoleImport plan,
  ) {
    return _enqueueConfirmedMutation(() async {
      while (true) {
        final original = List<OxAgentSummary>.of(_agents);
        final knownIds = original.map((agent) => agent.id).toSet();
        final added = <OxAgentSummary>[
          for (final card in plan.cards)
            if (knownIds.add(card.id))
              OxAgentSummary(
                id: card.id,
                name: card.name,
                systemPrompt: card.systemPrompt,
                promptModules: card.promptModules,
              ),
        ];
        final skipped = plan.skipped + plan.cards.length - added.length;
        if (added.isEmpty) return (added: 0, skipped: skipped);

        await persistence?.saveConfirmed(
          _composeStateMap(agentsOverride: <OxAgentSummary>[...original, ...added]),
        );
        if (!listEquals(_agents, original)) continue;
        _agents.addAll(added);
        if (!_disposed) notifyListeners();
        return (added: added.length, skipped: skipped);
      }
    });
  }

  void setDefaultStartupRoot(String rootKey) {
    if (_defaultStartupRoot == rootKey) return;
    _defaultStartupRoot = rootKey;
    persistNow();
    notifyListeners();
  }

  void setSystemAssistantBinding(OxSystemAssistantBinding? binding) {
    if (_systemAssistantBinding == binding) return;
    if (persistence case final store?) {
      final state = store.loadSync();
      if (binding == null) {
        state.remove(_systemAssistantBindingKey);
      } else {
        state[_systemAssistantBindingKey] = {
          'agent': binding.agent,
          'session': binding.session,
        };
      }
      store.saveSync(state);
    }
    _systemAssistantBinding = binding;
    notifyListeners();
  }

  OxToolPolicy phoneSystemApprovalFor(String agentId, OxPhoneSystemApproval group, {String? sessionId}) {
    final explicit = _phoneSystemApprovals[agentId]?[group];
    if (explicit != null) return explicit;
    final tool = toolRegistry.byName(OxPhoneSystemTool.name);
    return tool != null && hasFullToolGrant(agentId, tool, sessionId: sessionId)
        ? OxToolPolicy.auto
        : OxToolPolicy.ask;
  }

  void setPhoneSystemApproval(
    String agentId,
    OxPhoneSystemApproval group,
    OxToolPolicy policy,
  ) {
    if (activeAgentById(agentId) == null) {
      throw const FormatException('此 Agent 已不可用。');
    }
    if (_phoneSystemApprovals[agentId]?[group] == policy) return;
    final next = Map.of(_phoneSystemApprovals);
    final rules = {...?next[agentId]};
    rules[group] = policy;
    if (rules.isEmpty) {
      next.remove(agentId);
    } else {
      next[agentId] = rules;
    }
    if (persistence case final store?) {
      final state = store.loadSync();
      if (next.isEmpty) {
        state.remove(_phoneSystemApprovalsKey);
      } else {
        state[_phoneSystemApprovalsKey] = {
          for (final entry in next.entries)
            entry.key: {
              for (final rule in entry.value.entries)
                rule.key.name: rule.value.key,
            },
        };
      }
      store.saveSync(state);
    }
    _phoneSystemApprovals = next;
    notifyListeners();
  }

  void setActiveProvider(String providerId) {
    if (_activeProviderId == providerId) return;
    _activeProviderId = providerId;
    persistNow();
    notifyListeners();
  }

  void upsertProvider(OxProviderConfig config) {
    final marked = config.copyWith(userAdded: true);
    final idx = _providers.indexWhere((p) => p.id == marked.id);
    final old = idx >= 0 ? _providers[idx] : null;
    final deleted = _deletedProviderSlots(old, marked);
    if (idx >= 0) {
      _providers[idx] = marked;
    } else {
      _providers.add(marked);
    }
    _activeProviderId = marked.id;
    if (_sharedToolProviderId == marked.id &&
        (!OxDeepSeekAppApi.isOfficial(marked) ||
            marked.apiKey.trim().isEmpty)) {
      _sharedToolProviderId = '';
      _sharedToolCapabilities = <String>{};
    }
    persistNow(deletedSlots: deleted);
    notifyListeners();
  }

  /// 异步确认保存 Provider 配置：原生加密与写盘成功前不覆盖既有内存与磁盘凭据。
  Future<bool> saveProvider(OxProviderConfig config) {
    return _enqueueConfirmedMutation<bool>(
      () => _saveProviderLocked(config.copyWith(userAdded: true)),
    );
  }

  Future<bool> setProviderWebSettings(
    OxProviderConfig before, OxWebSettings settings, {String? braveSearchKey}
  ) => _enqueueConfirmedMutation<bool>(() async {
    final current = _providers.where((entry) => entry.id == before.id).firstOrNull;
    if (current == null || !before.hasSameChatDestination(current) ||
        current.webPreference != before.webPreference ||
        current.braveSearchKey != before.braveSearchKey) return false;
    return _saveProviderLocked(
      current.copyWith(webSettings: settings, braveSearchKey: braveSearchKey),
      activate: false,
    );
  });

  Future<bool> setProviderToolSearch(String id, bool enabled) {
    return _enqueueConfirmedMutation<bool>(() async {
      final provider = _providers.where((entry) => entry.id == id).firstOrNull;
      final update = switch (provider?.protocol) {
        'anthropic' => provider!.copyWith(nativeToolSearch: enabled),
        'openai-responses' => provider!.copyWith(responsesToolSearch: enabled),
        _ => null,
      };
      return update != null && await _saveProviderLocked(update, activate: false);
    });
  }

  Future<bool> _saveProviderLocked(
    OxProviderConfig config, {
    bool activate = true,
  }) async {
    final brave = config.braveSearchKey;
    if (brave.isNotEmpty && (!oxBraveKeyValid(brave) ||
        brave == config.apiKey.trim() ||
        _providers.any((p) => p.apiKey.trim() == brave))) {
      _lastCredentialError = '请填写独立的 Brave 搜索密钥。';
      if (!_disposed) notifyListeners();
      return false;
    }
    final idx = _providers.indexWhere((p) => p.id == config.id);
    final old = idx >= 0 ? _providers[idx] : null;
    final deleted = _deletedProviderSlots(old, config);
    final nextProviders = List<OxProviderConfig>.of(_providers);
    if (idx >= 0) {
      nextProviders[idx] = config;
    } else {
      nextProviders.add(config);
    }

    final clearsShared =
        _sharedToolProviderId == config.id &&
        (!OxDeepSeekAppApi.isOfficial(config) || config.apiKey.trim().isEmpty);
    final svc = persistence;
    if (svc != null) {
      try {
        await svc.saveConfirmed(
          _composeStateMap(
            providersOverride: nextProviders,
            activeProviderOverride: activate ? config.id : _activeProviderId,
            sharedToolProviderIdOverride: clearsShared ? '' : null,
            sharedToolCapabilitiesOverride: clearsShared ? const {} : null,
          ),
          deletedSlots: deleted,
        );
      } catch (e) {
        _lastCredentialError = _describeVaultError(e);
        if (!_disposed) notifyListeners();
        return false;
      }
    }

    final commitIdx = _providers.indexWhere((p) => p.id == config.id);
    if (commitIdx >= 0) {
      _providers[commitIdx] = config;
    } else {
      _providers.add(config);
    }
    if (activate) _activeProviderId = config.id;
    if (_sharedToolProviderId == config.id &&
        (!OxDeepSeekAppApi.isOfficial(config) || config.apiKey.trim().isEmpty)) {
      _sharedToolProviderId = '';
      _sharedToolCapabilities = <String>{};
    }
    _lastCredentialError = persistence?.lastVaultError;
    if (!_disposed) notifyListeners();
    return true;
  }

  /// 显式清空指定 Provider 的 API Key（含清除该槽位可能存在的损坏密文）。
  Future<bool> deleteProviderCredential(String providerId) {
    return _enqueueConfirmedMutation<bool>(() async {
      final idx = _providers.indexWhere((p) => p.id == providerId);
      if (idx < 0) return false;
      return _saveProviderLocked(_providers[idx].copyWith(apiKey: ''));
    });
  }

  void removeProvider(String providerId) {
    final idx = _providers.indexWhere((p) => p.id == providerId);
    if (idx < 0) return;
    _providers.removeAt(idx);
    if (_activeProviderId == providerId) {
      final vis = visibleProviders;
      _activeProviderId = vis.isNotEmpty
          ? vis.first.id
          : (_providers.isNotEmpty ? _providers.first.id : '');
    }
    if (_sharedToolProviderId == providerId) {
      _sharedToolProviderId = '';
      _sharedToolCapabilities = <String>{};
    }
    persistNow(deletedSlots: OxStateSecretCodec.slotsForProvider(providerId));
    notifyListeners();
  }

  OxAgentSummary _normalizeAgentToolPreferences(OxAgentSummary agent) {
    final original = agent.disabledTools;
    if (original.isEmpty) return agent;
    final normalized = {
      for (final key in original)
        toolRegistry.byName(key)?.agentPreferenceKey ?? key,
    };
    return setEquals(original, normalized)
        ? agent
        : agent.copyWith(disabledTools: Set<String>.unmodifiable(normalized));
  }

  void upsertAgent(OxAgentSummary agent) {
    agent = _normalizeAgentToolPreferences(agent);
    final idx = _agents.indexWhere((a) => a.id == agent.id);
    final old = idx >= 0 ? _agents[idx] : null;
    final deleted = _deletedAgentSlots(old, agent);
    if (idx >= 0) {
      _agents[idx] = agent;
    } else {
      _agents.add(agent);
    }
    persistNow(deletedSlots: deleted);
    notifyListeners();
  }

  /// 异步确认保存 Agent 配置（含 Harness 令牌、自定义鉴权头与多 Key 池）：
  /// 原生加密与原子落盘成功前不确认保存、不覆盖既有有效数据。
  Future<bool> saveAgent(OxAgentSummary agent) => _enqueueConfirmedMutation(
    () => _saveAgentLocked(
      agent.id,
      (_) => agent,
      deletedCredentials: _deletedAgentSlots,
    ),
  );

  final _archivingAgents = <String>{};

  bool isArchivingAgent(String id) => _archivingAgents.contains(id);

  /// 从聊天管理入口写入归档期间，仅阻止目标 Agent 开始新回复。
  Future<bool> commitChatAgentArchive(
    String id,
    bool Function() ready,
    Future<bool> Function() save,
  ) async {
    if (activeAgentById(id) == null || !_archivingAgents.add(id)) return false;
    try {
      return agentPresence.archiveActivityFor(id) == null &&
          ready() &&
          await save();
    } finally {
      _archivingAgents.remove(id);
    }
  }

  Future<bool> setAgentArchived(String id, bool archived) =>
      _enqueueConfirmedMutation(() => _saveAgentLocked(id, (current) {
        if (current == null || current.archived == archived) return null;
        return current.copyWith(archived: archived);
      }));

  Future<bool> saveAgentPersonaText(
    String id,
    String text, {
    required String previous,
  }) => _enqueueConfirmedMutation(() => _saveAgentLocked(id, (current) {
    if (current == null || current.archived || current.systemPrompt != previous) {
      return null;
    }
    return current.copyWith(systemPrompt: text);
  }));

  Future<bool> saveAgentVoiceProfile(
    String agentId,
    OxAgentVoiceProfile profile, {
    required OxAgentVoiceProfile? previous,
  }) => _enqueueConfirmedMutation(
    () => _saveAgentLocked(agentId, (agent) {
      if (agent == null ||
          agent.archived ||
          agent.voiceProfile != previous ||
          !profile.isComplete ||
          (!profile.localTranscription &&
              !_providers.any((p) => p.id == profile.providerId))) {
        return null;
      }
      return agent.copyWith(voiceProfile: profile);
    }),
  );

  static String? harnessEndpointOrigin(String raw) => _harnessEndpointUri(raw)?.origin;

  /// 反向代理的各个路径可对应不同 Host，凭据按完整服务地址归属。
  static String? harnessCredentialTarget(String raw) {
    final uri = _harnessEndpointUri(raw);
    if (uri == null) return null;
    return '${uri.origin}${uri.path.replaceFirst(RegExp(r'/+$'), '')}';
  }

  static Uri? _harnessEndpointUri(String raw) {
    final address = raw.trim();
    if (address.isEmpty) return null;
    try {
      final uri = Uri.parse(
        address.contains('://') ? address : 'http://$address',
      );
      if ((uri.scheme != 'http' && uri.scheme != 'https') ||
          uri.host.isEmpty ||
          uri.authority.contains('@') ||
          uri.hasQuery ||
          uri.hasFragment ||
          uri.port < 1 ||
          uri.port > 65535) {
        return null;
      }
      return uri;
    } on FormatException {
      return null;
    }
  }

  static bool _sameHarnessAuth(OxAgentSummary a, OxAgentSummary b) =>
      a.harnessToken == b.harnessToken &&
      a.harnessAuthType == b.harnessAuthType &&
      a.harnessHeaderName == b.harnessHeaderName &&
      a.harnessCustomHeaders == b.harnessCustomHeaders &&
      a.harnessKeyPool == b.harnessKeyPool;

  static bool sameHarnessSettings(OxAgentSummary a, OxAgentSummary b) =>
      a.harness == b.harness &&
      a.harnessEndpoint == b.harnessEndpoint &&
      _sameHarnessAuth(a, b) &&
      a.harnessTransport == b.harnessTransport &&
      a.harnessPermissionMode == b.harnessPermissionMode &&
      a.harnessCwd == b.harnessCwd &&
      a.harnessModel == b.harnessModel &&
      a.harnessAgent == b.harnessAgent &&
      a.harnessCompactCommand == b.harnessCompactCommand;

  /// 按打开时的配置合并本次连接编辑，主机切换同时清理旧鉴权。
  Future<OxAgentSummary> saveHarnessConnection(
    OxAgentSummary original,
    OxAgentSummary edited,
  ) => _enqueueConfirmedMutation(() async {
    String host(OxAgentSummary agent) =>
        harnessCredentialTarget(agent.harnessEndpoint) ??
        agent.harnessEndpoint.trim();
    final changedHost = host(original) != host(edited);
    final conflict = OxHarnessException('连接配置已在其他页面更改。请重新打开后核对。');
    late OxAgentSummary previous;
    late OxAgentSummary saved;
    final ok = await _saveAgentLocked(
      original.id,
      (current) {
        if (current == null || current.archived || edited.id != original.id) {
          throw OxHarnessException('此助手已删除或归档。');
        }
        previous = current;
        // 更换主机或后端时，保留属于同一个目标的一组运行参数。
        if ((changedHost ||
                host(original) != host(current) ||
                original.harness != edited.harness ||
                original.harness != current.harness) &&
            !sameHarnessSettings(original, current) &&
            !sameHarnessSettings(original, edited) &&
            !sameHarnessSettings(current, edited)) {
          throw conflict;
        }
        if ((original.harnessAuthType != edited.harnessAuthType ||
                original.harnessAuthType != current.harnessAuthType) &&
            !_sameHarnessAuth(original, current) &&
            !_sameHarnessAuth(original, edited) &&
            !_sameHarnessAuth(current, edited)) {
          throw conflict;
        }

        String merge(String Function(OxAgentSummary) read) {
          final before = read(original);
          final draft = read(edited);
          final latest = read(current);
          if (draft == before) return latest;
          if (latest != before && latest != draft) throw conflict;
          return draft;
        }

        return saved = current.copyWith(
          harness: merge((a) => a.harness),
          harnessEndpoint: merge((a) => a.harnessEndpoint),
          harnessToken: merge((a) => a.harnessToken),
          harnessAuthType: merge((a) => a.harnessAuthType),
          harnessHeaderName: merge((a) => a.harnessHeaderName),
          harnessCustomHeaders: merge((a) => a.harnessCustomHeaders),
          harnessKeyPool: merge((a) => a.harnessKeyPool),
          harnessTransport: merge((a) => a.harnessTransport),
          harnessPermissionMode: merge((a) => a.harnessPermissionMode),
          harnessCwd: merge((a) => a.harnessCwd),
          harnessModel: merge((a) => a.harnessModel),
          harnessAgent: merge((a) => a.harnessAgent),
          harnessCompactCommand: merge((a) => a.harnessCompactCommand),
        );
      },
      deletedCredentials: (_, next) => {
        if (next.harnessToken.isEmpty &&
            (changedHost || original.harnessToken != edited.harnessToken))
          OxStateSecretCodec.agentHarnessTokenSlot(original.id),
        if (next.harnessCustomHeaders.isEmpty &&
            (changedHost ||
                original.harnessCustomHeaders != edited.harnessCustomHeaders))
          OxStateSecretCodec.agentCustomHeadersSlot(original.id),
        if (next.harnessKeyPool.isEmpty &&
            (changedHost || original.harnessKeyPool != edited.harnessKeyPool))
          OxStateSecretCodec.agentKeyPoolSlot(original.id),
      },
    );
    if (!ok) throw OxHarnessException(_lastCredentialError ?? '保存连接配置失败。');
    final oldConfig = resolveHarnessConfig(previous);
    final newConfig = resolveHarnessConfig(saved);
    if (newConfig.endpoint.trim().isEmpty ||
        oldConfig.memoryBinding != newConfig.memoryBinding) {
      harnessService.forgetCapability(oldConfig);
    }
    return saved;
  });

  /// 保存编辑器改过的资料，保留打开页面以后从其他入口写入的配置与模块。
  Future<bool> saveAgentProfile(
    OxAgentSummary original,
    OxAgentSummary edited,
  ) {
    return _enqueueConfirmedMutation(
      () => _saveAgentLocked(original.id, (current) {
        if (current == null || current.archived || edited.id != original.id) {
          return null;
        }
        List<OxPromptModule>? modules;
        if (!listEquals(original.promptModules, edited.promptModules)) {
          final merged = {
            for (final module in current.promptModules)
              if (module.writingStyle == null) module.id: module,
          };
          final edits = {
            for (final module in edited.promptModules)
              if (module.writingStyle == null) module.id: module,
          };
          for (final before in original.promptModules) {
            if (before.writingStyle != null) continue;
            final after = edits.remove(before.id);
            final latest = merged[before.id];
            if (after == null) {
              if (!before.builtIn) merged.remove(before.id);
            } else if (latest != null && !identical(before, after)) {
              merged[before.id] = latest.copyWith(
                title: after.title == before.title ? null : after.title,
                category: after.category == before.category
                    ? null
                    : after.category,
                content: after.content == before.content ? null : after.content,
                description: after.description == before.description
                    ? null
                    : after.description,
                enabled: after.enabled == before.enabled ? null : after.enabled,
                tokenBudget: after.tokenBudget == before.tokenBudget
                    ? null
                    : after.tokenBudget,
              );
            }
          }
          merged.addAll(edits);
          final oldStyles = OxPromptModule.writingLevels(original.promptModules);
          final newStyles = OxPromptModule.writingLevels(edited.promptModules);
          final oldTexts = OxPromptModule.writingTexts(original.promptModules);
          final newTexts = OxPromptModule.writingTexts(edited.promptModules);
          modules = List.unmodifiable(OxPromptModule.withWritingLevels(
            [
              ...merged.values,
              ...current.promptModules.where((module) => module.writingStyle != null),
            ],
            {
              for (final style in OxWritingStyle.values)
                if (oldStyles[style] != newStyles[style]) style: newStyles[style],
            },
            texts: {
              for (final style in OxWritingStyle.values)
                if (oldTexts[style] != newTexts[style]) style: newTexts[style],
            },
          ));
        }
        final disabledTools = Set<String>.of(current.disabledTools)
          ..removeAll(original.disabledTools.difference(edited.disabledTools))
          ..addAll(edited.disabledTools.difference(original.disabledTools));
        return current.copyWith(
          name: edited.name == original.name ? null : edited.name,
          avatar: edited.avatar == original.avatar ? null : edited.avatar,
          providerId: edited.providerId == original.providerId ? null : edited.providerId,
          model: edited.model == original.model ? null : edited.model,
          temperature: edited.temperatureOverride == original.temperatureOverride
              ? null
              : edited.temperatureOverride,
          inheritTemperature: original.temperatureOverride != null &&
              edited.temperatureOverride == null,
          topPOverride: edited.topPOverride != original.topPOverride
              ? edited.topPOverride
              : null,
          inheritTopP: original.topPOverride != null && edited.topPOverride == null,
          topKOverride: edited.topKOverride != original.topKOverride
              ? edited.topKOverride
              : null,
          inheritTopK: original.topKOverride != null && edited.topKOverride == null,
          systemPrompt: edited.systemPrompt == original.systemPrompt
              ? null
              : edited.systemPrompt,
          promptModules: modules,
          disabledTools: Set<String>.unmodifiable(disabledTools),
          toolPolicy: edited.toolPolicy == original.toolPolicy ? null : edited.toolPolicy,
        );
      }),
    );
  }

  Future<bool> _saveAgentLocked(
    String id,
    OxAgentSummary? Function(OxAgentSummary? current) update, {
    Set<String> Function(OxAgentSummary?, OxAgentSummary)? deletedCredentials,
    bool selectAfterSave = false,
    String? archiveAfterCreation,
  }) async {
    while (true) {
      final original = List<OxAgentSummary>.of(_agents);
      final selectedId = _currentAgentId;
      final idx = original.indexWhere((agent) => agent.id == id);
      final current = idx < 0 ? null : original[idx];
      final updated = update(current);
      if (updated == null) return false;
      final agent = _normalizeAgentToolPreferences(updated);
      final next = List<OxAgentSummary>.of(original);
      if (idx < 0) {
        next.add(agent);
      } else {
        next[idx] = agent;
      }
      if (archiveAfterCreation != null) {
        final replaced = original.indexWhere(
          (profile) => profile.id == archiveAfterCreation && !profile.archived,
        );
        if (idx >= 0 || replaced < 0) return false;
        next[replaced] = original[replaced].copyWith(archived: true);
      }
      final remaining = next.where((profile) => !profile.archived).firstOrNull;
      if (agent.archived && remaining == null) return false;
      final nextSelected = selectAfterSave
          ? id
          : agent.archived && selectedId == id ? remaining!.id : selectedId;

      final svc = persistence;
      if (svc != null) {
        try {
          await svc.saveConfirmed(
            _composeStateMap(agentsOverride: next, currentAgentOverride: nextSelected),
            deletedSlots: deletedCredentials?.call(current, agent) ?? const {},
          );
        } catch (error) {
          _lastCredentialError = _describeVaultError(error);
          if (!_disposed) notifyListeners();
          return false;
        }
        if (!listEquals(original, _agents) || _currentAgentId != selectedId) continue;
      }
      _agents
        ..clear()
        ..addAll(next);
      _fullToolGrants.removeWhere((id, _) => activeAgentById(id) == null);
      _sessionToolAccess.updateAll((_, access) =>
          access.grants != null && activeAgentById(access.agentId) == null
              ? OxSessionToolAccess(access.mode, access.profile, '', null)
              : access);
      _currentAgentId = nextSelected;
      _lastCredentialError = svc?.lastVaultError;
      if (!_disposed) notifyListeners();
      return true;
    }
  }

  Future<bool> saveCharacterBookUse(OxAgentSummary original, bool enabled) =>
      _enqueueConfirmedMutation(
        () => _saveAgentLocked(original.id, (current) {
          if (current == null ||
              current.archived ||
              !current.sameBookSource(original) ||
              (enabled && current.characterBook?.canUse != true)) {
            return null;
          }
          final attached = current.standaloneBook;
          return attached == null
              ? current.copyWith(characterBookEnabled: enabled)
              : current.copyWith(standaloneBook: attached.copyWith(enabled: enabled));
        }),
      );

  Future<bool> saveCharacterBookEntryUse(
    OxAgentSummary original,
    int index,
    bool enabled,
  ) => _enqueueConfirmedMutation(
    () => _saveAgentLocked(original.id, (current) {
      if (current == null ||
          current.archived ||
          !current.sameBookSource(original) ||
          current.characterBook?.entries.any(
                (entry) => entry.index == index && entry.inactiveReason == null,
              ) != true) {
        return null;
      }
      final paused = {...current.pausedBookEntries};
      if (enabled) {
        paused.remove(index);
      } else {
        paused.add(index);
      }
      final next = Set<int>.unmodifiable(paused);
      final attached = current.standaloneBook;
      return attached == null
          ? current.copyWith(pausedCharacterBookEntries: next)
          : current.copyWith(standaloneBook: attached.copyWith(paused: next));
    }),
  );

  Future<bool> replaceStandaloneBook(
    OxAgentSummary original,
    OxStandaloneBookSource? source,
  ) => _enqueueConfirmedMutation(
    () => _saveAgentLocked(original.id, (current) {
      if (current == null || current.archived || !current.sameBookSource(original) ||
          current.activeBookEnabled != original.activeBookEnabled ||
          !setEquals(current.pausedBookEntries, original.pausedBookEntries)) {
        return null;
      }
      final attached = current.standaloneBook;
      if (source == null) return attached == null ? null : current.copyWith(removeStandaloneBook: true);
      final book = source.book;
      if (book == null) return null;
      if (attached != null && attached.source.sameFile(source)) return current;
      return current.copyWith(standaloneBook: OxAgentBookAttachment(source, enabled: book.canUse));
    }),
  );

  Future<bool> savePromptProfiles(
    String agentId,
    OxPromptProfiles initial,
    OxPromptProfiles edited,
  ) => _enqueueConfirmedMutation(
    () => _saveAgentLocked(agentId, (agent) {
      if (agent == null ||
          agent.archived ||
          jsonEncode(agent.promptProfiles.stored) !=
              jsonEncode(initial.stored)) {
        return null;
      }
      return agent.copyWith(promptProfiles: edited);
    }),
  );

  OxProfileContext promptProfileContext(
    OxAgentSummary agent, {
    String source = 'chat',
    String? model,
    OxProviderConfig? apiProvider,
  }) {
    if (agentUsesHarness(agent)) {
      final config = resolveHarnessConfig(agent);
      return (
        provider: agent.harness,
        model: model ?? config.model,
        reasoning: '',
        source: source,
      );
    }
    final provider = apiProvider ?? resolveProviderForAgent(agent);
    return (
      provider: provider?.id ?? '',
      model:
          model ??
          (agent.model.trim().isNotEmpty
              ? agent.model.trim()
              : provider?.selectedModel ?? ''),
      reasoning: provider?.effectiveReasoningEffort ?? '',
      source: source,
    );
  }

  Future<bool> addAgentPromptModule(String agentId, OxPromptModule module) =>
      addAgentPromptModules(agentId, [module]);

  Future<bool> addAgentPromptModules(
    String agentId,
    List<OxPromptModule> selected, {
    bool Function()? canCommit,
  }) => addPromptModules(selected, agentId: agentId, canCommit: canCommit);

  Future<bool> addPromptModules(
    List<OxPromptModule> selected, {
    String? agentId,
    bool Function()? canCommit,
  }) {
    final batch = List.of(selected, growable: false);
    return _changePromptModules(agentId, (modules) {
      if (canCommit?.call() == false) return null;
      final ids = modules.map((m) => m.id).toSet();
      if (batch.isEmpty || batch.any((m) => !ids.add(m.id))) return null;
      return [...modules, ...batch];
    });
  }

  Future<bool> saveAgentPromptModule(
    String agentId,
    OxPromptModule module, {
    bool remove = false,
  }) => savePromptModule(module, agentId: agentId, remove: remove);

  Future<bool> savePromptModule(
    OxPromptModule module, {
    String? agentId,
    bool remove = false,
    OxPromptModule? expected,
  }) => _updatePromptModule(
    module.id,
    agentId: agentId,
    expected: expected,
    update: (_) => remove ? null : module,
  );

  Future<bool> setPromptModuleEnabled(
    String id,
    bool enabled, {
    String? agentId,
  }) => _updatePromptModule(
    id,
    agentId: agentId,
    update: (current) => current?.copyWith(enabled: enabled),
  );

  Future<bool> _updatePromptModule(
    String id, {
    required String? agentId,
    required OxPromptModule? Function(OxPromptModule? current) update,
    OxPromptModule? expected,
  }) {
    List<OxPromptModule>? apply(List<OxPromptModule> source) {
      final modules = List<OxPromptModule>.of(source);
      final index = modules.indexWhere((entry) => entry.id == id);
      final current = index < 0 ? null : modules[index];
      if (expected != null && !identical(current, expected)) return null;
      final module = update(current);
      if (module == null) {
        if (current == null || current.builtIn) return null;
        modules.removeAt(index);
      } else if (index < 0) {
        modules.add(module);
      } else {
        modules[index] = module;
      }
      if (agentId == null && id == OxPromptModule.casualChat.id) {
        if (module?.enabled == true) {
          _enabledNetworkResources.add(OxNetworkResources.casualSlangId);
        } else {
          _enabledNetworkResources.remove(OxNetworkResources.casualSlangId);
        }
      }
      return modules;
    }

    return _changePromptModules(agentId, apply);
  }

  Future<bool> reorderPromptModules({
    required List<String> originalOrder,
    required List<String> order,
    String? agentId,
  }) {
    final previous = List.of(originalOrder);
    final next = List.of(order);
    return _changePromptModules(agentId, (modules) {
      final current = modules.where((module) => module.canReorder).toList();
      final movable = {
        for (final module in current) module.id: module,
      };
      if (movable.length != current.length ||
          !listEquals(movable.keys.toList(), previous) ||
          next.length != movable.length ||
          next.toSet().length != movable.length ||
          !next.every(movable.containsKey)) {
        return null;
      }
      var index = 0;
      return [
        for (final module in modules)
          module.canReorder ? movable[next[index++]]! : module,
      ];
    });
  }

  Future<bool> saveWritingStyles(
    Map<OxWritingStyle, OxStyleLevel?> changes, {
    String? agentId,
    Map<OxWritingStyle, String?> texts = const {},
    Map<OxWritingStyle, List<String>?> scopes = const {},
  }) => _changePromptModules(
    agentId,
    (modules) => OxPromptModule.withWritingLevels(
      modules, changes, texts: texts, scopes: scopes,
    ),
  );

  Future<bool> _changePromptModules(
    String? agentId,
    List<OxPromptModule>? Function(List<OxPromptModule>) apply,
  ) {
    return _enqueueConfirmedMutation<bool>(() async {
      if (agentId != null) {
        return _saveAgentLocked(agentId, (agent) {
          if (agent == null || agent.archived) return null;
          final modules = apply(agent.promptModules);
          if (modules == null) return null;
          return agent.copyWith(
            promptModules: List<OxPromptModule>.unmodifiable(modules),
          );
        });
      }
      final modules = apply(_promptModules);
      if (modules == null) return false;
      try {
        final svc = persistence;
        if (svc != null) {
          await svc.saveConfirmed(
            _composeStateMap(promptModulesOverride: modules),
          );
        }
      } catch (error) {
        _lastCredentialError = _describeVaultError(error);
        if (!_disposed) notifyListeners();
        return false;
      }
      _promptModules
        ..clear()
        ..addAll(modules);
      _lastCredentialError = persistence?.lastVaultError;
      if (!_disposed) notifyListeners();
      return true;
    });
  }

  Set<String> _deletedProviderSlots(
    OxProviderConfig? old,
    OxProviderConfig next,
  ) {
    final slot = OxStateSecretCodec.providerApiKeySlot(next.id);
    return <String>{
      if (next.braveSearchKey.isEmpty && old?.braveSearchKey.isNotEmpty == true)
        OxStateSecretCodec.providerBraveSlot(next.id),
      if (next.apiKey.isEmpty &&
          ((old != null && old.apiKey.isNotEmpty) ||
              corruptedCredentialSlots.containsKey(slot)))
        slot,
      if (next.customHeaders.isEmpty && old?.customHeaders.isNotEmpty == true)
        OxStateSecretCodec.providerHeadersSlot(next.id),
    };
  }

  Set<String> _deletedAgentSlots(OxAgentSummary? old, OxAgentSummary next) {
    final out = <String>{};
    final tokenSlot = OxStateSecretCodec.agentHarnessTokenSlot(next.id);
    if (next.harnessToken.isEmpty &&
        ((old != null && old.harnessToken.isNotEmpty) ||
            corruptedCredentialSlots.containsKey(tokenSlot))) {
      out.add(tokenSlot);
    }
    final headersSlot = OxStateSecretCodec.agentCustomHeadersSlot(next.id);
    if (next.harnessCustomHeaders.isEmpty &&
        ((old != null && old.harnessCustomHeaders.isNotEmpty) ||
            corruptedCredentialSlots.containsKey(headersSlot))) {
      out.add(headersSlot);
    }
    final poolSlot = OxStateSecretCodec.agentKeyPoolSlot(next.id);
    if (next.harnessKeyPool.isEmpty &&
        ((old != null && old.harnessKeyPool.isNotEmpty) ||
            corruptedCredentialSlots.containsKey(poolSlot))) {
      out.add(poolSlot);
    }
    return out;
  }

  Set<String> _deletedMcpSlots(OxMcpServerConfig? old, OxMcpServerConfig next) {
    final out = <String>{};
    final headersSlot = OxStateSecretCodec.mcpHeadersSlot(next.id);
    if (next.headers.isEmpty &&
        ((old != null && old.headers.isNotEmpty) ||
            corruptedCredentialSlots.containsKey(headersSlot))) {
      out.add(headersSlot);
    }
    final envSlot = OxStateSecretCodec.mcpEnvSlot(next.id);
    if (next.env.isEmpty &&
        ((old != null && old.env.isNotEmpty) ||
            corruptedCredentialSlots.containsKey(envSlot))) {
      out.add(envSlot);
    }
    final oauthSlot = OxStateSecretCodec.mcpOAuthSlot(next.id);
    if (!next.usesOAuth && ((old?.usesOAuth ?? false) ||
        corruptedCredentialSlots.containsKey(oauthSlot))) {
      out.add(oauthSlot);
    }
    return out;
  }

  static String _describeVaultError(Object error) {
    if (error is OxVaultException) return error.message;
    return '凭据保存失败：$error';
  }

  /// 聊天选中项与所属 Agent 一起更新。冷启动时等首屏构建结束后通知。
  void setChatSelection(String session, String agent, {bool restoring = false}) {
    final selectedAgent = agentById(agent)?.archived == true
        ? currentAgent.id
        : agent;
    if (_currentSessionId == session && _currentAgentId == selectedAgent) return;
    _currentSessionId = session;
    _currentAgentId = selectedAgent;
    void publish() {
      if (_disposed ||
          _currentSessionId != session ||
          _currentAgentId != selectedAgent) return;
      persistNow();
      notifyListeners();
    }
    if (restoring) {
      scheduleMicrotask(publish);
    } else {
      publish();
    }
  }

  void setAgent(String id) {
    if (_currentAgentId == id || agentById(id)?.archived == true) return;
    _currentAgentId = id;
    persistNow();
    notifyListeners();
  }

  void setSession(String id) {
    if (_currentSessionId == id) return;
    _currentSessionId = id;
    persistNow();
    notifyListeners();
  }

  void updateConnections(OxConnectionSummary next) {
    _connections = next;
    notifyListeners();
  }

  static Map<String, dynamic> _motionState(OxMotionConfig value) => {
    'enabled': value.enabled,
    'reduceMotion': value.reduceMotion,
    'durationScale': value.durationScale,
    'hapticsEnabled': value.hapticsEnabled,
  };

  bool _writeMotionPreference(OxMotionConfig value) {
    final svc = persistence;
    if (svc == null) return true;
    try {
      svc.saveMotionPreferenceSync(_motionState(value));
      return true;
    } on OxVaultException catch (e) {
      _handleVaultErrorChanged(e.message);
      return false;
    } on FileSystemException {
      return false;
    } on FormatException {
      return false;
    } on StateError {
      return false;
    }
  }

  bool updateMotion(OxMotionConfig next) {
    if (persistence != null &&
        OxThemeSkinService.ofController(themeController) == null) {
      _restoreSettings(persistence!.loadSync(), motionOnly: true);
    }
    if (_motion == next) return true;
    if (!next.durationScale.isFinite || next.durationScale < 0) return false;
    final previous = _motion;
    final skin = themeController.committedConfig;
    if (skin == null ||
        skin.motionConfig(hapticsEnabled: next.hapticsEnabled) == next) {
      if (!_writeMotionPreference(next)) return false;
    } else {
      final hapticsChanged = previous.hapticsEnabled != next.hapticsEnabled;
      final staged = previous.copyWith(hapticsEnabled: next.hapticsEnabled);
      if (hapticsChanged && !_writeMotionPreference(staged)) return false;
      final service = OxThemeSkinService.ofController(themeController) ??
          themeSkinService;
      _suppressThemeSave = true;
      try {
        final saved = service.saveCommitted(
          variant: themeController.value,
          config: skin.withMotion(next),
          document: themeController.committedDocument,
          controller: themeController,
        );
        if (!saved.ok) {
          if (hapticsChanged && !_writeMotionPreference(previous)) {
            _motion = staged;
            notifyListeners();
          }
          return false;
        }
      } finally {
        _suppressThemeSave = false;
      }
    }
    _motion = next;
    notifyListeners();
    return true;
  }

  void updateFontScale(double scale, {bool exact = false}) {
    final clamped = OxAppearanceConfig.normalizeFontScale(scale);
    final current = _fontScaleOverride;
    if (current != null &&
        (current == clamped || (!exact && (current - clamped).abs() < 0.005))) {
      return;
    }
    _saveFontScaleChoice(clamped);
  }

  void followThemeFontScale() {
    if (_fontScaleOverride == null) return;
    _saveFontScaleChoice(null);
  }

  void _saveFontScaleChoice(double? override) {
    _fontScaleOverride = override;
    persistNow();
    notifyListeners();
  }

  bool updateBodyLineHeight(double? height) {
    if (_disposed || (height != null && !height.isFinite)) return false;
    final next = height == null
        ? null
        : OxAppearanceConfig.normalizeBodyLineHeight(height);
    if (_bodyLineHeightOverride == next) return true;
    try {
      persistence?.saveBodyLineHeightSync(next);
    } on OxVaultException catch (error) {
      _handleVaultErrorChanged(error.message);
      return false;
    } on FileSystemException {
      return false;
    } on FormatException {
      return false;
    }
    _bodyLineHeightOverride = next;
    notifyListeners();
    return true;
  }

  void updateHighContrast(bool enabled) {
    if (_highContrast == enabled) return;
    _highContrast = enabled;
    persistNow();
    notifyListeners();
  }

  void updateBackgroundIntensity(double intensity) {
    final clamped = intensity.clamp(0.0, 1.0);
    if ((_backgroundIntensity - clamped).abs() < 0.01) return;
    _backgroundIntensity = clamped;
    persistNow();
    notifyListeners();
  }

  void updateSemanticLabels(bool enabled) {
    if (_semanticLabels == enabled) return;
    _semanticLabels = enabled;
    persistNow();
    notifyListeners();
  }

  void updateWallpaperPreset(String preset) {
    final next = preset.trim();
    if (next.isEmpty || _wallpaperPreset == next) return;
    _wallpaperPreset = next;
    persistNow();
    notifyListeners();
  }

  bool updateCustomWallpaperPath(String path) =>
      _saveWallpaperSelection(path: path.trim());

  bool selectBuiltInWallpaper(String preset) =>
      _saveWallpaperSelection(preset: preset, path: '');

  bool _saveWallpaperSelection({String? preset, required String path}) {
    if (_customWallpaperPath == path && (preset == null || _wallpaperPreset == preset)) return true;
    try {
      persistence?.saveWallpaperSelectionSync(preset: preset, path: path);
    } catch (_) {
      return false;
    }
    if (preset != null) _wallpaperPreset = preset;
    _customWallpaperPath = path;
    notifyListeners();
    return true;
  }

  void updatePageBackgroundIntensity(String pageKey, double intensity) {
    final key = pageKey.trim();
    if (key.isEmpty) return;
    final clamped = intensity.clamp(0.0, 1.0);
    final current = _pageBackgroundIntensities[key] ?? 1.0;
    if ((current - clamped).abs() < 0.01) return;
    _pageBackgroundIntensities[key] = clamped;
    persistNow();
    notifyListeners();
  }

  void resetPageBackgroundIntensities() {
    for (final k in <String>['chat', 'apps', 'terminal', 'devices', 'settings']) {
      _pageBackgroundIntensities[k] = 1.0;
    }
    persistNow();
    notifyListeners();
  }

  void updateWallpaperBlurRadius(double radius) {
    final clamped = radius.clamp(0.0, 40.0);
    if ((_wallpaperBlurRadius - clamped).abs() < 0.01) return;
    _wallpaperBlurRadius = clamped;
    persistNow();
    notifyListeners();
  }

  void updateCardRadius(double radius) {
    final clamped = radius.clamp(0.0, 32.0);
    if ((_cardRadius - clamped).abs() < 0.01) return;
    _cardRadius = clamped;
    persistNow();
    notifyListeners();
  }

  void updatePermFsWrite(bool enabled) {
    final changed = enabled
        ? _manualToolBlocks.remove('fs_write') : _manualToolBlocks.add('fs_write');
    if (!changed && _permFsWrite == enabled) return;
    _permFsWrite = enabled;
    persistNow();
    notifyListeners();
  }

  void updatePermNetAccess(bool enabled) {
    final changed = enabled
        ? _manualToolBlocks.remove('net_access') : _manualToolBlocks.add('net_access');
    if (!changed && _permNetAccess == enabled) return;
    _permNetAccess = enabled;
    persistNow();
    notifyListeners();
  }

  void updatePermExecCmd(bool enabled) {
    final changed = enabled
        ? _manualToolBlocks.remove('exec_cmd') : _manualToolBlocks.add('exec_cmd');
    if (!changed && _permExecCmd == enabled) return;
    _permExecCmd = enabled;
    persistNow();
    notifyListeners();
  }

  void updateTelemetry(bool enabled) {
    if (_telemetry == enabled) return;
    _telemetry = enabled;
    persistNow();
    notifyListeners();
  }

  void updateRedactLogs(bool enabled) {
    if (_redactLogs == enabled) return;
    _redactLogs = enabled;
    persistNow();
    notifyListeners();
  }

  void updateTerminalFontSize(double size) {
    final clamped = size.clamp(10.0, 22.0);
    if ((_terminalFontSize - clamped).abs() < 0.01) return;
    _terminalFontSize = clamped;
    persistNow();
    notifyListeners();
  }

  void updateTerminalCursor(String cursor) {
    final next = cursor.trim().toLowerCase();
    if (next != 'block' && next != 'bar') return;
    if (_terminalCursor == next) return;
    _terminalCursor = next;
    persistNow();
    notifyListeners();
  }

  void updateTerminalScrollback(int lines) {
    final clamped = lines.clamp(1000, 100000);
    if (_terminalScrollback == clamped) return;
    _terminalScrollback = clamped;
    persistNow();
    notifyListeners();
  }

  /// 收到配对客户端的成功回执后保存目标。
  void markWirelessPaired(String host, int port) {
    final h = host.trim();
    if (h.isEmpty || port <= 0 || port > 65535) return;
    if (_wirelessPairing.hasVerifiedPairing &&
        _wirelessPairing.host == h && _wirelessPairing.port == port) {
      return;
    }
    _wirelessPairing = OxWirelessPairingRecord(
      state: OxWirelessState.paired,
      host: h,
      port: port,
    );
    persistNow();
    notifyListeners();
  }

  /// 收到独立的调试连接回执后更新本次运行的状态。
  void markWirelessConnected() {
    if (_wirelessPairing.state != OxWirelessState.paired) return;
    _wirelessPairing = _wirelessPairing.copyWith(
      state: OxWirelessState.connected,
    );
    notifyListeners();
  }

  /// 清除配对记录。
  void clearWirelessPairing() {
    if (_wirelessPairing.state == OxWirelessState.notPaired &&
        !_wirelessPairing.hasTarget) {
      return;
    }
    _wirelessPairing = const OxWirelessPairingRecord();
    persistNow();
    notifyListeners();
  }

  void updateTerminalDraft(String draft) {
    _terminalDraft = draft;
    persistNow();
  }

  @override
  void dispose() {
    _disposed = true;
    notificationSync.onPersistedChange = null;
    _desktopWindowControl?.dispose();
    _desktopBrowser?.dispose();
    removeListener(guiActivity.configurationChanged);
    guiActivity.dispose();
    for (final renewal in _mcpOAuthRenewals.values) {
      renewal.operation.cancel();
    }
    _mcpOAuthRenewals.clear();
    _mcpOAuthFailures.clear();
    mcpChatTools.dispose();
    if (identical(persistence?.onVaultErrorChanged, _handleVaultErrorChanged)) {
      persistence?.onVaultErrorChanged = null;
    }
    themeController.removeListener(_handleThemeChanged);
    themeSkinService.dispose();
    themeController.dispose();
    memoryStore.dispose();
    agentDiaryStore.dispose();
    agentPresence.dispose();
    agentReading.dispose();
    agentAccounts.dispose();
    deviceUsage.close();
    workspaceVideoFrames?.dispose();
    workspaceVisionIndex?.dispose();
    workspaceStore.dispose();
    workspaceDocumentIndex?.dispose();
    if (_desktopHost case final host?) unawaited(host.close());
    if (_ownsHarnessService) {
      _harnessService = null;
      _ownsHarnessService = false;
    }
    super.dispose();
  }
}
