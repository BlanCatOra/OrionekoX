import 'package:orionekox/core/services/ox_memory_fts_service.dart';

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

  OxMemoryRecord copyWith({
    String? id,
    OxMemoryLayer? layer,
    String? content,
    String? sourceSession,
    String? sourceTurnId,
    String? agentId,
    String? updatedAt,
  }) {
    return OxMemoryRecord(
      id: id ?? this.id,
      layer: layer ?? this.layer,
      content: content ?? this.content,
      sourceSession: sourceSession ?? this.sourceSession,
      sourceTurnId: sourceTurnId ?? this.sourceTurnId,
      agentId: agentId ?? this.agentId,
      updatedAt: updatedAt ?? this.updatedAt,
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
      };

  static OxMemoryRecord fromJson(Map<String, dynamic> json) {
    return OxMemoryRecord(
      id: json['id']?.toString() ?? '',
      layer: OxMemoryLayer.fromKey(json['layer']?.toString()),
      content: json['content']?.toString() ?? '',
      sourceSession: json['sourceSession']?.toString() ?? '',
      sourceTurnId: json['sourceTurnId']?.toString() ?? '',
      agentId: json['agentId']?.toString() ?? '',
      updatedAt: json['updatedAt']?.toString() ?? '',
    );
  }
}

/// 记忆存储：Markdown 是事实源，FTS 索引可随时重建。
///
/// 记录按 Agent 隔离：读取、检索与重建都只作用于指定 Agent 的记录，
/// 避免跨 Agent 串数据。
class OxMemoryStore {
  OxMemoryStore({OxMemoryFtsService? fts})
      : _fts = fts ?? OxMemoryFtsService();

  final OxMemoryFtsService _fts;

  /// 全部记录，按 Agent 分组。
  final Map<String, List<OxMemoryRecord>> _byAgent =
      <String, List<OxMemoryRecord>>{};

  /// 指定 Agent 的记录。
  List<OxMemoryRecord> recordsOf(String agentId) =>
      List<OxMemoryRecord>.unmodifiable(
        _byAgent[agentId] ?? const <OxMemoryRecord>[],
      );

  /// 全部记录（跨 Agent），用于统计。
  List<OxMemoryRecord> get allRecords {
    final result = <OxMemoryRecord>[];
    for (final list in _byAgent.values) {
      result.addAll(list);
    }
    return List<OxMemoryRecord>.unmodifiable(result);
  }

  /// 写入或更新一条记录，并同步 FTS 索引。
  void upsert(OxMemoryRecord record) {
    if (record.id.isEmpty || record.content.trim().isEmpty) return;
    final list = _byAgent.putIfAbsent(
      record.agentId,
      () => <OxMemoryRecord>[],
    );
    final index = list.indexWhere(
      (r) => r.id == record.id && r.layer == record.layer,
    );
    if (index >= 0) {
      list[index] = record;
    } else {
      list.add(record);
    }
    _fts.upsertRecord(
      id: record.id,
      layer: record.layer.key,
      content: record.content,
      sourceSession: record.sourceSession,
    );
  }

  /// 追加一条 L0 原始对话记录。
  ///
  /// L0 是只追加的事件日志：同 id 不会被覆盖，重复追加会生成新 id。
  /// 返回实际写入的记录。
  OxMemoryRecord appendL0({
    required String agentId,
    required String turnId,
    required String content,
    String sourceSession = '',
    String updatedAt = '',
  }) {
    final list = _byAgent.putIfAbsent(agentId, () => <OxMemoryRecord>[]);
    // 同 turnId 已存在则不重复追加，保证只追加语义。
    for (final r in list) {
      if (r.layer == OxMemoryLayer.l0 && r.sourceTurnId == turnId) {
        return r;
      }
    }
    final record = OxMemoryRecord(
      id: 'l0_$turnId',
      layer: OxMemoryLayer.l0,
      content: content,
      sourceSession: sourceSession,
      sourceTurnId: turnId,
      agentId: agentId,
      updatedAt: updatedAt,
    );
    list.add(record);
    rebuildIndex(agentId);
    return record;
  }

