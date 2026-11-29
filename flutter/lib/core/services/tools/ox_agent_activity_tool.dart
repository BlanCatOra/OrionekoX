import 'dart:convert';

import '../agent_accounts/ox_agent_account_models.dart';
import '../agent_accounts/ox_agent_accounts_service.dart';
import '../agents/ox_agent_day_timeline.dart';
import '../agents/ox_agent_reading_store.dart';
import '../attachments/ox_workspace_store.dart';
import 'ox_tool_registry.dart';

abstract final class OxAgentActivityTool {
  static const name = 'agent_activity';
  static const shareName = 'share_agent_artifact';
  static const traceSummary = '已查看个人空间';

  static const _defaultLimit = 8;
  static const _maxLimit = 15;
  static const _kinds = ['all', 'artifact', 'community', 'reading'];
  static const _communityActions = {
    OxAgentAccountAction.home,
    OxAgentAccountAction.draft,
    OxAgentAccountAction.publish,
    OxAgentAccountAction.discard,
  };
  static final _dateFormat = RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$');
  static final _artifactIdFormat = RegExp(r'^[0-9a-f]{64}$');

  static const spec = OxToolSpec(
    name: name,
    description:
        '查询当前 Agent 在指定日期发布的作品、社区活动和阅读。可用于回答今天做过什么或找回已发布作品。'
        '社区记录的 actor 表示实际执行者，occurred_at 为 UTC 时间。'
        'community_available 为 false 时，社区记录暂不可用。',
    source: OxToolSource.builtin,
    policy: OxToolPolicy.auto,
    inputSchema: {
      'type': 'object',
      'properties': {
        'date': {'type': 'string', 'description': '本机日期（YYYY-MM-DD），省略时查询今天。'},
        'kind': {
          'type': 'string',
          'enum': _kinds,
          'description': 'artifact 查询作品，community 查询社区活动，reading 查询阅读，默认 all。',
        },
        'limit': {
          'type': 'integer',
          'minimum': 1,
          'maximum': _maxLimit,
          'description': '返回最近几条记录，默认 $_defaultLimit 条。',
        },
      },
      'additionalProperties': false,
    },
  );

  static const shareSpec = OxToolSpec(
    name: shareName,
    description: '将当前 Agent 已发布的原作品附在本轮回复中，用户可以点开查看。',
    source: OxToolSource.builtin,
    policy: OxToolPolicy.auto,
    inputSchema: {
      'type': 'object',
      'properties': {
        'artifact_id': {
          'type': 'string',
          'description': 'agent_activity 返回的 artifact_id。',
        },
      },
      'required': ['artifact_id'],
      'additionalProperties': false,
    },
  );

  static Future<String> read(
    OxWorkspaceStore workspace,
    OxAgentAccountsService accounts,
    Map<String, dynamic> arguments, {
    required String agentId,
    required void Function() checkCurrent,
    DateTime? now,
    OxAgentReadingStore? reading,
  }) async {
    checkCurrent();
    if (arguments.keys.any(
      (key) => !const {'date', 'kind', 'limit'}.contains(key),
    )) {
      throw const FormatException('请检查 date、kind 和 limit 的填写。');
    }
    final kind = arguments.containsKey('kind') ? arguments['kind'] : 'all';
    if (!_kinds.contains(kind)) {
      throw const FormatException('kind 需为 all、artifact、community 或 reading。');
    }
    final limit = arguments.containsKey('limit')
        ? arguments['limit']
        : _defaultLimit;
    if (limit is! int || limit < 1 || limit > _maxLimit) {
      throw const FormatException('limit 需为 1 到 $_maxLimit 之间的整数。');
    }
    final local = (now ?? DateTime.now()).toLocal();
    final today = DateTime(local.year, local.month, local.day);
    final day = arguments.containsKey('date')
        ? _parseDate(arguments['date'], today)
        : today;
    final queryCommunity = kind == 'all' || kind == 'community';
    final queryReading = (kind == 'all' || kind == 'reading') && reading != null;
    final timeline = await OxAgentDayTimeline.read(
      agentId: agentId,
      day: day,
      workspace: kind == 'all' || kind == 'artifact' ? workspace : null,
      accounts: queryCommunity ? accounts : null,
      reading: queryReading ? reading : null,
    );
    checkCurrent();

    final events = timeline.events
        .map((event) => _describe(workspace, agentId, event))
        .nonNulls
        .take(limit + 1)
        .toList();
    final hasMore = events.length > limit;
    if (hasMore) events.removeLast();
    return jsonEncode({
      'date': _dateText(day),
      'events': events,
      'has_more': hasMore,
      if (queryCommunity) 'community_available': timeline.communityAvailable,
      if (queryReading) 'reading_available': timeline.readingAvailable,
    });
  }

