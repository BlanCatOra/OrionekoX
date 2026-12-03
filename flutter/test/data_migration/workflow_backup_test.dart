import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/workflows/ox_workflow_store.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/features/backup/backup_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/integrations/workflow_runtime.dart';
import 'package:sqlite3/sqlite3.dart';

class _FailingImport extends OxPersistenceService {
  _FailingImport(String path) : super(filePath: path);
  @override
  Future<OxVaultImportResult> importMergedState(
    Map<String, dynamic> state, {
    void Function()? reviewAtCommit,
    OxBackupPreferenceMerge? reconcilePreferences,
  }) => throw const FileSystemException('无法写入应用资料');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  setUp(() {
    root = Directory.systemTemp.createTempSync('ox-workflow-backup-');
    addTearDown(() => root.deleteSync(recursive: true));
  });

  OxAppProviders app(
    String profile, {
    Map<String, String> sessions = const {},
    OxPersistenceService? service,
  }) {
    final storage =
        service ??
        OxPersistenceService(filePath: '${root.path}/$profile/state.json');
    if (!File(storage.filePath).existsSync()) {
      storage.saveSync({
        'agents': [
          for (final id in ['ink', 'tea']) {'id': id, 'name': id},
        ],
        'chatSessions': [
          for (final e in sessions.entries)
            {'id': e.key, 'agentId': e.value, 'title': e.key},
        ],
      });
    }
    final result = OxAppProviders(persistence: storage)..restoreFromDisk();
    addTearDown(result.dispose);
    return result;
  }

  OxWorkflowStore store(OxAppProviders owner) {
    final db = OxWorkflowStore.open(owner.persistence!.filePath);
    addTearDown(db.close);
    return db;
  }

  OxWorkflowRule saveRule(
    OxWorkflowStore db,
    String name, {
    String agent = 'ink',
    String session = 'pages',
  }) => db.save(
    name: name,
    agent: agent,
    session: session,
    prompt: '阅读 $name',
    trigger: OxWorkflowTrigger.interval,
    minutes: 30,
  );

  test('完整备份在另一个资料目录恢复规则和已结束的运行', () async {
    final source = app('source', sessions: {'pages': 'ink'});
    final sourceDb = store(source);
    final rule = sourceDb.save(
      name: '阅读提要',
      agent: 'ink',
      session: 'pages',
      prompt: '列出下一章。',
      trigger: OxWorkflowTrigger.interval,
      minutes: 30,
    );
    final run = sourceDb.enqueue(rule.id);
    sourceDb.claim(run.id);
    sourceDb.finish(run.id, OxWorkflowStatus.succeeded, text: '第三章');
    final file = await source.backupService.exportDocument(OxBackupScope.all);
    final target = app('target');
    final chat = OxChatRuntimeController(
      appProviders: target,
      seedInitialDemo: false,
    );
    final runtime = OxWorkflowRuntime(
      OxWorkflowStore.open(target.persistence!.filePath),
      chat,
    );
    await runtime.initialize();
    addTearDown(() {
      runtime.dispose();
      chat.dispose();
    });
    final preflight = await target.backupService.preflightDocument(file.json);
    expect(preflight.ok, isTrue);
    expect(preflight.workflowSummary, contains('工作流 1 条，运行记录 1 条'));
    await target.importBackupJson(file.json);
    final targetDb = store(target);
    expect(targetDb.rule(rule.id)?.name, '阅读提要');
    expect(targetDb.rule(rule.id)?.session, 'pages');
    expect(targetDb.rule(rule.id)?.enabled, isFalse);
    expect(targetDb.run(run.id)?.result, '第三章');
    expect(targetDb.openRuns(), isEmpty);
    expect(chat.sessions.singleWhere((s) => s.id == 'pages').agentId, 'ink');
    expect(jsonDecode(file.json)['scope'], 'all');
  });

