/// 收藏类型。
enum OxCollectionKind {
  card('卡片'),
  quote('引用'),
  file('文件'),
  project('项目');

  const OxCollectionKind(this.label);

  final String label;

  static OxCollectionKind fromKey(String? key) {
    for (final k in OxCollectionKind.values) {
      if (k.name == key) return k;
    }
    return OxCollectionKind.card;
  }
}

/// 一条收藏。
class OxCollectionEntry {
  const OxCollectionEntry({
    required this.id,
    required this.kind,
    required this.title,
    this.excerpt = '',
    this.sourceName = '',
    this.timeBucket = '',
    this.savedAt = '',
    this.linkedSession = '',
    this.tags = const <String>[],
  });

  final String id;
  final OxCollectionKind kind;
  final String title;

  /// 摘录正文。
  final String excerpt;

  /// 来源名称。
  final String sourceName;

  /// 时间分组，例如「本周」。
  final String timeBucket;

  /// 保存时间，展示用。
  final String savedAt;

  /// 关联会话名。
  final String linkedSession;

  /// 标签。
  final List<String> tags;

  OxCollectionEntry copyWith({
    String? id,
    OxCollectionKind? kind,
    String? title,
    String? excerpt,
    String? sourceName,
    String? timeBucket,
    String? savedAt,
    String? linkedSession,
    List<String>? tags,
  }) {
    return OxCollectionEntry(
      id: id ?? this.id,
      kind: kind ?? this.kind,
      title: title ?? this.title,
      excerpt: excerpt ?? this.excerpt,
      sourceName: sourceName ?? this.sourceName,
      timeBucket: timeBucket ?? this.timeBucket,
      savedAt: savedAt ?? this.savedAt,
      linkedSession: linkedSession ?? this.linkedSession,
      tags: tags ?? this.tags,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'kind': kind.name,
        'title': title,
        'excerpt': excerpt,
        'sourceName': sourceName,
        'timeBucket': timeBucket,
        'savedAt': savedAt,
        'linkedSession': linkedSession,
        'tags': tags,
      };

  static OxCollectionEntry fromJson(Map<String, dynamic> json) {
    return OxCollectionEntry(
      id: json['id']?.toString() ?? '',
      kind: OxCollectionKind.fromKey(json['kind']?.toString()),
      title: json['title']?.toString() ?? '',
      excerpt: json['excerpt']?.toString() ?? '',
      sourceName: json['sourceName']?.toString() ?? '',
      timeBucket: json['timeBucket']?.toString() ?? '',
      savedAt: json['savedAt']?.toString() ?? '',
      linkedSession: json['linkedSession']?.toString() ?? '',
      tags: (json['tags'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const <String>[],
    );
  }
}

/// 收藏存储：保存卡片、引用、文件与项目四类收藏。
///
/// 顺序即展示顺序：支持上移下移，移动后顺序随持久化保留。
class OxCollectionStore {
  final List<OxCollectionEntry> _entries = <OxCollectionEntry>[];

  /// 全部收藏，按当前顺序。
  List<OxCollectionEntry> get entries =>
      List<OxCollectionEntry>.unmodifiable(_entries);

  /// 指定类型的收藏。
  List<OxCollectionEntry> ofKind(OxCollectionKind kind) =>
      _entries.where((e) => e.kind == kind).toList(growable: false);

  /// 写入或更新一条。新条目追加到末尾。
  void upsert(OxCollectionEntry entry) {
    if (entry.id.isEmpty || entry.title.trim().isEmpty) return;
    final index = _entries.indexWhere((e) => e.id == entry.id);
    if (index >= 0) {
      _entries[index] = entry;
    } else {
      _entries.add(entry);
    }
  }

  /// 删除一条。
  void remove(String id) {
    _entries.removeWhere((e) => e.id == id);
  }

  /// 把指定条目上移一位；已在首位时不变。
  bool moveUp(String id) {
    final index = _entries.indexWhere((e) => e.id == id);
    if (index <= 0) return false;
    final item = _entries.removeAt(index);
    _entries.insert(index - 1, item);
    return true;
  }

  /// 把指定条目下移一位；已在末位时不变。
  bool moveDown(String id) {
    final index = _entries.indexWhere((e) => e.id == id);
    if (index < 0 || index >= _entries.length - 1) return false;
    final item = _entries.removeAt(index);
    _entries.insert(index + 1, item);
    return true;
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
        final entry = OxCollectionEntry.fromJson(
          Map<String, dynamic>.from(item),
        );
        if (entry.id.isNotEmpty) _entries.add(entry);
      } catch (_) {
        // 单条损坏不影响其他条目。
      }
    }
  }
}
