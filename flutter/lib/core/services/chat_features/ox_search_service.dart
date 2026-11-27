import 'ox_search_text.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';

/// 搜索范围。
enum OxSearchScope {
  all('全部'),
  session('会话'),
  memory('记忆'),
  tool('工具');

  const OxSearchScope(this.label);

  final String label;
}

/// 一条搜索结果。
class OxSearchHit {
  const OxSearchHit({
    required this.id,
    required this.scope,
    required this.title,
    required this.locationPath,
    required this.snippet,
    this.score = 0.0,
    this.sessionId = '',
    this.messageId = '',
    this.memory,
    this.tool,
  });

  final String id;
  final OxSearchScope scope;
  final String title;

  /// 命中位置的可读路径，例如「会话 A > 第 3 条消息」。
  final String locationPath;

  /// 命中片段。
  final String snippet;

  /// 相关度 0..1。
  final double score;

  /// 会话命中时的会话标识。
  final String sessionId;

  /// 会话命中时的消息标识。
  final String messageId;
  final OxMemoryRecord? memory;
  final OxToolSpec? tool;
}

/// 跨会话、记忆与工具的统一检索。
///
/// 只读：不修改任何数据。空查询返回空结果，不做模糊兜底。
class OxSearchService {
  OxSearchService({
    required this.sessions,
    required this.messagesOf,
    required this.memoryStore,
    required this.toolRegistry,
    required this.agentId,
  });

  /// 可检索的会话：标识与标题。
  final List<({String id, String title})> Function() sessions;

  /// 取指定会话的消息：标识、是否用户、正文。
  final List<({String id, bool isUser, String text})> Function(String sessionId)
      messagesOf;

  final OxMemoryStore memoryStore;
  final OxToolRegistry toolRegistry;

  /// 当前 Agent，用于记忆归属过滤。
  final String Function() agentId;

  /// 执行检索。
  List<OxSearchHit> search(String query, OxSearchScope scope) {
    final q = query.trim();
    if (q.isEmpty) return const <OxSearchHit>[];

    final pattern = OxSearchText.literal(q);
    final hits = <OxSearchHit>[];

    if (scope == OxSearchScope.all || scope == OxSearchScope.session) {
      for (final session in sessions()) {
        final titleHit = pattern.hasMatch(session.title);
        if (titleHit) {
          hits.add(
            OxSearchHit(
              id: 's_${session.id}',
              scope: OxSearchScope.session,
              title: session.title,
              locationPath: '会话标题',
              snippet: session.title,
              score: 0.9,
              sessionId: session.id,
            ),
          );
        }
        final messages = messagesOf(session.id);
        for (var i = 0; i < messages.length; i++) {
          final m = messages[i];
          final match = pattern.firstMatch(m.text);
          if (match == null) continue;
          hits.add(
            OxSearchHit(
              id: 'm_${m.id}',
              scope: OxSearchScope.session,
              title: session.title,
              locationPath: '${session.title} > 第 ${i + 1} 条消息',
              snippet: OxSearchText.snippet(m.text, match),
              score: 0.85,
              sessionId: session.id,
              messageId: m.id,
            ),
          );
        }
      }
    }

    if (scope == OxSearchScope.all || scope == OxSearchScope.memory) {
      final owner = agentId();
      for (final record in memoryStore.recordsOf(owner)) {
        final match = pattern.firstMatch(record.content);
        if (match == null) continue;
        hits.add(
          OxSearchHit(
            id: 'mem_${record.id}_${record.layer.key}',
            scope: OxSearchScope.memory,
            memory: record,
            title: '${record.layer.label} · ${record.id}',
            locationPath: [
              '记忆 > ${record.layer.key}',
              if (record.recallPaused) '已暂停召回',
            ].join(' · '),
            snippet: OxSearchText.snippet(record.content, match),
            score: 0.8,
          ),
        );
      }
    }

    if (scope == OxSearchScope.all || scope == OxSearchScope.tool) {
      for (final tool in toolRegistry.tools) {
        final match = pattern.firstMatch(tool.description);
        if (match == null && ![
          tool.name, tool.displayName, tool.displaySource, tool.switchLabel,
          tool.displayPolicy.label, ...tool.permissions,
        ].any(pattern.hasMatch)) {
          continue;
        }
        hits.add(
          OxSearchHit(
            id: 'tool_${tool.name}',
            scope: OxSearchScope.tool,
            tool: tool,
            title: tool.displayName,
            locationPath: '${tool.displaySource} · 全局${tool.switchLabel} · ${tool.displayPolicy.label}',
            snippet: OxSearchText.snippet(tool.description, match),
            score: 0.75,
          ),
        );
      }
    }

    hits.sort((a, b) => b.score.compareTo(a.score));
    return hits;
  }

}
