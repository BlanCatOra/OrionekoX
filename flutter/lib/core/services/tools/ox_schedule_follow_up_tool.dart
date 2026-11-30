import '../workflows/ox_follow_up_source.dart';
import '../workflows/ox_workflow_store.dart';
import 'ox_tool_registry.dart';

abstract final class OxScheduleFollowUpTool {
  static const name = 'schedule_follow_up';
  static const maxTitleLength = 80;
  static const maxIntervalMinutes = 525600;
  static const _dailyPattern = r'^(?:[01][0-9]|2[0-3]):[0-5][0-9]$';

  static const spec = OxToolSpec(
    name: name,
    description:
        '定期检查公开网页或共享工作区的文本文件，发现内容变化时在当前会话通知。'
        '用户确认后生效。请选择一个来源和一种检查时间。',
    source: OxToolSource.builtin,
    policy: OxToolPolicy.ask,
    inputSchema: {
      'type': 'object',
      'properties': {
        'title': {
          'type': 'string',
          'minLength': 1,
          'maxLength': maxTitleLength,
          'description': '一行跟进标题。',
        },
        'url': {
          'type': 'string',
          'maxLength': OxFollowUpSource.maxUrlLength,
          'description': '公开的 HTTP 或 HTTPS 地址，无账号信息、片段或跳转。',
        },
        'workspace_path': {
          'type': 'string',
          'maxLength': OxFollowUpSource.maxPathLength,
          'description': '共享工作区的文本文件路径。',
        },
        'contains': {
          'type': 'string',
          'minLength': 1,
          'maxLength': OxFollowUpSource.maxContainsLength,
          'description': '可选。仅跟进含有这段文字的行，区分大小写。',
        },
        'daily_at': {
          'type': 'string',
          'pattern': _dailyPattern,
          'description': '每天检查的本机时间，使用 HH:mm 格式。',
        },
        'interval_minutes': {
          'type': 'integer',
          'minimum': 1,
          'maximum': maxIntervalMinutes,
          'description': '两次检查之间的分钟数。',
        },
      },
      'required': ['title'],
      'additionalProperties': false,
      'minProperties': 3,
      'maxProperties': 4,
    },
  );

  static final _dailyFormat = RegExp(_dailyPattern);
  static final _invalidTitle = RegExp(
    r'[\x00-\x1f\x7f-\x9f\u061c\u200e\u200f\u2028-\u202e\u2066-\u2069\ud800-\udfff]',
    unicode: true,
  );

  static OxFollowUpRequest parse(Map<String, dynamic> arguments) {
    const fields = {
      'title',
      'url',
      'workspace_path',
      'contains',
      'daily_at',
      'interval_minutes',
    };
    if (arguments.keys.any((key) => !fields.contains(key))) {
      throw const FormatException('定时跟进包含无法识别的参数。');
    }
    final title = arguments['title'];
    if (title is! String ||
        title.length > maxTitleLength * 2 ||
        title.runes.length > maxTitleLength ||
        _invalidTitle.hasMatch(title) ||
        title.trim().isEmpty) {
      throw const FormatException('请填写 $maxTitleLength 字以内的单行跟进标题。');
    }
    final source = OxFollowUpSource.fromJson({
      for (final key in const ['url', 'workspace_path', 'contains'])
        if (arguments.containsKey(key)) key: arguments[key],
    });
    final hasDaily = arguments.containsKey('daily_at');
    if (hasDaily == arguments.containsKey('interval_minutes')) {
      throw const FormatException('请在 daily_at 和 interval_minutes 中选择一种检查时间。');
    }
    if (hasDaily) {
      final time = arguments['daily_at'];
      if (time is! String || time.length != 5 || !_dailyFormat.hasMatch(time)) {
        throw const FormatException('请用 HH:mm 格式填写每日检查时间。');
      }
      return OxFollowUpRequest._(
        title.trim(),
        source,
        OxWorkflowTrigger.daily,
        int.parse(time.substring(0, 2)) * 60 + int.parse(time.substring(3)),
      );
    }
    final interval = arguments['interval_minutes'];
    if (interval is! int || interval < 1 || interval > maxIntervalMinutes) {
      throw const FormatException(
        'interval_minutes 需为 1 到 $maxIntervalMinutes 之间的整数。',
      );
    }
    return OxFollowUpRequest._(
      title.trim(),
      source,
      OxWorkflowTrigger.interval,
      interval,
    );
  }
}

final class OxFollowUpRequest {
  const OxFollowUpRequest._(
    this.title,
    this.source,
    this.trigger,
    this.minutes,
  );

  final String title;
  final OxFollowUpSource source;
  final OxWorkflowTrigger trigger;
  final int minutes;

  String get timeLabel {
    if (trigger == OxWorkflowTrigger.interval) return '每 $minutes 分钟';
    final hour = (minutes ~/ 60).toString().padLeft(2, '0');
    final minute = (minutes % 60).toString().padLeft(2, '0');
    return '每日 $hour:$minute（本机时间）';
  }
}
