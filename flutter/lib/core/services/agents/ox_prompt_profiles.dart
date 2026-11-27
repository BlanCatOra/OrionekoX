import 'dart:convert';

const oxProfileBlockNames = <String, String>{
  'system': '系统',
  'persona': '人设',
  'world': '前置世界信息',
  'memory_core': '常驻记忆',
  'memory_top': '召回摘要',
  'tools': '工具说明',
  'examples': '示例',
  'style': '写作风格',
  'guard': '行为规则',
  'post_world': '后置世界信息',
  'user': '本轮输入',
};
const oxProfilePositions = ['before_system', 'after_system', 'before_user'];
const oxProfileRoles = ['auto', 'system', 'developer', 'user', 'assistant'];
const oxProfileSources = ['chat', 'workflow', 'voice', 'tool'];
const oxProfileMatchLabels = {
  'exact': '匹配规则',
  'provider_default': '服务商默认',
  'global_default': 'Agent 后备',
};

String _string(Map data, String key, [String fallback = '']) {
  final value = data[key];
  if (value == null) return fallback;
  if (value is! String) throw FormatException('$key 需要文本');
  return value;
}

int _integer(Map data, String key, int fallback) {
  final value = data[key];
  if (value == null) return fallback;
  if (value is! int) throw FormatException('$key 需要整数');
  return value;
}

bool _boolean(Map data, String key, bool fallback) {
  final value = data[key];
  if (value == null) return fallback;
  if (value is! bool) throw FormatException('$key 需要布尔值');
  return value;
}

List<Map<String, dynamic>> _objects(Object? raw, String label) {
  if (raw is! List || raw.any((e) => e is! Map<String, dynamic>)) {
    throw FormatException('$label 需要对象列表');
  }
  return raw.cast<Map<String, dynamic>>();
}

class OxProfileBlock {
  const OxProfileBlock({
    required this.key,
    required this.content,
    this.enabled = true,
    this.budget = 0,
    this.role = 'auto',
    this.position = '',
  });
  final String key;
  final String content;
  final bool enabled;
  final int budget;
  final String role;
  final String position;

  factory OxProfileBlock.fromJson(Map<String, dynamic> json) {
    final key = _string(json, 'key');
    final role = _string(json, 'role', 'auto');
    final position = _string(json, 'position');
    final budget = _integer(json, 'token_budget', 0);
    if (!oxProfileBlockNames.containsKey(key)) {
      throw FormatException('未知的提示词块 $key');
    }
    if (!oxProfileRoles.contains(role) ||
        (position.isNotEmpty && !oxProfilePositions.contains(position))) {
      throw FormatException('提示词块 $key 的角色或位置无效');
    }
    if (budget < 0) throw FormatException('提示词块 $key 的预算不能为负数');
    return OxProfileBlock(
      key: key,
      content: _string(json, 'content'),
      enabled: _boolean(json, 'enabled', true),
      budget: budget,
      role: role,
      position: position,
    );
  }

  Map<String, dynamic> toJson() => {
    'key': key,
    'content': content,
    'enabled': enabled,
    'token_budget': budget,
    if (role != 'auto') 'role': role,
    if (position.isNotEmpty) 'position': position,
  };
}

class OxPromptProfile {
  const OxPromptProfile({
    required this.id,
    required this.name,
    this.version = 1,
    this.blocks = const [],
    this.params = const {},
    this.memoryBinding = '',
    this.toolBinding = '',
    this.guardBinding = '',
    this.position = 'after_system',
    this.plugins = const [],
    this.contextBudget = 0,
    this.endpointMode = 'native',
  });
  final String id;
  final String name;
  final int version;
  final List<OxProfileBlock> blocks;
  final Map<String, String> params;
  final String memoryBinding;
  final String toolBinding;
  final String guardBinding;
  final String position;
  final List<String> plugins;
  final int contextBudget;
  final String endpointMode;