  static OxWorkspaceArtifactLink share(
    OxWorkspaceStore workspace,
    Map<String, dynamic> arguments, {
    required String agentId,
    required void Function() checkCurrent,
  }) {
    checkCurrent();
    final id = arguments['artifact_id'];
    if (arguments.length != 1 ||
        id is! String ||
        id.length != 64 ||
        !_artifactIdFormat.hasMatch(id)) {
      throw const FormatException('请填写 agent_activity 返回的 artifact_id。');
    }
    final file = workspace.files
        .where((file) => file.publication?.id == id)
        .firstOrNull;
    final link = file == null ? null : _shareableLink(workspace, agentId, file);
    if (link == null) throw StateError('该作品当前不可用。');
    return link;
  }

  static bool canShare(
    OxWorkspaceStore workspace,
    String agentId,
    OxWorkspaceArtifactLink link,
  ) {
    final file = workspace.byPath(link.path);
    return file != null &&
        _shareableLink(workspace, agentId, file)?.id == link.id;
  }

  static Iterable<OxWorkspaceArtifactLink> linksInRead(String result) sync* {
    if (jsonDecode(result) case {'events': final List events}) {
      for (final event in events) {
        if (event case {
          'type': 'artifact',
          'artifact_id': final String id,
          'path': final String path,
        }) {
          final link = OxWorkspaceArtifactLink.read({'id': id, 'path': path});
          if (link != null) yield link;
        }
      }
    }
  }

  static OxWorkspaceArtifactLink? _shareableLink(
    OxWorkspaceStore workspace,
    String agentId,
    OxWorkspaceFile file,
  ) {
    final source = file.artifactSource;
    final publication = file.publication;
    if (!file.isArtifact ||
        !file.status.usable ||
        (file.origin != OxWorkspaceOrigin.agentModified &&
            file.origin != OxWorkspaceOrigin.userModified) ||
        source == null ||
        source.agentId != agentId ||
        source.sessionId.isEmpty ||
        source.messageId.isEmpty ||
        publication == null ||
        publication.versionDigest != source.digest ||
        OxWorkspacePublication.read(publication.toJson()) == null ||
        !identical(workspace.byPath(file.path), file)) {
      return null;
    }
    return OxWorkspaceArtifactLink.read({
      'id': publication.id,
      'path': file.path,
    });
  }

  static Map<String, Object>? _describe(
    OxWorkspaceStore workspace,
    String agentId,
    OxAgentDayEvent event,
  ) {
    switch (event) {
      case OxAgentDayArtifact(:final file):
        final link = _shareableLink(workspace, agentId, file);
        if (link == null) return null;
        return {
          'type': 'artifact',
          'artifact_id': link.id,
          'path': link.path,
          'occurred_at': _occurredAt(event.atMs),
        };
      case OxAgentDayCommunity(:final activity)
          when _communityActions.contains(activity.action):
        return {
          'type': 'community',
          'action': activity.action.name,
          'result': activity.result.name,
          'actor': activity.actor.name,
          'occurred_at': _occurredAt(event.atMs),
        };
      case OxAgentDayReading(event: final reading):
        return {
          'type': 'reading',
          'reading_id': reading.item.id,
          'title': reading.item.title,
          'state': reading.finished ? 'finished' : 'started',
          'occurred_at': _occurredAt(reading.atMs),
        };
      default:
        return null;
    }
  }

  static DateTime _parseDate(Object? value, DateTime today) {
    const invalid = FormatException('请填写 1970 年起且不晚于本机今天的有效日期（YYYY-MM-DD）。');
    if (value is! String ||
        value.length != 10 ||
        !_dateFormat.hasMatch(value)) {
      throw invalid;
    }
    final day = DateTime.parse(value);
    if (day.year < 1970 || day.isAfter(today) || _dateText(day) != value) {
      throw invalid;
    }
    return day;
  }

  static String _dateText(DateTime day) =>
      day.toIso8601String().substring(0, 10);

  static String _occurredAt(int atMs) =>
      DateTime.fromMillisecondsSinceEpoch(atMs, isUtc: true).toIso8601String();
}
