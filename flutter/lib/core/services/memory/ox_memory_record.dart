/// 记忆层级。
///
/// 与原生 `OxMemoryLayers` 一致的四层：
/// L0 是原始对话来源（只追加，不被派生记忆覆盖）；
/// L1 是短期事实，L2 是稳定偏好，L3 是长期画像。
enum OxMemoryLayer {
  l0('L0', '原始对话'),
  l1('L1', '短期事实'),
  l2('L2', '稳定偏好'),
  l3('L3', '长期画像');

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
    this.history = const [],
  });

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

  final List<OxMemoryVersion> history;

  int get version => history.isEmpty ? 1 : history.last.number + 1;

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
    List<OxMemoryVersion>? history,
  }) {
    return OxMemoryRecord(
      id: id ?? this.id,
      layer: layer ?? this.layer,
      content: content ?? this.content,
      sourceSession: sourceSession ?? this.sourceSession,
      sourceTurnId: sourceTurnId ?? this.sourceTurnId,
      agentId: agentId ?? this.agentId,
      updatedAt: updatedAt ?? this.updatedAt,
      history: history == null ? this.history : List.unmodifiable(history),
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
    if (history.isNotEmpty) 'history': history.map((v) => v.toJson()).toList(),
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
      history: decodeHistory(json['history']),
    );
  }
}
