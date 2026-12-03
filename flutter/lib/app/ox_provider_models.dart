import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/services/agents/ox_writing_style.dart';
import 'package:orionekox/core/services/providers/ox_provider_model_info.dart';

typedef OxSystemAssistantBinding = ({String agent, String? session});

@immutable
class OxProviderModelSettings {
  const OxProviderModelSettings({
    this.contextTokens,
    this.maxTokens = 0,
    this.thinkingLevel = 'auto',
    this.temperature,
    this.topP,
    this.topK,
    this.presencePenalty,
    this.frequencyPenalty,
  });

  final int? contextTokens;
  final int maxTokens;
  final String thinkingLevel;
  final double? temperature;
  final double? topP;
  final int? topK;
  final double? presencePenalty;
  final double? frequencyPenalty;

  Map<String, Object> toJson() => {
    'contextTokens': ?contextTokens,
    if (maxTokens > 0) 'maxTokens': maxTokens,
    if (thinkingLevel != 'auto') 'thinkingLevel': thinkingLevel,
    'temperature': ?temperature,
    'topP': ?topP,
    'topK': ?topK,
    'presencePenalty': ?presencePenalty,
    'frequencyPenalty': ?frequencyPenalty,
  };

  factory OxProviderModelSettings.fromJson(Map json) {
    double? number(String key) {
      final raw = json[key];
      return raw is num && raw.isFinite ? raw.toDouble() : null;
    }

    return OxProviderModelSettings(
      contextTokens: OxProviderModelInfo.positiveInteger(json['contextTokens']),
      maxTokens: OxProviderModelInfo.positiveInteger(json['maxTokens']) ?? 0,
      thinkingLevel: json['thinkingLevel'] is String ? json['thinkingLevel'] : 'auto',
      temperature: number('temperature'),
      topP: number('topP'),
      topK: OxProviderModelInfo.positiveInteger(json['topK']),
      presencePenalty: number('presencePenalty'),
      frequencyPenalty: number('frequencyPenalty'),
    );
  }
}

enum OxSpeechProtocol {
  automatic('自动'),
  openai('OpenAI 兼容音频'),
  deepSeek('DeepSeek 语音'),
  gemini('Gemini Interactions');

  const OxSpeechProtocol(this.label);

  final String label;
}

@immutable
class OxAgentVoiceProfile {
  const OxAgentVoiceProfile({
    required this.providerId,
    this.sttModel = defaultSttModel,
    this.ttsModel = defaultTtsModel,
    this.voice = defaultVoice,
    this.localTranscription = false,
    this.speechProtocol = OxSpeechProtocol.automatic,
    this.pauseMs = 1000,
    this.waitSeconds = 60,
  });

  static const defaultSttModel = 'whisper-1';
  static const defaultTtsModel = 'gpt-4o-mini-tts';
  static const defaultVoice = 'alloy';
  static const pauseChoices = [600, 1000, 2000, 4000, 0];
  static const waitChoices = [10, 20, 40, 60];

  final String providerId;
  final String sttModel;
  final String ttsModel;
  final String voice;
  final bool localTranscription;
  final OxSpeechProtocol speechProtocol;
  final int pauseMs; // 0 表示由用户结束录音并发送。
  final int waitSeconds;

  bool get isComplete =>
      localTranscription || (hasSynthesis && sttModel.trim().isNotEmpty);

  bool get hasSynthesis =>
      [providerId, ttsModel, voice].every((value) => value.trim().isNotEmpty);

  Map<String, Object> toJson() => {
    'providerId': providerId,
    'sttModel': sttModel,
    'ttsModel': ttsModel,
    'voice': voice,
    if (localTranscription) 'localTranscription': true,
    if (pauseMs != 1000) 'pauseMs': pauseMs,
    if (waitSeconds != 60) 'waitSeconds': waitSeconds,
    if (speechProtocol != OxSpeechProtocol.automatic)
      'speechProtocol': speechProtocol.name,
  };

