import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/credentials/ox_credential_vault.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/backup/ox_backup_waifu.dart';
import 'package:orionekox/core/services/chat_features/ox_reply_split.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';

const rules =
    '# 编目员\n```ox-waifu\n{"version":1,"mode":"longform","max_segments":2}\n```\n';
const local = '# 本地修订\n$rules';

class _Vault implements OxVaultClient {
  final started = Completer<void>(), release = Completer<void>();
  bool fail = false;
  @override
  Future<Map<String, String>> wrapBatch(Map<String, String> entries) async {
    if (!started.isCompleted) started.complete();
    await release.future;
    if (fail) throw StateError('test write failed');
    return entries.map((k, _) => MapEntry(k, 'ox1:fixture'));
  }

  @override
  Future<Map<String, OxUnwrapItem>> unwrapBatch(
    Map<String, String> entries,
  ) async => {};
}

void main() {
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('ox-waifu-backup-');
  });
  tearDown(() => dir.deleteSync(recursive: true));
  OxAppProviders app(String root, {OxVaultClient? vault}) {
    final app = OxAppProviders(
      persistence: OxPersistenceService(
        filePath: '${dir.path}/$root/state.json',
        vaultClient: vault,
      ),
    );
    addTearDown(app.dispose);
    return app;
  }

  File ruleFile(String folder, String id) =>
      File('${dir.path}/$folder/oxworkspace/$id/waifu.md');
  void add(OxAppProviders p, String id, [String? rule]) {
    p.upsertAgent(OxAgentSummary(id: id, name: '同名助手'));
    if (rule != null) p.waifuStore.save(id, rule, previous: null);
  }

  test('全量与指定 Agent 只携带已保存的原文，继承、专项、其他资料和 .bak 保持归属', () async {
    final source = app('src');
    add(source, 'shelf', rules);
    add(source, 'other', local);
    add(source, 'inherit');
    final portable = '\uFEFF${rules.replaceAll('\n', '\r\n')}';
    final srcFile = ruleFile('src', 'shelf');
    final backup = File('${srcFile.path}.bak')..writeAsStringSync(portable);
    File('${srcFile.parent.path}/private.md')
        .writeAsStringSync('unrelated-side-file');
    source.updateReplyMode(OxReplyMode.auto);
    final selected = await source.backupService.exportDocument(
      OxBackupScope.selectedAgent,
      agentId: 'shelf',
    );
    final all = await source.backupService.exportDocument(OxBackupScope.all);
    final settings = await source.backupService.exportDocument(
      OxBackupScope.settingsOnly,
    );
    final inherited = await source.backupService.exportDocument(
      OxBackupScope.selectedAgent,
      agentId: 'inherit',
    );
    expect(selected.waifuFiles, 1);
    expect(all.waifuFiles, 2);
    expect(selected.json, isNot(contains('本地修订')));
    expect(all.json, isNot(contains('unrelated-side-file')));
    expect(
      jsonDecode(all.json)['data'][OxBackupWaifu.key]['files'].keys,
      unorderedEquals(['shelf', 'other']),
    );
    for (final doc in [settings, inherited]) {
      expect(
        jsonDecode(doc.json)['data'].containsKey(OxBackupWaifu.key),
        false,
      );
    }
    expect(backup.readAsBytesSync(), utf8.encode(portable));
    expect(srcFile.readAsStringSync(), rules);
    final target = app('dest');
    add(target, 'other', local);
    target.updateReplyMode(OxReplyMode.off);
    final pre = await target.backupService.preflightDocument(selected.json);
    expect(pre.ok, true);
    expect(pre.waifu!.added, 1);
    expect(ruleFile('dest', 'shelf').existsSync(), false);
    await target.importBackupJson(selected.json, reviewedWaifu: pre.waifu);
    final fresh = app('dest')..restoreFromDisk();
    expect(ruleFile('dest', 'shelf').readAsBytesSync(), utf8.encode(portable));
    expect(fresh.waifuStore.resolve('shelf', fresh.replyMode).mode, 'longform');
    expect(fresh.replyMode, OxReplyMode.off);
    expect(fresh.waifuStore.read('other'), local);
    expect(
      fresh.persistence!.loadSync().containsKey(OxBackupWaifu.pendingKey),
      false,
    );
    final again = await fresh.backupService.preflightDocument(selected.json);
    expect(again.waifu!.summary, contains('1 份与本机相同'));
    await fresh.importBackupJson(selected.json, reviewedWaifu: again.waifu);
    fresh.waifuStore.inherit('shelf', previous: fresh.waifuStore.read('shelf'));
    final restart = app('dest')..restoreFromDisk();
    expect(restart.waifuStore.read('shelf'), isNull);
    await restart.importBackupJson(all.json);
    expect(ruleFile('dest', 'shelf').readAsBytesSync(), utf8.encode(portable));
    expect(ruleFile('dest', 'inherit').existsSync(), false);
  });

  test('源规则无效、超限或无法解码分别预检，保留目标有效和损坏原件；旧备份维持原样', () async {
    final src = app('s');
    for (final id in ['a', 'b', 'c', 'bad', 'large', 'binary', 'linked']) {
      add(src, id, rules);
    }
    ruleFile('s', 'bad').writeAsStringSync('损坏源正文不会打包');
    ruleFile('s', 'large').writeAsStringSync('花' * 12000);
    ruleFile('s', 'binary').writeAsBytesSync([0xff]);
    final secret = File('${dir.path}/outside')
      ..writeAsStringSync('outside-only');
    ruleFile('s', 'linked').deleteSync();
    Link(ruleFile('s', 'linked').path).createSync(secret.path);
    final doc = await src.backupService.exportDocument(OxBackupScope.all);
    expect(doc.waifuFiles, 3);
    expect(doc.unavailableWaifu, 4);
    for (final text in ['损坏源正文', 'outside-only', secret.path]) {
      expect(doc.json, isNot(contains(text)));
    }
    final dest = app('t');
    add(dest, 'a', local);
    add(dest, 'b', rules);
    add(dest, 'c', local);
    ruleFile('t', 'c').writeAsBytesSync([0xfe, 0xfe]);
    add(dest, 'bad', local);
    final preview = await dest.backupService.preflightDocument(doc.json);
    expect(preview.ok, true);
    final summary = preview.waifu!.summary;
    final details = {for (final r in preview.waifu!.details) r.id: r};
    expect(details['b']!.result, '本机已有相同规则');
    expect(details['large']!.result, '源文件超过 32 KiB，跳过');
    expect(details['bad']!.name, '同名助手');
    for (final message in [
      '1 份与本机相同',
      '1 份保留本机修订',
      '1 份保留本机无法解析的原件',
      '源文件超过 32 KiB 1 份',
      '源文件无效 3 份',
    ]) {
      expect(summary, contains(message));
    }
    await dest.importBackupJson(doc.json, reviewedWaifu: preview.waifu);
    expect(dest.waifuStore.read('a'), local);
    expect(dest.waifuStore.read('bad'), local);
    expect(ruleFile('t', 'c').readAsBytesSync(), [0xfe, 0xfe]);
    expect(ruleFile('t', 'large').existsSync(), false);
    final legacy = jsonDecode(doc.json) as Map;
    (legacy['data'] as Map).remove(OxBackupWaifu.key);
    final archive = jsonEncode(legacy);
    expect((await dest.backupService.preflightDocument(archive)).waifu, isNull);
    await dest.importBackupJson(archive);
    expect(dest.waifuStore.read('a'), local);
  });

  test('工作区目录拒绝读取时报告跳过，不将无法访问的源或目标当作继承', () async {
    final src = app('source'), dest = app('destination');
    add(src, 'locked', rules);
    add(dest, 'locked', local);
    final folder = ruleFile('source', 'locked').parent;
    Process.runSync('chmod', ['000', folder.path]);
    try {
      try {
        ruleFile('source', 'locked').openSync().closeSync();
        markTestSkipped('当前账户仍能读取受限目录');
        return;
      } on PathAccessException {
        final doc = await src.backupService.exportDocument(OxBackupScope.all);
        expect(doc.unavailableWaifu, 1);
        final preview = await dest.backupService.preflightDocument(doc.json);
        expect(preview.waifu!.details.single.result, '源文件无法读取，跳过');
        await dest.importBackupJson(doc.json, reviewedWaifu: preview.waifu);
        expect(dest.waifuStore.read('locked'), local);
      }
    } finally {
      Process.runSync('chmod', ['700', folder.path]);
    }
    final valid = src.backupService.exportJson(
      OxBackupScope.selectedAgent,
      agentId: 'locked',
    );
    final localFolder = ruleFile('destination', 'locked').parent;
    Process.runSync('chmod', ['000', localFolder.path]);
    try {
      final preview = await dest.backupService.preflightDocument(valid);
      expect(preview.waifu!.added, 0);
      expect(preview.waifu!.retained, 1);
      await dest.importBackupJson(valid, reviewedWaifu: preview.waifu);
    } finally {
      Process.runSync('chmod', ['700', localFolder.path]);
    }
    expect(dest.waifuStore.read('locked'), local);
  }, skip: !Platform.isLinux);

  test('错误归属、内部恢复标记与无效内容在导入前拒绝', () async {
    final src = app('s');
    add(src, 'a', rules);
    final dest = app('d');
    add(dest, 'a', local);
    final valid = src.backupService.exportJson(
      OxBackupScope.selectedAgent,
      agentId: 'a',
    );
    for (final edit in <void Function(Map, Map)>[
      (envelope, data) => envelope['scope'] = 'settingsOnly',
      (envelope, data) => envelope['scope'] = 'other',
      (_, data) => data[OxBackupWaifu.pendingKey] = {
        'version': 1,
        'files': {'a': rules},
      },
      (_, data) => data[OxBackupWaifu.key]['files']['b'] = rules,
      (_, data) => data[OxBackupWaifu.key]['files']['../outside'] = rules,
      (_, data) => data[OxBackupWaifu.key]['files']['a'] = 'malformed text',
      (_, data) => data[OxBackupWaifu.key]['files']['a'] = '页' * 12000,
      (_, data) => data[OxBackupWaifu.key]['unavailable'] = {'a': 'oversize'},
    ]) {
      final envelope = jsonDecode(valid) as Map;
      edit(envelope, envelope['data'] as Map);
      final raw = jsonEncode(envelope);
      expect((await dest.backupService.preflightDocument(raw)).ok, false);
      await expectLater(dest.importBackupJson(raw), throwsFormatException);
      expect(dest.waifuStore.read('a'), local);
    }
  });

  test('凭据处理期间的新编辑阻止已确认方案写盘；失败及再次导入保留两边的资料', () async {
    final src = app('s');
    add(src, 'a', rules);
    add(src, 'b', rules);
    final archive =
        jsonDecode(src.backupService.exportJson(OxBackupScope.all)) as Map;
    archive['data']['providers'] = [
      {
        'id': 'synth',
        'apiKey': 'fixture-key',
        'name': '合成',
        'endpoint': 'http://127.0.0.1',
        'models': [],
        'selectedModel': '',
      },
    ];
    final raw = jsonEncode(archive), vault = _Vault();
    final dest = app('d', vault: vault);
    final review = (await dest.backupService.preflightDocument(raw)).waifu!;
    final change = dest.importBackupJson(raw, reviewedWaifu: review);
    final checked = expectLater(change, throwsA(isA<OxWaifuBackupChanged>()));
    await vault.started.future;
    dest.waifuStore.save('a', local, previous: null);
    vault.release.complete();
    await checked;
    expect(dest.hasStoredAgent('a'), false);
    expect(dest.waifuStore.read('a'), local);
    expect(ruleFile('d', 'b').existsSync(), false);
    vault.fail = true;
    await expectLater(dest.importBackupJson(raw), throwsStateError);
    expect(ruleFile('d', 'b').existsSync(), false);
    expect(dest.hasStoredAgent('b'), false);
    vault.fail = false;
    await dest.importBackupJson(raw);
    expect(dest.waifuStore.read('a'), local);
    expect(dest.waifuStore.read('b'), rules);
  });

  test('已提交待恢复记录在冷开补齐；持锁的 Agent 稍后重试，其他本地改动保持', () async {
    final target = app('s');
    add(target, 'a');
    add(target, 'b');
    add(target, 'c');
    final d = target.persistence!;
    final state = d.loadSync()
      ..[OxBackupWaifu.pendingKey] = {
        'version': 1,
        'files': {'a': rules, 'b': rules, 'c': rules},
      };
    final ready = Completer<void>();
    final child = await Process.start('python3', [
      '-c',
      'import fcntl,os,sys; p=sys.argv[1]; os.makedirs(os.path.dirname(p),exist_ok=True); f=open(p,"a"); fcntl.lockf(f,fcntl.LOCK_EX); print("locked",flush=True); input()',
      '${ruleFile('s', 'b').path}.lock',
    ]);
    child.stdout.transform(utf8.decoder).listen((_) {
      if (!ready.isCompleted) ready.complete();
    });
    try {
      await ready.future.timeout(const Duration(seconds: 5));
      await d.saveConfirmed(state);
      final interrupted = app('s')..restoreFromDisk();
      expect(interrupted.waifuStore.read('a'), rules);
      expect(interrupted.waifuStore.read('b'), isNull);
      expect(
        d.loadSync()[OxBackupWaifu.pendingKey]['files'].containsKey('a'),
        false,
      );
      interrupted.waifuStore.inherit('a', previous: rules);
      interrupted.waifuStore.save('x', local, previous: null);
      expect(interrupted.waifuStore.read('x'), local);
    } finally {
      await child.stdin.close();
      await child.exitCode;
    }
    final cold = app('s')..restoreFromDisk();
    expect(cold.waifuStore.read('a'), isNull);
    expect(cold.waifuStore.read('b'), rules);
    expect(cold.waifuStore.read('c'), rules);
    expect(
      cold.persistence!.loadSync().containsKey(OxBackupWaifu.pendingKey),
      false,
    );
  }, skip: !Platform.isLinux);
}
