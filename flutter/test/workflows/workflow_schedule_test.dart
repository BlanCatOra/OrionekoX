import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/workflows/ox_workflow_store.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  late Directory dir;
  late String path;
  late OxWorkflowStore store;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('ox_wf_due_');
    path = '${dir.path}/state.json';
    store = OxWorkflowStore.open(path);
  });
  tearDown(() {
    store.close();
    dir.deleteSync(recursive: true);
  });
  OxWorkflowRule rule(
    OxWorkflowTrigger trigger, {
    String agent = 'a',
    String name = '书目',
  }) => store.save(
    name: name,
    agent: agent,
    session: 's_$agent',
    prompt: '核对目录',
    trigger: trigger,
    minutes: trigger == OxWorkflowTrigger.interval ? 30 : 0,
  );
  const open = OxWorkflowPolicy(
    enabled: true,
    quietStart: 0,
    quietEnd: 0,
    intervalHours: 0,
  );
  test('第一版数据库的完整结果和归属在调度升级后保留', () {
    final stored = rule(OxWorkflowTrigger.manual);
    final id = store.enqueue(stored.id).id;
    expect(store.claim(id), isTrue);
    store.finish(id, OxWorkflowStatus.succeeded, text: '初版目录 · 完整');
    store.close();
    final old = sqlite3.open('$path.workflows.sqlite3');
    old.execute('''
      ALTER TABLE workflow_run DROP COLUMN notice;
      DROP TABLE workflow_unanswered;
      DROP TABLE workflow_sent;
      DROP TABLE workflow_schedule_meta;
      PRAGMA user_version=1;
    ''');
    old.close();
    store = OxWorkflowStore.open(path);
    final migrated = store.run(id)!;
    expect(migrated.result, '初版目录 · 完整');
    expect(migrated.session, stored.session);
    expect(migrated.agent, stored.agent);
    expect(migrated.notice, isEmpty);
    expect(store.policy.enabled, isFalse);
    store.recordNotice(id, '已发送系统通知');
    expect(store.run(id)!.notice, '已发送系统通知');
  });
  test('默认关闭，未授权的启动无动作；重复启动回执和系统重复派发只生成一轮', () {
    final start = rule(OxWorkflowTrigger.startup);
    expect(store.collectDue(DateTime.now(), startup: 'A'), isEmpty);
    store.savePolicy(open);
    final first = store.collectDue(DateTime.now(), startup: 'B').single;
    expect(store.collectDue(DateTime.now(), startup: 'B'), isEmpty);
    expect(store.claim(first), isTrue);
    store.finish(first, OxWorkflowStatus.succeeded, text: '书目');
    expect(store.collectDue(DateTime.now(), startup: 'B'), isEmpty);
    expect(store.history(start.id), hasLength(1));
    final periodic = rule(OxWorkflowTrigger.interval);
    final due = DateTime.fromMillisecondsSinceEpoch(periodic.nextMs!);
    expect(
      store.collectDue(due.subtract(const Duration(milliseconds: 1))),
      isEmpty,
    );
    final timed = store.collectDue(due.add(const Duration(hours: 3))).single;
    expect(store.run(timed)!.trigger, 'interval');
    expect(store.collectDue(due.add(const Duration(hours: 3))), isEmpty);
    expect(
      store.rule(periodic.id)!.nextMs,
      due.add(const Duration(hours: 3, minutes: 30)).millisecondsSinceEpoch,
    );
  });
  test('编辑表单打开期间发生到期调度，保存标题保留已推进的触发时间', () {
    store.savePolicy(open);
    final editing = rule(OxWorkflowTrigger.interval);
    final due = DateTime.fromMillisecondsSinceEpoch(editing.nextMs!);
    final run = store.collectDue(due).single;
    expect(store.claim(run), isTrue);
    store.finish(run, OxWorkflowStatus.succeeded, text: '目录已核对');
    final edited = store.save(
      original: editing,
      name: '修订书目',
      agent: editing.agent,
      session: editing.session,
      prompt: editing.prompt,
      trigger: editing.trigger,
      minutes: editing.minutes,
    );
    expect(
      edited.nextMs,
      due.add(const Duration(minutes: 30)).millisecondsSinceEpoch,
    );
    expect(store.collectDue(due), isEmpty);
    store.remove(edited);
    expect(store.rules(), isEmpty);
    expect(store.hasHistory, isTrue);
    expect(store.history(null).single.id, run);
  });
  test('同 Agent 多条规则提交后再次核对频次，单独 Agent、真实回复和撤销授权独立生效', () {
    store.savePolicy(
      const OxWorkflowPolicy(
        enabled: true,
        quietStart: 0,
        quietEnd: 0,
        intervalHours: 0,
        unansweredLimit: 1,
      ),
    );
    rule(OxWorkflowTrigger.startup);
    rule(OxWorkflowTrigger.startup, name: '索引');
    rule(OxWorkflowTrigger.startup, agent: 'b');
    final runs = store.collectDue(DateTime.now(), startup: 'B');
    expect(runs, hasLength(3));
    expect(store.claim(runs[0]), isTrue);
    store.finish(runs[0], OxWorkflowStatus.succeeded, text: '完成');
    expect(store.claim(runs[1]), isFalse);
    expect(store.run(runs[1])!.status, OxWorkflowStatus.skipped);
    expect(store.run(runs[1])!.detail, contains('未回复'));
    expect(store.claim(runs[2]), isTrue);
    store.finish(runs[2], OxWorkflowStatus.succeeded);
    store.humanTurn('a');
    final resumed = store.collectDue(DateTime.now(), startup: 'C');
    expect(resumed, hasLength(2));
    store.savePolicy(const OxWorkflowPolicy(enabled: true, allowChat: false));
    expect(store.claim(resumed.first), isFalse);
    expect(store.run(resumed.first)!.detail, contains('授权'));
    expect(store.nextDue(), isNull);
  });
  test('夜间安静时段和每日墙钟，旧授权与频次只迁移一次', () {
    store.importJavaPolicy({
      'enabled': true,
      'allow_chat': true,
      'quiet_start': 23,
      'quiet_end': 8,
      'daily_cap': 1,
      'min_interval_h': 0,
      'unanswered_limit': 3,
      'sent.a': DateTime.now().millisecondsSinceEpoch.toString(),
      'unanswered.a': 1,
    });
    final r = rule(OxWorkflowTrigger.startup);
    final late = DateTime(2026, 8, 2, 23, 25);
    expect(store.collectDue(late, startup: 'night'), isEmpty);
    expect(store.history(r.id).single.detail, contains('免打扰'));
    expect(
      OxWorkflowStore.nextTime(
        OxWorkflowTrigger.daily,
        540,
        DateTime(2026, 8, 1, 9),
      ),
      DateTime(2026, 8, 2, 9).millisecondsSinceEpoch,
    );
    store.savePolicy(open);
    store.importJavaPolicy({'enabled': false});
    expect(store.policy.enabled, isTrue);
    final db = sqlite3.open('$path.workflows.sqlite3');
    expect(db.select('SELECT count(*) AS n FROM workflow_sent').single['n'], 1);
    db.close();
  });
}
