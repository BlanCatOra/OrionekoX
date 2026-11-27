/// 技能来源。
enum OxSkillSource {
  local('本地技能目录'),
  official('官方扩展'),
  user('用户安装');

  const OxSkillSource(this.label);

  final String label;

  static OxSkillSource fromKey(String? key) {
    for (final s in OxSkillSource.values) {
      if (s.name == key) return s;
    }
    return OxSkillSource.local;
  }
}

/// 一个技能包。
class OxSkillEntry {
  const OxSkillEntry({
    required this.name,
    required this.source,
    this.version = '',
    this.description = '',
    this.body = '',
    this.frontmatter = '',
    this.utf8Bom = false,
    this.enabled = true,
  });

  /// 技能名，唯一键。
  final String name;

  final OxSkillSource source;

  /// 版本号，展示用。
  final String version;

  /// 面向用户的说明。
  final String description;

  /// SKILL.md 中 YAML 文件头之后的 Markdown 正文。
  final String body;

  /// 原文件头，包括两个分隔行、注释和自定义字段。
  final String frontmatter;
  final bool utf8Bom;

  static final _text = RegExp(r'\S');
  bool get hasBody => _text.hasMatch(body);

  /// 仅标记与旧版自动登记完全相符的资料，保留用户可能修改的开关。
  bool get matchesLegacyExample =>
      !hasBody &&
      switch ((name, source, version, description)) {
        ('report-writing', OxSkillSource.local, 'v1.2', '结构化报告与文档写作') ||
        ('google-sheets', OxSkillSource.official, 'v2.0', '表格读写与公式') => true,
        _ => false,
      };

  /// 是否启用。
  final bool enabled;

  OxSkillEntry copyWith({
    String? name,
    OxSkillSource? source,
    String? version,
    String? description,
    String? body,
    bool? enabled,
  }) {
    return OxSkillEntry(
      name: name ?? this.name,
      source: source ?? this.source,
      version: version ?? this.version,
      description: description ?? this.description,
      body: body ?? this.body,
      frontmatter:
          (name == null || name == this.name) &&
              (version == null || version == this.version) &&
              (description == null || description == this.description)
          ? frontmatter
          : '',
      utf8Bom: utf8Bom,
      enabled: enabled ?? this.enabled,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'name': name,
    'source': source.name,
    'version': version,
    'description': description,
    if (body.isNotEmpty) 'body': body,
    if (frontmatter.isNotEmpty) 'frontmatter': frontmatter,
    if (utf8Bom) 'utf8Bom': true,
    'enabled': enabled,
  };

  static OxSkillEntry fromJson(Map<String, dynamic> json) {
    return OxSkillEntry(
      name: json['name']?.toString() ?? '',
      source: OxSkillSource.fromKey(json['source']?.toString()),
      version: json['version']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      body: json['body'] is String ? json['body'] as String : '',
      frontmatter: json['frontmatter'] is String
          ? json['frontmatter'] as String
          : '',
      utf8Bom: json['utf8Bom'] == true,
      enabled: json['enabled'] != false,
    );
  }
}

/// 技能存储：登记已安装技能包与启用状态。
///
/// 技能名是唯一键：同名再次登记视为更新。停用的技能保留记录，只由
/// enabled 字段表达，不静默移除。
class OxSkillStore {
  final List<OxSkillEntry> _skills = <OxSkillEntry>[];

  /// 全部技能，按登记顺序。
  List<OxSkillEntry> get skills => List<OxSkillEntry>.unmodifiable(_skills);

  /// 已启用的技能。
  List<OxSkillEntry> get enabledSkills =>
      _skills.where((s) => s.enabled).toList(growable: false);

  /// 已启用且具有 Markdown 正文的技能，供聊天选择。
  List<OxSkillEntry> get enabledDocuments =>
      _skills.where((s) => s.enabled && s.hasBody).toList(growable: false);

  /// 按名称取技能；不存在时为 null。
  OxSkillEntry? byName(String name) {
    final index = _skills.indexWhere((s) => s.name == name);
    return index < 0 ? null : _skills[index];
  }

  /// 登记或更新一个技能。
  void upsert(OxSkillEntry skill) {
    if (skill.name.trim().isEmpty) return;
    final index = _skills.indexWhere((s) => s.name == skill.name);
    if (index >= 0) {
      _skills[index] = skill;
    } else {
      _skills.add(skill);
    }
  }

  /// 设置启用状态。
  void setEnabled(String name, bool enabled) {
    final index = _skills.indexWhere((s) => s.name == name);
    if (index < 0) return;
    _skills[index] = _skills[index].copyWith(enabled: enabled);
  }

  /// 移除一个技能。
  void remove(String name) {
    _skills.removeWhere((s) => s.name == name);
  }

  /// 序列化。
  Map<String, dynamic> toJson({OxSkillEntry? replacing, String? removing}) {
    return {
      'skills': [
        for (final skill in _skills)
          if (skill.name != removing)
            (skill.name == replacing?.name ? replacing! : skill).toJson(),
        if (replacing != null && byName(replacing.name) == null)
          replacing.toJson(),
      ],
    };
  }

  /// 恢复。损坏条目跳过。
  void restore(Map<String, dynamic> json) {
    _skills.clear();
    final raw = json['skills'];
    if (raw is! List) return;
    for (final item in raw) {
      if (item is! Map) continue;
      try {
        final skill = OxSkillEntry.fromJson(Map<String, dynamic>.from(item));
        if (skill.name.isNotEmpty) _skills.add(skill);
      } catch (_) {
        // 单条损坏不影响其他技能。
      }
    }
  }
}
