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
  test('单项授权只对当前规则生效，重新绑定或关闭自动写入撤销授权', () {
    store.savePolicy(const OxWorkflowPolicy(quietStart: 0, quietEnd: 0));
    rule(OxWorkflowTrigger.startup);
    rule(OxWorkflowTrigger.interval);
    OxWorkflowRule save({OxWorkflowRule? previous, String session = 'a', bool grant = true}) =>
        store.save(original: previous, name: '联系', agent: 'a', session: session,
          prompt: '问候', trigger: OxWorkflowTrigger.idle, minutes: 45, grantContact: grant);
    final contact = save();
    expect(store.policy.enabled, isFalse);
    expect(store.scopedContacts, 1);
    expect(store.nextDue(), contact.nextMs);
    final due = DateTime.fromMillisecondsSinceEpoch(contact.nextMs!);
    final id = store.collectDue(due, startup: 'opened').single;
    final edited = save(previous: contact, session: 'other', grant: false);
    expect(store.claim(id), isFalse);
    expect(store.scopedContacts, 0);
    expect(store.nextDue(), isNull);
    final rebound = save(previous: edited, session: 'other');
    expect(store.contactEnabled(rebound.id), isTrue);
    store.savePolicy(const OxWorkflowPolicy(allowChat: false));
    expect(store.contactEnabled(rebound.id), isFalse);
    expect(() => save(previous: rebound), throwsStateError);
    store.savePolicy(const OxWorkflowPolicy());
    expect(store.scopedContacts, 0);
    expect(store.nextDue(), isNull);
  });

  test('重复联系延长冷却，重开保留次数，聊过重置，失败后停止', () {
    store.savePolicy(const OxWorkflowPolicy(quietStart: 0, quietEnd: 0, intervalHours: 0));
    final r = store.save(name: '消息', agent: 'a', session: 'owner', prompt: '聊聊',
      trigger: OxWorkflowTrigger.idle, minutes: 15, maxContacts: 3, grantContact: true);
    DateTime due() => DateTime.fromMillisecondsSinceEpoch(store.nextDue()!);
    String deliver() {
      final at = due();
      final id = store.collectDue(at).single;
      expect(store.collectDue(at), isEmpty);
      expect(store.claim(id, time: at), isTrue);
      expect(store.finish(id, OxWorkflowStatus.succeeded, text: '问候'), isTrue);
      return id;
    }
    final first = due();
    deliver();
    expect(due().difference(first).inMinutes, 60);
    store.close();
    store = OxWorkflowStore.open(path);
    expect(store.contactCount(r.id), 1);
    final second = due();
    deliver();
    expect(due().difference(second).inMinutes, 120);
    deliver();
    expect(store.nextDue(), isNull);
    expect(store.contactCount(r.id), 3);
    final human = second.add(const Duration(hours: 5));
    store.humanTurn('a', time: human);
    expect(store.contactCount(r.id), 0);
    expect(due().difference(human).inMinutes, 15);
    final id = store.collectDue(due()).single;
    store.finish(id, OxWorkflowStatus.failed);
    expect(store.nextDue(), isNull);
  });

  test('主动联系遵守跨午夜免扰，编辑中顺延，返聊取消排队，每次空闲只运行一次', () {
    store.savePolicy(const OxWorkflowPolicy(enabled: true, intervalHours: 0));
    OxWorkflowRule contact() => store.save(
      name: '联系', agent: 'a', session: 's_a', prompt: '问候',
      trigger: OxWorkflowTrigger.idle, minutes: 60, maxContacts: 1,
    );
    final saved = contact();
    expect(contact, throwsStateError);
    final day = DateTime.now().add(const Duration(days: 2));
    DateTime at(int hour, [int minute = 0]) =>
        DateTime(day.year, day.month, day.day, hour, minute);
    store.humanTurn('a', time: at(22));
    store.humanTurn('b', time: at(22, 50));
    expect(store.nextDue(), at(23).millisecondsSinceEpoch);
    expect(store.collectDue(at(23)), isEmpty);
    expect(store.nextDue(), at(32).millisecondsSinceEpoch);
    expect(store.collectDue(at(32), composing: 's_a'), isEmpty);
    final queued = store.collectDue(at(32, 15)).single;
    store.humanTurn('a', time: at(32, 16));
    expect(store.claim(queued, time: at(32, 17)), isFalse);
    expect(store.run(queued)!.status, OxWorkflowStatus.skipped);
    expect(store.collectDue(at(33, 15)), isEmpty);
    final id = store.collectDue(at(33, 16)).single;
    expect(store.claim(id, time: at(33, 16)), isTrue);
    expect(store.finish(id, OxWorkflowStatus.succeeded, text: '最近好吗'), isTrue);
    store.close();
    store = OxWorkflowStore.open(path);
    expect(store.collectDue(at(80)), isEmpty);
    expect(store.rule(saved.id)!.nextMs, isNull);
    expect(store.pendingContactNotices().single.id, id);
    store.recordNotice(id, '通知已关闭');
    expect(store.pendingContactNotices(), isEmpty);
    store.humanTurn('a', time: at(80, 30));
    expect(store.nextDue(), at(81, 30).millisecondsSinceEpoch);
  });

  test('第一版数据库的完整结果和归属在调度升级后保留', () {
    final stored = rule(OxWorkflowTrigger.manual);
    final id = store.enqueue(stored.id).id;
    expect(store.claim(id), isTrue);
    store.finish(id, OxWorkflowStatus.succeeded, text: '初版目录 · 完整');
    store.close();
    final old = sqlite3.open('$path.workflows.sqlite3');
    old.execute('''
      DROP INDEX workflow_one_open;
      CREATE UNIQUE INDEX workflow_one_open ON workflow_run(rule)
        WHERE status IN ('queued','running','approval');
      DROP INDEX workflow_once_source;
      DROP INDEX workflow_once_run;
      DROP INDEX workflow_follow_up_source;
      ALTER TABLE workflow_rule DROP COLUMN once_at_ms;
      ALTER TABLE workflow_rule DROP COLUMN once_source_key;
      ALTER TABLE workflow_rule DROP COLUMN publication_boundary;
      ALTER TABLE workflow_run DROP COLUMN publication;
      ALTER TABLE workflow_run DROP COLUMN notice;
      ALTER TABLE workflow_rule DROP COLUMN follow_up;
      ALTER TABLE workflow_rule DROP COLUMN follow_up_source_key;
      ALTER TABLE workflow_rule DROP COLUMN follow_up_baseline;
      ALTER TABLE workflow_run DROP COLUMN follow_up;
      ALTER TABLE workflow_run DROP COLUMN follow_up_digest;
      ALTER TABLE workflow_run DROP COLUMN rule_revision;
      DROP TABLE workflow_unanswered;
      DROP TABLE workflow_sent;
      DROP TABLE workflow_schedule_meta;
      PRAGMA user_version=1;
    ''');
    old.close();
    final archive = OxWorkflowBackup.decode(OxWorkflowBackup.snapshot(path))!;
    expect(archive.runs.single['result'], '初版目录 · 完整');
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

  test('作品排队沿用免打扰和频次，规则修改及重启后同一发布只消耗一次', () {
    OxWorkflowPublicationEvent event(
      int id, {
      int? at,
      String session = 's_a',
    }) => OxWorkflowPublicationEvent(
      id: id.toString().padLeft(64, '0'),
      publishedAtMs: at ?? DateTime.now().millisecondsSinceEpoch,
      versionDigest: 'a' * 64,
      name: 'Catalog $id.md',
      agent: 'a',
      session: session,
      messageId: 'reply',
    );
    final old = event(1, at: DateTime.now().millisecondsSinceEpoch - 3600000);
    final one = rule(OxWorkflowTrigger.artifactPublished);
    final two = rule(OxWorkflowTrigger.artifactPublished, name: '索引');
    expect(store.collectPublications([old]), isFalse);
    final hour = DateTime.now().hour;
    store.savePolicy(
      OxWorkflowPolicy(
        enabled: true,
        quietStart: (hour + 23) % 24,
        quietEnd: (hour + 1) % 24,
      ),
      existingPublications: [old],
    );
    final a = event(2), b = event(3), c = event(4);
    final events = [old, event(5, session: 'other'), a, b, c];
    expect(store.collectPublications(events), isTrue);
    expect(store.history(two.id), isEmpty);
    final [first, next, last] = store.openRuns();
    expect(first.publication!.id, a.id);
    expect(next.publication!.id, b.id);
    expect(last.publication!.id, c.id);
    expect(store.claim(first.id), isFalse);
    expect(store.run(first.id)!.status, OxWorkflowStatus.queued);
    expect(store.run(first.id)!.detail, contains('免打扰'));
    expect(
      store.publicationWait(first, DateTime.now())?.reconsiderMs,
      DateTime(
        DateTime.now().year,
        DateTime.now().month,
        DateTime.now().day,
        hour + 1,
      ).millisecondsSinceEpoch,
    );

    store.savePolicy(
      const OxWorkflowPolicy(
        enabled: true,
        quietStart: 0,
        quietEnd: 0,
        intervalHours: 0,
        dailyCap: 1,
      ),
    );
    expect(store.claim(first.id), isTrue);
    expect(store.claim(next.id), isFalse);
    expect(store.run(next.id)!.status, OxWorkflowStatus.queued);
    store.finish(first.id, OxWorkflowStatus.succeeded, text: '书目已确认');
    expect(store.claim(next.id), isFalse);
    expect(store.run(next.id)!.detail, contains('今天'));

    store.savePolicy(
      const OxWorkflowPolicy(
        enabled: true,
        quietStart: 0,
        quietEnd: 0,
        intervalHours: 1,
      ),
    );
    expect(store.claim(next.id), isFalse);
    expect(store.run(next.id)!.detail, contains('最小间隔'));
    store.savePolicy(
      const OxWorkflowPolicy(
        enabled: true,
        quietStart: 0,
        quietEnd: 0,
        intervalHours: 0,
        unansweredLimit: 1,
      ),
    );
    expect(store.claim(next.id), isFalse);
    expect(store.run(next.id)!.detail, contains('未回复'));
    expect(
      store.publicationWait(next, DateTime.now())?.reconsiderMs,
      next.publication!.expiresMs,
    );
    store.humanTurn('a');
    expect(store.claim(next.id), isTrue);
    store.finish(next.id, OxWorkflowStatus.succeeded, text: '下一份已确认');

    store.save(
      original: one,
      name: one.name,
      agent: one.agent,
      session: one.session,
      prompt: '核对新版目录',
      trigger: one.trigger,
    );
    expect(store.run(last.id)!.status, OxWorkflowStatus.skipped);
    store.close();
    store = OxWorkflowStore.open(path);
    expect(store.collectPublications(events), isFalse);
    expect(store.history(one.id), hasLength(3));
    expect(store.history(two.id), isEmpty);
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
