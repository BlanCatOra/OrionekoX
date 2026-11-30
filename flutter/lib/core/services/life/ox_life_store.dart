/// 生活模块类型。
enum OxLifeModule {
  todos('待办'),
  notes('笔记'),
  thisWeek('本周'),
  records('记录'),
  letters('信件'),
  polaroid('拍立得'),
  journal('日记'),
  anniversary('纪念日'),
  together('共处'),
  weather('天气'),
  listening('在听');

  const OxLifeModule(this.label);

  final String label;

  static OxLifeModule fromKey(String? key) {
    for (final m in OxLifeModule.values) {
      if (m.name == key) return m;
    }
    return OxLifeModule.todos;
  }
}

/// 一条生活条目。
class OxLifeEntry {
  const OxLifeEntry({
    required this.id,
    required this.module,
    required this.title,
    this.detail = '',
    this.metaTag = '',
    this.timestampLabel = '',
    this.eventAtMs,
    this.createdAtMs,
    this.editedAtMs,
    this.done = false,
    this.agentProposal = '',
  });

  final String id;
  final OxLifeModule module;
  final String title;
  final String detail;
  final String metaTag;
  final String timestampLabel;
  final int? eventAtMs;
  final int? createdAtMs;
  final int? editedAtMs;

  DateTime? get eventDate {
    final millis = _millis(eventAtMs);
    return millis == null ? null : DateTime.fromMillisecondsSinceEpoch(millis);
  }

  /// 是否已完成；仅待办模块有意义。
  final bool done;

  /// Agent 建议文本；空表示没有建议。
  final String agentProposal;

  OxLifeEntry copyWith({
    String? id,
    OxLifeModule? module,
    String? title,
    String? detail,
    String? metaTag,
    String? timestampLabel,
    int? eventAtMs,
    int? createdAtMs,
    int? editedAtMs,
    bool? done,
    String? agentProposal,
  }) {
    return OxLifeEntry(
      id: id ?? this.id,
      module: module ?? this.module,
      title: title ?? this.title,
      detail: detail ?? this.detail,
      metaTag: metaTag ?? this.metaTag,
      timestampLabel: timestampLabel ?? this.timestampLabel,
      eventAtMs: eventAtMs ?? this.eventAtMs,
      createdAtMs: createdAtMs ?? this.createdAtMs,
      editedAtMs: editedAtMs ?? this.editedAtMs,
      done: done ?? this.done,
      agentProposal: agentProposal ?? this.agentProposal,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'module': module.name,
        'title': title,
        'detail': detail,
        'metaTag': metaTag,
        'timestampLabel': timestampLabel,
        'eventAtMs': ?eventAtMs,
        'createdAtMs': ?createdAtMs,
        'editedAtMs': ?editedAtMs,
        'done': done,
        'agentProposal': agentProposal,
      };

  static OxLifeEntry fromJson(Map<String, dynamic> json) {
    return OxLifeEntry(
      id: json['id']?.toString() ?? '',
      module: OxLifeModule.fromKey(json['module']?.toString()),
      title: json['title']?.toString() ?? '',
      detail: json['detail']?.toString() ?? '',
      metaTag: json['metaTag']?.toString() ?? '',
      timestampLabel: json['timestampLabel']?.toString() ?? '',
      eventAtMs: _millis(json['eventAtMs']),
      createdAtMs: _millis(json['createdAtMs']),
      editedAtMs: _millis(json['editedAtMs']),
      done: json['done'] == true,
      agentProposal: json['agentProposal']?.toString() ?? '',
    );
  }

  static int? _millis(Object? value) =>
      value is int && value > 0 && value <= 8640000000000000 ? value : null;
}

/// 生活条目存储：按模块保存待办、日历、天气与倒数日。
class OxLifeStore {
  final List<OxLifeEntry> _entries = <OxLifeEntry>[];

  /// 全部条目。
  List<OxLifeEntry> get entries => List<OxLifeEntry>.unmodifiable(_entries);

  /// 指定模块的条目。
  List<OxLifeEntry> ofModule(OxLifeModule module) =>
      _entries.where((e) => e.module == module).toList(growable: false);

  /// 写入或更新一条。
  void upsert(OxLifeEntry entry) {
    if (entry.id.isEmpty || entry.title.trim().isEmpty) return;
    final index = _entries.indexWhere((e) => e.id == entry.id);
    if (index >= 0) {
      _entries[index] = entry;
    } else {
      _entries.add(entry);
    }
  }

  /// 切换完成状态。
  void toggleDone(String id) {
    final index = _entries.indexWhere((e) => e.id == id);
    if (index < 0) return;
    _entries[index] = _entries[index].copyWith(
      done: !_entries[index].done,
    );
  }

  /// 删除一条。
  void remove(String id) {
    _entries.removeWhere((e) => e.id == id);
  }

  /// 批量删除。
  void removeAll(Iterable<String> ids) {
    final set = ids.toSet();
    _entries.removeWhere((e) => set.contains(e.id));
  }

  /// 序列化。
  Map<String, dynamic> toJson() => <String, dynamic>{
        'entries': _entries.map((e) => e.toJson()).toList(),
      };

  /// 恢复。损坏条目跳过。
  void restore(Map<String, dynamic> json) {
    _entries.clear();
    final raw = json['entries'];
    if (raw is! List) return;
    for (final item in raw) {
      if (item is! Map) continue;
      try {
        final entry = OxLifeEntry.fromJson(Map<String, dynamic>.from(item));
        if (entry.id.isNotEmpty) _entries.add(entry);
      } catch (_) {
        // 单条损坏不影响其他条目。
      }
    }
  }
}
