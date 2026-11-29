import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_account_models.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_account_store.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_accounts_service.dart';
import 'package:orionekox/core/services/credentials/ox_credential_vault.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../data_migration/synthetic_keyed_vault.dart';

void main() {
  late Directory root;
  late String path;
  late DateTime clock;
  late _Vault vault;
  final rejected = throwsA(isA<OxAgentAccountException>());
  final origin = Uri.parse('https://social.example');
  const identity = OxAgentSocialIdentity(remoteId: '100', handle: '@garden');
  const token = 'fixture-credential-garden';
  const text = '温室将在周末开放。';

  setUp(() async {
    root = await Directory.systemTemp.createTemp('ox-account-store-');
    addTearDown(() => root.delete(recursive: true));
    path = '${root.path}/accounts';
    clock = DateTime.utc(2026, 1, 1);
    vault = _Vault();
  });

  OxAgentAccountStore createStore() => OxAgentAccountStore(
    null,
    vault: vault,
    resolveDirectory: () async => path,
    now: () => clock,
  );

  OxAgentAccountStore open() {
    final store = createStore();
    addTearDown(store.dispose);
    return store;
  }

  Database raw() {
    final db = sqlite3.open('$path/accounts.sqlite3');
    addTearDown(db.close);
    return db;
  }

  Future<OxAgentAccount> connect(
    OxAgentAccountStore store, {
    String agentId = 'agent-a',
    String label = '植物园',
    String accessToken = token,
    OxAgentSocialIdentity remote = identity,
    bool workflow = false,
    OxAgentAccount? replace,
    void Function()? checkCurrent,
  }) => store.saveAccount(
    agentId: agentId,
    origin: origin,
    label: label,
    identity: remote,
    accessToken: accessToken,
    allowRead: true,
    allowDrafts: true,
    allowAutomation: workflow,
    replace: replace,
    checkCurrent: checkCurrent,
  );

  Future<OxAgentAccountDraft> draft(
    OxAgentAccountStore store,
    OxAgentAccount account, {
    String id = 'draft-1',
    String body = text,
    OxAgentAccountActor actor = OxAgentAccountActor.agent,
    void Function()? checkCurrent,
  }) => store.saveDraft(
    account: account,
    id: id,
    text: body,
    visibility: OxAgentPostVisibility.followers,
    actor: actor,
    sessionId: 'session-1',
    checkCurrent: checkCurrent,
  );

  test('账号、草稿和活动按 Agent 保存，令牌与正文以密文落盘', () async {
    final store = open();
    final first = await connect(store);
    final second = await connect(
      store,
      agentId: 'agent-b',
      accessToken: 'fixture-credential-library',
    );
    final saved = await draft(store, first);
    final duplicate = await draft(store, first, body: '更新后的内容。');
    await draft(store, second, body: '图书馆今天开放。');
    expect(duplicate.createdAtMs, saved.createdAtMs);

    final reopened = open();
    expect(await reopened.account(first.agentId, second.id), isNull);
    expect(await reopened.listAccounts(first.agentId), hasLength(1));
    expect(await reopened.accessToken(first), token);
    expect(await reopened.accessToken(second), 'fixture-credential-library');
    expect((await reopened.reviewDraft(first.agentId, saved.id)).text, text);
    expect(
      (await reopened.reviewDraft(second.agentId, saved.id)).text,
      '图书馆今天开放。',
    );
    await expectLater(reopened.reviewDraft('agent-c', saved.id), rejected);
    final view = await reopened.dashboard(first.agentId);
    expect(view.drafts, hasLength(1));
    expect(view.activity.map((entry) => entry.action), [
      OxAgentAccountAction.draft,
      OxAgentAccountAction.connect,
    ]);
    expect(view.activity.first.actor, OxAgentAccountActor.agent);
    expect(view.activity.first.sessionId, 'session-1');

    final db = raw();
    for (final (table, column) in [
      ('agent_accounts', 'token_ciphertext'),
      ('account_drafts', 'ciphertext'),
    ]) {
      expect(
        db.select('SELECT $column FROM $table').map((row) => row[column]),
        everyElement(startsWith(oxVaultPrefix)),
      );
    }
    final rawText = utf8.decode(
      await File('$path/accounts.sqlite3').readAsBytes(),
      allowMalformed: true,
    );
    expect(rawText, isNot(contains(token)));
    expect(rawText, isNot(contains(text)));
    if (Platform.isLinux) {
      expect((await Directory(path).stat()).mode & 0x1ff, 0x1c0);
    }
  });

  test('按日期和 Agent 读取活动，按 ID 查找原记录和仍可查看的草稿', () async {
    final store = createStore();
    final accounts = OxAgentAccountsService(
      store,
      isAgentActive: (id) => id == 'agent-a' || id == 'agent-b',
    );
    addTearDown(accounts.dispose);
    final first = await connect(store);
    final second = await connect(store, agentId: 'agent-b');
    final start = clock.add(const Duration(days: 1));
    final end = start.add(const Duration(days: 1));
    clock = start;
    final saved = await draft(store, first);
    await draft(store, second);
    await store.recordHome(
      first,
      actor: OxAgentAccountActor.agent,
      sessionId: 'session-1',
      result: OxAgentAccountResult.succeeded,
      detail: 'read_count=2',
    );
    clock = end.subtract(const Duration(milliseconds: 1));
    await store.recordHome(
      first,
      actor: OxAgentAccountActor.agent,
      sessionId: 'session-1',
      result: OxAgentAccountResult.rejected,
    );
    clock = end;
    await store.setPaused(first, true);
    final unwrapCalls = vault.unwrapCalls;

    final activity = await accounts.activityForDay(
      first.agentId,
      startMs: start.millisecondsSinceEpoch,
      endMs: end.millisecondsSinceEpoch,
    );
    expect(activity.map((entry) => (entry.action, entry.atMs)), [
      (OxAgentAccountAction.home, end.millisecondsSinceEpoch - 1),
      (OxAgentAccountAction.home, start.millisecondsSinceEpoch),
      (OxAgentAccountAction.draft, start.millisecondsSinceEpoch),
    ]);
    expect(activity[1].id, greaterThan(activity[2].id));
    expect(activity[1].detail, '返回 2 条帖子。');
    final draftId = activity.last.id.toString();
    final detail = await accounts.activityById(first.agentId, draftId);
    expect(detail?.activity.id, activity.last.id);
    expect(detail?.draft?.id, saved.id);
    expect(detail?.draft?.accountId, first.id);
    expect(await accounts.activityById(second.agentId, draftId), isNull);
    expect(await accounts.activityById(first.agentId, 'missing'), isNull);
    await expectLater(
      accounts.activityById('agent-removed', draftId),
      rejected,
    );

    await store.discardDraft(saved);
    final historical = await accounts.activityById(first.agentId, draftId);
    expect(historical?.activity.id, activity.last.id);
    expect(historical?.draft, isNull);
    expect(vault.unwrapCalls, unwrapCalls);
  });

  test('更新令牌保留原身份和暂停状态，移除清除密文并保留旧草稿', () async {
    final store = open();
    final account = await connect(store);
    final saved = await draft(store, account);
    await store.setPaused(account, true);
    final paused = (await store.account(account.agentId, account.id))!;
    expect(paused.revision, account.revision + 1);
    expect(() => store.checkCurrent(account), rejected);
    await expectLater(store.accessToken(paused), rejected);
    await expectLater(connect(store, replace: account), rejected);
    await expectLater(
      connect(
        store,
        replace: paused,
        remote: const OxAgentSocialIdentity(remoteId: '200', handle: '@other'),
      ),
      rejected,
    );
    await expectLater(
      connect(store, replace: paused, agentId: 'agent-b'),
      rejected,
    );
    final updated = await connect(
      store,
      replace: paused,
      label: '新的名称',
      remote: const OxAgentSocialIdentity(remoteId: '100', handle: '@renamed'),
      accessToken: 'fixture-credential-renewed',
      checkCurrent: () => store.checkCurrent(paused),
    );
    expect(updated.id, account.id);
    expect(updated.label, account.label);
    expect(updated.identity.handle, account.identity.handle);
    expect(updated.paused, isTrue);
    expect(updated.revision, paused.revision + 1);
    await store.setPaused(updated, false);
    final active = (await store.account(account.agentId, account.id))!;
    expect(await store.accessToken(active), 'fixture-credential-renewed');

    final db = raw();
    final sealedToken =
        db
                .select('SELECT token_ciphertext FROM agent_accounts')
                .single['token_ciphertext']
            as String;
    vault.failWrap = true;
    vault.failUnwrap = true;
    await store.revoke(active);
    expect(await store.account(account.agentId, account.id), isNull);
    expect(
      db
          .select('SELECT token_ciphertext FROM agent_accounts')
          .single['token_ciphertext'],
      isNull,
    );
    final rawText = utf8.decode(
      await File('$path/accounts.sqlite3').readAsBytes(),
      allowMalformed: true,
    );
    expect(rawText, isNot(contains(sealedToken)));
    await expectLater(store.accessToken(active), rejected);
    vault.failUnwrap = false;
    final review = await open().reviewDraft(account.agentId, saved.id);
    expect(review.account, isNull);
    expect(review.text, text);
    expect(
      (await store.dashboard(account.agentId)).activity
          .map((entry) => entry.action),
      [
        OxAgentAccountAction.revoke,
        OxAgentAccountAction.resume,
        OxAgentAccountAction.reauthorize,
        OxAgentAccountAction.pause,
        OxAgentAccountAction.draft,
        OxAgentAccountAction.connect,
      ],
    );
  });

  test('拒绝调换账号令牌和草稿密文，也拒绝回放先前的令牌密文', () async {
    final store = open();
    final first = await connect(store);
    final second = await connect(store, agentId: 'agent-b');
    final saved = await draft(store, first);
    await draft(store, second);
    final other = await connect(store, label: '另一个账号');
    await expectLater(draft(store, other), rejected);
    final db = raw();
    final oldCiphertext = db.select(
      'SELECT token_ciphertext FROM agent_accounts WHERE id=?',
      [first.id],
    ).single['token_ciphertext'];
    final renewed = await connect(store, replace: first);
    db.execute('UPDATE agent_accounts SET token_ciphertext=? WHERE id=?', [
      oldCiphertext,
      first.id,
    ]);
    await expectLater(store.accessToken(renewed), rejected);
    db.execute(
      'UPDATE agent_accounts SET token_ciphertext=(SELECT token_ciphertext FROM agent_accounts WHERE id=?) WHERE id=?',
      [second.id, first.id],
    );
    await expectLater(store.accessToken(renewed), rejected);
    db.execute(
      'UPDATE account_drafts SET ciphertext=(SELECT ciphertext FROM account_drafts WHERE agent_id=?) WHERE agent_id=?',
      [second.agentId, first.agentId],
    );
    await expectLater(store.reviewDraft(first.agentId, saved.id), rejected);
    expect((await store.reviewDraft(second.agentId, saved.id)).text, text);
  });

  test('密文未通过验证或会话已经结束时回滚账号和草稿写入', () async {
    final store = open();
    vault.failUnwrap = true;
    await expectLater(connect(store), rejected);
    vault.failUnwrap = false;
    expect((await store.dashboard('agent-a')).activity, isEmpty);
    final existing = await connect(store);
    final existingToken = await store.accessToken(existing);

    final wrapStarted = vault.wrapStarted = Completer<void>();
    final wrapGate = vault.wrapGate = Completer<void>();
    var active = true;
    final connecting = expectLater(
      connect(
        store,
        replace: existing,
        accessToken: 'fixture-next-credential',
        checkCurrent: () {
          if (!active) throw StateError('fixture-callback-value');
        },
      ),
      throwsA(
        isA<OxAgentAccountException>().having(
          (error) => error.message,
          'message',
          isNot(contains('fixture-callback-value')),
        ),
      ),
    );
    await wrapStarted.future;
    active = false;
    wrapGate.complete();
    await connecting;
    expect(await store.accessToken(existing), existingToken);
    expect((await store.dashboard('agent-a')).activity, hasLength(1));

    final draftStarted = vault.wrapStarted = Completer<void>();
    final draftGate = vault.wrapGate = Completer<void>();
    final saving = expectLater(draft(store, existing), rejected);
    await draftStarted.future;
    final other = open();
    await other.updatePermissions(
      existing,
      allowRead: true,
      allowDrafts: false,
      allowAutomation: false,
    );
    draftGate.complete();
    await saving;
    final view = await store.dashboard(existing.agentId);
    expect(view.accounts.single.allowDrafts, isFalse);
    expect(view.drafts, isEmpty);
    expect(view.activity.map((entry) => entry.action), [
      OxAgentAccountAction.permissions,
      OxAgentAccountAction.connect,
    ]);
  });

  test('解密期间暂停账号会拒绝返回令牌，恢复后新修订可以读取', () async {
    final store = open();
    final account = await connect(store);
    final started = vault.unwrapStarted = Completer<void>();
    final gate = vault.unwrapGate = Completer<void>();
    final reading = expectLater(store.accessToken(account), rejected);
    await started.future;
    final peer = open();
    await peer.setPaused(account, true);
    final paused = (await peer.account(account.agentId, account.id))!;
    await peer.setPaused(paused, false);
    gate.complete();
    await reading;
    final resumed = (await store.account(account.agentId, account.id))!;
    expect(await store.accessToken(resumed), token);
  });

  test('拒绝伪造预览和重复认领，发布结果绑定尝试序号及真实回执', () async {
    final store = open();
    final account = await connect(store);
    final saved = await draft(store, account);
    final review = await store.reviewDraft(account.agentId, saved.id);
    await expectLater(
      store.beginPublish((
        account: review.account,
        draft: review.draft,
        text: '另一个版本。',
      )),
      rejected,
    );
    final other = open();
    await other.listAccounts(account.agentId);
    final claims = await Future.wait([
      store
          .beginPublish(review)
          .then<OxAgentAccountDraft?>((value) => value, onError: (_) => null),
      other
          .beginPublish(review)
          .then<OxAgentAccountDraft?>((value) => value, onError: (_) => null),
    ]);
    final first = claims.whereType<OxAgentAccountDraft>().single;
    expect(first.state, OxAgentDraftState.sending);
    expect(first.attempt, 1);
    await expectLater(store.discardDraft(saved), rejected);
    final failed = await store.finishPublish(
      first,
      result: OxAgentAccountResult.rejected,
      detail: 'rate_limited',
    );
    expect(failed.state, OxAgentDraftState.failed);
    expect(failed.detail, contains('频率'));
    await expectLater(store.beginPublish(review), rejected);

    final retry = await store.beginPublish(
      await store.reviewDraft(account.agentId, saved.id),
    );
    expect(retry.attempt, 2);
    await expectLater(
      store.finishPublish(
        first,
        result: OxAgentAccountResult.succeeded,
        remoteId: 'post-100',
      ),
      rejected,
    );
    await other.setPaused(account, true);
    final published = await store.finishPublish(
      retry,
      result: OxAgentAccountResult.succeeded,
      remoteId: 'post-200',
    );
    expect(published.state, OxAgentDraftState.published);
    expect(published.remoteId, 'post-200');
    await store.finishPublish(
      retry,
      result: OxAgentAccountResult.succeeded,
      remoteId: 'post-200',
    );
    final activity = (await store.dashboard(account.agentId)).activity
        .where((entry) => entry.action == OxAgentAccountAction.publish);
    expect(activity.map((entry) => entry.result), [
      OxAgentAccountResult.succeeded,
      OxAgentAccountResult.rejected,
    ]);
    expect(
      activity.every((entry) => entry.actor == OxAgentAccountActor.user),
      isTrue,
    );
    expect(activity.every((entry) => entry.sessionId == 'session-1'), isTrue);
  });

  test('超时后重开只记录一次不确定状态，丢弃原稿仍保留迟到的发布回执', () async {
    final store = open();
    final first = await connect(store);
    final second = await connect(store, agentId: 'agent-b');
    final saved = await draft(store, first);
    await draft(store, second);
    final claim = await store.beginPublish(
      await store.reviewDraft(first.agentId, saved.id),
    );
    await store.beginPublish(await store.reviewDraft(second.agentId, saved.id));
    final peer = open();
    clock = clock.add(const Duration(seconds: 89));
    expect(
      (await peer.dashboard(first.agentId)).drafts.single.state,
      OxAgentDraftState.sending,
    );
    clock = clock.add(const Duration(seconds: 1));
    final view = await peer.dashboard(first.agentId);
    expect(view.drafts.single.state, OxAgentDraftState.uncertain);
    expect(view.activity.first.result, OxAgentAccountResult.uncertain);
    expect(
      (await peer.dashboard(first.agentId)).activity,
      hasLength(view.activity.length),
    );
    expect(
      (await store.reviewDraft(second.agentId, saved.id)).draft.state,
      OxAgentDraftState.sending,
    );
    final review = await peer.reviewDraft(first.agentId, saved.id);
    expect(review.text, text);
    await expectLater(store.beginPublish(review), rejected);

    await peer.discardDraft(review.draft);
    await peer.discardDraft(review.draft);
    final replay = await draft(peer, first);
    expect(replay.state, OxAgentDraftState.discarded);
    await expectLater(peer.reviewDraft(first.agentId, saved.id), rejected);
    final finished = await store.finishPublish(
      claim,
      result: OxAgentAccountResult.succeeded,
      remoteId: 'post-900',
    );
    expect(finished.state, OxAgentDraftState.discarded);
    expect(finished.remoteId, 'post-900');
    final activity = (await peer.dashboard(first.agentId)).activity;
    expect(
      activity.where((entry) => entry.action == OxAgentAccountAction.discard),
      hasLength(1),
    );
    expect(
      activity
          .where((entry) => entry.action == OxAgentAccountAction.publish)
          .map((entry) => entry.result),
      [OxAgentAccountResult.succeeded, OxAgentAccountResult.uncertain],
    );
  });

  test('活动记录授权结果和固定原因，拒绝保留任意错误内容', () async {
    final store = open();
    final account = await connect(store);
    await expectLater(
      draft(store, account, actor: OxAgentAccountActor.workflow),
      rejected,
    );
    await store.recordHome(
      account,
      actor: OxAgentAccountActor.agent,
      sessionId: 'session-2',
      result: OxAgentAccountResult.succeeded,
      detail: 'read_count=12',
    );
    await expectLater(
      store.recordHome(
        account,
        actor: OxAgentAccountActor.workflow,
        sessionId: 'workflow-1',
        result: OxAgentAccountResult.succeeded,
      ),
      rejected,
    );
    await store.revoke(account);
    await expectLater(
      store.recordHome(
        account,
        actor: OxAgentAccountActor.agent,
        sessionId: 'session-3',
        result: OxAgentAccountResult.succeeded,
      ),
      rejected,
    );
    await store.recordHome(
      account,
      actor: OxAgentAccountActor.workflow,
      sessionId: 'workflow-1',
      result: OxAgentAccountResult.rejected,
      detail: '$token $text',
    );
    final activity = (await store.dashboard(account.agentId)).activity
        .where((entry) => entry.action == OxAgentAccountAction.home)
        .toList();
    expect(activity, hasLength(2));
    expect(activity.first.result, OxAgentAccountResult.rejected);
    expect(activity.first.actor, OxAgentAccountActor.workflow);
    expect(activity.first.sessionId, 'workflow-1');
    expect(activity.first.detail, '未读取关注流。');
    expect(activity.last.detail, '返回 12 条帖子。');
  });

  test('活动写入失败时保留原令牌和账号授权', () async {
    final store = open();
    final account = await connect(store);
    raw().execute('''
      CREATE TRIGGER reject_activity BEFORE INSERT ON account_activity
      BEGIN SELECT RAISE(ABORT, 'fixture-activity-failure'); END;
    ''');
    await expectLater(
      store.revoke(account),
      throwsA(
        isA<OxAgentAccountException>().having(
          (error) => error.message,
          'message',
          isNot(contains('fixture-activity-failure')),
        ),
      ),
    );
    expect(await store.accessToken(account), token);
    final view = await store.dashboard(account.agentId);
    expect(view.accounts.single.revision, account.revision);
    expect(view.activity.single.action, OxAgentAccountAction.connect);
  });
}

class _Vault extends SyntheticKeyedVault {
  int unwrapCalls = 0;
  Completer<void>? unwrapStarted;
  Completer<void>? unwrapGate;

  @override
  Future<Map<String, OxUnwrapItem>> unwrapBatch(
    Map<String, String> entries,
  ) async {
    unwrapCalls++;
    unwrapStarted?.complete();
    unwrapStarted = null;
    final gate = unwrapGate;
    unwrapGate = null;
    if (gate != null) await gate.future;
    return super.unwrapBatch(entries);
  }
}
