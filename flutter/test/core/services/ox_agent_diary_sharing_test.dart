import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/credentials/ox_credential_vault.dart';
import 'package:orionekox/core/services/diary/ox_agent_diary_store.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../data_migration/synthetic_keyed_vault.dart';

void main() {
  const agentId = 'agent-a';
  const otherAgent = 'agent-b';
  const defaultSession = 'session-a';
  const entryId = 'entry-a';
  final diaryError = throwsA(isA<OxAgentDiaryException>());
  late Directory root;
  late String databasePath;
  late _DiaryVault vault;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('ox-diary-sharing-');
    addTearDown(() => root.delete(recursive: true));
    databasePath = '${root.path}/diary.sqlite3';
    vault = _DiaryVault();
  });

  OxAgentDiaryShareScope scope({
    String agent = agentId,
    String session = defaultSession,
    String? recipient,
  }) => (agentId: agent, sessionId: session, recipient: recipient ?? 'a' * 64);

  OxAgentDiaryStore store({Future<bool> Function()? authenticate}) {
    final diary = OxAgentDiaryStore(
      null,
      vault: vault,
      resolveDirectory: () async => root.path,
      canAuthenticate: () async => authenticate != null,
      authenticate: authenticate,
    );
    addTearDown(diary.dispose);
    return diary;
  }

  Future<void> append(
    OxAgentDiaryStore diary,
    String id, {
    String author = agentId,
  }) async {
    await diary.append(
      agentId: author,
      id: id,
      title: '展览记录',
      markdown: '## 观展\n阅读作品介绍。',
    );
  }

  test('旧库迁移保留密文和锁定状态，日记在明确分享后才可按会话读取', () async {
    const title = '图书分类';
    const markdown = '记录目录的分类方式。';
    const createdAtMs = 123456;
    final ciphertext = vault.encodeForCurrentDevice(
      jsonEncode({
        'version': 1,
        'agentId': agentId,
        'id': entryId,
        'createdAtMs': createdAtMs,
        'title': title,
        'markdown': markdown,
      }),
    );
    final legacy = sqlite3.open(databasePath);
    try {
      legacy.execute('''
        CREATE TABLE diary_entries(
          agent_id TEXT NOT NULL,
          entry_id TEXT NOT NULL,
          created_at_ms INTEGER NOT NULL,
          ciphertext TEXT,
          PRIMARY KEY(agent_id, entry_id)
        ) STRICT;
        CREATE INDEX diary_recent ON diary_entries(agent_id, created_at_ms DESC)
          WHERE ciphertext IS NOT NULL;
        CREATE TABLE diary_protection(
          agent_id TEXT PRIMARY KEY NOT NULL,
          enabled INTEGER NOT NULL CHECK(enabled IN (0, 1)),
          revision INTEGER NOT NULL CHECK(revision > 0)
        ) STRICT;
        PRAGMA user_version=1;
      ''');
      legacy.execute('INSERT INTO diary_entries VALUES (?, ?, ?, ?)', [
        agentId,
        entryId,
        createdAtMs,
        ciphertext,
      ]);
      legacy.execute('INSERT INTO diary_protection VALUES (?, 1, 3)', [
        agentId,
      ]);
    } finally {
      legacy.close();
    }
    var prompts = 0;
    final diary = store(
      authenticate: () async {
        prompts++;
        return true;
      },
    );
    final target = scope();
    expect(await diary.hasSharedEntries(target), isFalse);
    expect(await diary.readSharedEntries(target), isEmpty);
    expect(await diary.isProtected(agentId), isTrue);
    expect(vault.unwrapSlots, isEmpty);
    expect(prompts, 0);
    final access = (await diary.open(agentId))!;
    expect(await diary.hasSharedEntries(target), isFalse);
    await access.shareEntry(entryId, scope: target);
    access.close();
    expect(prompts, 1);
    expect(vault.unwrapSlots, isEmpty);

    final reopened = store();
    expect(await reopened.hasSharedEntries(target), isTrue);
    final read = (await reopened.readSharedEntries(target)).single;
    expect(read.scope, target);
    expect(read.entry.id, entryId);
    expect(read.entry.createdAtMs, createdAtMs);
    expect(read.entry.title, title);
    expect(read.entry.markdown, markdown);
    expect(reopened.stillShared(read), isTrue);
    expect(prompts, 1);

    final migrated = sqlite3.open(databasePath, mode: OpenMode.readOnly);
    try {
      expect(migrated.userVersion, 3);
      expect(
        migrated.select('SELECT ciphertext FROM diary_entries').single.values,
        [ciphertext],
      );
      expect(
        migrated.select('SELECT * FROM diary_shares').single.keys,
        unorderedEquals([
          'grant_id',
          'agent_id',
          'entry_id',
          'session_id',
          'recipient',
        ]),
      );
    } finally {
      migrated.close();
    }
    final raw = utf8.decode(
      await File(databasePath).readAsBytes(),
      allowMalformed: true,
    );
    expect(raw, isNot(contains(title)));
    expect(raw, isNot(contains(markdown)));
  });

  test('分享与撤回验证预览、条目归属和当前操作范围', () async {
    var prompts = 0;
    final diary = store(
      authenticate: () async {
        prompts++;
        return true;
      },
    );
    await append(diary, entryId);
    await append(diary, 'other-entry', author: otherAgent);
    final target = scope();
    final foreign = scope(agent: otherAgent);
    final beforeLock = (await diary.open(agentId))!;
    expect(await diary.setProtected(agentId, true), isTrue);
    var notifications = 0;
    diary.addListener(() => notifications++);
    expect(await diary.open(agentId, requestAuthentication: false), isNull);
    expect(() => beforeLock.sharedScopes(entryId), diaryError);
    await expectLater(
      beforeLock.shareEntry(entryId, scope: target),
      diaryError,
    );
    await expectLater(
      beforeLock.revokeEntry(entryId, scope: target),
      diaryError,
    );
    expect(await diary.hasSharedEntries(target), isFalse);
    expect(prompts, 1);

    final access = (await diary.open(agentId))!;
    await expectLater(
      access.shareEntry('other-entry', scope: target),
      diaryError,
    );
    await expectLater(access.shareEntry(entryId, scope: foreign), diaryError);
    await expectLater(access.revokeEntry(entryId, scope: foreign), diaryError);
    await expectLater(
      access.shareEntry(entryId, scope: scope(recipient: 'invalid')),
      diaryError,
    );
    const expired = OxAgentDiaryException('会话已切换。');
    void checkCurrent() => throw expired;
    await expectLater(
      access.shareEntry(entryId, scope: target, checkCurrent: checkCurrent),
      throwsA(same(expired)),
    );
    expect(access.sharedScopes(entryId), isEmpty);
    expect(await diary.hasSharedEntries(target), isFalse);
    expect(notifications, 0);

    await access.shareEntry(entryId, scope: target);
    await expectLater(
      access.revokeEntry(entryId, scope: target, checkCurrent: checkCurrent),
      throwsA(same(expired)),
    );
    expect(access.sharedScopes(entryId), {target});
    expect(await diary.hasSharedEntries(target), isTrue);
    expect(notifications, 1);
    expect(prompts, 2);
    expect(vault.unwrapSlots, isEmpty);
    expect(await diary.setProtected(agentId, false), isTrue);
    expect(access.isOpen, isFalse);
    expect(await diary.hasSharedEntries(target), isTrue);
    expect((await diary.readSharedEntries(target)).single.entry.id, entryId);
    expect(prompts, 3);
  });

  test('按精确范围和分享顺序分页，只解密查询命中的条目', () async {
    final diary = store();
    await append(diary, 'first');
    await append(diary, 'second');
    await append(diary, 'private');
    final access = (await diary.open(agentId))!;
    final target = scope();
    await access.shareEntry('second', scope: target);
    await access.shareEntry('first', scope: target);
    for (final different in [
      scope(agent: otherAgent),
      scope(session: 'session-b'),
      scope(recipient: 'b' * 64),
    ]) {
      expect(await diary.hasSharedEntries(different), isFalse);
      expect(await diary.readSharedEntries(different), isEmpty);
    }
    expect(await diary.readSharedEntries(target, entryId: 'private'), isEmpty);
    expect(await diary.readSharedEntries(target, limit: 0), isEmpty);
    expect(await diary.readSharedEntries(target, offset: 2), isEmpty);
    await expectLater(diary.readSharedEntries(target, limit: -1), diaryError);
    await expectLater(diary.readSharedEntries(target, offset: -1), diaryError);
    expect(vault.unwrapSlots, isEmpty);

    expect((await diary.readSharedEntries(target)).single.entry.id, 'first');
    expect(
      (await diary.readSharedEntries(target, offset: 1)).single.entry.id,
      'second',
    );
    expect(
      (await diary.readSharedEntries(
        target,
        entryId: 'second',
      )).single.entry.id,
      'second',
    );
    expect(vault.unwrapSlots, [
      [
        jsonEncode(['diary', agentId, 'first']),
      ],
      [
        jsonEncode(['diary', agentId, 'second']),
      ],
      [
        jsonEncode(['diary', agentId, 'second']),
      ],
    ]);
    final all = await diary.readSharedEntries(target, limit: 2);
    expect(all.map((read) => read.entry.id), ['first', 'second']);
  });

  test('Agent 锁定日记后隐藏内容并撤销分享，公开后可重新分享', () async {
    final diary = store(authenticate: () async => true);
    await append(diary, entryId);
    final target = scope();
    final access = (await diary.open(agentId))!;
    await access.shareEntry(entryId, scope: target);
    final shared = (await diary.readSharedEntries(target)).single;
    expect(await diary.setPrivateForOwner(agentId, entryId,
      isPrivate: true, checkCurrent: () {},
    ), isTrue);
    expect(diary.stillShared(shared), isFalse);
    expect(await diary.readSharedEntries(target), isEmpty);
    final previews = vault.unwrapSlots.length;
    final row = (await access.list()).single;
    expect(row.isPrivate, isTrue);
    expect(row.title, isEmpty);
    expect(row.markdown, isEmpty);
    expect(vault.unwrapSlots, hasLength(previews));
    await expectLater(access.shareEntry(entryId, scope: target), diaryError);
    await expectLater(diary.setPrivateForOwner(otherAgent, entryId,
      isPrivate: false, checkCurrent: () {},
    ), diaryError);
    await diary.setPrivateForOwner(agentId, entryId,
      isPrivate: false, checkCurrent: () {},
    );
    expect((await access.list()).single.title, '展览记录');
    expect(await diary.hasSharedEntries(target), isFalse);
    await access.shareEntry(entryId, scope: target);
    expect(await diary.hasSharedEntries(target), isTrue);
  });

  test('再次分享同篇日记会置于当前范围首位并更新授权版本', () async {
    final diary = store();
    await append(diary, entryId);
    await append(diary, 'entry-b');
    final target = scope();
    final otherTarget = scope(session: 'session-b');
    final access = (await diary.open(agentId))!;
    await access.shareEntry(entryId, scope: target);
    await access.shareEntry(entryId, scope: otherTarget);
    final previous = (await diary.readSharedEntries(target)).single;
    final other = (await diary.readSharedEntries(otherTarget)).single;
    await access.shareEntry('entry-b', scope: target);
    expect((await diary.readSharedEntries(target)).single.entry.id, 'entry-b');
    expect(diary.stillShared(previous), isTrue);

    await access.shareEntry(entryId, scope: target);
    expect(diary.stillShared(previous), isFalse);
    expect(diary.stillShared(other), isTrue);
    final updated = await diary.readSharedEntries(target, limit: 3);
    expect(updated.map((read) => read.entry.id), [entryId, 'entry-b']);
    expect(diary.stillShared(updated.first), isTrue);
  });

  test('撤回旧接收方的分享，删除日记清理该条目的所有授权', () async {
    final diary = store();
    final second = store();
    await append(diary, entryId);
    await append(diary, entryId, author: otherAgent);
    final oldRecipient = scope();
    final newRecipient = scope(recipient: 'b' * 64);
    final otherSession = scope(session: 'session-b');
    final otherOwner = scope(agent: otherAgent);
    final access = (await diary.open(agentId))!;
    final other = (await diary.open(otherAgent))!;
    await access.shareEntry(entryId, scope: oldRecipient);
    await access.shareEntry(entryId, scope: newRecipient);
    await access.shareEntry(entryId, scope: otherSession);
    await other.shareEntry(entryId, scope: otherOwner);
    final oldRead = (await second.readSharedEntries(oldRecipient)).single;
    expect(access.sharedScopes(entryId), {
      oldRecipient,
      newRecipient,
      otherSession,
    });
    expect(other.sharedScopes(entryId), {otherOwner});
    await access.revokeEntry(entryId, scope: oldRecipient);
    expect(second.stillShared(oldRead), isFalse);
    expect(await second.hasSharedEntries(oldRecipient), isFalse);
    expect(access.sharedScopes(entryId), {newRecipient, otherSession});
    final newRead = (await second.readSharedEntries(newRecipient)).single;

    await access.remove(entryId);
    expect(second.stillShared(newRead), isFalse);
    expect(await second.hasSharedEntries(newRecipient), isFalse);
    expect(await second.readSharedEntries(otherSession), isEmpty);
    expect(access.sharedScopes(entryId), isEmpty);
    expect(await second.hasSharedEntries(otherOwner), isTrue);
    await expectLater(
      access.shareEntry(entryId, scope: newRecipient),
      diaryError,
    );
    final db = sqlite3.open(databasePath, mode: OpenMode.readOnly);
    try {
      expect(
        db.select('SELECT agent_id FROM diary_shares').single['agent_id'],
        otherAgent,
      );
    } finally {
      db.close();
    }
  });

  test('解密期间撤回并重授后，待完成读取和旧回执均失效', () async {
    final diary = store();
    final second = store();
    await append(diary, entryId);
    final target = scope();
    final access = (await second.open(agentId))!;
    await access.shareEntry(entryId, scope: target);
    final previous = (await diary.readSharedEntries(target)).single;
    final started = vault.unwrapStarted = Completer<void>();
    final gate = vault.unwrapGate = Completer<void>();
    final pending = diary.readSharedEntries(target);
    await started.future;
    await access.revokeEntry(entryId, scope: target);
    await access.shareEntry(entryId, scope: target);
    expect(diary.stillShared(previous), isFalse);
    gate.complete();
    expect(await pending, isEmpty);
    final current = (await diary.readSharedEntries(target)).single;
    expect(diary.stillShared(current), isTrue);
  });

  test('解密结束后重新检查当前会话和接收方', () async {
    final diary = store();
    await append(diary, entryId);
    final target = scope();
    final access = (await diary.open(agentId))!;
    await access.shareEntry(entryId, scope: target);
    final started = vault.unwrapStarted = Completer<void>();
    final gate = vault.unwrapGate = Completer<void>();
    var current = target;
    const stale = OxAgentDiaryException('此会话的接收方已更换。');
    final pending = expectLater(
      diary.readSharedEntries(
        target,
        checkCurrent: () {
          if (current != target) throw stale;
        },
      ),
      throwsA(same(stale)),
    );
    await started.future;
    current = scope(recipient: 'c' * 64);
    gate.complete();
    await pending;
    expect(await diary.hasSharedEntries(target), isTrue);
    expect(await diary.readSharedEntries(current), isEmpty);
  });
}

class _DiaryVault extends SyntheticKeyedVault {
  final unwrapSlots = <List<String>>[];
  Completer<void>? unwrapStarted;
  Completer<void>? unwrapGate;

  @override
  Future<Map<String, OxUnwrapItem>> unwrapBatch(
    Map<String, String> entries,
  ) async {
    unwrapSlots.add(entries.keys.toList());
    final result = await super.unwrapBatch(entries);
    unwrapStarted?.complete();
    unwrapStarted = null;
    await unwrapGate?.future;
    return result;
  }
}