  factory OxPromptProfile.fromJson(Map<String, dynamic> json) {
    if (_integer(json, 'format_version', 1) != 1) {
      throw const FormatException('提示词配置的格式版本暂不支持');
    }
    final id = _string(json, 'id').trim(), name = _string(json, 'name').trim();
    if (id.isEmpty || name.isEmpty) {
      throw const FormatException('提示词配置需要 ID 和名称');
    }
    final version = _integer(json, 'version', 1),
        budget = _integer(json, 'context_budget', 0);
    final mode = _string(json, 'endpoint_mode', 'native');
    if (!const ['native', 'system_only', 'user_only'].contains(mode)) {
      throw const FormatException('不支持的端点指令角色');
    }
    final position = _string(json, 'injection_position', 'after_system');
    if (version < 1 || budget < 0 || !oxProfilePositions.contains(position)) {
      throw const FormatException('请检查配置版本、预算和注入位置');
    }
    final blocks = <String, OxProfileBlock>{};
    for (final data in _objects(json['blocks'] ?? [], 'blocks')) {
      final block = OxProfileBlock.fromJson(data);
      if (blocks.containsKey(block.key)) {
        throw FormatException('重复的提示词块 ${block.key}');
      }
      blocks[block.key] = block;
    }
    final params = json['params'] ?? <String, String>{};
    final plugins = json['plugins'] ?? <String>[];
    if (params is! Map ||
        params.keys.any((k) => k is! String) ||
        params.values.any((v) => v is! String) ||
        plugins is! List ||
        plugins.any((v) => v is! String)) {
      throw const FormatException('params 需要文本键值，plugins 需要文本列表');
    }
    final sortedKeys = params.keys.cast<String>().toList()..sort();
    return OxPromptProfile(
      id: id,
      name: name,
      version: version,
      contextBudget: budget,
      endpointMode: mode,
      position: position,
      blocks: List.unmodifiable([
        for (final key in oxProfileBlockNames.keys) ?blocks[key],
      ]),
      params: Map.unmodifiable({
        for (final key in sortedKeys) key: params[key] as String,
      }),
      plugins: List.unmodifiable(plugins.cast<String>()),
      memoryBinding: _string(json, 'memory_binding'),
      toolBinding: _string(json, 'tool_binding'),
      guardBinding: _string(json, 'guard_binding'),
    );
  }

  OxPromptProfile duplicate({required String id, required String name}) =>
      OxPromptProfile(
        id: id,
        name: name,
        version: version,
        blocks: List.unmodifiable(blocks),
        params: Map.unmodifiable(params),
        memoryBinding: memoryBinding,
        toolBinding: toolBinding,
        guardBinding: guardBinding,
        position: position,
        plugins: List.unmodifiable(plugins),
        contextBudget: contextBudget,
        endpointMode: endpointMode,
      );

  Map<String, dynamic> toJson() => {
    'format_version': 1,
    'id': id,
    'name': name,
    'version': version,
    'blocks': [for (final block in blocks) block.toJson()],
    'params': params,
    'memory_binding': memoryBinding,
    'tool_binding': toolBinding,
    'guard_binding': guardBinding,
    'injection_position': position,
    'plugins': plugins,
    if (contextBudget > 0) 'context_budget': contextBudget,
    if (endpointMode != 'native') 'endpoint_mode': endpointMode,
  };
}

typedef OxProfileContext = ({
  String provider,
  String model,
  String reasoning,
  String source,
});
typedef OxProfileMatch = ({OxPromptProfile profile, String level});
typedef OxProfileSelection = ({OxProfileMatch match, OxProfileRule rule});

class OxProfileRule {
  const OxProfileRule({
    required this.profileId,
    this.provider = '',
    this.model = '',
    this.reasoning = '',
    this.source = '',
    this.priority = 100,
    this.providerDefault = false,
  });
  final String profileId;
  final String provider;
  final String model;
  final String reasoning;
  final String source;
  final int priority;
  final bool providerDefault;
  static bool _any(String value) => value.isEmpty || value == '*';
  static bool _matches(String pattern, String value) =>
      _any(pattern) || pattern.toLowerCase() == value.toLowerCase();
  bool get globalDefault =>
      _any(provider) && _any(model) && _any(reasoning) && _any(source);

