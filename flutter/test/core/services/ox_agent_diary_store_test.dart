import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/credentials/ox_credential_vault.dart';
import 'package:orionekox/core/services/diary/ox_agent_diary_store.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../data_migration/synthetic_keyed_vault.dart';

void main() {
  late Directory root;
  late String diaryPath;
  late _DiaryVault vault;
  final diaryError = throwsA(isA<OxAgentDiaryException>());

  setUp(() async {
    root = await Directory.systemTemp.createTemp('ox-agent-diary-');
    addTearDown(() => root.delete(recursive: true));
    diaryPath = '${root.path}/diary';
    vault = _DiaryVault();
  });

  OxAgentDiaryStore store({
    OxVaultClient? client,
    Future<bool> Function()? authenticate,
  }) {
    final result = OxAgentDiaryStore(
      null,
      vault: client ?? vault,
      resolveDirectory: () async => diaryPath,
      canAuthenticate: () async => authenticate != null,
      authenticate: authenticate,
    );
    addTearDown(result.dispose);
    return result;
  }

  Future<OxAgentDiaryReceipt> append(
    OxAgentDiaryStore store,
    String agentId,
    String id, {
    String title = '参观记录',
    String markdown = '## 观展\n记录展品与介绍。',
    void Function()? checkCurrent,
  }) => store.append(
    agentId: agentId,
    id: id,
    title: title,
    markdown: markdown,
    checkCurrent: checkCurrent,
  );

  test('标题与正文以密文落盘，按 Agent 和调用标识去重', () async {
    final diary = store();
    var notifications = 0;
    diary.addListener(() => notifications++);
    const title = '图书馆参观记录';
    const markdown = '## 观展\n记录图书分类与目录。\n';
    final receipt = await append(
      diary,
      'agent-a',
      'call',
      title: title,
      markdown: markdown,
    );
    expect(receipt.id, 'call');
    expect(receipt.removed, isFalse);
    final duplicate = await append(diary, 'agent-a', 'call', title: '重复调用');
    expect(duplicate.createdAtMs, receipt.createdAtMs);
    await append(diary, 'agent-b', 'call', title: '另一位记录者');
    expect(notifications, 2);

    final access = (await diary.open('agent-a'))!;
    final entry = (await access.list()).single;
    expect(entry.id, receipt.id);
    expect(entry.createdAtMs, receipt.createdAtMs);
    expect(entry.title, title);
    expect(entry.markdown, markdown);
    expect(await access.list(limit: 0), isEmpty);
    final other = (await diary.open('agent-b'))!;
    expect((await other.list()).single.title, '另一位记录者');

    final db = sqlite3.open(
      '$diaryPath/diary.sqlite3',
      mode: OpenMode.readOnly,
    );
    try {
      expect(db.select('SELECT ciphertext FROM diary_entries'), hasLength(2));
      expect(
        db
            .select('SELECT ciphertext FROM diary_entries')
            .map((row) => row['ciphertext']),
        everyElement(startsWith(oxVaultPrefix)),
      );
      final columns = db
          .select('PRAGMA table_info(diary_entries)')
          .map((row) => row['name']);
      expect(
        columns,
        unorderedEquals([
          'agent_id',
          'entry_id',
          'created_at_ms',
          'ciphertext',
          'private_to_agent',
        ]),
      );
    } finally {
      db.close();
    }
    await for (final file in Directory(diaryPath).list()) {
      if (file is! File) continue;
      final raw = utf8.decode(await file.readAsBytes(), allowMalformed: true);
      expect(raw, isNot(contains(title)));
      expect(raw, isNot(contains('记录图书分类与目录。')));
    }
  });

  test('删除只作用于当前 Agent，重开数据库后重放仍保留删除标记', () async {
    final diary = store();
    final receipt = await append(diary, 'agent-a', 'call');
    await append(diary, 'agent-b', 'call');
    final access = (await diary.open('agent-a'))!;
    var notifications = 0;
    diary.addListener(() => notifications++);
    await access.remove('call');
    await access.remove('call');
    expect(notifications, 1);
    expect(await access.list(), isEmpty);
    final reopened = store();
    vault.failWrap = true;
    final replay = await append(reopened, 'agent-a', 'call');
    expect(replay.removed, isTrue);
    expect(replay.createdAtMs, receipt.createdAtMs);
    expect(await (await reopened.open('agent-a'))!.list(), isEmpty);
    expect(await (await reopened.open('agent-b'))!.list(), hasLength(1));
  });

  test('按给定日界读取当前 Agent 所有未删除日记的时间点', () async {
    final diary = store();
    final startMs = DateTime.utc(2026, 3, 8, 5).millisecondsSinceEpoch;
    final endMs = startMs + const Duration(hours: 23).inMilliseconds;
    final fixtures = [
      ('agent-a', 'before', startMs - 1),
      ('agent-a', 'first', startMs),
      for (var i = 1; i <= 41; i++) ('agent-a', 'entry-$i', startMs + i),
      ('agent-a', 'tied-first', endMs - 1),
      ('agent-a', 'tied-second', endMs - 1),
      ('agent-a', 'after', endMs),
      ('agent-a', 'removed', startMs + 5),
      ('agent-b', 'other', startMs),
    ];
    for (final (agentId, id, _) in fixtures) {
      await append(diary, agentId, id);
    }
    final access = (await diary.open('agent-a'))!;
    await access.remove('removed');
    access.close();

    final db = sqlite3.open('$diaryPath/diary.sqlite3');
    try {
      for (final (agentId, id, time) in fixtures) {
        db.execute(
          'UPDATE diary_entries SET created_at_ms=? WHERE agent_id=? AND entry_id=?',
          [time, agentId, id],
        );
      }
    } finally {
      db.close();
    }
    vault.failUnwrap = true;

    final preview = await diary.dayPreview(
      'agent-a',
      startMs: startMs,
      endMs: endMs,
    );
    expect(preview.isProtected, isFalse);
    expect(preview.entries.map((entry) => (entry.id, entry.createdAtMs)), [
      ('tied-second', endMs - 1),
      ('tied-first', endMs - 1),
      for (var i = 41; i >= 1; i--) ('entry-$i', startMs + i),
      ('first', startMs),
    ]);
    expect(vault.unwrapRequests, 0);
  });

  test('日记已锁定时仅返回保护状态，已有预览授权也不读取时间点', () async {
    var authRequests = 0;
    final diary = store(
      authenticate: () async {
        authRequests++;
        return true;
      },
    );
    final entry = await append(diary, 'agent-a', 'entry');
    expect(await diary.setProtected('agent-a', true), isTrue);
    final access = (await diary.open('agent-a'))!;
    expect(access.isOpen, isTrue);
    vault.failUnwrap = true;

    for (final agentId in ['agent-a', 'agent-b']) {
      final preview = await diary.dayPreview(
        agentId,
        startMs: entry.createdAtMs,
        endMs: entry.createdAtMs + 1,
      );
      expect(preview.isProtected, agentId == 'agent-a');
      expect(preview.entries, isEmpty);
    }
    expect(authRequests, 2);
    expect(vault.unwrapRequests, 0);
    access.close();
  });

  test('锁的双向切换均需授权，成功后仅撤销当前 Agent 的访问', () async {
    var confirm = false;
    var prompts = 0;
    final diary = store(
      authenticate: () async {
        prompts++;
        return confirm;
      },
    );
    final first = (await diary.open('agent-a'))!;
    final other = (await diary.open('agent-b'))!;
    final accessAtNotification = <bool>[];
    diary.addListener(() => accessAtNotification.add(first.isOpen));

    expect(await diary.supportsLock(), isTrue);
    expect(await diary.setProtected('agent-a', true), isFalse);
    expect(await diary.isProtected('agent-a'), isFalse);
    expect(first.isOpen, isTrue);
    expect(accessAtNotification, isEmpty);
    confirm = true;
    expect(await diary.setProtected('agent-a', true), isTrue);
    expect(await diary.isProtected('agent-a'), isTrue);
    expect(accessAtNotification, [false]);
    expect(first.isOpen, isFalse);
    expect(other.isOpen, isTrue);
    await expectLater(first.list(), diaryError);
    await expectLater(first.remove('call'), diaryError);
    expect(await diary.open('agent-a', requestAuthentication: false), isNull);
    expect(prompts, 2);

    confirm = false;
    expect(await diary.open('agent-a'), isNull);
    expect(await diary.setProtected('agent-a', false), isFalse);
    expect(await diary.isProtected('agent-a'), isTrue);
    await append(diary, 'agent-a', 'call');
    confirm = true;
    final authenticated = (await diary.open('agent-a'))!;
    expect(authenticated.isProtected, isTrue);
    expect(await authenticated.list(), hasLength(1));
    expect(await diary.setProtected('agent-a', false), isTrue);
    expect(authenticated.isOpen, isFalse);
    final unlocked = (await diary.open('agent-a'))!;
    expect(unlocked.isProtected, isFalse);
    expect(prompts, 6);
  });

  test('关闭预览后不会收到正在解密的日记', () async {
    final diary = store();
    await append(diary, 'agent-a', 'call');
    final access = (await diary.open('agent-a'))!;
    vault.pauseUnwrap();
    final pending = expectLater(access.list(), diaryError);
    await vault.unwrapStarted.future;
    access.close();
    expect(access.isOpen, isFalse);
    vault.resumeUnwrap();
    await pending;
    await expectLater(access.remove('call'), diaryError);
  });

  test('另一实例切换锁状态后再还原仍撤销正在解密的旧访问', () async {
    final reader = store();
    final settings = store(authenticate: () async => true);
    await append(reader, 'agent-a', 'call');
    final access = (await reader.open('agent-a'))!;
    vault.pauseUnwrap();
    final pending = expectLater(access.list(), diaryError);
    await vault.unwrapStarted.future;
    expect(await settings.setProtected('agent-a', true), isTrue);
    expect(await settings.setProtected('agent-a', false), isTrue);
    expect(access.isOpen, isFalse);
    vault.resumeUnwrap();
    await pending;
    expect(await (await reader.open('agent-a'))!.list(), hasLength(1));
  });

  test('打开时系统验证绑定于当次锁版本', () async {
    final started = Completer<void>();
    final result = Completer<bool>();
    final reader = store(
      authenticate: () {
        started.complete();
        return result.future;
      },
    );
    final settings = store(authenticate: () async => true);
    expect(await settings.setProtected('agent-a', true), isTrue);
    final pending = reader.open('agent-a');
    await started.future;
    expect(await settings.setProtected('agent-a', false), isTrue);
    expect(await settings.setProtected('agent-a', true), isTrue);
    result.complete(true);
    expect(await pending, isNull);
  });

  test('解密结束前删除的记录不会出现在结果中', () async {
    final diary = store();
    await append(diary, 'agent-a', 'call');
    final access = (await diary.open('agent-a'))!;
    vault.pauseUnwrap();
    final pending = access.list();
    await vault.unwrapStarted.future;
    final other = (await store().open('agent-a'))!;
    await other.remove('call');
    vault.resumeUnwrap();
    expect(await pending, isEmpty);
  });

  test('写入期间授权失效时回滚，重试可写入同一标识', () async {
    final diary = store();
    final wrapStarted = vault.wrapStarted = Completer<void>();
    final wrapGate = vault.wrapGate = Completer<void>();
    const revoked = '写入授权已撤回';
    var valid = true;
    var notifications = 0;
    diary.addListener(() => notifications++);
    final pending = expectLater(
      append(
        diary,
        'agent-a',
        'call',
        checkCurrent: () {
          if (!valid) throw revoked;
        },
      ),
      throwsA(revoked),
    );
    await wrapStarted.future;
    valid = false;
    wrapGate.complete();
    await pending;
    expect(notifications, 0);
    final access = (await diary.open('agent-a'))!;
    expect(await access.list(), isEmpty);
    final retry = await append(diary, 'agent-a', 'call', title: '重试后的记录');
    expect(retry.removed, isFalse);
    expect(notifications, 1);
    expect((await access.list()).single.title, '重试后的记录');
  });

  test('并发实例只提交一条同标识写入', () async {
    final first = store();
    final otherVault = _DiaryVault();
    final second = store(client: otherVault);
    final firstStarted = vault.wrapStarted = Completer<void>();
    final secondStarted = otherVault.wrapStarted = Completer<void>();
    final gate = vault.wrapGate = otherVault.wrapGate = Completer<void>();
    final firstWrite = append(first, 'agent-a', 'call', title: '第一份记录');
    final secondWrite = append(second, 'agent-a', 'call', title: '第二份记录');
    await Future.wait([firstStarted.future, secondStarted.future]);
    gate.complete();
    final receipts = await Future.wait([firstWrite, secondWrite]);
    expect(
      receipts.map((receipt) => receipt.createdAtMs).toSet(),
      hasLength(1),
    );
    expect(await (await first.open('agent-a'))!.list(), hasLength(1));
  });

  test('Vault 失败或返回明文时没有落盘记录', () async {
    final diary = store();
    vault.failWrap = true;
    await expectLater(append(diary, 'agent-a', 'first'), diaryError);
    vault.failWrap = false;
    vault.returnPlaintext = true;
    await expectLater(append(diary, 'agent-a', 'second'), diaryError);
    expect(await (await diary.open('agent-a'))!.list(), isEmpty);
    final db = sqlite3.open(
      '$diaryPath/diary.sqlite3',
      mode: OpenMode.readOnly,
    );
    try {
      expect(db.select('SELECT * FROM diary_entries'), isEmpty);
    } finally {
      db.close();
    }
  });

  for (final (transplant, sourceAgent, sourceId) in [
    ('其他条目', 'agent-a', 'source'),
    ('其他 Agent', 'agent-b', 'target'),
  ]) {
    test('拒绝替换为$transplant密文的记录', () async {
      final diary = store();
      await append(diary, 'agent-a', 'target');
      await append(diary, sourceAgent, sourceId);
      final db = sqlite3.open('$diaryPath/diary.sqlite3');
      try {
        db.execute(
          '''
          UPDATE diary_entries SET (ciphertext, created_at_ms) = (
            SELECT ciphertext, created_at_ms FROM diary_entries WHERE agent_id=? AND entry_id=?
          ) WHERE agent_id=? AND entry_id=?
        ''',
          [sourceAgent, sourceId, 'agent-a', 'target'],
        );
      } finally {
        db.close();
      }
      final access = (await diary.open('agent-a'))!;
      await expectLater(access.list(), diaryError);
    });
  }

  test('Linux 在状态文件旁创建用户私有日记目录', skip: !Platform.isLinux, () async {
    final statePath = '${root.path}/state.json';
    final diary = OxAgentDiaryStore(statePath, vault: vault);
    addTearDown(diary.dispose);
    expect(await diary.supportsLock(), isFalse);
    await append(diary, 'agent-a', 'call');
    expect(await File('$statePath.agent-diary/diary.sqlite3').exists(), isTrue);
    expect(
      (await Directory('$statePath.agent-diary').stat()).mode & 0x1ff,
      0x1c0,
    );
  });
}

class _DiaryVault extends SyntheticKeyedVault {
  bool returnPlaintext = false;
  int unwrapRequests = 0;
  Completer<void>? _unwrapGate;
  late Completer<void> unwrapStarted;

  void pauseUnwrap() {
    unwrapStarted = Completer<void>();
    _unwrapGate = Completer<void>();
  }

  void resumeUnwrap() {
    _unwrapGate!.complete();
    _unwrapGate = null;
  }

  @override
  Future<Map<String, String>> wrapBatch(Map<String, String> entries) async =>
      returnPlaintext ? entries : super.wrapBatch(entries);

  @override
  Future<Map<String, OxUnwrapItem>> unwrapBatch(
    Map<String, String> entries,
  ) async {
    unwrapRequests++;
    final result = await super.unwrapBatch(entries);
    final gate = _unwrapGate;
    if (gate != null) {
      unwrapStarted.complete();
      await gate.future;
    }
    return result;
  }
}
