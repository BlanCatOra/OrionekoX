import 'dart:convert';

import '../device_usage/ox_device_usage_sharing.dart';

/// 工具的授权策略。
///
/// 与原生 `OxTool` 的三档策略一致：自动执行、每次询问、拒绝。
enum OxToolPolicy {
  auto('auto', '自动执行'),
  ask('ask', '每次询问'),
  deny('deny', '禁止');

  const OxToolPolicy(this.key, this.label);

  final String key;
  final String label;

  static OxToolPolicy fromKey(String? key) {
    for (final p in OxToolPolicy.values) {
      if (p.key == key) return p;
    }
    // 未知策略按最保守处理。
    return OxToolPolicy.ask;
  }
}

/// 工具来源。
enum OxToolSource {
  builtin('内置'),
  mcp('MCP'),
  skill('Skill'),
  operit('Operit');

  const OxToolSource(this.label);

  final String label;

  static OxToolSource fromKey(String? key) {
    for (final s in OxToolSource.values) {
      if (s.name == key) return s;
    }
    return OxToolSource.builtin;
  }
}

typedef OxToolRegistration = ({
  String name, String source, String server, String remoteName,
});

/// 一个工具的注册信息。
class OxToolSpec {
  const OxToolSpec({
    required this.name,
    required this.description,
    required this.source,
    this.policy = OxToolPolicy.ask,
    this.enabled = true,
    this.permissions = const <String>[],
    this.server = '',
    this.packageName = '',
    this.remoteName = '',
    this.inputSchema = const <String, dynamic>{},
  });

  /// 工具名，与后端调用标识一致。
  final String name;

  /// Operit 的界面名称使用原始导出名，调用与诊断仍使用 [name]。
  String get displayName {
    if (source == OxToolSource.mcp && remoteName.isNotEmpty) return remoteName;
    if (source != OxToolSource.operit) return name;
    final binding = server.split(':');
    return binding.length < 3 ? name : binding.skip(2).join(':');
  }

  final String packageName;
  final String remoteName;

  String get mcpLabel => source == OxToolSource.mcp && remoteName.isNotEmpty
      ? [if (packageName.isNotEmpty) packageName, remoteName].join(' · ')
      : '';

  OxToolRegistration get registration => (
    name: name, source: source.name, server: server, remoteName: remoteName,
  );

  String get displaySource => [
    source.label,
    if (packageName.trim().isNotEmpty) packageName
    else if (server.isNotEmpty)
      source == OxToolSource.operit ? server.split(':').first : server,
  ].join(' · ');

  bool get asksBeforeUse => source == OxToolSource.mcp ||
      (source == OxToolSource.builtin &&
          (name == oxDeviceUsageToolName ||
              name == 'phone_system' ||
              name == 'schedule_reminder' ||
              name == 'schedule_follow_up'));

  OxToolPolicy get displayPolicy =>
      asksBeforeUse && policy == OxToolPolicy.auto ? OxToolPolicy.ask : policy;

  String get switchLabel => enabled ? '已启用' : '已停用';
  String get permissionLabel =>
      permissions.isEmpty ? '未声明权限' : '声明权限 · ${permissions.join('、')}';

  /// 工作流工具沿用发起 Agent 的数据与账号授权。
  bool get availableToWorkflow => source == OxToolSource.builtin &&
      const {
        'memory_search', 'memory_add', 'agent_diary_append', 'agent_accounts',
        'agent_activity', 'share_agent_artifact',
        'agent_reading',
      }.contains(name);


  bool get availableToDesktopPet => source == OxToolSource.builtin && name == 'desk_pet_set_svg';

  /// 群聊工具使用当前会话的共同输入与答复。
  bool get availableToGroupChat =>
      source == OxToolSource.builtin && name == 'ask_user_question';

