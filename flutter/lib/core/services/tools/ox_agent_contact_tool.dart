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
  bool Function()? Function(
    String agent,
    String session,
    List<String> interactions,
  )
  feedback,
});

abstract final class OxAgentContactTool {
  static const name = 'agent_contact';
  static const spec = OxToolSpec(
    name: name,
    source: OxToolSource.builtin,
    policy: OxToolPolicy.auto,
    description:
        '用户授权你安排本会话的主动联系。结合这轮互动和自己当下的感受，决定是否想稍后续聊。'
        '先 view 读计划和近期状态，同轮修改可省略 version。feel 表达自己的 feeling、想续聊的 topic 和 intent，不需设时间。'
        '每次都可用 ready 在 earliest 续聊或 plan 自选时间，无需等到空闲检查。遵守用户的频率、免扰和次数设置。limit 为 0 时不限制连续未回复次数。later 再等一段，none 暂不联系，无需话题。'
        'plan 指定明确时间，写明自己的 feeling、topic 和 at 或 delay_minutes。'
        'skip 本轮不发，cancel 仅在收到明确的暂停指令时使用。不要猜测用户的情绪或行踪。每轮用户消息重置计划。',
    inputSchema: {
      'type': 'object',
      'properties': {
        'action': {
          'type': 'string',
          'enum': ['view', 'feel', 'plan', 'skip', 'cancel'],
        },
        'version': {'type': 'string', 'description': '原样使用 view 返回的版本，或在本轮查看后省略。'},
        'intent': {
          'type': 'string',
          'enum': ['none', 'later', 'ready'],
        },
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
    if (next is! String) return '暂时不联系';
    final date = DateTime.parse(next).toLocal();
    return '计划在 ${date.toString().substring(0, 16)} 判断是否联系';
  }

  static ({
    String action,
    String version,
    String intent,
    String feeling,
    String topic,
    int? at,
  })
  parse(Map<String, dynamic> args) {
    final action = args['action'];
    final plan = action == 'plan';
    final feel = action == 'feel';
    final intent = args['intent'];
    if (feel && !const {'none', 'later', 'ready'}.contains(intent)) {
      throw const FormatException('请填写联系意愿 intent。');
    }
    final fields = {
      'action',
      if (action != 'view') 'version',
      if (plan) ...{'feeling', 'topic', 'at', 'delay_minutes'},
      if (feel) ...{'feeling', 'intent', 'topic'},
    };
    if (!const {'view', 'feel', 'plan', 'skip', 'cancel'}.contains(action) ||
        args.keys.any((k) => !fields.contains(k)) ||
        action != 'view' && args['version'] is! String) {
      throw const FormatException('请先 view 查看自己的计划，再提交该操作需要的字段。');
    }
    final request = !plan && !feel
        ? null
        : OxScheduleReminderTool.parse({
            'title': args['feeling'],
            'reminder': intent == 'none' && !args.containsKey('topic')
                ? '暂不联系'
                : args['topic'],
            if (feel) 'delay_minutes': 1,
            if (args.containsKey('at')) 'at': args['at'],
            if (args.containsKey('delay_minutes'))
              'delay_minutes': args['delay_minutes'],
          });
    return (
      action: action as String,
      version: args['version'] as String? ?? '',
      feeling: request?.title ?? '',
      topic: args.containsKey('topic') ? request?.reminder ?? '' : '',
      intent: feel ? intent as String : '',
      at: plan
          ? request?.timeAtConfirmation(DateTime.now()).millisecondsSinceEpoch
          : null,
    );
  }
}
