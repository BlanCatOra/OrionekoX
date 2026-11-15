import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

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

@immutable
class OxProviderConfig {
  const OxProviderConfig({
    required this.id,
    required this.name,
    required this.endpoint,
    required this.models,
    required this.selectedModel,
    this.apiKey = '',
    this.supportsTools = true,
    this.supportsVision = true,
    this.supportsThinking = false,
    this.supportsLongContext = true,
    this.isCustom = false,
    this.thinkingLevel = 'medium',
    this.timeoutSec = 30,
    this.maxRetries = 2,
  });

  final String id;
  final String name;
  final String endpoint;
  final List<String> models;
  final String selectedModel;
  final String apiKey;
  final bool supportsTools;
  final bool supportsVision;
  final bool supportsThinking;
  final bool supportsLongContext;
  final bool isCustom;
  final String thinkingLevel;
  final int timeoutSec;
  final int maxRetries;

  bool get isLocalEndpoint {
    final lower = endpoint.trim().toLowerCase();
    return isCustom ||
        lower.startsWith('http://127.0.0.1') ||
        lower.startsWith('http://localhost') ||
        lower.startsWith('http://10.') ||
        lower.startsWith('http://192.168.');
  }

  bool get isConfigured {
    if (endpoint.trim().isEmpty || selectedModel.trim().isEmpty) return false;
    if (isLocalEndpoint) return true;
    return apiKey.trim().isNotEmpty;
  }