  test('单 Agent 只携带确切归属，缺少会话先绑定，设置和旧归档保留原范围', () async {
    final source = app('source', sessions: {'pages': 'ink', 'leaves': 'tea'});
    final db = store(source);
    final ink = saveRule(db, '书页'),
        foreign = saveRule(db, '另一份私人规则', agent: 'tea', session: 'leaves');
    final read = db.enqueue(ink.id);
    db.finish(read.id, OxWorkflowStatus.succeeded, text: '书目回执');
    final tea = db.enqueue(foreign.id);
    db.finish(tea.id, OxWorkflowStatus.succeeded, text: '另一份私人回执');
    db.importJava(
      jsonEncode([
        {
          'id': 'old',
          'name': '旧规则',
          'agent_id': 'ink',
          'prompt': '首版',
          'last_result': '无归属旧预览',
          'runs': [
            {'ok': true, 'text': '无归属旧回执'},
          ],
        },
      ]),
    );
    db.savePolicy(const OxWorkflowPolicy(enabled: true, dailyCap: 11));
    final selected = await source.backupService.exportDocument(
      OxBackupScope.selectedAgent,
      agentId: 'ink',
    );
    for (final private in [
      '另一份私人规则',
      '另一份私人回执',
      '无归属旧预览',
      '无归属旧回执',
      'leaves',
      'daily_cap',
    ]) {
      expect(selected.json, isNot(contains(private)));
    }
    final target = app(
      'target',
      sessions: {'new-pages': 'ink', 'pages': 'tea'},
    );
    final targetDb = store(target);
    targetDb.savePolicy(
      const OxWorkflowPolicy(enabled: true, allowChat: false, dailyCap: 7),
    );
    final report = await target.backupService.preflightDocument(selected.json);
    expect(report.workflowSummary, contains('待绑定会话'));
    await target.importBackupJson(selected.json);
    expect(targetDb.rule(ink.id)?.session, isNull);
    expect(targetDb.rule(ink.id)?.enabled, isFalse);
    expect(targetDb.policy.allowChat, isFalse);
    expect(targetDb.policy.dailyCap, 7);
    // 用户给缺源规则重新绑定并启用后，重复导入保留在本机的选择和下次调度时间。
    final attached = targetDb.save(
      original: targetDb.rule(ink.id),
      name: ink.name,
      agent: ink.agent,
      session: 'new-pages',
      prompt: ink.prompt,
      trigger: ink.trigger,
      minutes: ink.minutes,
    );
    await target.importBackupJson(selected.json);
    expect(targetDb.rule(ink.id)?.session, 'new-pages');
    expect(targetDb.rule(ink.id)?.revision, attached.revision);
    expect(targetDb.rule(ink.id)?.nextMs, attached.nextMs);
    expect(targetDb.history(ink.id), hasLength(1));
    final settings = await source.backupService.exportDocument(
      OxBackupScope.settingsOnly,
    );
    expect(
      (jsonDecode(settings.json)['data'] as Map),
      isNot(contains(OxWorkflowBackup.key)),
    );
    final old = jsonEncode({
      'format': 'orionekox.backup',
      'version': 1,
      'scope': 'all',
      'data': {'fontScale': 1.1},
    });
    for (final text in [settings.json, old]) {
      await target.importBackupJson(text);
    }
    expect(targetDb.rule(ink.id)?.revision, attached.revision);
    // 源端改绑到别的未迁移会话，不能借用本机对原目标的授权。
    final changedSource = jsonDecode(selected.json);
    changedSource['data']['workflows']['rules'].firstWhere(
      (r) => r['id'] == ink.id,
    )['session'] = 'other-source';
    await target.importBackupJson(jsonEncode(changedSource));
    expect(targetDb.rule(ink.id)?.session, isNull);
    expect(targetDb.rule(ink.id)?.enabled, isFalse);
    final invalidTime = jsonDecode(selected.json);
    invalidTime['data']['workflows']['runs'][0]['created_ms'] =
        8640000000000001;
    expect(target.backupService.preflight(jsonEncode(invalidTime)).ok, isFalse);
    expect(targetDb.history(ink.id), hasLength(1));
    final wrong = jsonDecode(selected.json) as Map;
    wrong['data']['workflows']['runs'][0]['agent'] = 'tea';
    expect(target.backupService.preflight(jsonEncode(wrong)).ok, isFalse);
    await expectLater(
      target.importBackupJson(jsonEncode(wrong)),
      throwsFormatException,
    );
    wrong['scope'] = 'settingsOnly';
    expect(target.backupService.preflight(jsonEncode(wrong)).ok, isFalse);
  });