  bool matches(OxProfileContext context) {
    if (!_matches(provider, context.provider) ||
        !_matches(reasoning, context.reasoning) ||
        !_matches(source, context.source)) {
      return false;
    }
    if (_any(model)) return true;
    final pattern = model.trim().toLowerCase();
    final value = context.model.trim().toLowerCase();
    final pieces = pattern.split('*');
    if (pieces.length == 1) return value == pattern;
    if (!value.startsWith(pieces.first) || !value.endsWith(pieces.last)) {
      return false;
    }
    var offset = pieces.first.length;
    final end = value.length - pieces.last.length;
    for (final piece in pieces.skip(1).take(pieces.length - 2)) {
      if (piece.isEmpty) continue;
      final index = value.indexOf(piece, offset);
      if (index < 0) return false;
      offset = index + piece.length;
    }
    return offset <= end;
  }

  factory OxProfileRule.fromJson(Map<String, dynamic> json) {
    final id = _string(json, 'profile_id').trim();
    if (id.isEmpty) throw const FormatException('匹配规则缺少 profile_id');
    return OxProfileRule(
      profileId: id,
      provider: _string(json, 'provider').trim(),
      model: _string(json, 'model_pattern').trim(),
      reasoning: _string(json, 'reasoning_level').trim(),
      source: _string(json, 'source').trim(),
      priority: _integer(json, 'priority', 100),
      providerDefault: _boolean(json, 'provider_default', false),
    );
  }
  Map<String, dynamic> toJson() => {
    'profile_id': profileId,
    'provider': provider,
    'model_pattern': model,
    'reasoning_level': reasoning,
    'source': source,
    'priority': priority,
    'provider_default': providerDefault,
  };
}

class OxPromptProfiles {
  const OxPromptProfiles({
    this.enabled = false,
    this.includeRecall = false,
    this.profiles = const [],
    this.rules = const [],
    this.unreadable,
  });
  final Object? unreadable;
  Object get stored => unreadable ?? toJson();
  factory OxPromptProfiles.restore(Object? data) {
    if (data == null) return const OxPromptProfiles();
    if (data is Map<String, dynamic>) {
      try {
        return OxPromptProfiles.fromJson(data);
      } on FormatException {
        return OxPromptProfiles(unreadable: data);
      }
    }
    return OxPromptProfiles(unreadable: data);
  }

  final bool enabled;
  final bool includeRecall;
  final List<OxPromptProfile> profiles;
  final List<OxProfileRule> rules;
  bool get isEmpty => profiles.isEmpty && rules.isEmpty;

  factory OxPromptProfiles.fromJson(Map<String, dynamic> json) {
    if (_integer(json, 'format_version', 1) != 1) {
      throw const FormatException('提示词配置集的格式版本暂不支持');
    }
    final profiles = _objects(
      json['profiles'],
      'profiles',
    ).map(OxPromptProfile.fromJson).toList();
    final rules = _objects(
      json['rules'] ?? [],
      'rules',
    ).map(OxProfileRule.fromJson).toList();
    final ids = profiles.map((p) => p.id).toSet();
    if (profiles.length != ids.length) {
      throw const FormatException('配置集包含重复的 ID');
    }
    if (rules.any((r) => !ids.contains(r.profileId))) {
      throw const FormatException('匹配规则引用了不存在的配置');
    }
    return OxPromptProfiles(
      enabled: _boolean(json, 'enabled', false),
      includeRecall: _boolean(json, 'include_recall', false),
      profiles: List.unmodifiable(profiles),
      rules: List.unmodifiable(rules),
    );
  }

  OxProfileMatch? select(OxProfileContext context) =>
      selectRule(context)?.match;