  /// Agent 的 Operit 工具偏好以包和导出名称为准，调用名称仍绑定已安装版本。
  String get agentPreferenceKey {
    if (source == OxToolSource.mcp && remoteName.isNotEmpty) {
      return 'mcp:${jsonEncode([server, remoteName])}';
    }
    if (source != OxToolSource.operit) return name;
    final packageEnd = server.indexOf(':');
    if (packageEnd <= 0) return name;
    final versionEnd = server.indexOf(':', packageEnd + 1);
    if (versionEnd <= packageEnd + 1 || versionEnd + 1 >= server.length) {
      return name;
    }
    return 'operit:${server.substring(0, packageEnd)}:${server.substring(versionEnd + 1)}';
  }

  bool disabledFor(Set<String> preferences) =>
      preferences.isNotEmpty &&
      (preferences.contains(name) || preferences.contains(agentPreferenceKey));

  /// 面向用户的说明。
  final String description;

  /// 工具来源。
  final OxToolSource source;

  /// 授权策略。
  final OxToolPolicy policy;

  /// 是否启用。
  final bool enabled;

  /// 该工具涉及的权限，用于展示与风险提示。
  final List<String> permissions;

  /// MCP 服务器名，或 Operit 的包、版本与导出名称。
  final String server;

  /// 工具输入参数的 JSON Schema（包含 `type`、`properties`、`required` 等）。
  final Map<String, dynamic> inputSchema;

  /// 从 [inputSchema] 提取的必填参数名列表。
  List<String> get requiredParameters {
    final raw = inputSchema['required'];
    if (raw is! List) return const <String>[];
    return <String>[
      for (final item in raw)
        if (item != null && item.toString().trim().isNotEmpty)
          item.toString().trim(),
    ];
  }