  test('本地会话的同 ID 跨归属冲突不混入消息，规则冲突保留目的端，来源已删除仅留历史', () async {
    final source = app('source', sessions: {'pages': 'ink', 's-ink': 'ink'});
    final sourceDb = store(source);
    final bindConflict = saveRule(sourceDb, '绑定冲突');
    final ruleConflict = saveRule(sourceDb, '归属冲突', session: 's-ink');
    final gone = saveRule(sourceDb, '已完成的旧条目', session: 's-ink');
    final tomb = sourceDb.enqueue(gone.id);
    sourceDb.finish(tomb.id, OxWorkflowStatus.succeeded, text: '原结果');
    sourceDb.remove(gone);
    final empty = saveRule(sourceDb, '无历史的已删条目');
    sourceDb.remove(empty);
    final origin = source.persistence!;
    origin.saveSync({
      ...origin.loadSync(),
      'chatMessages': {
        'pages': [
          {'id': 'from-ink', 'text': '原设备资料'},
        ],
      },
    });
    final raw = (await source.backupService.exportDocument(OxBackupScope.all))
        .json;
    expect(raw, isNot(contains('无历史的已删条目')));
    final target = app('target', sessions: {'pages': 'tea'});
    final current = target.persistence!;
    current.saveSync({
      ...current.loadSync(),
      'chatMessages': {
        'pages': [
          {'id': 'from-tea', 'text': '目标设备资料'},
        ],
      },
    });
    final db = store(target);
    final local = saveRule(db, '本地归属', agent: 'tea', session: 'pages');
    final native = sqlite3.open('${current.filePath}.workflows.sqlite3');
    native.execute('UPDATE workflow_rule SET id=? WHERE id=?', [
      ruleConflict.id,
      local.id,
    ]);
    native.close();
    expect(
      target.backupService.preflight(raw).workflowSummary,
      contains('1 个会话保留本机归属'),
    );
    await target.importBackupJson(raw);
    expect(OxWorkflowBackup.sessionOwners(current.loadSync())['pages'], 'tea');
    expect(
      (current.loadSync()['chatMessages']['pages'] as List).single['text'],
      '目标设备资料',
    );
    expect(db.rule(bindConflict.id)?.session, isNull);
    expect(db.rule(ruleConflict.id)?.name, '本地归属');
    expect(db.rule(gone.id), isNull);
    expect(db.run(tomb.id)?.result, '原结果');
    expect(db.history(null), hasLength(1));
  });

  test('旧会话省略 Agent 时保留内置 Ox 的归属', () async {
    final source = app('source', sessions: {'pages': 'ink'});
    final imported = saveRule(store(source), '新设备规则');
    final raw = (await source.backupService.exportDocument(OxBackupScope.all))
        .json;
    final target = app('target');
    final disk = target.persistence!;
    disk.saveSync({
      'agents': [
        {'id': 'ox', 'name': 'Ox 助手'},
      ],
      'chatSessions': [
        {'id': 'pages', 'title': '原笔记'},
      ],
      'chatMessages': {
        'pages': [
          {'id': 'local', 'text': '旧设备回执'},
        ],
      },
    });
    expect(
      target.backupService.preflight(raw).workflowSummary,
      contains('1 个会话保留本机归属'),
    );
    await target.importBackupJson(raw);
    expect(store(target).rule(imported.id)?.session, isNull);
    expect(OxWorkflowBackup.sessionOwners(disk.loadSync())['pages'], 'ox');
    expect(disk.loadSync()['chatMessages']['pages'].single['text'], '旧设备回执');
  });

