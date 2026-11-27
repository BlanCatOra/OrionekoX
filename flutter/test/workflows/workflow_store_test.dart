import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/workflows/ox_workflow_store.dart';

void main() {
  test('间隔超出可表示的日期时保留原规则', () {
    final db = OxWorkflowStore.open(null);
    addTearDown(db.close);
    final initial = db.save(
      name: '章节',
      agent: 'a',
      session: 's',
      prompt: '列出章节',
      trigger: OxWorkflowTrigger.interval,
      minutes: 75,
    );
    expect(
      () => db.save(
        original: initial,
        name: '章节',
        agent: 'a',
        session: 's',
        prompt: '列出章节',
        trigger: OxWorkflowTrigger.interval,
        minutes: 9000000000000000000,
      ),
      throwsFormatException,
    );
    expect(db.rules().single.minutes, 75);
  });
  test('两次连接共享同一运行，迟到的结果或过期表单不能修改终态', () {
    final dir = Directory.systemTemp.createTempSync('ox_workflow_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/state.json';
    final a = OxWorkflowStore.open(path), b = OxWorkflowStore.open(path);
    addTearDown(a.close);
    addTearDown(b.close);
    final r = a.save(
      name: '校对',
      agent: 'a',
      session: 's',
      prompt: '初版',
      trigger: OxWorkflowTrigger.manual,
    );
    final first = a.enqueue(r.id);
    expect(b.enqueue(r.id).id, first.id);
    expect(a.claim(first.id), isTrue);
    expect(b.claim(first.id), isFalse);
    final edited = b.save(
      original: r,
      name: '新版',
      agent: 'a',
      session: 's',
      prompt: '改版',
      trigger: OxWorkflowTrigger.manual,
    );
    expect(() => a.remove(r), throwsStateError);
    expect(
      () => a.save(
        original: r,
        name: '过期',
        agent: 'a',
        session: 's',
        prompt: '旧内容',
        trigger: OxWorkflowTrigger.manual,
      ),
      throwsStateError,
    );
    expect(
      b.finish(first.id, OxWorkflowStatus.cancelled, text: '已收到的片段'),
      isTrue,
    );
    expect(
      a.finish(first.id, OxWorkflowStatus.succeeded, text: '迟到结果'),
      isFalse,
    );
    expect(a.run(first.id)!.prompt, '初版');
    final second = b.enqueue(r.id);
    expect(second.prompt, '改版');
    expect(second.id, isNot(first.id));
    a.claim(second.id);
    final full = List.filled(800, '原文\n').join();
    a.finish(second.id, OxWorkflowStatus.succeeded, text: full);
    b.remove(edited);
    expect(a.rules(), isEmpty);
    expect(a.history(r.id).map((r) => r.result), [full, '已收到的片段']);
    final reopened = OxWorkflowStore.open(path);
    addTearDown(reopened.close);
    expect(reopened.history(r.id).first.result, full);
  });

  test('旧版完整记录、预览与运行中回执分别保存，导入和删除可重试', () {
    final a = OxWorkflowStore.open(null);
    addTearDown(a.close);
    final body = List.filled(410, '音叉校准\n').join();
    final raw = jsonEncode([
      {
        'id': 'w1',
        'name': '校对',
        'agent_id': 'amy',
        'prompt': '核对清单',
        'enabled': true,
        'interval_minutes': 30,
        'daily_minute': 380,
        'next_run': 2000,
        'last_run': 1000,
        'last_result': '短预览…',
        'active_run': 'pending-one',
        'active_agent': 'old',
        'runs': [
          {'ts': 999, 'ok': true, 'text': body},
          {'text': '未知状态'},
        ],
      },
    ]);
    expect(a.importJava(raw), 1);
    expect(a.importJava(raw), 0);
    final rule = a.rules().single;
    expect(rule.agent, 'amy');
    expect(rule.session, isNull);
    expect(rule.trigger, OxWorkflowTrigger.daily);
    expect(rule.minutes, 380);
    expect(rule.legacyPreview, '短预览…');
    expect(rule.legacyLastMs, 1000);
    expect(() => a.enqueue(rule.id), throwsStateError);
    final runs = a.history(rule.id);
    expect(runs.map((r) => r.status), [
      OxWorkflowStatus.interrupted,
      OxWorkflowStatus.unknown,
      OxWorkflowStatus.succeeded,
    ]);
    expect(runs.first.agent, 'old');
    expect(runs.first.result, isNull);
    expect(runs.last.result, body);
    expect(runs.last.startedMs, isNull);
    expect(runs.last.prompt, isNull);
    expect(a.openRuns(), isEmpty);
    a.remove(rule);
    expect(a.importJava(raw), 0);
    expect(a.rules(), isEmpty);
    expect(() => a.importJava('{'), throwsFormatException);
  });
  test('原地升级从旧 Agent 私有日志的原始回执恢复，越界路径和工具中间帧不能匹配', () async {
    final root = Directory.systemTemp.createTempSync('ox_workflow_java_');
    addTearDown(() => root.deleteSync(recursive: true));
    final store = OxWorkflowStore.open('${root.path}/state.json');
    addTearDown(store.close);
    final dir = Directory('${root.path}/oxagents/desk')
      ..createSync(recursive: true);
    final wire = jsonEncode({'role': 'assistant', 'content': '校对后的完整原文'});
    final backup = File('${dir.path}/chat.json.bak')
      ..writeAsStringSync(
        jsonEncode([
          {'turn_id': 'matched', 'context_message': wire, 'ts': 70},
          {
            'turn_id': 'tool',
            'context_message': jsonEncode({
              'role': 'assistant',
              'content': '',
              'tool_calls': [],
            }),
          },
        ]),
      );
    File('${dir.path}/chat.json').writeAsStringSync('[]');
    final raw = jsonEncode([
      for (final pair in [
        ('match', 'desk', 'matched'),
        ('middle', 'desk', 'tool'),
        ('escape', '../desk', 'matched'),
      ])
        {'id': pair.$1, 'agent_id': pair.$2, 'active_run': pair.$3, 'runs': []},
    ]);
    expect(await store.importJavaInstallation(raw), 3);
    expect(
      store.history('java:match').single.status,
      OxWorkflowStatus.succeeded,
    );
    expect(store.history('java:match').single.result, '校对后的完整原文');
    expect(store.history('java:match').single.endedMs, 70);
    expect(
      store.history('java:middle').single.status,
      OxWorkflowStatus.interrupted,
    );
    expect(store.history('java:escape').single.result, isNull);
    expect(backup.existsSync(), isTrue);
    expect(await store.importJavaInstallation(raw), 0);
  });
}
