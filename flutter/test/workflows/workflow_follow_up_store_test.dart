import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/workflows/ox_follow_up_source.dart';
import 'package:orionekox/core/services/workflows/ox_workflow_store.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  const enabled = OxWorkflowPolicy(
    enabled: true,
    quietStart: 0,
    quietEnd: 0,
    intervalHours: 0,
    dailyCap: 1,
  );
  final source = OxFollowUpSource.fromJson({
    'workspace_path': 'notes/releases.md',
  });
  final first = OxFollowUpObservation(digest: 'a' * 64, preview: '首版公告');
  final changed = OxFollowUpObservation(digest: 'b' * 64, preview: '新版公告');
  late Directory dir;
  late String path;
  late OxWorkflowStore store;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('ox_follow_up_');
    path = '${dir.path}/state.json';
    store = OxWorkflowStore.open(path);
  });
  tearDown(() {
    store.close();
    dir.deleteSync(recursive: true);
  });

  OxWorkflowRule schedule({
    OxWorkflowStore? connection,
    String agent = 'desk',
    String session = 'reading',
    String key = 'approved-release-check',
    OxFollowUpSource? from,
    OxWorkflowTrigger trigger = OxWorkflowTrigger.interval,
  }) => (connection ?? store).scheduleFollowUp(
    name: '查看发行公告',
    agent: agent,
    session: session,
    source: from ?? source,
    trigger: trigger,
    minutes: 1,
    sourceKey: key,
  );

  OxWorkflowRule edit(
    OxWorkflowRule rule, {
    OxWorkflowStore? connection,
    String? session,
    bool active = true,
  }) => (connection ?? store).save(
    original: rule,
    name: '发行公告',
    agent: rule.agent,
    session: session ?? rule.session,
    prompt: '',
    trigger: rule.trigger,
    minutes: rule.minutes,
    enabled: active,
  );

  String manual(String rule) {
    final run = store.enqueue(rule);
    expect(run.message, isNull);
    expect(store.claim(run.id), isTrue);
    return run.id;
  }

  DateTime scheduledTime() {
    final future = DateTime.now().add(const Duration(days: 2));
    return DateTime(future.year, future.month, future.day, 12);
  }

  test('重复审批保留原规则和已删除回执，审批只在原归属下去重', () {
    expect(() => schedule(), throwsStateError);
    store.savePolicy(enabled);
    expect(
      () => schedule(trigger: OxWorkflowTrigger.startup),
      throwsFormatException,
    );
    final rule = schedule();
    final other = OxWorkflowStore.open(path);
    addTearDown(other.close);
    expect(schedule(connection: other).id, rule.id);
    expect(schedule(session: 'drafts').id, isNot(rule.id));
    expect(schedule(agent: 'editor').id, isNot(rule.id));
    expect(
      () => schedule(
        from: OxFollowUpSource.fromJson({
          'url': 'https://example.com/releases',
        }),
      ),
      throwsStateError,
    );

    final paused = edit(rule, active: false);
    expect(schedule(connection: other).name, paused.name);
    expect(schedule(connection: other).enabled, isFalse);
    expect(() => store.enqueue(rule.id), throwsStateError);
    expect(() => edit(paused, session: 'drafts'), throwsStateError);
    store.remove(paused);
    final prior = schedule(connection: other);
    expect(prior.id, rule.id);
    expect(prior.enabled, isFalse);
    expect(other.rule(rule.id), isNull);
    expect(other.rules(), hasLength(2));
  });

  test('基线和未变化检查保持静默，只有自动变化投递占用频次', () {
    store.savePolicy(enabled);
    final rule = schedule();
    final other = OxWorkflowStore.open(path);
    addTearDown(other.close);
    var at = scheduledTime();
    String due() {
      final id = store.collectDue(at).single;
      expect(other.collectDue(at), isEmpty);
      expect(store.claim(id, time: at), isTrue);
      expect(other.claim(id, time: at), isFalse);
      return id;
    }

    final baseline = due();
    expect(
      store.stageFollowUp(baseline, first, time: at),
      OxFollowUpStage.finished,
    );
    expect(store.run(baseline)!.detail, contains('基线'));
    expect(store.run(baseline)!.result, isNull);
    expect(store.run(baseline)!.followUpDigest, isNull);

    at = at.add(const Duration(minutes: 1));
    final unchanged = due();
    expect(
      store.stageFollowUp(unchanged, first, time: at),
      OxFollowUpStage.finished,
    );
    expect(store.run(unchanged)!.detail, contains('没有变化'));
    expect(store.pendingFollowUpNotices(), isEmpty);

    at = at.add(const Duration(minutes: 1));
    final update = due();
    expect(
      store.stageFollowUp(update, changed, time: at),
      OxFollowUpStage.ready,
    );
    final staged = other.run(update)!;
    expect(staged.followUpDigest, changed.digest);
    expect(staged.result, changed.preview);
    expect(staged.replyId, 'wf_${update}_reply');
    expect(store.pendingFollowUpNotices(), isEmpty);
    expect(store.deliverFollowUp(update, () => true, time: at), isTrue);
    expect(store.pendingFollowUpNotices().single.id, update);
    expect(store.completeFollowUpDelivery(update, time: at), isFalse);

    expect(
      store
          .nextScheduledRuleForAgent(
            rule.agent,
            sessions: {rule.session!},
            now: at,
          )
          ?.id,
      rule.id,
    );
    at = at.add(const Duration(minutes: 1));
    final limited = due();
    expect(
      store.stageFollowUp(limited, first, time: at),
      OxFollowUpStage.finished,
    );
    expect(store.run(limited)!.status, OxWorkflowStatus.skipped);
    expect(store.run(limited)!.detail, contains('今天'));
    expect(store.run(limited)!.result, isNull);
    final manualChange = manual(rule.id);
    expect(store.stageFollowUp(manualChange, first), OxFollowUpStage.ready);
    expect(store.deliverFollowUp(manualChange, () => true), isTrue);

    final db = sqlite3.open('$path.workflows.sqlite3', mode: OpenMode.readOnly);
    try {
      expect(
        db.select('SELECT receipt FROM workflow_sent').single['receipt'],
        update,
      );
      expect(
        db.select('SELECT count FROM workflow_unanswered').single['count'],
        1,
      );
    } finally {
      db.close();
    }
  });

  test('免打扰在读取前生效，暂存后改变授权或频次时重新核对', () {
    store.savePolicy(enabled);
    final bulletin = schedule();
    final otherRule = schedule(key: 'approved-other-check');
    for (final rule in [bulletin, otherRule]) {
      expect(
        store.stageFollowUp(manual(rule.id), first),
        OxFollowUpStage.finished,
      );
    }
    final now = scheduledTime();
    final quiet = OxWorkflowPolicy(
      enabled: true,
      quietStart: now.hour,
      quietEnd: now.hour + 1,
      intervalHours: 0,
    );
    store.savePolicy(quiet);
    expect(store.collectDue(now), isEmpty);
    expect(store.history(bulletin.id).first.detail, contains('免打扰'));
    final afterQuiet = now.add(const Duration(hours: 1));
    store.savePolicy(enabled);
    final [early, later] = store.collectDue(afterQuiet);
    for (final id in [early, later]) {
      expect(store.claim(id, time: afterQuiet), isTrue);
      expect(
        store.stageFollowUp(id, changed, time: afterQuiet),
        OxFollowUpStage.ready,
      );
    }
    expect(store.deliverFollowUp(early, () => true, time: afterQuiet), isTrue);
    expect(
      store.deliverFollowUp(
        later,
        () => throw StateError('禁止写入'),
        time: afterQuiet,
      ),
      isFalse,
    );
    expect(store.run(later)!.detail, contains('今天'));

    final tomorrow = afterQuiet.add(const Duration(days: 1));
    final next = store
        .collectDue(tomorrow)
        .singleWhere((id) => store.run(id)!.rule == otherRule.id);
    expect(store.claim(next, time: tomorrow), isTrue);
    expect(
      store.stageFollowUp(next, changed, time: tomorrow),
      OxFollowUpStage.ready,
    );
    store.savePolicy(const OxWorkflowPolicy(enabled: true, allowChat: false));
    store.savePolicy(enabled);
    expect(
      store.deliverFollowUp(
        next,
        () => throw StateError('禁止写入'),
        time: tomorrow,
      ),
      isFalse,
    );
    expect(store.run(next)!.detail, contains('授权已关闭'));
  });

  test('规则编辑使排队和正在读取的检查失效，原会话失效后暂停', () {
    store.savePolicy(enabled);
    final rule = schedule();
    final editor = OxWorkflowStore.open(path);
    addTearDown(editor.close);
    final queued = store.enqueue(rule.id);
    final paused = edit(rule, connection: editor, active: false);
    expect(store.claim(queued.id), isFalse);
    expect(store.run(queued.id)!.status, OxWorkflowStatus.skipped);
    final resumed = edit(paused);
    final started = manual(rule.id);
    edit(resumed, connection: editor);
    expect(store.stageFollowUp(started, first), OxFollowUpStage.inactive);
    expect(store.run(started)!.status, OxWorkflowStatus.skipped);
    expect(
      store.stageFollowUp(manual(rule.id), first),
      OxFollowUpStage.finished,
    );
    final pending = manual(rule.id);
    expect(store.stageFollowUp(pending, changed), OxFollowUpStage.ready);
    editor.withdrawTargets(
      detached: {(agent: rule.agent, session: rule.session!)},
      unavailableAgents: {},
    );
    final detached = store.rule(rule.id)!;
    expect(detached.session, rule.session);
    expect(detached.enabled, isFalse);
    expect(store.run(pending)!.status, OxWorkflowStatus.interrupted);
    expect(store.run(pending)!.followUpDigest, isNull);
    expect(store.run(pending)!.result, isNull);
    expect(() => store.enqueue(rule.id), throwsStateError);
  });

  test('写入会话时持有规则写锁，SQLite 中断后可凭原回执恢复', () {
    store.savePolicy(enabled);
    final rule = schedule();
    expect(
      store.stageFollowUp(manual(rule.id), first),
      OxFollowUpStage.finished,
    );
    final id = manual(rule.id);
    expect(store.stageFollowUp(id, changed), OxFollowUpStage.ready);
    expect(store.deliverFollowUp(id, () => false), isFalse);
    expect(store.run(id)!.status, OxWorkflowStatus.running);
    final receipt = File('${dir.path}/receipt.json');
    final replyId = store.run(id)!.replyId;
    expect(
      () => store.deliverFollowUp(id, () {
        final editor = sqlite3.open('$path.workflows.sqlite3');
        try {
          editor.execute('PRAGMA busy_timeout=0');
          expect(
            () => editor.execute('BEGIN IMMEDIATE'),
            throwsA(isA<SqliteException>()),
          );
        } finally {
          editor.close();
        }
        receipt.writeAsStringSync(
          jsonEncode({'id': replyId, 'text': changed.preview}),
        );
        throw StateError('模拟会话回执已写入后的 SQLite 中断');
      }),
      throwsStateError,
    );
    store.close();
    store = OxWorkflowStore.open(path);
    final paused = edit(store.rule(rule.id)!, active: false);
    final pending = store.openRuns().single;
    expect(pending.followUpDigest, changed.digest);
    expect(
      pending.replyId,
      (jsonDecode(receipt.readAsStringSync()) as Map)['id'],
    );
    expect(store.pendingFollowUpNotices(), isEmpty);
    expect(store.completeFollowUpDelivery(pending.id), isTrue);
    expect(store.pendingFollowUpNotices().single.id, id);
    store.recordNotice(id, '通知已发送', expectedStatus: OxWorkflowStatus.succeeded);
    expect(store.pendingFollowUpNotices(), isEmpty);
    edit(paused);
    final repeated = manual(rule.id);
    expect(store.stageFollowUp(repeated, changed), OxFollowUpStage.finished);
    expect(store.run(repeated)!.detail, contains('没有变化'));
  });

  test('工作流备份恢复来源和历史，规则暂停且历史回执不会再次通知', () {
    store.savePolicy(enabled);
    final rule = schedule();
    final removed = schedule(key: 'removed-approval');
    store.remove(removed);
    expect(
      store.stageFollowUp(manual(rule.id), first),
      OxFollowUpStage.finished,
    );
    final update = manual(rule.id);
    expect(store.stageFollowUp(update, changed), OxFollowUpStage.ready);
    expect(store.deliverFollowUp(update, () => true), isTrue);
    final staged = manual(rule.id);
    expect(store.stageFollowUp(staged, first), OxFollowUpStage.ready);
    final snapshot = OxWorkflowBackup.snapshot(path)!;
    final json = jsonEncode(snapshot);
    expect(json, isNot(contains(changed.preview)));
    expect(json, isNot(contains(first.preview)));
    expect(json, isNot(contains('removed-approval')));
    final archive = OxWorkflowBackup.decode(jsonDecode(json))!;
    final state = <String, dynamic>{
      'agents': [
        {'id': rule.agent},
      ],
      'chatSessions': [
        {'id': rule.session, 'agentId': rule.agent},
      ],
    };
    final restoredPath = '${dir.path}/restored.json';
    final preview = archive.preview(restoredPath, state);
    expect(preview.rules, 1);
    expect(preview.paused, 1);
    expect(preview.unbound, 0);
    final stagedArchive = archive.stage(state, restoresChatSessions: true);
    expect(OxWorkflowBackup.recover(restoredPath, state), stagedArchive);
    expect(OxWorkflowBackup.recover(restoredPath, state), stagedArchive);

    final restored = OxWorkflowStore.open(restoredPath);
    addTearDown(restored.close);
    final task = restored.rules().single;
    expect(task.followUp!.toJson(), source.toJson());
    expect(task.enabled, isFalse);
    expect(task.nextMs, isNull);
    expect(restored.policy.enabled, isFalse);
    expect(restored.run(update)!.followUpDigest, changed.digest);
    expect(restored.run(update)!.notice, '回执来自备份。');
    expect(restored.run(staged)!.status, OxWorkflowStatus.interrupted);
    expect(restored.run(staged)!.followUpDigest, isNull);
    expect(restored.pendingFollowUpNotices(), isEmpty);
    expect(restored.openRuns(), isEmpty);
    expect(
      schedule(connection: restored, key: 'removed-approval').id,
      removed.id,
    );
    expect(restored.rule(removed.id), isNull);
    edit(task, connection: restored);
    final next = restored.enqueue(task.id);
    expect(restored.claim(next.id), isTrue);
    expect(restored.stageFollowUp(next.id, changed), OxFollowUpStage.finished);
    expect(restored.run(next.id)!.detail, contains('基线'));
  });
}