  test('源端审批只恢复中断记录，确认后的真实终态可补入，目的端活跃运行保持原状', () async {
    final source = app('source', sessions: {'pages': 'ink'});
    final sourceDb = store(source);
    final rule = saveRule(sourceDb, '每日书目');
    sourceDb.savePolicy(const OxWorkflowPolicy(enabled: true, dailyCap: 9));
    final run = sourceDb.enqueue(rule.id);
    sourceDb.claim(run.id);
    sourceDb.awaitingApproval(run.id, true);
    final pending = (await source.backupService.exportDocument(
      OxBackupScope.all,
    )).json;
    final target = app('target');
    final db = store(target);
    expect(target.backupService.preflight(pending).ok, isTrue);
    await target.importBackupJson(pending);
    expect(db.policy.enabled, isFalse);
    expect(db.policy.dailyCap, 9);
    expect(db.openRuns(), isEmpty);
    expect(db.run(run.id)?.status, OxWorkflowStatus.interrupted);
    expect(db.run(run.id)?.endedMs, isNull);
    expect(db.collectDue(DateTime.now().add(const Duration(days: 2))), isEmpty);
    sourceDb.finish(run.id, OxWorkflowStatus.succeeded, text: '确认后的正文');
    final complete = (await source.backupService.exportDocument(
      OxBackupScope.all,
    )).json;
    final unrelated = jsonDecode(complete);
    unrelated['data']['workflows']['runs'].single['prompt'] = '不同来源的指令';
    await target.importBackupJson(jsonEncode(unrelated));
    expect(db.run(run.id)?.status, OxWorkflowStatus.interrupted);
    await target.importBackupJson(complete);
    expect(db.run(run.id)?.result, '确认后的正文');
    final local = db.enqueue(rule.id);
    db.claim(local.id);
    sourceDb.save(
      original: rule,
      name: '换了时间',
      agent: rule.agent,
      session: rule.session,
      prompt: '改写的另一段指令',
      trigger: OxWorkflowTrigger.daily,
      minutes: 100,
    );
    final changed = (await source.backupService.exportDocument(
      OxBackupScope.all,
    )).json;
    await target.importBackupJson(changed);
    expect(db.run(local.id)?.status, OxWorkflowStatus.running);
    expect(db.rule(rule.id)?.prompt, rule.prompt);
    db.finish(local.id, OxWorkflowStatus.succeeded, text: '目的端完成');
    await target.importBackupJson(changed);
    expect(db.rule(rule.id)?.prompt, '改写的另一段指令');
    expect(db.rule(rule.id)?.enabled, isFalse);
    expect(db.run(local.id)?.result, '目的端完成');
    expect(db.history(null), hasLength(2));
  });

  test('外层写盘失败无规则副作用，SQLite 中断整笔回滚，冷开后幂等完成', () async {
    final source = app('source', sessions: {'pages': 'ink'}),
        sdb = store(source);
    final rule = saveRule(sdb, '恢复进度');
    final run = sdb.enqueue(rule.id);
    sdb.finish(run.id, OxWorkflowStatus.failed, detail: '原始原因');
    final raw = (await source.backupService.exportDocument(OxBackupScope.all))
        .json;
    final skipped = app(
      'readonly',
      service: _FailingImport('${root.path}/readonly/state.json'),
    );
    await expectLater(
      skipped.importBackupJson(raw),
      throwsA(isA<FileSystemException>()),
    );
    expect(store(skipped).rules(), isEmpty);
    final target = app('target'), db = store(target);
    final liveChat = OxChatRuntimeController(
      appProviders: target,
      seedInitialDemo: false,
    );
    final liveRuntime = OxWorkflowRuntime(
      OxWorkflowStore.open(target.persistence!.filePath),
      liveChat,
    );
    await liveRuntime.initialize();
    addTearDown(() {
      liveRuntime.dispose();
      liveChat.dispose();
    });
    final path = target.persistence!.filePath;
    final fault = sqlite3.open('$path.workflows.sqlite3');
    fault.execute(
      "CREATE TRIGGER stop_history BEFORE INSERT ON workflow_run BEGIN SELECT RAISE(ABORT,'fixture write interrupted'); END",
    );
    await expectLater(target.importBackupJson(raw), throwsFormatException);
    expect(db.rule(rule.id), isNull);
    expect(
      jsonDecode(File(path).readAsStringSync())[OxWorkflowBackup.pendingKey],
      isA<Map>(),
    );
    final settings = jsonEncode({
      'format': 'orionekox.backup',
      'version': 1,
      'scope': 'settingsOnly',
      'data': {'fontScale': 1.15},
    });
    await target.importBackupJson(settings);
    expect(db.rule(rule.id), isNull);
    expect(
      target.persistence!.loadSync()[OxWorkflowBackup.pendingKey],
      isA<Map>(),
    );
    fault.execute('DROP TRIGGER stop_history');
    fault.close();
    final cold = app('target');
    expect(cold.workflowRestoreError, isNull);
    expect(db.rule(rule.id)?.prompt, rule.prompt);
    expect(db.run(run.id)?.detail, '原始原因');
    target.ensureWorkflowBackupRestored();
    expect(
      liveChat.sessions.singleWhere((session) => session.id == 'pages').agentId,
      'ink',
    );
    final changed = db.save(
      original: db.rule(rule.id),
      name: '恢复后的编辑',
      agent: rule.agent,
      session: rule.session,
      prompt: rule.prompt,
      trigger: rule.trigger,
      minutes: rule.minutes,
    );
    cold.restoreFromDisk();
    expect(db.rule(rule.id)?.revision, changed.revision);
    final reexport = (await cold.backupService.exportDocument(
      OxBackupScope.all,
    )).json;
    expect(reexport, isNot(contains(OxWorkflowBackup.pendingKey)));
    final fake = jsonDecode(raw);
    fake['data'][OxWorkflowBackup.pendingKey] = {'id': 'injected'};
    expect(cold.backupService.preflight(jsonEncode(fake)).ok, isFalse);
  });