  static OxAgentVoiceProfile? restore(Object? value) {
    if (value is! Map) return null;
    final local = value['localTranscription'] == true;
    final provider = value['providerId'];
    final id = provider is String ? provider.trim() : '';
    if (!local && id.isEmpty) return null;
    String field(String key, String fallback) {
      final text = value[key];
      return text is String && (local || text.trim().isNotEmpty)
          ? text.trim()
          : fallback;
    }

    return OxAgentVoiceProfile(
      providerId: id,
      sttModel: field('sttModel', defaultSttModel),
      ttsModel: field('ttsModel', defaultTtsModel),
      voice: field('voice', defaultVoice),
      localTranscription: local,
      pauseMs: pauseChoices.where((ms) => ms == value['pauseMs']).firstOrNull ?? 1000,
      waitSeconds: waitChoices.where((s) => s == value['waitSeconds']).firstOrNull ?? 60,
      speechProtocol: OxSpeechProtocol.values
              .where((protocol) => protocol.name == value['speechProtocol'])
              .firstOrNull ??
          OxSpeechProtocol.automatic,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is OxAgentVoiceProfile &&
      providerId == other.providerId &&
      sttModel == other.sttModel &&
      ttsModel == other.ttsModel &&
      voice == other.voice &&
      localTranscription == other.localTranscription &&
      pauseMs == other.pauseMs &&
      waitSeconds == other.waitSeconds &&
      speechProtocol == other.speechProtocol;

  @override
  int get hashCode =>
      Object.hash(providerId, sttModel, ttsModel, voice, localTranscription, speechProtocol, pauseMs, waitSeconds);
}

/// 单个模型的能力配置（与具体模型 ID 绑定，而非粗粒度绑在 Provider 上）。
@immutable
class OxModelCapabilities {
  const OxModelCapabilities({
    this.supportsTools = true,
    this.supportsVision = false,
    this.supportsThinking = false,
    this.supportsLongContext = true,
    this.supportedThinkingLevels = const <String>[],
  });

  final bool supportsTools;
  final bool supportsVision;
  final bool supportsThinking;
  final bool supportsLongContext;

  /// 为该模型配置的思考档位（如 `['low', 'medium', 'high']`）。
  final List<String> supportedThinkingLevels;

  OxModelCapabilities copyWith({
    bool? supportsTools,
    bool? supportsVision,
    bool? supportsThinking,
    bool? supportsLongContext,
    List<String>? supportedThinkingLevels,
  }) {
    return OxModelCapabilities(
      supportsTools: supportsTools ?? this.supportsTools,
      supportsVision: supportsVision ?? this.supportsVision,
      supportsThinking: supportsThinking ?? this.supportsThinking,
      supportsLongContext: supportsLongContext ?? this.supportsLongContext,
      supportedThinkingLevels:
          supportedThinkingLevels ?? this.supportedThinkingLevels,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'supportsTools': supportsTools,
        'supportsVision': supportsVision,
        'supportsThinking': supportsThinking,
        'supportsLongContext': supportsLongContext,
        if (supportedThinkingLevels.isNotEmpty)
          'supportedThinkingLevels': supportedThinkingLevels,
      };

  factory OxModelCapabilities.fromJson(Map<String, dynamic> json) {
    final levels = json['supportedThinkingLevels'] is List
        ? (json['supportedThinkingLevels'] as List)
            .map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList()
        : const <String>[];
    return OxModelCapabilities(
      supportsTools: json['supportsTools'] != false,
      supportsVision: json['supportsVision'] == true,
      supportsThinking: json['supportsThinking'] == true,
      supportsLongContext: json['supportsLongContext'] != false,
      supportedThinkingLevels: levels,
    );
  }

  /// 按真实模型 ID 规则推断默认能力（用户可随时逐模型覆盖）。
  static OxModelCapabilities inferForModel(String modelId) {
    final m = modelId.trim().toLowerCase();
    if (m.isEmpty) return const OxModelCapabilities();

    final thinking = m.contains('reasoner') ||
        m.contains('r1') ||
        m.contains('thinking') ||
        m.contains('o3') ||
        m.contains('o4') ||
        m.contains('gpt-5') ||
        m.contains('gpt-6') ||
        m.contains('claude-sonnet-4') ||
        m.contains('claude-opus-4') ||
        m.contains('claude-sonnet-5') ||
        m.contains('claude-opus-5') ||
        m.contains('gemini-2.5') ||
        m.contains('gemini-3') ||
        m.contains('gemini-4') ||
        m.contains('qwen3') ||
        m.contains('glm-4.5') ||
        m.contains('glm-5') ||
        m.contains('k2');

    final vision = m.contains('vision') ||
        m.contains('vl') ||
        m.contains('4o') ||
        m.contains('gpt-5') ||
        m.contains('gpt-6') ||
        m.contains('claude-') ||
        m.contains('gemini-') ||
        m.contains('grok-3') ||
        m.contains('grok-4') ||
        m.contains('kimi');

    final tools = !m.contains('embed') && !m.contains('tts') && !m.contains('whisper');
    final longCtx = !m.contains('embed');

    List<String> inferredLevels = const <String>[];
    if (thinking) {
      if (m.contains('claude-')) {
        inferredLevels = const <String>['auto', 'none', 'low', 'medium', 'high', 'max'];
      } else if (m.contains('gemini-')) {
        inferredLevels = const <String>['auto', 'none', 'minimal', 'low', 'medium', 'high'];
      } else if (m.contains('gpt-') || m.contains('o3') || m.contains('o4')) {
        inferredLevels = const <String>['auto', 'none', 'low', 'medium', 'high', 'xhigh'];
      } else {
        inferredLevels = const <String>['auto', 'none', 'low', 'medium', 'high'];
      }
    } else {
      inferredLevels = const <String>['auto', 'none'];
    }

    return OxModelCapabilities(
      supportsTools: tools,
      supportsVision: vision,
      supportsThinking: thinking,
      supportsLongContext: longCtx,
      supportedThinkingLevels: inferredLevels,
    );
  }
}

/// 工具权限四档模式：只读 / 工作区内完全 / 完全 / 自定义。
enum OxToolPermissionMode {
  readOnly,
  workspaceFull,
  full,
  custom,
}

/// 用户自定义命名的工具权限档案（由用户自主勾选并命名）。
@immutable
class OxCustomPermissionProfile {
  const OxCustomPermissionProfile({
    required this.id,
    required this.name,
    required this.allowedPermissions,
  });

  final String id;
  final String name;

  /// 已勾选的权限键集合，如 `fs_read`, `fs_write_workspace`, `fs_write_all`, `net_access`, `exec_cmd`, `memory_write`, `apps_control`。
  final List<String> allowedPermissions;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'allowedPermissions': allowedPermissions,
      };

  factory OxCustomPermissionProfile.fromJson(Map<String, dynamic> json) {
    return OxCustomPermissionProfile(
      id: json['id']?.toString() ?? 'perm_${DateTime.now().millisecondsSinceEpoch}',
      name: json['name']?.toString() ?? '',
      allowedPermissions: json['allowedPermissions'] is List
          ? (json['allowedPermissions'] as List).map((e) => e.toString()).toList()
          : const <String>[],
    );
  }
}

/// 提示词模块匹配的运行环境。
enum OxPromptEnvironment {
  any('所有环境'),
  windows('Windows'),
  linux('Linux'),
  android('Android');

  const OxPromptEnvironment(this.label);

  final String label;

  static OxPromptEnvironment? parse(Object? value) =>
      values.where((environment) => environment.name == value).firstOrNull;
}

class OxPromptModule {
  const OxPromptModule({
    required this.id,
    required this.title,
    required this.category,
    required this.content,
    this.description = '',
    this.enabled = true,
    this.builtIn = false,
    this.tokenBudget = 0,
    this.environment = OxPromptEnvironment.any,
    this.writingStyle,
    this.agentIds,
    this.dictionary = '',
    this.styleLevel = OxStyleLevel.off,
  });

  final String id;
  final String title;
  final String category;
  final String content;
  final String description;
  final bool enabled;
  final bool builtIn;
  final int tokenBudget;
  final OxPromptEnvironment environment;
  final OxWritingStyle? writingStyle;
  final OxStyleLevel styleLevel;
  final List<String>? agentIds;
  final String dictionary;

  // null 包括以后新增的 Agent，空列表用于暂未指定任何人。
  bool appliesTo(String id) => agentIds?.contains(id) ?? true;

  static const _oxMdId = 'mod_ox_md';
  static const _legacyPersonaText =
      '你是 {{assistant_name}}，运行在本地优先客户端中的 AI Agent，回答清晰、准确、诚实且直接。';
  static const _oxMdContent = '使用 OX.md 查找环境说明，按当前请求提供的工具与参数执行。';
  static const _previousOxMdReference = '按 OX.md 中列出的工具和权限处理应用操作。';
  static const _priorMemoryContent =
      '本机记忆按四层管理：L0（当轮即时上下文）、L1（会话短期摘要）、L2（跨会话长期事实记忆）、L3（用户固化偏好与规则）。仅在信息长期有效时写入 L2/L3，并及时纠正过期条目。';
  static const _memoryContent =
      'L0 是会话原文，L1 是可回溯的会话摘要。用户请你记住一件事时，检索已有记录后按意图选择层级。'
      'L2 保存跨会话事实、偏好或有期限的事项，L3 保存需长期遵循的核心规则。写清对象、内容和适用范围，核对写入回执。'
      '详细操作见 ox-memory.md。';
  static const _previousOxMdContent =
      '可通过内置桌面工具读取与更新应用桌面卡片（日历日程、倒数日、待办清单、随手便笺）。操作前核对条目 ID，避免覆盖用户未提及的数据。';

  bool get isOxMd => builtIn && id == _oxMdId;
  bool get canReorder => !builtIn && writingStyle == null;
  bool get isLegacyDefaultPersona =>
      builtIn && id == 'mod_persona' && content == _legacyPersonaText;

  factory OxPromptModule.persona({
    required String title,
    required String content,
    int tokenBudget = 0,
  }) {
    return OxPromptModule(
      id: 'mod_persona_${DateTime.now().microsecondsSinceEpoch}',
      title: title,
      category: '人设',
      content: content,
      tokenBudget: tokenBudget,
    );
  }

  OxPromptModule copyWith({
    String? title,
    String? category,
    String? content,
    String? description,
    bool? enabled,
    int? tokenBudget,
    OxPromptEnvironment? environment,
    List<String>? agentIds,
    bool allAgents = false,
    String? dictionary,
  }) {
    return OxPromptModule(
      id: id,
      title: title ?? this.title,
      category: category ?? this.category,
      content: content ?? this.content,
      description: description ?? this.description,
      enabled: enabled ?? this.enabled,
      builtIn: builtIn,
      writingStyle: writingStyle,
      styleLevel: styleLevel,
      tokenBudget: tokenBudget ?? this.tokenBudget,
      environment: environment ?? this.environment,
      agentIds: allAgents ? null : agentIds == null
          ? this.agentIds : List<String>.unmodifiable(agentIds.toSet()),
      dictionary: dictionary ?? this.dictionary,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'title': title,
        'category': category,
        'content': content,
        if (description.isNotEmpty) 'description': description,
        'enabled': enabled,
        'builtIn': builtIn,
        if (agentIds != null) 'agentIds': agentIds,
        if (dictionary.isNotEmpty) 'dictionary': dictionary,
        if (tokenBudget > 0) 'tokenBudget': tokenBudget,
        if (environment != OxPromptEnvironment.any) 'environment': environment.name,
        if (writingStyle != null) ...{
          'writingStyle': writingStyle!.key,
          'styleLevel': styleLevel.name,
        },
      };

  factory OxPromptModule.fromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString() ?? 'mod_${DateTime.now().millisecondsSinceEpoch}';
    final builtIn = json['builtIn'] == true;
    final content = json['content']?.toString() ?? '';
    return OxPromptModule(
      id: id,
      title: json['title']?.toString() ?? '未命名片段',
      category: json['category']?.toString() ?? '自定义',
      content: switch (id) {
        _oxMdId when builtIn &&
            (content == _previousOxMdContent || content == _previousOxMdReference) => _oxMdContent,
        'mod_memory' when builtIn && content == _priorMemoryContent => _memoryContent,
        _ => content,
      },
      description: json['description']?.toString() ?? '',
      enabled: json['enabled'] != false,
      agentIds: switch (json['agentIds']) {
        null => null,
        List ids => List<String>.unmodifiable(ids.whereType<String>().toSet()),
        _ => const <String>[],
      },
      dictionary: json['dictionary'] is String ? json['dictionary'] as String : '',
      builtIn: builtIn,
      environment: OxPromptEnvironment.parse(json['environment']) ??
          OxPromptEnvironment.any,
      writingStyle: OxWritingStyle.values
          .where((style) => style.key == json['writingStyle'])
          .firstOrNull,
      styleLevel: OxStyleLevel.values
          .where((level) => level.name == json['styleLevel'])
          .firstOrNull ?? OxStyleLevel.off,
      tokenBudget: switch (json['tokenBudget']) {
        int value when value > 0 => value,
        _ => 0,
      },
    );
  }

  static Map<OxWritingStyle, OxStyleLevel> writingLevels(
    Iterable<OxPromptModule> modules,
  ) => {
    for (final module in modules)
      if (module.writingStyle != null)
        module.writingStyle!: module.enabled
            ? module.styleLevel
            : OxStyleLevel.off,
  };

  static Map<OxWritingStyle, String> writingTexts(
    Iterable<OxPromptModule> modules,
  ) => {
    for (final module in modules)
      if (module.writingStyle case final style?)
        if (module.content.trim().isNotEmpty) style: module.content.trim(),
  };

  static List<OxPromptModule> withWritingLevels(
    List<OxPromptModule> source,
    Map<OxWritingStyle, OxStyleLevel?> changes, {
    Map<OxWritingStyle, String?> texts = const {},
    Map<OxWritingStyle, List<String>?> scopes = const {},
  }) {
    final modules = List.of(source);
    for (final style in {...changes.keys, ...texts.keys, ...scopes.keys}) {
      final old = modules
          .where((entry) => entry.writingStyle == style)
          .firstOrNull;
      modules.removeWhere((entry) => entry.writingStyle == style);
      final level = changes.containsKey(style) ? changes[style] : old?.styleLevel;
      if (level == null) continue;
      final stem = 'ox_style_${style.key}';
      var id = old?.id ?? stem;
      var suffix = 1;
      while (modules.any((entry) => entry.id == id)) {
        id = '${stem}_${++suffix}';
      }
      modules.add(
        OxPromptModule(
          id: id,
          title: style.label,
          category: '写作风格',
          content: texts.containsKey(style)
              ? texts[style]?.trim() ?? ''
              : old?.content ?? '',
          enabled: level != OxStyleLevel.off,
          writingStyle: style,
          agentIds: scopes.containsKey(style) ? scopes[style] : old?.agentIds,
          styleLevel: level,
        ),
      );
    }
    return modules;
  }

  static const casualChat = OxPromptModule(
    id: 'mod_casual_chat',
    title: '日常聊天',
    category: '表达',
    content: '顺着对方刚说的细节聊，用自己的口吻。轻松时偶尔接一个贴切的梗，也可以改成自己的说法。'
        '对方没接就让它过去。认真说事、倾诉或争执时，直接回应对方在意的事。'
        '玩笑的亲昵程度随彼此的关系调整。',
    enabled: false,
    builtIn: true,
  );

  static const runtimeModules = <OxPromptModule>[
    OxPromptModule(
      id: 'mod_runtime_windows',
      title: 'Windows · PowerShell 7',
      category: '运行环境',
      content: '在 Windows 主机上使用 PowerShell 7（pwsh）。用 Get-Command pwsh 与 '
          r'$PSVersionTable.PSVersion 确认版本。缺少 pwsh 时，使用 WinGet 安装 Microsoft.PowerShell，'
          '或使用 Microsoft 提供的对应架构安装包。后续命令使用 PowerShell 语法。'
          r'用 $env:NAME 读写环境变量，用 Join-Path 组合路径，用 -LiteralPath 处理含空格或通配符的路径。'
          '用 UTF-8 交换文本，核对原生程序的退出码。WSL 中的命令按 Linux 环境编写。',
      builtIn: true,
      environment: OxPromptEnvironment.windows,
    ),
    OxPromptModule(
      id: 'mod_runtime_linux',
      title: 'Linux · Shell',
      category: '运行环境',
      content: '在 Linux 主机上按实际 shell 编写命令。需要 Bash 特性时显式使用 bash。'
          '用 /etc/os-release 确认发行版，按发行版选择软件包和安装方式。'
          '保护带空格的路径，使用 UTF-8 处理文本。桌面操作先识别 Wayland 或 X11，'
          '优先使用当前桌面会话提供的控件和运行接口。',
      builtIn: true,
      environment: OxPromptEnvironment.linux,
    ),
  ];

  static List<OxPromptModule> defaultModules() => const <OxPromptModule>[
        OxPromptModule(
          id: 'mod_tools',
          title: '工具调用规范',
          category: '工具',
          content: '调用本地工具前先确认最小必要参数与权限范围；写入或执行高风险命令时必须尊重用户授权策略并如实报告结果。',
          enabled: true,
          builtIn: true,
        ),
        OxPromptModule(
          id: 'mod_memory',
          title: '记忆系统协议（L0–L3）',
          category: '记忆',
          content: _memoryContent,
          enabled: true,
          builtIn: true,
        ),
        OxPromptModule(
          id: _oxMdId,
          title: '应用操控协议（OX.md）',
          category: '应用',
          content: _oxMdContent,
          enabled: true,
          builtIn: true,
        ),
        ...runtimeModules,
        casualChat,
      ];
}

/// 终端自定义快捷键条目。
@immutable
class OxTerminalShortcutItem {
  const OxTerminalShortcutItem({
    required this.id,
    required this.label,
    required this.sequence,
    this.primary = true,
    this.enabled = true,
  });

  final String id;
  final String label;

  /// 发送到终端的控制序列或特殊动作标识（`__CTRL__`、`__PASTE__`、`__SECRET__`）。
  final String sequence;

  /// true 表示默认折叠态即展示在前 5 个常用键中；false 表示展开后展示。
  final bool primary;
  final bool enabled;

  OxTerminalShortcutItem copyWith({
    String? label,
    String? sequence,
    bool? primary,
    bool? enabled,
  }) {
    return OxTerminalShortcutItem(
      id: id,
      label: label ?? this.label,
      sequence: sequence ?? this.sequence,
      primary: primary ?? this.primary,
      enabled: enabled ?? this.enabled,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'label': label,
        'sequence': sequence,
        'primary': primary,
        'enabled': enabled,
      };

  factory OxTerminalShortcutItem.fromJson(Map<String, dynamic> json) {
    return OxTerminalShortcutItem(
      id: json['id']?.toString() ?? 'key_${DateTime.now().millisecondsSinceEpoch}',
      label: json['label']?.toString() ?? '',
      sequence: json['sequence']?.toString() ?? '',
      primary: json['primary'] != false,
      enabled: json['enabled'] != false,
    );
  }

  /// 默认 5 个常驻主栏键（ESC / Ctrl / Tab / 粘贴 / 密码）+ 6 个展开扩展键（↑ ↓ ← → Ctrl+C Ctrl+L）。
  static List<OxTerminalShortcutItem> defaults() => const <OxTerminalShortcutItem>[
        OxTerminalShortcutItem(id: 'esc', label: 'ESC', sequence: '\x1b', primary: true),
        OxTerminalShortcutItem(id: 'ctrl', label: 'Ctrl', sequence: '__CTRL__', primary: true),
        OxTerminalShortcutItem(id: 'tab', label: 'Tab', sequence: '\t', primary: true),
        OxTerminalShortcutItem(id: 'paste', label: '粘贴', sequence: '__PASTE__', primary: true),
        OxTerminalShortcutItem(id: 'secret', label: '密码', sequence: '__SECRET__', primary: true),
        OxTerminalShortcutItem(id: 'up', label: '↑', sequence: '\x1b[A', primary: false),
        OxTerminalShortcutItem(id: 'down', label: '↓', sequence: '\x1b[B', primary: false),
        OxTerminalShortcutItem(id: 'left', label: '←', sequence: '\x1b[D', primary: false),
        OxTerminalShortcutItem(id: 'right', label: '→', sequence: '\x1b[C', primary: false),
        OxTerminalShortcutItem(id: 'ctrl_c', label: 'Ctrl+C', sequence: '\x03', primary: false),
        OxTerminalShortcutItem(id: 'ctrl_l', label: 'Ctrl+L', sequence: '\x0c', primary: false),
      ];
}

/// 凭据保险箱中用户手动添加的自定义凭据记录。
@immutable
class OxCustomVaultEntry {
  const OxCustomVaultEntry({
    required this.id,
    required this.name,
    required this.scope,
    required this.secret,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String scope;
  final String secret;
  final String updatedAt;

  OxCustomVaultEntry withSecret(String value) => OxCustomVaultEntry(
    id: id,
    name: name,
    scope: scope,
    secret: value,
    updatedAt: updatedAt,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'scope': scope,
        'secret': secret,
        'updatedAt': updatedAt,
      };

  factory OxCustomVaultEntry.fromJson(Map<String, dynamic> json) {
    return OxCustomVaultEntry(
      id: json['id']?.toString() ?? 'vault_${DateTime.now().millisecondsSinceEpoch}',
      name: json['name']?.toString() ?? '未命名凭据',
      scope: json['scope']?.toString() ?? '通用令牌',
      secret: json['secret']?.toString() ?? '',
      updatedAt: json['updatedAt']?.toString() ?? '',
    );
  }
}
