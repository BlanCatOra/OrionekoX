import 'dart:convert';

/// 记忆层级。
///
/// 与原生 `OxMemoryLayers` 一致的四层：
/// L0 是原始对话来源（只追加，不被派生记忆覆盖）；
/// L1 是会话摘要，L2 是结构化记忆，L3 是常驻核心。
enum OxMemoryLayer {
  l0('L0', '原始对话'),
  l1('L1', '会话摘要'),
  l2('L2', '结构化记忆'),
  l3('L3', '常驻核心');

  const OxMemoryLayer(this.key, this.label);

  final String key;
  final String label;

  static OxMemoryLayer fromKey(String? key) {
    for (final l in OxMemoryLayer.values) {
      if (l.key == key) return l;
    }
    return OxMemoryLayer.l1;
  }
}

enum OxMemorySection {
  general('GENERAL', '通用事实'),
  aboutUser('ABOUT_USER', '关于用户'),
  aboutAgent('ABOUT_AGENT', '关于助手'),
  current('CURRENT', '当前事项'),
  core('CORE', '核心指令');

  const OxMemorySection(this.key, this.label);
  final String key;
  final String label;

  static OxMemorySection? read(Object? key) =>
      values.where((section) => section.key == key).firstOrNull;
}

/// 编辑前保留的正文、来源与原更新时间。
typedef OxMemoryVersion = ({
  int number,
  String content,
  String sourceSession,
  String sourceTurnId,
  String updatedAt,
});

extension OxMemoryVersionJson on OxMemoryVersion {
  Map<String, dynamic> toJson() => {
    'version': number,
    'content': content,
    if (sourceSession.isNotEmpty) 'sourceSession': sourceSession,
    if (sourceTurnId.isNotEmpty) 'sourceTurnId': sourceTurnId,
    if (updatedAt.isNotEmpty) 'updatedAt': updatedAt,
  };
}

/// Java 版随记录写入的原始来源。会话编号与来源通道分别存储。
class OxJavaMemorySource {
  OxJavaMemorySource(this.agent, this.file, Map<String, dynamic> metadata)
    : metadata = Map.unmodifiable(metadata);

  final String agent;
  final String file;
  final Map<String, dynamic> metadata;
  String get publicId => metadata['id'] as String? ?? '';
  String get channel => metadata['source'] as String? ?? '';
  bool get sourceDeleted => metadata['source_deleted'] == true;
  int get version => metadata['version'] as int? ?? 1;

  Map<String, dynamic>? versionDetails(int number) {
    final history = metadata['history'];
    if (history is List) {
      for (final entry in history.whereType<Map<String, dynamic>>()) {
        if (entry['version'] == number) return entry;
      }
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
    'agent': agent,
    'file': file,
    'metadata': metadata,
  };
  static OxJavaMemorySource? decode(Object? value) {
    if (value == null) return null;
    if (value is Map &&
        value['agent'] is String &&
        (value['file'] == 'memory.md' || value['file'] == 'core.md') &&
        value['metadata'] is Map<String, dynamic>) {
      final meta = value['metadata'] as Map<String, dynamic>;
      if ((meta['id'] is String) &&
          (meta['source'] == null || meta['source'] is String) &&
          (meta['version'] == null ||
              (meta['version'] is int && (meta['version'] as int) > 0)) &&
          (meta['source_deleted'] == null || meta['source_deleted'] is bool)) {
        return OxJavaMemorySource(
          value['agent'] as String,
          value['file'] as String,
          meta,
        );
      }
    }
    throw const FormatException('旧版记忆的来源信息格式不完整。');
  }

  bool sameSource(OxJavaMemorySource? other) =>
      other != null && jsonEncode(toJson()) == jsonEncode(other.toJson());
}

/// 一条记忆记录。
class OxMemoryRecord {
  const OxMemoryRecord({
    required this.id,
    required this.layer,
    required this.content,
    this.sourceSession = '',
    this.sourceTurnId = '',
    this.agentId = '',
    this.updatedAt = '',
    this.recallPaused = false,
    this.section,
    this.history = const [],
    this.javaSource,
  });

  /// 按更新时间排列。同一时刻的记录保留传入顺序，缺少时间的列在最后。
  static List<OxMemoryRecord> newestFirst(Iterable<OxMemoryRecord> records) {
    final dated = [
      for (final (index, record) in records.indexed)
        (record: record, time: DateTime.tryParse(record.updatedAt), index: index),
    ];
    dated.sort((a, b) {
      final first = a.time;
      final second = b.time;
      if (first == null && second != null) return 1;
      if (first != null && second == null) return -1;
      final order = second?.compareTo(first!) ?? 0;
      return order == 0 ? a.index.compareTo(b.index) : order;
    });
    return [for (final row in dated) row.record];
  }

