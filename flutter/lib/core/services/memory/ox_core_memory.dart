import 'ox_memory_record.dart';

/// API 对话常读的 L3 正文。预算与 Android 的核心记忆估算方式一致。
class OxCoreMemory {
  const OxCoreMemory._(this.records, this.tokens);

  static const maxEntries = 20;
  static const maxTokens = 2000;

  final List<OxMemoryRecord> records;
  List<String> get entries =>
      List.unmodifiable(records.map((r) => r.content.trim()));
  final int tokens;

  static int estimateTokens(String text) {
    var cjk = 0;
    for (final unit in text.codeUnits) {
      if (unit >= 0x4e00 && unit <= 0x9fff) cjk++;
    }
    return cjk + (text.length - cjk + 3) ~/ 4;
  }

  static bool hasSource(
    OxMemoryRecord record,
    bool Function(OxMemoryRecord)? available,
  ) =>
      !record.sourceDeleted &&
      (!record.hasImportedSource || record.sourceTurnId.isEmpty) &&
      (available?.call(record) ??
          (!record.requiresSourceReview &&
              record.sourceTurnId.isEmpty &&
              !record.sourceSession.startsWith('s_')));

  static bool sourceNeedsReview(
    OxMemoryRecord record,
    bool Function(OxMemoryRecord) available,
  ) =>
      record.isLongTerm &&
      record.requiresSourceReview &&
      !record.sourceDeleted &&
      !hasSource(record, available);

  static OxCoreMemory select(
    String agentId,
    Iterable<OxMemoryRecord> records, {
    bool Function(OxMemoryRecord)? sourceAvailable,
  }) {
    final entries = <OxMemoryRecord>[];
    final seen = <String>{};
    var tokens = 0;
    for (final record in records) {
      if (record.layer != OxMemoryLayer.l3 ||
          record.agentId != agentId || !record.canRecall) {
        continue;
      }
      final content = record.content.trim();
      if (content.isEmpty || seen.contains(content)) continue;
      final cost = estimateTokens(content);
      if (tokens + cost > maxTokens) continue;
      // 自由书写的来源标注保留；会话和消息引用交给聊天记录核对。
      if (!hasSource(record, sourceAvailable)) continue;
      seen.add(content);
      entries.add(record);
      tokens += cost;
      if (entries.length == maxEntries || tokens == maxTokens) break;
    }
    return OxCoreMemory._(List.unmodifiable(entries), tokens);
  }

  String get prompt => entries.isEmpty
      ? ''
      : '## 常驻记忆\n${entries.map((entry) => '- $entry').join('\n')}';
}