  OxProviderConfig copyWith({
    String? name,
    String? endpoint,
    List<String>? models,
    String? selectedModel,
    String? apiKey,
    bool? supportsTools,
    bool? supportsVision,
    bool? supportsThinking,
    bool? supportsLongContext,
    bool? isCustom,
    String? thinkingLevel,
    int? timeoutSec,
    int? maxRetries,
  }) {
    return OxProviderConfig(
      id: id,
      name: name ?? this.name,
      endpoint: endpoint ?? this.endpoint,
      models: models ?? this.models,
      selectedModel: selectedModel ?? this.selectedModel,
      apiKey: apiKey ?? this.apiKey,
      supportsTools: supportsTools ?? this.supportsTools,
      supportsVision: supportsVision ?? this.supportsVision,
      supportsThinking: supportsThinking ?? this.supportsThinking,
      supportsLongContext: supportsLongContext ?? this.supportsLongContext,
      isCustom: isCustom ?? this.isCustom,
      thinkingLevel: thinkingLevel ?? this.thinkingLevel,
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
        'apiKey': apiKey,
        'supportsTools': supportsTools,
        'supportsVision': supportsVision,
        'supportsThinking': supportsThinking,
        'supportsLongContext': supportsLongContext,
        'isCustom': isCustom,
        'thinkingLevel': thinkingLevel,
        'timeoutSec': timeoutSec,
        'maxRetries': maxRetries,
      };

  factory OxProviderConfig.fromJson(Map<String, dynamic> json) {
    final models = (json['models'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList() ??
        const <String>[];
    final selected = json['selectedModel'] as String? ?? '';
    return OxProviderConfig(
      id: json['id'] as String? ?? 'provider_custom',
      name: json['name'] as String? ?? '自定义服务商',
      endpoint: json['endpoint'] as String? ?? '',
      models: models,
      selectedModel: selected.isNotEmpty
          ? selected
          : (models.isNotEmpty ? models.first : ''),
      apiKey: json['apiKey'] as String? ?? '',
      supportsTools: json['supportsTools'] as bool? ?? true,
      supportsVision: json['supportsVision'] as bool? ?? false,
      supportsThinking: json['supportsThinking'] as bool? ?? false,
      supportsLongContext: json['supportsLongContext'] as bool? ?? false,
      isCustom: json['isCustom'] as bool? ?? false,
      thinkingLevel: json['thinkingLevel'] as String? ?? 'medium',
      timeoutSec: (json['timeoutSec'] as num?)?.toInt() ?? 30,
      maxRetries: (json['maxRetries'] as num?)?.toInt() ?? 2,
    );
  }
}

@immutable
class OxAgentSummary {
  const OxAgentSummary({
    required this.id,
    required this.name,
    this.providerId = '',
    this.model = '',
    this.systemPrompt = '',
    this.pinned = false,
    this.builtIn = false,
    this.archived = false,
  });

  final String id;
  final String name;
  final String providerId;
  final String model;
  final String systemPrompt;
  final bool pinned;
  final bool builtIn;
  final bool archived;

  OxAgentSummary copyWith({
    String? name,
    String? providerId,
    String? model,
    String? systemPrompt,
    bool? pinned,
    bool? builtIn,
    bool? archived,
  }) {
    return OxAgentSummary(
      id: id,
      name: name ?? this.name,
      providerId: providerId ?? this.providerId,
      model: model ?? this.model,
      systemPrompt: systemPrompt ?? this.systemPrompt,
      pinned: pinned ?? this.pinned,
      builtIn: builtIn ?? this.builtIn,
      archived: archived ?? this.archived,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'providerId': providerId,
        'model': model,
        'systemPrompt': systemPrompt,
        'pinned': pinned,
        'builtIn': builtIn,
        'archived': archived,
      };

  factory OxAgentSummary.fromJson(Map<String, dynamic> json) {
    return OxAgentSummary(
      id: json['id'] as String? ?? 'ox',
      name: json['name'] as String? ?? 'Ox 助手',
      providerId: json['providerId'] as String? ?? '',
      model: json['model'] as String? ?? '',
      systemPrompt: json['systemPrompt'] as String? ?? '',
      pinned: json['pinned'] as bool? ?? false,
      builtIn: json['builtIn'] as bool? ?? false,
      archived: json['archived'] as bool? ?? false,
    );
  }
}

class OxAppProviders extends ChangeNotifier {
  OxAppProviders({
    OxThemeVariant initialTheme = OxThemeVariant.obsidianGlass,
    this.persistence,
  }) : themeController = OxThemeController(initialTheme) {
    themeController.addListener(_handleThemeChanged);
    _seedDefaultsIfEmpty();
  }

  final OxThemeController themeController;
  final OxPersistenceService? persistence;

  String _currentAgentId = 'ox';
  String _currentSessionId = 's_main';
  String _defaultStartupRoot = 'chat';
  String _activeProviderId = 'openai_compatible';
  OxConnectionSummary _connections = const OxConnectionSummary();
  OxMotionConfig _motion = const OxMotionConfig();
  double _fontScale = 1.0;
  bool _highContrast = false;
  double _backgroundIntensity = 1.0;
  String _terminalDraft = '';

  final List<OxProviderConfig> _providers = <OxProviderConfig>[];
  final List<OxAgentSummary> _agents = <OxAgentSummary>[];

  String get currentAgentId => _currentAgentId;
  String get currentSessionId => _currentSessionId;
  String get defaultStartupRoot => _defaultStartupRoot;
  String get activeProviderId => _activeProviderId;
  OxConnectionSummary get connections => _connections;
  OxMotionConfig get motion => _motion;
  double get fontScale => _fontScale;
  bool get highContrast => _highContrast;
  double get backgroundIntensity => _backgroundIntensity;
  String get terminalDraft => _terminalDraft;

  List<OxProviderConfig> get providers =>
      List<OxProviderConfig>.unmodifiable(_providers);
  List<OxAgentSummary> get agents =>
      List<OxAgentSummary>.unmodifiable(_agents.where((a) => !a.archived));

  OxProviderConfig? get activeProvider {
    if (_providers.isEmpty) return null;
    return _providers.firstWhere(
      (p) => p.id == _activeProviderId,
      orElse: () => _providers.first,
    );
  }

  OxAgentSummary get currentAgent => resolveAgent(_currentAgentId);

  OxAgentSummary resolveAgent(String agentId) {
    if (_agents.isEmpty) {
      return const OxAgentSummary(id: 'ox', name: 'Ox 助手', builtIn: true);
    }
    return _agents.firstWhere(
      (a) => a.id == agentId && !a.archived,
      orElse: () => _agents.firstWhere(
        (a) => !a.archived,
        orElse: () => _agents.first,
      ),
    );
  }

  OxProviderConfig? resolveProviderForAgent(OxAgentSummary agent) {
    if (_providers.isEmpty) return null;
    if (agent.providerId.isNotEmpty) {
      final matched = _providers.where((p) => p.id == agent.providerId);
      if (matched.isNotEmpty) return matched.first;
    }
    return activeProvider;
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

  void _seedDefaultsIfEmpty() {
    if (_providers.isEmpty) {
      _providers.addAll(const <OxProviderConfig>[
        OxProviderConfig(
          id: 'openai_compatible',
          name: 'OpenAI 兼容接口',
          endpoint: 'https://api.openai.com/v1',
          models: <String>['gpt-4.1', 'o4-mini'],
          selectedModel: 'gpt-4.1',
          supportsTools: true,
          supportsVision: true,
          supportsThinking: true,
          supportsLongContext: true,
        ),
        OxProviderConfig(
          id: 'anthropic',
          name: 'Anthropic Claude',
          endpoint: 'https://api.anthropic.com/v1',
          models: <String>['claude-3-7-sonnet', 'claude-3-5-haiku'],
          selectedModel: 'claude-3-7-sonnet',
          supportsTools: true,
          supportsVision: true,
          supportsThinking: true,
          supportsLongContext: true,
        ),
        OxProviderConfig(
          id: 'ollama_local',
          name: '本地 Ollama',
          endpoint: 'http://127.0.0.1:11434/v1',
          models: <String>['qwen2.5-coder:14b'],
          selectedModel: 'qwen2.5-coder:14b',
          supportsTools: true,
          supportsVision: false,
          supportsThinking: false,
          supportsLongContext: false,
          isCustom: true,
        ),
      ]);
    }
    if (_agents.isEmpty) {
      _agents.addAll(const <OxAgentSummary>[
        OxAgentSummary(
          id: 'ox',
          name: 'Ox 助手',
          systemPrompt: '你是 OrionekoX 本地优先的智能助手，回答清晰、诚实、直接。',
          pinned: true,
          builtIn: true,
        ),
        OxAgentSummary(
          id: 'architect',
          name: '架构审校',
          systemPrompt: '专注于系统设计、代码核对与边界条件审查，输出结论简明结构化。',
          builtIn: true,
        ),
        OxAgentSummary(
          id: 'researcher',
          name: '资料整理',
          systemPrompt: '协助梳理文档要点、待办事项与上下文线索。',
          builtIn: true,
        ),
      ]);
    }
  }

  void _handleThemeChanged() {
    persistNow();
    notifyListeners();
  }

  void restoreFromDisk() {
    final data = persistence?.loadSync();
    if (data == null || data.isEmpty) return;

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
          .toList();
      if (loaded.isNotEmpty) {
        _agents
          ..clear()
          ..addAll(loaded);
      }
    }
    if (data['agentId'] is String) {
      _currentAgentId = data['agentId'] as String;
    }
    if (data['sessionId'] is String) {
      _currentSessionId = data['sessionId'] as String;
    }
    if (data['fontScale'] is num) {
      _fontScale = (data['fontScale'] as num).toDouble().clamp(0.85, 1.35);
    }
    if (data['highContrast'] is bool) {
      _highContrast = data['highContrast'] as bool;
    }
    if (data['backgroundIntensity'] is num) {
      _backgroundIntensity =
          (data['backgroundIntensity'] as num).toDouble().clamp(0.0, 1.0);
    }
    if (data['terminalDraft'] is String) {
      _terminalDraft = data['terminalDraft'] as String;
    }
    notifyListeners();
  }

  void persistNow() {
    final existing = persistence?.loadSync() ?? <String, dynamic>{};
    existing.addAll(<String, dynamic>{
      'theme': themeController.value.name,
      'defaultStartupRoot': _defaultStartupRoot,
      'activeProviderId': _activeProviderId,
      'providers': _providers.map((p) => p.toJson()).toList(),
      'agents': _agents.map((a) => a.toJson()).toList(),
      'agentId': _currentAgentId,
      'sessionId': _currentSessionId,
      'fontScale': _fontScale,
      'highContrast': _highContrast,
      'backgroundIntensity': _backgroundIntensity,
      'terminalDraft': _terminalDraft,
    });
    persistence?.saveSync(existing);
  }

  void setDefaultStartupRoot(String rootKey) {
    if (_defaultStartupRoot == rootKey) return;
    _defaultStartupRoot = rootKey;
    persistNow();
    notifyListeners();
  }

  void setActiveProvider(String providerId) {
    if (_activeProviderId == providerId) return;
    _activeProviderId = providerId;
    persistNow();
    notifyListeners();
  }

  void upsertProvider(OxProviderConfig config) {
    final idx = _providers.indexWhere((p) => p.id == config.id);
    if (idx >= 0) {
      _providers[idx] = config;
    } else {
      _providers.add(config);
    }
    _activeProviderId = config.id;
    persistNow();
    notifyListeners();
  }

  void removeProvider(String providerId) {
    if (_providers.length <= 1) return;
    _providers.removeWhere((p) => p.id == providerId);
    if (_activeProviderId == providerId) {
      _activeProviderId = _providers.first.id;
    }
    persistNow();
    notifyListeners();
  }

  void upsertAgent(OxAgentSummary agent) {
    final idx = _agents.indexWhere((a) => a.id == agent.id);
    if (idx >= 0) {
      _agents[idx] = agent;
    } else {
      _agents.add(agent);
    }
    persistNow();
    notifyListeners();
  }

  void setAgent(String id) {
    if (_currentAgentId == id) return;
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

  void updateMotion(OxMotionConfig next) {
    _motion = next;
    notifyListeners();
  }

  void updateFontScale(double scale) {
    final clamped = scale.clamp(0.85, 1.35);
    if ((_fontScale - clamped).abs() < 0.005) return;
    _fontScale = clamped;
    persistNow();
    notifyListeners();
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

  void updateTerminalDraft(String draft) {
    _terminalDraft = draft;
    persistNow();
  }

  @override
  void dispose() {
    themeController.removeListener(_handleThemeChanged);
    themeController.dispose();
    super.dispose();
  }
}