  /// 按轮次标识回查 L0 原始对话；找不到时返回 null。
  OxMemoryRecord? findL0(String agentId, String turnId) {
    for (final r in _byAgent[agentId] ?? const <OxMemoryRecord>[]) {
      if (r.layer == OxMemoryLayer.l0 && r.sourceTurnId == turnId) return r;
    }
    return null;
  }

  /// 回查某条派生记忆对应的 L0 原文。
  ///
  /// 优先用 sourceTurnId 精确匹配；没有 turnId 时退回按 sourceSession 找
  /// 该会话的第一条 L0。都找不到返回 null，不猜测。
  OxMemoryRecord? sourceOf(String agentId, OxMemoryRecord record) {
    if (record.sourceTurnId.isNotEmpty) {
      final hit = findL0(agentId, record.sourceTurnId);
      if (hit != null) return hit;
    }
    if (record.sourceSession.isNotEmpty) {
      for (final r in _byAgent[agentId] ?? const <OxMemoryRecord>[]) {
        if (r.layer == OxMemoryLayer.l0 &&
            r.sourceSession == record.sourceSession) {
          return r;
        }
      }
    }
    return null;
  }

  /// 删除一条记录。FTS 索引通过重建同步。
  void remove(String agentId, String id, OxMemoryLayer layer) {
    final list = _byAgent[agentId];
    if (list == null) return;
    list.removeWhere((r) => r.id == id && r.layer == layer);
    if (list.isEmpty) _byAgent.remove(agentId);
    rebuildIndex(agentId);
  }

  /// 从 Markdown 事实源重建指定 Agent 的记录与索引。
  ///
  /// 返回写入的记录数。格式与原生一致：`## <id>` 起头，`- Source:` 指定
  /// 来源，`- L<n>:` 起头的是该层的内容行。
  int rebuildFromMarkdown(String agentId, String markdown) {
    final parsed = _parseMarkdown(agentId, markdown);
    _byAgent[agentId] = parsed;
    rebuildIndex(agentId);
    return parsed.length;
  }

  /// 重建指定 Agent 的 FTS 索引。
  void rebuildIndex(String agentId) {
    final buffer = StringBuffer();
    for (final record in _byAgent[agentId] ?? const <OxMemoryRecord>[]) {
      buffer.writeln('## ${record.id}');
      if (record.sourceSession.isNotEmpty) {
        buffer.writeln('- Source: ${record.sourceSession}');
      }
      buffer.writeln('- ${record.layer.key}: ${record.content}');
      buffer.writeln();
    }
    _fts.rebuildFromMarkdown(buffer.toString());
  }

  /// 检索指定 Agent 的记忆。
  List<OxMemoryFtsHit> search(String agentId, String keyword, {int limit = 20}) {
    final hits = _fts.query(keyword, limit: limit);
    // 只保留属于该 Agent 的记录：FTS 是全局索引，这里按记录归属过滤。
    final owned = <String>{};
    for (final r in _byAgent[agentId] ?? const <OxMemoryRecord>[]) {
      owned.add('${r.id}\u0000${r.layer.key}');
    }
    return hits
        .where((h) => owned.contains('${h.id}\u0000${h.layer}'))
        .toList();
  }

  /// 导出指定 Agent 的 Markdown 事实源。
  /// 导出为 Markdown 事实源。
  ///
  /// 结构：
  /// ```
  /// ## <id>
  /// - Source: <session>
  /// - Turn: <turnId>
  /// - Layer: <layerKey>
  ///
  /// <正文，多行原样缩进 4 格>
  /// ```
  ///
  /// 正文单独成块并缩进，避免多行内容里的换行破坏结构；
  /// 回源身份（会话 + 轮次）完整保留。
  String exportMarkdown(String agentId) {
    final buffer = StringBuffer();
    for (final record in _byAgent[agentId] ?? const <OxMemoryRecord>[]) {
      buffer.writeln('## ${record.id}');
      if (record.sourceSession.isNotEmpty) {
        buffer.writeln('- Source: ${record.sourceSession}');
      }
      if (record.sourceTurnId.isNotEmpty) {
        buffer.writeln('- Turn: ${record.sourceTurnId}');
      }
      buffer.writeln('- Layer: ${record.layer.key}');
      buffer.writeln();
      // 正文逐行缩进 4 格；空行保留为空行，便于还原。
      for (final line in record.content.split('\n')) {
        buffer.writeln(line.isEmpty ? '' : '    $line');
      }
      buffer.writeln();
    }
    return buffer.toString();
  }