  OxProfileSelection? selectRule(OxProfileContext context) {
    if (!enabled || profiles.isEmpty) return null;
    final byId = {for (final p in profiles) p.id: p};
    OxProfileRule? exact, provider, fallback;
    for (final r in rules) {
      if (r.providerDefault) {
        if (OxProfileRule._matches(r.provider, context.provider) &&
            (provider == null || r.priority < provider.priority)) {
          provider = r;
        }
      } else if (r.globalDefault) {
        fallback ??= r;
      } else if (r.matches(context) &&
          (exact == null || r.priority < exact.priority)) {
        exact = r;
      }
    }
    final selected = exact ?? provider ?? fallback;
    if (selected == null) return null;
    return (
      match: (
        profile: byId[selected.profileId]!,
        level: exact != null
            ? 'exact'
            : provider != null
            ? 'provider_default'
            : 'global_default',
      ),
      rule: selected,
    );
  }

  OxPromptProfiles change({
    bool? enabled,
    bool? includeRecall,
    List<OxPromptProfile>? profiles,
    List<OxProfileRule>? rules,
  }) => OxPromptProfiles(
    enabled: enabled ?? this.enabled,
    includeRecall: includeRecall ?? this.includeRecall,
    profiles: List.unmodifiable(profiles ?? this.profiles),
    rules: List.unmodifiable(rules ?? this.rules),
  );

  OxPromptProfiles setFallback(String id) => change(
    rules: [
      for (final rule in rules)
        if (rule.providerDefault || !rule.globalDefault) rule,
      OxProfileRule(profileId: id),
    ],
  );

  OxPromptProfiles remove(String id) {
    final remaining = profiles.where((p) => p.id != id).toList();
    if (remaining.isEmpty) return const OxPromptProfiles();
    return change(
      profiles: remaining,
      rules: rules.where((r) => r.profileId != id).toList(),
    );
  }

  Map<String, dynamic> toJson() => {
    'format_version': 1,
    'enabled': enabled,
    if (includeRecall) 'include_recall': true,
    'profiles': [for (final p in profiles) p.toJson()],
    'rules': [for (final r in rules) r.toJson()],
  };

  OxPromptProfiles importText(String text) {
    final decoded = jsonDecode(text.trim());
    if (decoded is List) {
      final additional = _objects(decoded, '匹配规则').map(OxProfileRule.fromJson);
      final ids = profiles.map((p) => p.id).toSet();
      final merged = {
        for (final rule in rules) jsonEncode(rule.toJson()): rule,
      };
      for (final rule in additional) {
        if (!ids.contains(rule.profileId)) {
          throw FormatException('请先导入匹配规则对应的配置 ${rule.profileId}');
        }
        merged[jsonEncode(rule.toJson())] = rule;
      }
      return change(rules: merged.values.toList());
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('请选择配置或配置集 JSON 对象');
    }
    final single = !decoded.containsKey('profiles');
    final incoming = single
        ? OxPromptProfiles(profiles: [OxPromptProfile.fromJson(decoded)])
        : OxPromptProfiles.fromJson(decoded);
    return mergeBundle(incoming);
  }

  OxPromptProfiles mergeBundle(OxPromptProfiles incoming) {
    final merged = {for (final p in profiles) p.id: p};
    for (final p in incoming.profiles) {
      final old = merged[p.id];
      if (old != null &&
          jsonEncode(old.toJson()) != jsonEncode(p.toJson()) &&
          p.version <= old.version) {
        throw FormatException('「${p.name}」与本地 v${old.version} 有冲突，请提高版本后再导入');
      }
      merged[p.id] = p;
    }
    final mergedRules = {
      for (final r in rules) jsonEncode(r.toJson()): r,
      for (final r in incoming.rules) jsonEncode(r.toJson()): r,
    };
    return OxPromptProfiles(
      enabled: enabled,
      includeRecall: includeRecall,
      profiles: List.unmodifiable(merged.values),
      rules: List.unmodifiable(mergedRules.values),
    );
  }
}
