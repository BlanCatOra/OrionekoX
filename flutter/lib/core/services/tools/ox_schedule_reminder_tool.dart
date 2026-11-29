import 'ox_tool_registry.dart';

abstract final class OxScheduleReminderTool {
  static const name = 'schedule_reminder';
  static const maxTitleLength = 80;
  static const maxReminderLength = 320;
  static const maxDelayMinutes = 525600;

  static const _atPattern =
      r'^([0-9]{4})-([0-9]{2})-([0-9]{2})'
      r'T(?:[01][0-9]|2[0-3]):[0-5][0-9]'
      r'(?::[0-5][0-9](?:[.,][0-9]{1,6})?)?'
      r'(?:Z|[+-](?:[01][0-9]|2[0-3])(?::?[0-5][0-9])?)$';

  static const spec = OxToolSpec(
    name: name,
    description: '预约一次提醒，用户确认后生效。填写标题和提醒内容，并从 at 和 delay_minutes 中选择一个。',
    source: OxToolSource.builtin,
    policy: OxToolPolicy.ask,
    inputSchema: {
      'type': 'object',
      'properties': {
        'title': {
          'type': 'string',
          'minLength': 1,
          'maxLength': maxTitleLength,
          'description': '一行提醒标题。',
        },
        'reminder': {
          'type': 'string',
          'minLength': 1,
          'maxLength': maxReminderLength,
          'description': '一行提醒内容。',
        },
        'at': {
          'type': 'string',
          'pattern': _atPattern,
          'description': '带时区偏移的 ISO 8601 日期时间，例如 2026-12-01T09:00:00+08:00。',
        },
        'delay_minutes': {
          'type': 'integer',
          'minimum': 1,
          'maximum': maxDelayMinutes,
          'description': '从用户确认时起等待的分钟数。',
        },
      },
      'required': ['title', 'reminder'],
      'additionalProperties': false,
      'minProperties': 3,
      'maxProperties': 3,
    },
  );

  static final _atFormat = RegExp(_atPattern);
  static final _invalidText = RegExp(
    r'[\x00-\x1f\x7f-\x9f\u061c\u200e\u200f\u2028-\u202e\u2066-\u2069\ud800-\udfff]',
    unicode: true,
  );

  static OxReminderRequest parse(Map<String, dynamic> arguments) {
    const fields = {'title', 'reminder', 'at', 'delay_minutes'};
    if (arguments.keys.any((key) => !fields.contains(key))) {
      throw const FormatException('提醒参数只接受 title、reminder、at 和 delay_minutes。');
    }
    final hasAt = arguments.containsKey('at');
    if (hasAt == arguments.containsKey('delay_minutes')) {
      throw const FormatException('请在 at 和 delay_minutes 中选择一种提醒时间。');
    }
    final title = _readText(arguments['title'], '提醒标题', maxTitleLength);
    final reminder = _readText(
      arguments['reminder'],
      '提醒内容',
      maxReminderLength,
    );
    if (hasAt) {
      return OxReminderRequest._absolute(
        title,
        reminder,
        _readAt(arguments['at']),
      );
    }
    final minutes = arguments['delay_minutes'];
    if (minutes is! int || minutes < 1 || minutes > maxDelayMinutes) {
      throw const FormatException(
        'delay_minutes 需为 1 到 $maxDelayMinutes 之间的整数。',
      );
    }
    return OxReminderRequest._relative(title, reminder, minutes);
  }

  static String _readText(Object? value, String label, int maxLength) {
    if (value is! String ||
        value.length > maxLength * 2 ||
        value.runes.length > maxLength ||
        _invalidText.hasMatch(value)) {
      throw FormatException('请填写 $maxLength 字以内的单行$label。');
    }
    final text = value.trim();
    if (text.isEmpty) throw FormatException('请填写$label。');
    return text;
  }

  static DateTime _readAt(Object? value) {
    const invalid = FormatException('请提供带时区偏移的有效 ISO 8601 日期时间。');
    if (value is! String) throw invalid;
    final match = _atFormat.firstMatch(value);
    if (match == null || match.end != value.length) throw invalid;
    final year = int.parse(match[1]!);
    final month = int.parse(match[2]!);
    final day = int.parse(match[3]!);
    final date = DateTime.utc(year, month, day);
    if (date.month != month || date.day != day) throw invalid;
    return DateTime.parse(value);
  }
}

final class OxReminderRequest {
  const OxReminderRequest._absolute(
    this.title,
    this.reminder,
    DateTime this._at,
  ) : _delayMinutes = null;

  const OxReminderRequest._relative(
    this.title,
    this.reminder,
    int this._delayMinutes,
  ) : _at = null;

  final String title;
  final String reminder;
  final DateTime? _at;
  final int? _delayMinutes;

  /// 生成确认时的触发时间。相对时间从传入的确认时间起算。
  DateTime scheduledAt(DateTime now) {
    final scheduled = timeAtConfirmation(now);
    if (!scheduled.isAfter(now)) {
      throw const FormatException('提醒时间已过，请选择将来的时间。');
    }
    return scheduled;
  }

  /// 存储层先查审批回执，再判断时间是否可创建新提醒。
  DateTime timeAtConfirmation(DateTime now) =>
      _at ?? now.add(Duration(minutes: _delayMinutes!));

  String get timeLabel {
    if (_at case final at?) return '${oxReminderTimeLabel(at)}（本机时间）';
    final delay = Duration(minutes: _delayMinutes!);
    final days = delay.inDays;
    final hours = delay.inHours % Duration.hoursPerDay;
    final minutes = delay.inMinutes % Duration.minutesPerHour;
    final parts = [
      if (days > 0) '$days 天',
      if (hours > 0) '$hours 小时',
      if (minutes > 0) '$minutes 分钟',
    ];
    return '确认后 ${parts.join(' ')}';
  }
}

String oxReminderTimeLabel(DateTime at) {
  final local = at.toLocal();
  String twoDigits(int number) => number.toString().padLeft(2, '0');
  final hour = twoDigits(local.hour);
  final minute = twoDigits(local.minute);
  final microseconds =
      local.millisecond * Duration.microsecondsPerMillisecond +
      local.microsecond;
  final seconds = local.second == 0 && microseconds == 0
      ? ''
      : ':${twoDigits(local.second)}';
  final fraction = microseconds == 0
      ? ''
      : '.${microseconds.toString().padLeft(6, '0').replaceFirst(RegExp(r'0+$'), '')}';
  return '${local.year}年${local.month}月${local.day}日 $hour:$minute$seconds$fraction';
}
