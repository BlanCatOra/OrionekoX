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
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const <OxSearchHit>[];

    final hits = <OxSearchHit>[];

    if (scope == OxSearchScope.all || scope == OxSearchScope.session) {
      for (final session in sessions()) {
        final titleHit = session.title.toLowerCase().contains(q);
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
          if (!m.text.toLowerCase().contains(q)) continue;
          hits.add(
            OxSearchHit(
              id: 'm_${m.id}',
              scope: OxSearchScope.session,
              title: session.title,
              locationPath: '${session.title} > 第 ${i + 1} 条消息',
              snippet: _snippetAround(m.text, q),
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
        if (!record.content.toLowerCase().contains(q)) continue;
        hits.add(
          OxSearchHit(
            id: 'mem_${record.id}_${record.layer.key}',
            scope: OxSearchScope.memory,
            memory: record,
            title: '${record.layer.label} · ${record.id}',
            locationPath: '记忆 > ${record.layer.key}',
            snippet: _snippetAround(record.content, q),
            score: 0.8,
          ),
        );
      }
    }

    if (scope == OxSearchScope.all || scope == OxSearchScope.tool) {
      for (final tool in toolRegistry.tools) {
        final haystack =
            '${tool.name} ${tool.description} ${tool.permissions.join(' ')}'
                .toLowerCase();
        if (!haystack.contains(q)) continue;
        hits.add(
          OxSearchHit(
            id: 'tool_${tool.name}',
            scope: OxSearchScope.tool,
            title: tool.name,
            locationPath: '工具 > ${tool.source.label}',
            snippet: tool.description.isEmpty ? tool.name : tool.description,
            score: 0.75,
          ),
        );
      }
    }

    hits.sort((a, b) => b.score.compareTo(a.score));
    return hits;
  }

  /// 取命中词附近的片段，避免整段正文塞进结果。
  String _snippetAround(String text, String query) {
    final lower = text.toLowerCase();
    final index = lower.indexOf(query);
    if (index < 0) return text.length > 80 ? '${text.substring(0, 80)}…' : text;
    final start = index - 30 < 0 ? 0 : index - 30;
    final end = index + query.length + 50;
    final slice = text.substring(start, end > text.length ? text.length : end);
    final prefix = start > 0 ? '…' : '';
    final suffix = end < text.length ? '…' : '';
    return '$prefix$slice$suffix';
  }
}
