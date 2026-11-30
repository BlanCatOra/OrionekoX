import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/tools/ox_schedule_follow_up_tool.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/services/workflows/ox_workflow_store.dart';

void main() {
  const fields = {'title': ' 跟进发布进度 ', 'workspace_path': 'docs/发布计划.md'};

  test('内置工具的默认策略要求审批', () {
    final spec = OxScheduleFollowUpTool.spec;
    expect(spec.name, 'schedule_follow_up');
    expect(spec.source, OxToolSource.builtin);
    expect(spec.policy, OxToolPolicy.ask);
    expect(spec.requiredParameters, ['title']);
  });

  test('每日检查按本机分钟保存并显示 24 小时时间', () {
    final request = OxScheduleFollowUpTool.parse({
      ...fields,
      'contains': '发布进度',
      'daily_at': '09:05',
    });
    expect(request.title, '跟进发布进度');
    expect(request.trigger, OxWorkflowTrigger.daily);
    expect(request.minutes, 9 * 60 + 5);
    expect(request.timeLabel, '每日 09:05（本机时间）');
    expect(request.source.toJson(), {
      'workspace_path': fields['workspace_path'],
      'contains': '发布进度',
    });
  });

  test('间隔的上下限均为有效整数分钟', () {
    for (final minutes in [1, OxScheduleFollowUpTool.maxIntervalMinutes]) {
      final request = OxScheduleFollowUpTool.parse({
        'title': fields['title'],
        'url': 'https://updates.example.com/release',
        'interval_minutes': minutes,
      });
      expect(request.trigger, OxWorkflowTrigger.interval);
      expect(request.minutes, minutes);
      expect(request.timeLabel, '每 $minutes 分钟');
      expect(request.source.url?.host, 'updates.example.com');
    }
  });

  test('拒绝矛盾、缺失、非整分钟和超出范围的参数', () {
    final invalid = <Map<String, dynamic>>[
      fields,
      {...fields, 'daily_at': '06:00', 'interval_minutes': null},
      {'title': '无来源', 'daily_at': '06:00'},
      {...fields, 'url': 'https://updates.example.com', 'interval_minutes': 1},
      {...fields, 'interval_minutes': 1, 'repeat': true},
      for (final time in ['6:00', '24:00', '06:60', '06:00\n', '06:00Z', null])
        {...fields, 'daily_at': time},
      for (final minutes in [0, -1, '1', 1.0, 525601, null])
        {...fields, 'interval_minutes': minutes},
      for (final title in ['\u3000', '标题\n内容', '\u202e通知', '\uD800', '📌' * 81])
        {...fields, 'title': title, 'interval_minutes': 2},
    ];
    for (final input in invalid) {
      expect(
        () => OxScheduleFollowUpTool.parse(input),
        throwsFormatException,
        reason: '$input',
      );
    }
  });
}
