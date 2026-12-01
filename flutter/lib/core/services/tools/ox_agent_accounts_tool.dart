import 'dart:convert';

import '../agent_accounts/ox_agent_account_models.dart';
import '../agent_accounts/ox_agent_accounts_service.dart';
import '../harness/harness_digest.dart';
import 'ox_tool_registry.dart';

abstract final class OxAgentAccountsTool {
  static const name = 'agent_accounts';

  static const spec = OxToolSpec(
    name: name,
    description:
        '使用当前 Agent 的账号。list 列出平台与授权。'
        'home 读取已连接的 Mastodon 关注流。'
        'draft 按账号保存供审阅的草稿。Mastodon 草稿可在账号页确认发布。',
    source: OxToolSource.builtin,
    policy: OxToolPolicy.auto,
    inputSchema: {
      'type': 'object',
      'properties': {
        'action': {
          'type': 'string',
          'enum': ['list', 'home', 'draft'],
        },
        'account_id': {'type': 'string', 'description': 'list 返回的账号 ID'},
        'limit': {'type': 'integer', 'minimum': 1, 'maximum': 12},
        'text': {'type': 'string', 'maxLength': 8000},
        'visibility': {
          'type': 'string',
          'enum': ['followers', 'unlisted', 'public'],
        },
      },
      'required': ['action'],
      'additionalProperties': false,
    },
  );

  static String draftId({
    required String agent,
    required String session,
    required String turn,
    required String call,
    required String sourceDigest,
  }) => OxHarnessDigest.sha256Hex(
    jsonEncode([name, agent, session, turn, call, sourceDigest]),
  );

  static Future<String> run(
    OxAgentAccountsService accounts,
    Map<String, dynamic> args, {
    required String agentId,
    required String sessionId,
    required String draftId,
    required bool workflow,
    required void Function() checkCurrent,
  }) async {
    final actor = workflow
        ? OxAgentAccountActor.workflow
        : OxAgentAccountActor.agent;
    checkCurrent();
    switch (args['action']) {
      case 'list':
        _requireOnly(args, const {'action'});
        final available = await accounts.available(agentId, actor);
        checkCurrent();
        return jsonEncode({
          'action': 'list',
          'accounts': [
            for (final account in available)
              {
                'id': account.id,
                'label': account.label,
                'instance': account.origin.host,
                'platform': account.platform.name,
                'mayRead': account.allowRead,
                'mayDraft': account.allowDrafts,
                'canPublish': account.platform.supportsPublishing,
              },
          ],
        });
      case 'home':
        _requireOnly(args, const {'action', 'account_id', 'limit'});
        final limit = args['limit'] ?? 6;
        if (limit is! int || limit < 1 || limit > 12) {
          throw const OxAgentAccountException('关注流数量应在 1 到 12 之间。');
        }
        final feed = await accounts.readHome(
          agentId: agentId,
          accountId: _accountId(args),
          sessionId: sessionId,
          actor: actor,
          limit: limit,
          checkCurrent: checkCurrent,
        );
        return jsonEncode({
          'action': 'home',
          'account': feed.account.label,
          'source': 'mastodon_timeline',
          'posts': feed.posts.map((post) => post.toJson()).toList(),
        });
      case 'draft':
        _requireOnly(args, const {
          'action',
          'account_id',
          'text',
          'visibility',
        });
        final text = args['text'];
        final mode = args['visibility'] ?? OxAgentPostVisibility.followers.name;
        final visibility = OxAgentPostVisibility.values
            .where((item) => item.name == mode)
            .firstOrNull;
        if (text is! String || visibility == null) {
          throw const OxAgentAccountException('请提供帖子正文并选择有效的可见范围。');
        }
        final draft = await accounts.saveDraft(
          agentId: agentId,
          accountId: _accountId(args),
          draftId: draftId,
          sessionId: sessionId,
          actor: actor,
          text: text,
          visibility: visibility,
          checkCurrent: checkCurrent,
        );
        return jsonEncode({
          'action': 'draft',
          'draft_id': draft.id,
          'account': draft.accountLabel,
          'state': draft.state.name,
          'visibility': draft.visibility.name,
        });
      default:
        throw const OxAgentAccountException('请选择 list、home 或 draft。');
    }
  }

  static String traceSummary(String result) {
    final value = jsonDecode(result) as Map;
    return switch (value['action']) {
      'list' => '找到 ${(value['accounts'] as List).length} 个已授权账号',
      'home' => '已读取 ${(value['posts'] as List).length} 条帖子',
      'draft' => switch (value['state']) {
        'sending' => '草稿正在发布',
        'failed' => '草稿待复核',
        'uncertain' => '待核对发布结果',
        'published' => '已收到发布回执',
        'discarded' => '草稿已丢弃',
        _ => '草稿待确认',
      },
      _ => '已完成账号操作',
    };
  }

  static String _accountId(Map<String, dynamic> args) {
    final id = args['account_id'];
    if (id is! String || id.isEmpty || id.length > 128) {
      throw const OxAgentAccountException('请选择 list 返回的账号 ID。');
    }
    return id;
  }

  static void _requireOnly(Map<String, dynamic> args, Set<String> fields) {
    if (args.keys.any((field) => !fields.contains(field))) {
      throw const OxAgentAccountException('请检查当前账号操作支持的参数。');
    }
  }
}
