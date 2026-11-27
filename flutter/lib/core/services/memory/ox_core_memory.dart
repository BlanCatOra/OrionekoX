import 'ox_memory_record.dart';

/// API 对话常读的 L3 正文。预算与 Android 的核心记忆估算方式一致。
class OxCoreMemory {
  const OxCoreMemory._(this.entries, this.tokens);

  static const maxEntries = 20;
  static const maxTokens = 2000;

  final List<String> entries;
  final int tokens;

  static int estimateTokens(String text) {
    var cjk = 0;
    for (final unit in text.codeUnits) {
      if (unit >= 0x4e00 && unit <= 0x9fff) cjk++;
    }
    return cjk + (text.length - cjk + 3) ~/ 4;
  }

  static OxCoreMemory select(
    String agentId,
    Iterable<OxMemoryRecord> records, {
    bool Function(OxMemoryRecord)? sourceAvailable,
  }) {
    final entries = <String>[];
    final seen = <String>{};
    var tokens = 0;
    for (final record in records) {
      if (record.layer != OxMemoryLayer.l3 ||
          record.agentId != agentId ||
          record.javaSource?.sourceDeleted == true ||
          (record.javaSource != null && record.sourceTurnId.isNotEmpty)) {
        continue;
      }
      final content = record.content.trim();
      if (content.isEmpty || seen.contains(content)) continue;
      final cost = estimateTokens(content);
      if (tokens + cost > maxTokens) continue;
      // 自由书写的来源标注保留；会话和消息引用交给聊天记录核对。
      final available =
          sourceAvailable?.call(record) ??
          (record.sourceTurnId.isEmpty &&
              !record.sourceSession.startsWith('s_'));
      if (!available) continue;
      seen.add(content);
      entries.add(content);
      tokens += cost;
      if (entries.length == maxEntries || tokens == maxTokens) break;
    }
    return OxCoreMemory._(List.unmodifiable(entries), tokens);
  }

  String get prompt => entries.isEmpty
      ? ''
      : '## 常驻记忆\n${entries.map((entry) => '- $entry').join('\n')}';
}