  /// 生成供模型 `tools[].function.parameters` 使用的参数 Schema。
  Map<String, dynamic> toParametersSchema() {
    if (inputSchema.isEmpty) {
      return <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{},
      };
    }
    final copied = _copyJsonMap(inputSchema);
    final rawType = copied['type']?.toString().trim() ?? '';
    copied['type'] = rawType.isEmpty ? 'object' : rawType;
    final rawProps = copied['properties'];
    copied['properties'] = rawProps is Map
        ? _copyJsonMap(rawProps)
        : <String, dynamic>{};
    final rawReq = copied['required'];
    if (rawReq is List) {
      final req = <String>[
        for (final item in rawReq)
          if (item != null && item.toString().trim().isNotEmpty)
            item.toString().trim(),
      ];
      if (req.isNotEmpty) {
        copied['required'] = req;
      } else {
        copied.remove('required');
      }
    }
    return copied;
  }

  OxToolSpec copyWith({
    String? name,
    String? description,
    OxToolSource? source,
    OxToolPolicy? policy,
    bool? enabled,
    List<String>? permissions,
    String? server,
    String? packageName,
    String? remoteName,
    Map<String, dynamic>? inputSchema,
  }) {
    return OxToolSpec(
      name: name ?? this.name,
      description: description ?? this.description,
      source: source ?? this.source,
      policy: policy ?? this.policy,
      enabled: enabled ?? this.enabled,
      permissions: permissions ?? this.permissions,
      server: server ?? this.server,
      packageName: packageName ?? this.packageName,
      remoteName: remoteName ?? this.remoteName,
      inputSchema: inputSchema ?? this.inputSchema,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'name': name,
    'description': description,
    'source': source.name,
    'policy': policy.key,
    'enabled': enabled,
    'permissions': permissions,
    'server': server,
    if (remoteName.isNotEmpty) 'remoteName': remoteName,
    if (packageName.isNotEmpty) 'packageName': packageName,
    if (inputSchema.isNotEmpty) 'inputSchema': _copyJsonMap(inputSchema),
  };

  static OxToolSpec fromJson(Map<String, dynamic> json) {
    final rawSchema = json['inputSchema'] ?? json['parameters'];
    return OxToolSpec(
      name: json['name']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      source: OxToolSource.fromKey(json['source']?.toString()),
      policy: OxToolPolicy.fromKey(json['policy']?.toString()),
      enabled: json['enabled'] != false,
      permissions:
          (json['permissions'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const <String>[],
      server: json['server']?.toString() ?? '',
      remoteName: json['remoteName']?.toString() ?? '',
      packageName: json['packageName']?.toString() ?? '',
      inputSchema: rawSchema is Map
          ? _copyJsonMap(rawSchema)
          : const <String, dynamic>{},
    );
  }

  static Map<String, dynamic> _copyJsonMap(Map<dynamic, dynamic> source) {
    return <String, dynamic>{
      for (final entry in source.entries)
        entry.key.toString(): _copyJsonValue(entry.value),
    };
  }

  static dynamic _copyJsonValue(dynamic value) {
    if (value is Map) return _copyJsonMap(value);
    if (value is List) {
      return <dynamic>[for (final item in value) _copyJsonValue(item)];
    }
    return value;
  }
}

/// 工具注册表：保存工具清单、授权策略与启用状态。
///
/// 只做本地登记与查询；实际执行由后端负责。策略与启用状态参与执行前的
/// 授权判断，因此必须可持久化、可重启读取。
class OxToolRegistry {
  OxToolRegistry({Map<String, dynamic>? initial}) {
    if (initial != null) restore(initial);
  }

  final Map<String, OxToolSpec> _tools = <String, OxToolSpec>{};

  /// 全部工具，按名称排序。
  List<OxToolSpec> get tools {
    final list = _tools.values.toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    return List<OxToolSpec>.unmodifiable(list);
  }

  /// 已启用的工具。
  List<OxToolSpec> get enabledTools =>
      tools.where((t) => t.enabled).toList(growable: false);

  Iterable<OxToolSpec> availableTo(Set<String> disabledTools) => tools.where(
    (tool) => denyReason(tool.name) == null && !tool.disabledFor(disabledTools),
  );

  /// 按名称取工具；不存在时为 null。
  OxToolSpec? byName(String name) => _tools[name];

  /// 登记或更新一个工具。
  void upsert(OxToolSpec spec) {
    if (spec.name.isEmpty) return;
    _tools[spec.name] = spec;
  }

  /// 移除一个工具。
  void remove(String name) {
    _tools.remove(name);
  }

  /// 设置授权策略。
  void setPolicy(String name, OxToolPolicy policy) {
    final existing = _tools[name];
    if (existing == null) return;
    _tools[name] = existing.copyWith(policy: existing.asksBeforeUse && policy == OxToolPolicy.auto
        ? OxToolPolicy.ask : policy);
  }

  /// 设置启用状态。
  void setEnabled(String name, bool enabled) {
    final existing = _tools[name];
    if (existing == null) return;
    _tools[name] = existing.copyWith(enabled: enabled);
  }

  /// 执行前判断：这个工具当前是否允许执行。
  ///
  /// 返回 null 表示允许；否则返回拒绝原因。
  String? denyReason(String name) {
    final tool = _tools[name];
    if (tool == null) return '工具未登记：$name';
    if (!tool.enabled) return '工具已停用：$name';
    if (tool.policy == OxToolPolicy.deny) return '工具策略为禁止：$name';
    return null;
  }

  /// 执行前判断：是否需要用户确认。
  bool needsConfirmation(String name) {
    final tool = _tools[name];
    if (tool == null) return true;
    return tool.asksBeforeUse || tool.policy == OxToolPolicy.ask;
  }

  /// 序列化为可持久化的结构。
  Map<String, dynamic> toJson() => <String, dynamic>{
    'tools': _tools.values.map((t) => t.toJson()).toList(),
  };

  /// 从持久化结构恢复。未知或损坏的条目跳过，不影响其他工具。
  void restore(Map<String, dynamic> json) {
    _tools.clear();
    final raw = json['tools'];
    if (raw is! List<dynamic>) return;
    for (final item in raw) {
      if (item is! Map) continue;
      try {
        final spec = OxToolSpec.fromJson(Map<String, dynamic>.from(item));
        if (spec.name.isNotEmpty) _tools[spec.name] = spec;
      } catch (_) {
        // 单条损坏不影响其他工具。
      }
    }
  }

  /// 从 JSON 字符串恢复。
  void restoreFromString(String? raw) {
    if (raw == null || raw.trim().isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) restore(decoded);
    } catch (_) {
      // 整体损坏时保持空表，不抛给调用方。
    }
  }

  /// 序列化为 JSON 字符串。
  String toJsonString() => jsonEncode(toJson());
}
