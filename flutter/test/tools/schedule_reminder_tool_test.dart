import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/tools/ox_schedule_reminder_tool.dart';

void main() {
  const text = {'title': '领取包裹', 'reminder': '带上取件码'};

  test('绝对时间按明确时区换算并校验确认时尚未到期', () {
    final request = OxScheduleReminderTool.parse({
      ...text,
      'at': '2032-02-29T09:15:30.123456+08:30',
    });
    final when = DateTime.utc(2032, 2, 29, 0, 45, 30, 123, 456);
    expect(request.scheduledAt(DateTime.utc(2032, 2, 28)), when);
    expect(() => request.scheduledAt(when), throwsFormatException);
    expect(
      () => request.scheduledAt(when.add(const Duration(microseconds: 1))),
      throwsFormatException,
    );

    final fromNegativeOffset = OxScheduleReminderTool.parse({
      ...text,
      'at': '2032-03-01T01:05-0330',
    });
    expect(
      fromNegativeOffset.scheduledAt(when),
      DateTime.utc(2032, 3, 1, 4, 35),
    );

    final local = DateTime(2032, 3, 1, 7, 5);
    final sameLocalTime = OxScheduleReminderTool.parse({
      ...text,
      'at': local.toUtc().toIso8601String(),
    });
    expect(sameLocalTime.timeLabel, '2032年3月1日 07:05（本机时间）');
  });

  test('拒绝缺少时区、无效日期和会发生溢出的时间', () {
    for (final at in [
      '2032-02-29T09:15:00',
      '2100-02-29T09:15:00Z',
      '2032-02-30T09:15:00Z',
      '2032-01-00T09:15:00Z',
      '2032-13-01T09:15:00Z',
      '2032-02-29T24:00:00Z',
      '2032-02-29T09:60:00Z',
      '2032-02-29T09:15:60Z',
      '2032-02-29T09:15:00+24:00',
      '2032-02-29T09:15:00-08:60',
      '2032-02-29T09:15:00Z\n',
    ]) {
      expect(
        () => OxScheduleReminderTool.parse({...text, 'at': at}),
        throwsFormatException,
        reason: at,
      );
    }
  });

  test('相对时间从每次传入的确认时刻起算', () {
    final request = OxScheduleReminderTool.parse({
      'title': '  领取包裹  ',
      'reminder': ' 带上取件码 ',
      'delay_minutes': 1505,
    });
    final confirmedAt = DateTime.utc(2032, 1, 1, 10, 5, 17);
    expect(request.title, '领取包裹');
    expect(request.reminder, '带上取件码');
    expect(request.timeLabel, '确认后 1 天 1 小时 5 分钟');
    expect(
      request.scheduledAt(confirmedAt),
      DateTime.utc(2032, 1, 2, 11, 10, 17),
    );
    expect(
      request.scheduledAt(confirmedAt.add(const Duration(minutes: 10))),
      DateTime.utc(2032, 1, 2, 11, 20, 17),
    );
    final longest = OxScheduleReminderTool.parse({
      ...text,
      'delay_minutes': OxScheduleReminderTool.maxDelayMinutes,
    });
    expect(longest.timeLabel, '确认后 365 天');
  });

  test('相对分钟必须为整数且时间字段只能填写一种', () {
    for (final minutes in [null, 0, -1, 1.0, '1', 525601]) {
      expect(
        () => OxScheduleReminderTool.parse({...text, 'delay_minutes': minutes}),
        throwsFormatException,
        reason: '$minutes',
      );
    }
    expect(() => OxScheduleReminderTool.parse(text), throwsFormatException);
    expect(
      () => OxScheduleReminderTool.parse({
        ...text,
        'at': '2032-02-29T09:15Z',
        'delay_minutes': null,
      }),
      throwsFormatException,
    );
    expect(
      () => OxScheduleReminderTool.parse({
        ...text,
        'delay_minutes': 1,
        'repeat': true,
      }),
      throwsFormatException,
    );
  });

  test('标题与内容按 Unicode 字符数限长并拒绝控制字符', () {
    final title = '📦' * OxScheduleReminderTool.maxTitleLength;
    final request = OxScheduleReminderTool.parse({
      ...text,
      'title': title,
      'delay_minutes': 1,
    });
    expect(request.title, title);
    expect(request.timeLabel, '确认后 1 分钟');
    for (final invalid in [
      {'title': '$title📦'},
      {'title': '　'},
      {'title': '列车\n时刻'},
      {'title': '取件\u202e下午'},
      {'reminder': '码\x00失效'},
      {'reminder': '追踪\uD800进度'},
      {'reminder': '件' * (OxScheduleReminderTool.maxReminderLength + 1)},
      {'reminder': null},
    ]) {
      expect(
        () => OxScheduleReminderTool.parse({
          ...text,
          ...invalid,
          'delay_minutes': 1,
        }),
        throwsFormatException,
      );
    }
  });
}
