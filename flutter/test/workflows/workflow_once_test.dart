import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/workflows/ox_workflow_store.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  const allowed = OxWorkflowPolicy(
    enabled: true,
    quietStart: 0,
    quietEnd: 0,
    intervalHours: 0,
  );
  final due = DateTime(2025, 1, 2, 15);
  late String path;

  setUp(() {
    final dir = Directory.systemTemp.createTempSync('ox-once-');
    addTearDown(() => dir.deleteSync(recursive: true));
    path = '${dir.path}/state.json';
  });

  OxWorkflowStore open([String? file]) {
    final store = OxWorkflowStore.open(file ?? path);
    addTearDown(store.close);
    return store;
  }

  OxWorkflowRule schedule(
    OxWorkflowStore store, {
    DateTime? at,
    String key = 'request-a',
    String session = 's',
    String prompt = '检查温度记录。',
  }) {
    final time = at ?? due;
    return store.scheduleOnce(
      name: '记录提醒',
      agent: 'a',
      session: session,
      prompt: prompt,
      at: time,
      now: time.subtract(const Duration(minutes: 1)),
      sourceKey: key,
    );
  }

  test('同次审批保存原定时间和会话，入队重开后只认领一次', () {
    late final OxWorkflowRule original;
    late final String queued;
    final writer = OxWorkflowStore.open(path);
    try {
      expect(() => schedule(writer), throwsStateError);
      writer.savePolicy(allowed);
      original = schedule(writer);
      final replay = schedule(writer, at: due.add(const Duration(minutes: 10)));
      expect(replay.id, original.id);
      expect(replay.onceAtMs, due.millisecondsSinceEpoch);
      expect(writer.nextDue(), due.millisecondsSinceEpoch);
      expect(
        writer.nextScheduledRuleForAgent('a', sessions: {'s'}, now: due)?.id,
        original.id,
      );
      expect(
        writer.collectDue(due.subtract(const Duration(milliseconds: 1))),
        isEmpty,
      );
      expect(() => writer.enqueue(original.id), throwsStateError);
      queued = writer.collectDue(due).single;
      expect(writer.nextDue(), isNull);
    } finally {
      writer.close();
    }

    final restarted = open(), other = open();
    expect(restarted.collectDue(due), isEmpty);
    final run = restarted.run(queued)!;
    expect(run.agent, 'a');
    expect(run.session, 's');
    expect(run.prompt, '检查温度记录。');
    expect(run.message, contains('约定的提醒时间'));
    expect(run.message, endsWith(run.prompt!));
    expect(restarted.claim(queued, time: due), isTrue);
    expect(other.claim(queued, time: due), isFalse);
    expect(other.rule(original.id)?.enabled, isFalse);
    other.finish(queued, OxWorkflowStatus.succeeded, text: '核对完成。');
    expect(schedule(restarted).id, original.id);
    expect(restarted.collectDue(due.add(const Duration(hours: 2))), isEmpty);
    expect(restarted.history(original.id).single.id, queued);
  });

  test('取消与会话归属撤回保留同一审批，已排队提醒也可取消', () {
    final store = open()..savePolicy(allowed);
    final pending = schedule(store);
    store.remove(pending);
    expect(store.rule(pending.id), isNull);
    expect(
      store.rule(pending.id, includeDeleted: true)?.onceAtMs,
      pending.onceAtMs,
    );
    expect(store.history(pending.id).single.status, OxWorkflowStatus.cancelled);
    final replay = schedule(store);
    expect(replay.id, pending.id);
    expect(replay.enabled, isFalse);
    expect(() => schedule(store, prompt: '另外一条提醒'), throwsStateError);
    expect(() => schedule(store, session: 'new'), throwsStateError);

    final detached = schedule(store, key: 'detached');
    store.withdrawTargets(
      detached: {(agent: 'a', session: 's')},
      unavailableAgents: {},
    );
    expect(store.rule(detached.id)?.session, 's');
    expect(store.rule(detached.id)?.nextMs, isNull);
    expect(
      store.history(detached.id).single.status,
      OxWorkflowStatus.cancelled,
    );
    final archived = schedule(store, key: 'archived');
    store.withdrawTargets(detached: {}, unavailableAgents: {'a'});
    expect(
      store.history(archived.id).single.status,
      OxWorkflowStatus.cancelled,
    );
    expect(store.collectDue(due), isEmpty);

    final beforeClaim = schedule(store, key: 'queued');
    final queued = store.collectDue(due).single;
    store.remove(beforeClaim);
    expect(store.claim(queued, time: due), isFalse);
    expect(
      store.history(beforeClaim.id).single.status,
      OxWorkflowStatus.cancelled,
    );
    expect(store.collectDue(due.add(const Duration(hours: 1))), isEmpty);
  });

  test('免打扰和最小间隔共同顺延，今日使用实际下次时间', () {
    final store = open();
    store.importJavaPolicy({
      'enabled': true,
      'daily_cap': 1,
      'min_interval_h': 12,
      'sent.a': DateTime(2025, 1, 2, 22).millisecondsSinceEpoch.toString(),
    });
    final originalTime = DateTime(2025, 1, 2, 23, 15);
    final actualTime = DateTime(2025, 1, 3, 10);
    final rule = schedule(store, at: originalTime);
    expect(store.collectDue(originalTime), isEmpty);
    expect(store.history(rule.id), isEmpty);
    expect(store.nextDue(), actualTime.millisecondsSinceEpoch);
    final today = store.nextScheduledRuleForAgent(
      'a',
      sessions: {'s'},
      now: originalTime,
    );
    expect(today?.onceAtMs, originalTime.millisecondsSinceEpoch);
    expect(today?.nextMs, actualTime.millisecondsSinceEpoch);
    final id = store.collectDue(actualTime).single;
    expect(store.claim(id, time: actualTime), isTrue);
  });

  test('入队后取得新的频次限制时延期同一轮，过期后只记一次跳过', () {
    final store = open()..savePolicy(allowed);
    store.savePolicy(
      const OxWorkflowPolicy(
        enabled: true,
        quietStart: 0,
        quietEnd: 0,
        intervalHours: 0,
        dailyCap: 1,
      ),
    );
    final rule = schedule(store);
    final queued = store.collectDue(due).single;
    final database = sqlite3.open('$path.workflows.sqlite3');
    try {
      database.execute(
        'INSERT INTO workflow_sent(agent,ts,receipt) VALUES(?,?,?)',
        ['a', due.millisecondsSinceEpoch, 'earlier-result'],
      );
    } finally {
      database.close();
    }
    expect(store.claim(queued, time: due), isFalse);
    final reconsider = DateTime(2025, 1, 3).millisecondsSinceEpoch;
    expect(store.onceWait(store.run(queued)!, due)?.reconsiderMs, reconsider);
    expect(store.nextDue(), reconsider);
    final ready = store.collectDue(
      DateTime.fromMillisecondsSinceEpoch(reconsider),
    );
    expect(ready, [queued]);
    expect(store.history(rule.id), hasLength(1));
    final expiry = due.add(const Duration(hours: 24));
    expect(store.claim(queued, time: expiry), isFalse);
    expect(store.run(queued)?.detail, '一次性提醒已过期。');
    expect(store.run(queued)?.status, OxWorkflowStatus.skipped);
    expect(store.pendingReminderNotices(), isEmpty);
    expect(store.collectDue(expiry), isEmpty);
  });

  test('未回复达到上限与过期的提醒记录跳过，授权关闭阻止认领', () {
    final store = open();
    store.importJavaPolicy({
      ...allowed.toJson(),
      'unanswered_limit': 1,
      'unanswered.a': 1,
    });
    final capped = schedule(store);
    expect(store.collectDue(due), isEmpty);
    expect(store.history(capped.id).single.detail, contains('未回复'));
    store.humanTurn('a');
    expect(store.collectDue(due), isEmpty);

    final missed = schedule(store, key: 'missed');
    expect(store.collectDue(due.add(const Duration(days: 1))), isEmpty);
    expect(store.history(missed.id).single.detail, contains('已过期'));
    final next = schedule(store, key: 'revoked');
    final queued = store.collectDue(due).single;
    store.savePolicy(const OxWorkflowPolicy(enabled: true, allowChat: false));
    expect(store.claim(queued, time: due), isFalse);
    expect(store.history(next.id).single.detail, contains('授权'));
    expect(store.nextDue(), isNull);
    store.savePolicy(allowed);
    expect(store.collectDue(due), isEmpty);
  });

  test('成功提醒等待本机通知，审批阶段的迟到回执不会覆盖完成通知', () {
    final store = open()..savePolicy(allowed);
    final rule = schedule(store);
    final queued = store.collectDue(due).single;
    expect(store.claim(queued, time: due), isTrue);
    store.awaitingApproval(queued, true);
    store.recordNotice(
      queued,
      '审批通知',
      expectedStatus: OxWorkflowStatus.approval,
    );
    expect(store.pendingReminderNotices(), isEmpty);
    store.finish(queued, OxWorkflowStatus.succeeded, text: '已确认');
    store.recordNotice(
      queued,
      '迟到的审批通知',
      expectedStatus: OxWorkflowStatus.approval,
    );
    expect(store.pendingReminderNotices().single.rule, rule.id);
    store.recordNotice(
      queued,
      '已发送完成通知',
      expectedStatus: OxWorkflowStatus.succeeded,
    );
    expect(store.pendingReminderNotices(), isEmpty);
  });

  test('备份恢复待执行、完成和取消提醒时保留审批来源及本机状态', () {
    final source = open()..savePolicy(allowed);
    final original = schedule(source);
    final cancelled = schedule(source, key: 'cancelled');
    source.remove(cancelled);

    final state = <String, dynamic>{
      'agents': [
        {'id': 'a'},
      ],
      'chatSessions': [
        {'id': 's', 'agentId': 'a'},
      ],
    };
    void restore(Map<String, dynamic> payload, String file) {
      final archive = OxWorkflowBackup.decode(payload)!;
      final id = archive.stage(state, restoresChatSessions: true);
      expect(OxWorkflowBackup.recover(file, state), id);
      state.remove(OxWorkflowBackup.pendingKey);
    }

    final pending = OxWorkflowBackup.snapshot(path)!;
    restore(pending, path);
    expect(source.nextDue(), original.nextMs);
    final different = OxWorkflowBackup.snapshot(path)!;
    different['rules'][0]['once_at_ms'] = due.millisecondsSinceEpoch + 60000;
    restore(different, path);
    expect(source.rule(original.id)?.onceAtMs, original.onceAtMs);

    final otherPath = '$path-other';
    restore(pending, otherPath);
    final imported = open(otherPath);
    expect(imported.policy.enabled, isFalse);
    imported.savePolicy(allowed);
    expect(imported.rule(original.id)?.onceAtMs, original.onceAtMs);
    expect(schedule(imported).id, original.id);
    expect(schedule(imported, key: 'cancelled').id, cancelled.id);
    expect(imported.rule(cancelled.id), isNull);
    expect(imported.nextDue(), isNull);
    expect(imported.collectDue(due), isEmpty);

    final queued = source.collectDue(due).single;
    expect(source.claim(queued, time: due), isTrue);
    source.finish(queued, OxWorkflowStatus.succeeded, text: '已确认');
    final complete = OxWorkflowBackup.snapshot(path)!;
    restore(pending, path);
    expect(source.nextDue(), isNull);
    restore(complete, otherPath);
    restore(pending, otherPath);
    expect(imported.run(queued)?.status, OxWorkflowStatus.succeeded);
    expect(imported.pendingReminderNotices(), isEmpty);
    expect(imported.collectDue(due), isEmpty);
    final unrelated = OxWorkflowBackup.snapshot(path)!;
    unrelated['runs'].last['session'] = 'other';
    expect(() => OxWorkflowBackup.decode(unrelated), throwsFormatException);
  });
}