  /// 稳定标识；同一 id + layer 视为同一条记录。
  final String id;

  /// 所属层级。
  final OxMemoryLayer layer;

  /// 记忆正文。
  final String content;

  /// 来源会话标识。
  final String sourceSession;

  /// 来源 L0 轮次标识；用于回查原始对话。
  final String sourceTurnId;

  /// 归属 Agent；跨 Agent 隔离的依据。
  final String agentId;

  /// 最近更新时间，展示用。
  final String updatedAt;

  /// 暂停后仍可手动读取、编辑和导出。
  final bool recallPaused;

  final OxMemorySection? section;
  OxMemorySection get effectiveSection => section ??
      OxMemorySection.read(javaSource?.metadata['section']) ??
      OxMemorySection.general;

  double get promotionConfidence {
    final value = javaSource?.metadata['confidence'];
    return value is num && value.isFinite
        ? value.toDouble().clamp(0.0, 1.0)
        : 0.90;
  }

  final List<OxMemoryVersion> history;

  final OxJavaMemorySource? javaSource;

  bool get sourceDeleted => javaSource?.sourceDeleted == true;
  bool get canRecall => !recallPaused && !sourceDeleted;

  int get version {
    final current = history.isEmpty ? 1 : history.last.number + 1;
    final imported = javaSource?.version ?? 1;
    return imported > current ? imported : current;
  }

  bool get isLongTerm => layer == OxMemoryLayer.l2 || layer == OxMemoryLayer.l3;

  OxMemoryVersion get currentVersion => (
    number: version,
    content: content,
    sourceSession: sourceSession,
    sourceTurnId: sourceTurnId,
    updatedAt: updatedAt,
  );

  OxMemoryRecord copyWith({
    String? id,
    OxMemoryLayer? layer,
    String? content,
    String? sourceSession,
    String? sourceTurnId,
    String? agentId,
    String? updatedAt,
    bool? recallPaused,
    OxMemorySection? section,
    List<OxMemoryVersion>? history,
    OxJavaMemorySource? javaSource,
  }) {
    return OxMemoryRecord(
      id: id ?? this.id,
      layer: layer ?? this.layer,
      content: content ?? this.content,
      sourceSession: sourceSession ?? this.sourceSession,
      sourceTurnId: sourceTurnId ?? this.sourceTurnId,
      agentId: agentId ?? this.agentId,
      updatedAt: updatedAt ?? this.updatedAt,
      recallPaused: recallPaused ?? this.recallPaused,
      section: section ?? this.section,
      history: history == null ? this.history : List.unmodifiable(history),
      javaSource: javaSource ?? this.javaSource,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'layer': layer.key,
    'content': content,
    'sourceSession': sourceSession,
    if (sourceTurnId.isNotEmpty) 'sourceTurnId': sourceTurnId,
    'agentId': agentId,
    'updatedAt': updatedAt,
    if (recallPaused) 'recallPaused': true,
    if (section case final value?) 'section': value.key,
    if (history.isNotEmpty) 'history': history.map((v) => v.toJson()).toList(),
    if (javaSource != null) 'javaSource': javaSource!.toJson(),
  };

  static List<OxMemoryVersion> decodeHistory(Object? raw) {
    if (raw == null) return const [];
    const invalid = FormatException('记忆历史版本格式不完整。');
    if (raw is! List) throw invalid;
    final versions = <OxMemoryVersion>[];
    var last = 0;
    for (final item in raw) {
      if (item is! Map) throw invalid;
      final number = item['version'];
      final content = item['content'];
      final session = item['sourceSession'] ?? '';
      final turn = item['sourceTurnId'] ?? '';
      final updated = item['updatedAt'] ?? '';
      if (number is! int ||
          number <= last ||
          content is! String ||
          content.trim().isEmpty ||
          session is! String ||
          turn is! String ||
          updated is! String) {
        throw invalid;
      }
      versions.add((
        number: number,
        content: content,
        sourceSession: session,
        sourceTurnId: turn,
        updatedAt: updated,
      ));
      last = number;
    }
    return List.unmodifiable(versions);
  }

  static OxMemoryRecord fromJson(Map<String, dynamic> json) {
    return OxMemoryRecord(
      id: json['id']?.toString() ?? '',
      layer: OxMemoryLayer.fromKey(json['layer']?.toString()),
      content: json['content']?.toString() ?? '',
      sourceSession: json['sourceSession']?.toString() ?? '',
      sourceTurnId: json['sourceTurnId']?.toString() ?? '',
      agentId: json['agentId']?.toString() ?? '',
      updatedAt: json['updatedAt']?.toString() ?? '',
      recallPaused: json['recallPaused'] == true,
      section: OxMemorySection.read(json['section']),
      history: decodeHistory(json['history']),
      javaSource: OxJavaMemorySource.decode(json['javaSource']),
    );
  }
}
