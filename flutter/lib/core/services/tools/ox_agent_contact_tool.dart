import 'dart:convert';

import 'ox_schedule_reminder_tool.dart';
import 'ox_tool_registry.dart';

typedef OxAgentContactBinding = ({
  bool Function(String agent, String session) available,
  String Function(
    String agent,
    String session,
    String turn,
    Map<String, dynamic> args,
  )
  execute,
  bool Function(String agent, String session) feedback,
});

abstract final class OxAgentContactTool {
  static const name = 'agent_contact';
  static const spec = OxToolSpec(
    name: name,
    source: OxToolSource.builtin,
    policy: OxToolPolicy.auto,
    description:
        '用户授权你安排本会话的主动联系。结合这轮互动和自己当下的感受，决定是否想稍后续聊。'
        '先 view 读计划和 version。plan 新建或改期，写明自己的 feeling、topic 和 at 或 delay_minutes。'
        'skip 本轮不发，cancel 仅在收到明确的暂停指令时使用。不要猜测用户的情绪或行踪。每轮用户消息重置计划。',
    inputSchema: {
      'type': 'object',
      'properties': {
        'action': {
          'type': 'string',
          'enum': ['view', 'plan', 'skip', 'cancel'],
        },
        'version': {'type': 'string'},
        'feeling': {'type': 'string', 'maxLength': 80},
        'topic': {'type': 'string', 'maxLength': 320},
        'at': {'type': 'string', 'description': '带时区的 ISO 8601 时间。'},
        'delay_minutes': {'type': 'integer', 'minimum': 1, 'maximum': 43200},
      },
      'required': ['action'],
      'additionalProperties': false,
    },
  );

  static String summary(Object? action, String output) {
    if (action == 'skip') return '已跳过本轮联系';
    if (action == 'cancel') return '已暂停主动联系';
    if (action == 'view') return '已查看联系计划';
    final next = (jsonDecode(output) as Map)['next'];
    if (next is! String) return '已更新联系计划';
    final date = DateTime.parse(next).toLocal();
    return '计划在 ${date.toString().substring(0, 16)} 判断是否联系';
  }

  static ({
    String action,
    String version,
    String feeling,
    String topic,
    int? at,
  })
  parse(Map<String, dynamic> args) {
    final action = args['action'];
    final plan = action == 'plan';
    final fields = {
      'action',
      if (action != 'view') 'version',
      if (plan) ...{'feeling', 'topic', 'at', 'delay_minutes'},
    };
    if (!const {'view', 'plan', 'skip', 'cancel'}.contains(action) ||
        args.keys.any((k) => !fields.contains(k)) ||
        action != 'view' && args['version'] is! String) {
      throw const FormatException('请先 view 查看自己的计划，修改时提供 version。');
    }
    final request = !plan
        ? null
        : OxScheduleReminderTool.parse({
            'title': args['feeling'],
            'reminder': args['topic'],
            if (args.containsKey('at')) 'at': args['at'],
            if (args.containsKey('delay_minutes'))
              'delay_minutes': args['delay_minutes'],
          });
    return (
      action: action as String,
      version: args['version'] as String? ?? '',
      feeling: request?.title ?? '',
      topic: request?.reminder ?? '',
      at: request?.timeAtConfirmation(DateTime.now()).millisecondsSinceEpoch,
    );
  }
}