  /// 序列化全部记录，用于持久化。
  Map<String, dynamic> toJson() => <String, dynamic>{
        'agents': _byAgent.map(
          (agent, list) => MapEntry(
            agent,
            list.map((r) => r.toJson()).toList(),
          ),
        ),
      };

  /// 从持久化结构恢复，并重建索引。
  void restore(Map<String, dynamic> json) {
    _byAgent.clear();
    final raw = json['agents'];
    if (raw is! Map) return;
    for (final entry in raw.entries) {
      final agentId = entry.key.toString();
      final list = entry.value;
      if (list is! List) continue;
      final records = <OxMemoryRecord>[];
      for (final item in list) {
        if (item is! Map) continue;
        try {
          final record = OxMemoryRecord.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (record.id.isNotEmpty) records.add(record);
        } catch (_) {
          // 单条损坏不影响其他记录。
        }
      }
      if (records.isNotEmpty) _byAgent[agentId] = records;
    }
    for (final agentId in _byAgent.keys.toList()) {
      rebuildIndex(agentId);
    }
  }

  /// 解析 Markdown 事实源。
  ///
  /// 兼容两种写法：
  /// - 新格式：`- Layer: <key>` 后跟缩进 4 格的正文块
  /// - 旧格式：`- <key>: <单行正文>`
  ///
  /// 回源身份从 `- Source:` 与 `- Turn:` 读取。
  List<OxMemoryRecord> _parseMarkdown(String agentId, String markdown) {
    final records = <OxMemoryRecord>[];
    String currentId = '';
    String currentSource = '';
    String currentTurn = '';
    OxMemoryLayer currentLayer = OxMemoryLayer.l1;
    final body = <String>[];

    void flush() {
      if (currentId.isEmpty) return;
      final content = body.join('\n').trim();
      if (content.isNotEmpty) {
        records.add(
          OxMemoryRecord(
            id: currentId,
            layer: currentLayer,
            content: content,
            sourceSession: currentSource,
            sourceTurnId: currentTurn,
            agentId: agentId,
          ),
        );
      }
      body.clear();
    }

    for (final raw in markdown.split('\n')) {
      final trimmed = raw.trim();

      if (trimmed.startsWith('## ')) {
        flush();
        currentId = trimmed.substring(3).split(' ').first.trim();
        currentSource = '';
        currentTurn = '';
        currentLayer = OxMemoryLayer.l1;
        continue;
      }

      if (trimmed.startsWith('- Source:')) {
        currentSource = trimmed.substring(9).trim();
        continue;
      }

      if (trimmed.startsWith('- Turn:')) {
        currentTurn = trimmed.substring(7).trim();
        continue;
      }

      if (trimmed.startsWith('- Layer:')) {
        currentLayer = OxMemoryLayer.fromKey(trimmed.substring(8).trim());
        continue;
      }

      // 旧格式：`- L1: 单行正文`。
      //
      // 旧格式里同一个 `## id` 下可以有多行 `- Lx:`，每行是一条独立记录
      // （同一 id 不同层级）。因此这里立即落一条记录，不并入正文块。
      if (trimmed.startsWith('- L') && currentId.isNotEmpty) {
        final colon = trimmed.indexOf(':');
        if (colon > 2) {
          final layerKey = trimmed.substring(2, colon).trim();
          final inline = trimmed.substring(colon + 1).trim();
          if (inline.isNotEmpty) {
            records.add(
              OxMemoryRecord(
                id: currentId,
                layer: OxMemoryLayer.fromKey(layerKey),
                content: inline,
                sourceSession: currentSource,
                sourceTurnId: currentTurn,
                agentId: agentId,
              ),
            );
          }
          continue;
        }
      }

      // 正文块：缩进 4 格的行（或空行）。
      if (raw.startsWith('    ')) {
        body.add(raw.substring(4));
      } else if (raw.trim().isEmpty) {
        // 空行：若正文已有内容，作为段落分隔保留；否则忽略。
        if (body.isNotEmpty) body.add('');
      }
    }

    flush();
    return records;
  }

  void dispose() {
    _fts.dispose();
  }
}