  for (final fromPage in [true, false]) {
    testWidgets('备份页同步${fromPage ? '就地恢复' : '其他入口恢复'}的工作流回执', (tester) async {
      final source = app('source', sessions: {'pages': 'ink'});
      final target = app('target');
      final sourceDb = store(source);
      final targetDb = store(target);
      final rule = saveRule(sourceDb, '阅读进度');
      final run = sourceDb.enqueue(rule.id);
      sourceDb.finish(run.id, OxWorkflowStatus.failed, detail: '还有一页待读');
      final raw = (await tester.runAsync(() => source.backupService.exportDocument(OxBackupScope.all)))!.json;
      final path = target.persistence!.filePath;
      final fault = sqlite3.open('$path.workflows.sqlite3');
      addTearDown(fault.close);
      fault.execute('''
CREATE TRIGGER fixture_pause_workflow BEFORE INSERT ON workflow_run
BEGIN SELECT RAISE(ABORT, 'fixture write interrupted'); END
''');

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(580, 1250);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: OxThemeHost(
        controller: target.themeController,
        child: BackupPage(providers: target),
      )));
      await tester.pumpAndSettle();
      final input = find.byType(TextField).first;
      await tester.ensureVisible(input);
      await tester.enterText(input, raw);
      await tester.pumpAndSettle();
      final prepare = find.widgetWithText(OxButton, '按预检方案导入');
      await tester.ensureVisible(prepare);
      await tester.tap(prepare);
      await tester.pumpAndSettle();
      await tester.tap(find.text('开始导入'));
      await tester.pumpAndSettle();

      expect(find.text('备份已保存'), findsOneWidget);
      expect(find.text('工作流待恢复'), findsOneWidget);
      expect(prepare, findsNothing);
      expect(targetDb.rules(), isEmpty);
      expect(targetDb.history(null), isEmpty);
      final state = target.persistence!.loadSync();
      expect(state['chatSessions'] as List, contains(containsPair('id', 'pages')));
      final id = state[OxWorkflowBackup.pendingKey]['id'] as String;
      expect(target.pendingWorkflowImport, id);
      final before = File(path).readAsBytesSync();

      expect(() => target.ensureWorkflowBackupRestored(expectedImport: 'different'), throwsFormatException);
      fault.execute('DROP TRIGGER fixture_pause_workflow');
      final resume = find.widgetWithText(OxButton, '继续恢复工作流');
      if (fromPage) {
        await tester.ensureVisible(resume);
        await tester.tap(resume);
      } else {
        target.ensureWorkflowBackupRestored();
      }
      await tester.pumpAndSettle();
      expect(resume, findsNothing);
      expect(find.text('导入完成'), findsOneWidget);
      expect(target.pendingWorkflowImport, isNull);
      expect(File(path).readAsBytesSync(), before);
      expect(targetDb.rules().single.id, rule.id);
      expect(targetDb.history(null).single.id, run.id);
      expect(targetDb.run(run.id)?.detail, '还有一页待读');

      final cold = app('target');
      expect(cold.pendingWorkflowImport, isNull);
      expect(targetDb.history(null), hasLength(1));
    });
  }
}
