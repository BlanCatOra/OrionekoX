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

  OxAgentAccountStore createStore({DateTime Function()? now}) =>
      OxAgentAccountStore(
        null,
        vault: vault,
        resolveDirectory: () async => path,
        now: now ?? () => clock,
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

  test('本机账号可独立保存凭据和草稿，不会进入远程发布流程', () async {
    final store = createStore();
    final service = OxAgentAccountsService(store, isAgentActive: (id) => id == 'agent-a');
    addTearDown(service.dispose);
    final credential = await service.saveLocalCredential(
      agentId: 'agent-a', platform: OxAgentAccountPlatform.github,
      handle: 'garden-notes', label: 'GitHub 凭据', secret: token, checkCurrent: () {},
    );
    final account = await service.saveLocalAccount(
      agentId: 'agent-a', platform: OxAgentAccountPlatform.github,
      handle: 'garden-notes', label: '植物园', credential: credential,
      allowDrafts: true, checkCurrent: () {},
    );
    final draft = await service.saveDraft(
      agentId: 'agent-a', accountId: account.id, sessionId: 'room-a', draftId: 'draft-local',
      actor: OxAgentAccountActor.agent, text: text,
      visibility: OxAgentPostVisibility.public, checkCurrent: () {},
    );
    expect(draft.platform, OxAgentAccountPlatform.github);
    expect((await store.dashboard('agent-b')).accounts, isEmpty);
    final review = await service.reviewDraft('agent-a', draft.id);
    expect(review.text, text);
    await expectLater(service.publish(review), rejected);
    expect((await store.dashboard('agent-a')).drafts.single.state, OxAgentDraftState.pending);
    await service.revokeCredential(credential);
    expect((await store.dashboard('agent-a')).accounts.single.id, account.id);
    expect((await service.reviewDraft('agent-a', draft.id)).text, text);
  });

  test('自定义平台按网站、账号和 Agent 关联凭据', () async {
    final store = createStore();
    final service = OxAgentAccountsService(store, isAgentActive: (_) => true);
    addTearDown(service.dispose);
    const platform = OxAgentAccountPlatform.custom;
    final saved = await service.saveLocalCredential(
      agentId: 'agent-a',
      platform: platform,
      serviceAddress: 'https://projects.example/',
      handle: 'garden-notes',
      label: '项目站访问密钥',
      secret: token,
      checkCurrent: () {},
    );
    Future<OxAgentAccount> account(String agent, String site, String handle) =>
        service.saveLocalAccount(
          agentId: agent,
          platform: platform,
          serviceAddress: site,
          handle: handle,
          label: '项目站',
          credential: saved,
          allowDrafts: true,
          checkCurrent: () {},
        );
    await expectLater(account('agent-a', 'https://other.example', 'garden-notes'), rejected);
    await expectLater(account('agent-b', 'https://projects.example', 'garden-notes'), rejected);
    await expectLater(account('agent-a', 'https://projects.example', 'other'), rejected);
    final item = await account('agent-a', 'https://PROJECTS.example', 'garden-notes');
    final stored = (await store.dashboard('agent-a')).accounts.single;
    expect(stored.id, item.id);
    expect(stored.platform.labelForOrigin(stored.origin), 'projects.example');
    expect(stored.credentialAvailable, isTrue);
  });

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

  Future<OxAgentAccount> confirmConnection(
    OxAgentAccountsService accounts, {
    String label = '  植物园  ',
    bool allowRead = true,
    bool allowDrafts = true,
    void Function()? checkCurrent,
  }) => accounts.connectAndSaveMastodonCredential(
    agentId: 'agent-a',
    sessionId: 'conversation-1',
    instance: ' https://SOCIAL.example/ ',
    label: label,
    accessToken: ' $token ',
    allowRead: allowRead,
    allowDrafts: allowDrafts,
    checkCurrent: checkCurrent,
  );

  Future<void> expectNoAccountRows(OxAgentAccountStore store) async {
    await store.listAccounts('agent-a');
    final db = raw();
    for (final table in const [
      'agent_credentials',
      'agent_accounts',
      'account_activity',
    ]) {
      expect(
        db.select('SELECT COUNT(*) AS total FROM $table').single['total'],
        0,
      );
    }
  }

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

  Future<OxAgentCredential> saveCredential(
    OxAgentAccountStore store, {
    String agentId = 'agent-a',
    String label = '植物园凭据',
    String accessToken = token,
    OxAgentCredential? replace,
    void Function()? checkCurrent,
  }) => store.saveCredential(
    agentId: agentId,
    label: label,
    origin: origin,
    identity: identity,
    accessToken: accessToken,
    replace: replace,
    checkCurrent: checkCurrent,
  );

  Future<OxAgentAccount> bind(
    OxAgentAccountStore store,
    OxAgentCredential credential, {
    String agentId = 'agent-a',
    String label = '植物园',
    Uri? instance,
    OxAgentSocialIdentity remote = identity,
    bool workflow = false,
    OxAgentAccount? replace,
  }) => store.saveAccount(
    agentId: agentId,
    label: label,
    origin: instance ?? origin,
    identity: remote,
    credential: credential,
    allowRead: replace?.allowRead ?? true,
    allowDrafts: replace?.allowDrafts ?? true,
    allowAutomation: replace?.allowAutomation ?? workflow,
    replace: replace,
  );

  Future<Database> legacyDatabase() async {
    path = (await root.createTemp('version-1-')).path;
    final db = raw();
    _createVersion1Fixture(db);
    const agentId = 'agent-a';
    const accountId = 'legacy-account';
    const accountLabel = '植物园';
    const draftId = 'legacy-draft';
    const sessionId = 'legacy-session';
    final created = clock.millisecondsSinceEpoch;
    final tokenCiphertext = _sealFixture(vault, [
      'agent-account-token',
      agentId,
      accountId,
      1,
      accountLabel,
      origin.toString(),
      identity.remoteId,
      identity.handle,
    ], token);
    db.execute(
      '''
      INSERT INTO agent_accounts VALUES (?, ?, ?, ?, ?, ?, 2, 1, ?, 0, 1, 1, 1)
      ''',
      [
        agentId,
        accountId,
        accountLabel,
        origin.toString(),
        identity.remoteId,
        identity.handle,
        tokenCiphertext,
      ],
    );
    final draftCiphertext = _sealFixture(vault, [
      'agent-account-draft',
      agentId,
      draftId,
      accountId,
      accountLabel,
      origin.toString(),
      identity.remoteId,
      2,
      'followers',
      'agent',
      sessionId,
      created,
    ], text);
    db.execute(
      '''
      INSERT INTO account_drafts(
        agent_id, id, account_id, account_label, origin, account_remote_id,
        account_revision, visibility, actor, session_id, created_at_ms, ciphertext
      ) VALUES (?, ?, ?, ?, ?, ?, 2, 'followers', 'agent', ?, ?, ?)
      ''',
      [
        agentId,
        draftId,
        accountId,
        accountLabel,
        origin.toString(),
        identity.remoteId,
        sessionId,
        created,
        draftCiphertext,
      ],
    );
    db.execute(
      '''
      INSERT INTO account_activity(
        agent_id, account_id, account_label, action, actor, result, at_ms,
        session_id, draft_id
      ) VALUES (?, ?, ?, 'draft', 'agent', 'succeeded', ?, ?, ?)
      ''',
      [agentId, accountId, accountLabel, created, sessionId, draftId],
    );
    return db;
  }

  test('从 v1 升级保留既有令牌、授权、草稿和活动，并支持换绑', () async {
    final db = await legacyDatabase();
    expect(db.userVersion, 1);
    final tokenCiphertext = db
        .select('SELECT token_ciphertext FROM agent_accounts')
        .single['token_ciphertext'];
    final store = open();
    final dashboard = await store.dashboard('agent-a');
    expect(db.userVersion, 3);
    final account = dashboard.accounts.single;
    final saved = dashboard.drafts.single;
    expect((account.credentialId, account.credentialLabel), (null, null));
    expect(account.credentialAvailable, isTrue);
    expect(account.revision, 2);
    expect(
      account.allowRead && account.allowDrafts && account.allowAutomation,
      isTrue,
    );
    expect(await store.accessToken(account), token);
    expect(
      db
          .select('SELECT token_ciphertext FROM agent_accounts')
          .single['token_ciphertext'],
      tokenCiphertext,
    );
    expect((await store.reviewDraft(account.agentId, saved.id)).text, text);
    expect(dashboard.activity.single.draftId, saved.id);
    expect(await store.listCredentials(account.agentId), isEmpty);

    const newToken = 'fixture-legacy-rebind';
    final credential = await saveCredential(store, accessToken: newToken);
    final bound = await bind(store, credential, replace: account);
    expect(bound.id, account.id);
    expect(bound.revision, account.revision + 1);
    expect(bound.credentialId, credential.id);
    expect(bound.allowAutomation, isTrue);
    expect(await store.accessToken(bound), newToken);
    expect(
      db
          .select('SELECT token_ciphertext FROM agent_accounts')
          .single['token_ciphertext'],
      isNull,
    );
    final review = await store.reviewDraft(account.agentId, saved.id);
    expect(review.account?.credentialId, credential.id);
    expect(review.text, text);
  });

  test('迁移中途失败会回滚新增表和列，解除阻塞后可以重试', () async {
    final db = await legacyDatabase();
    db.execute('CREATE INDEX credential_account_refs ON agent_accounts(id)');
    final store = open();
    await expectLater(store.listAccounts('agent-a'), rejected);
    expect(db.userVersion, 1);
    expect(
      db.select(
        "SELECT name FROM sqlite_schema WHERE name='agent_credentials'",
      ),
      isEmpty,
    );
    expect(
      db.select('PRAGMA table_info(agent_accounts)').map((row) => row['name']),
      isNot(contains('credential_id')),
    );
    db.execute('DROP INDEX credential_account_refs');
    final account = (await store.listAccounts('agent-a')).single;
    expect(db.userVersion, 3);
    expect(await store.accessToken(account), token);
  });

  test('共享凭据只保存一份密文，账号移除后其他引用仍可用', () async {
    final store = open();
    final credential = await saveCredential(store);
    final first = await bind(store, credential);
    final second = await bind(store, credential, label: '植物园公告');
    final reopened = open();
    final saved = (await reopened.listCredentials(credential.agentId)).single;
    expect(saved.id, credential.id);
    expect(saved.label, credential.label);
    expect(saved.origin, credential.origin);
    expect(saved.identity.remoteId, credential.identity.remoteId);
    expect(await reopened.listCredentials('agent-b'), isEmpty);
    expect(await reopened.accessCredential(saved), token);
    expect(await reopened.accessToken(first), token);
    expect(await reopened.accessToken(second), token);

    final db = raw();
    final stored = db
        .select('SELECT token_ciphertext FROM agent_credentials')
        .single;
    expect(stored['token_ciphertext'], startsWith(oxVaultPrefix));
    expect(
      db
          .select('SELECT token_ciphertext FROM agent_accounts')
          .map((row) => row['token_ciphertext']),
      everyElement(isNull),
    );
    final storage = utf8.decode(
      await File('$path/accounts.sqlite3').readAsBytes(),
      allowMalformed: true,
    );
    expect(storage, isNot(contains(token)));

    await reopened.revoke(first);
    expect(await store.account(first.agentId, first.id), isNull);
    expect(
      db.select('SELECT credential_id FROM agent_accounts WHERE id=?', [
        first.id,
      ]).single['credential_id'],
      isNull,
    );
    expect(await store.accessToken(second), token);
    expect(
      (await store.listCredentials(saved.agentId)).single.revision,
      saved.revision,
    );
  });

  test('绑定校验凭据归属、远端主体、实例、修订和暂停状态', () async {
    final store = open();
    final credential = await saveCredential(store);
    await expectLater(bind(store, credential, agentId: 'agent-b'), rejected);
    await expectLater(
      bind(store, credential, instance: Uri.parse('https://other.example')),
      rejected,
    );
    await expectLater(
      bind(
        store,
        credential,
        remote: const OxAgentSocialIdentity(remoteId: '200', handle: '@other'),
      ),
      rejected,
    );
    final forged = OxAgentCredential(
      id: credential.id,
      agentId: credential.agentId,
      label: '伪造名称',
      origin: credential.origin,
      identity: credential.identity,
      revision: credential.revision,
      paused: credential.paused,
    );
    await expectLater(bind(store, forged), rejected);
    await store.setCredentialPaused(credential, true);
    await expectLater(bind(store, credential), rejected);
    final paused = (await store.listCredentials(credential.agentId)).single;
    expect(paused.paused, isTrue);
    store.checkCredentialCurrent(paused);
    expect(
      () => store.checkCredentialCurrent(paused, requireAvailable: true),
      rejected,
    );
    await expectLater(bind(store, paused), rejected);
    await expectLater(store.accessCredential(paused), rejected);
    expect(await store.listAccounts(credential.agentId), isEmpty);
    expect(await store.listAccounts('agent-b'), isEmpty);
  });

  test('轮换、暂停、恢复和撤回使引用账号的旧授权失效，草稿回执仍可写入', () async {
    final store = open();
    final credential = await saveCredential(store);
    final first = await bind(store, credential, workflow: true);
    final second = await bind(store, credential, label: '植物园公告');
    final independent = await connect(store);
    final saved = await draft(store, first);
    final review = await store.reviewDraft(first.agentId, saved.id);
    final claim = await store.beginPublish(review);
    final peer = open();
    final db = raw();

    Future<OxAgentAccount> current(OxAgentAccount account) async =>
        (await store.account(account.agentId, account.id))!;

    const newToken = 'fixture-credential-rotated';
    final rotated = await saveCredential(
      peer,
      replace: credential,
      accessToken: newToken,
    );
    expect(rotated.revision, credential.revision + 1);
    expect(() => store.checkCredentialCurrent(credential), rejected);
    expect(() => store.checkCurrent(first), rejected);
    await expectLater(store.accessToken(second), rejected);
    final rotatedFirst = await current(first);
    final rotatedSecond = await current(second);
    expect(rotatedFirst.revision, first.revision + 1);
    expect(rotatedSecond.revision, second.revision + 1);
    expect(await store.accessToken(rotatedFirst), newToken);
    expect(await store.accessToken(rotatedSecond), newToken);

    final started = vault.unwrapStarted = Completer<void>();
    final gate = vault.unwrapGate = Completer<void>();
    final reading = expectLater(store.accessToken(rotatedFirst), rejected);
    await started.future;
    await peer.setCredentialPaused(rotated, true);
    final paused = (await peer.listCredentials(credential.agentId)).single;
    expect(paused.revision, rotated.revision + 1);
    final pausedFirst = await current(first);
    final pausedSecond = await current(second);
    expect(pausedFirst.revision, rotatedFirst.revision + 1);
    expect(pausedSecond.revision, rotatedSecond.revision + 1);
    expect(pausedFirst.paused, isFalse);
    expect(pausedFirst.credentialAvailable, isFalse);
    expect(pausedSecond.credentialAvailable, isFalse);
    expect(pausedFirst.allowAutomation, isTrue);
    await expectLater(draft(store, pausedFirst, id: 'draft-2'), rejected);
    await expectLater(
      store.recordHome(
        pausedFirst,
        actor: OxAgentAccountActor.agent,
        sessionId: 'session-1',
        result: OxAgentAccountResult.succeeded,
      ),
      rejected,
    );
    await peer.setCredentialPaused(paused, false);
    gate.complete();
    await reading;
    final resumed = (await peer.listCredentials(credential.agentId)).single;
    final resumedFirst = await current(first);
    final resumedSecond = await current(second);
    expect(resumed.revision, paused.revision + 1);
    expect(resumedFirst.revision, pausedFirst.revision + 1);
    expect(resumedSecond.revision, pausedSecond.revision + 1);
    expect(await store.accessToken(resumedFirst), newToken);
    expect(await store.accessToken(resumedSecond), newToken);

    final ciphertext =
        db
                .select('SELECT token_ciphertext FROM agent_credentials')
                .single['token_ciphertext']
            as String;
    vault.failUnwrap = true;
    await peer.revokeCredential(resumed);
    vault.failUnwrap = false;
    expect(await store.listCredentials(credential.agentId), isEmpty);
    await expectLater(store.accessCredential(resumed), rejected);
    final revokedFirst = await current(first);
    final revokedSecond = await current(second);
    expect(revokedFirst.revision, resumedFirst.revision + 1);
    expect(revokedSecond.revision, resumedSecond.revision + 1);
    expect(revokedFirst.credentialId, credential.id);
    expect(revokedFirst.credentialLabel, credential.label);
    expect(revokedFirst.credentialAvailable, isFalse);
    expect(revokedSecond.credentialAvailable, isFalse);
    expect(revokedFirst.allowAutomation, isTrue);
    expect(
      db
          .select('SELECT token_ciphertext FROM agent_credentials')
          .single['token_ciphertext'],
      isNull,
    );
    final storage = utf8.decode(
      await File('$path/accounts.sqlite3').readAsBytes(),
      allowMalformed: true,
    );
    expect(storage, isNot(contains(ciphertext)));
    await expectLater(store.accessToken(revokedFirst), rejected);
    expect((await current(independent)).revision, independent.revision);
    expect(await store.accessToken(independent), token);

    final receipt = await store.finishPublish(
      claim,
      result: OxAgentAccountResult.succeeded,
      remoteId: 'post-985',
    );
    expect(receipt.state, OxAgentDraftState.published);
    expect(receipt.remoteId, 'post-985');
    await store.updatePermissions(
      revokedFirst,
      allowRead: true,
      allowDrafts: true,
      allowAutomation: false,
    );
    final replacement = await saveCredential(store, label: '替换凭据');
    final rebound = await bind(
      store,
      replacement,
      replace: await current(first),
    );
    expect(rebound.id, first.id);
    expect(rebound.credentialId, replacement.id);
    expect(rebound.allowAutomation, isFalse);
    expect(await store.accessToken(rebound), token);
    final reviewed = await store.reviewDraft(first.agentId, saved.id);
    expect(reviewed.text, text);
    expect(reviewed.account?.id, first.id);
    expect(reviewed.draft.remoteId, 'post-985');
  });

  test('轮换写入失败或操作会话结束时保留原密文和引用账号修订', () async {
    final store = open();
    final credential = await saveCredential(store);
    final bound = await bind(store, credential);
    final db = raw();
    db.execute('''
      CREATE TRIGGER reject_reference_update BEFORE UPDATE ON agent_accounts
      BEGIN SELECT RAISE(ABORT, 'fixture-revision-failure'); END;
    ''');
    await expectLater(
      saveCredential(
        store,
        replace: credential,
        accessToken: 'fixture-credential-next',
      ),
      rejected,
    );
    await expectLater(store.setCredentialPaused(credential, true), rejected);
    await expectLater(store.revokeCredential(credential), rejected);
    db.execute('DROP TRIGGER reject_reference_update');
    expect(await store.accessCredential(credential), token);
    expect(await store.accessToken(bound), token);

    final started = vault.wrapStarted = Completer<void>();
    final gate = vault.wrapGate = Completer<void>();
    var active = true;
    final rotating = expectLater(
      saveCredential(
        store,
        replace: credential,
        accessToken: 'fixture-credential-next',
        checkCurrent: () {
          if (!active) throw StateError('fixture-session-ended');
        },
      ),
      rejected,
    );
    await started.future;
    active = false;
    gate.complete();
    await rotating;
    expect(await store.accessCredential(credential), token);
    expect(await store.accessToken(bound), token);
  });

  test('凭据密文绑定 Agent、实例、远端主体、记录编号、令牌修订和用途', () async {
    final store = open();
    final credential = await saveCredential(store);
    final bound = await bind(store, credential);
    final inline = await connect(store);
    final db = raw();
    final original = db
        .select('SELECT token_ciphertext FROM agent_credentials')
        .single['token_ciphertext'];

    for (final (column, changed, previous) in [
      ('id', 'different-credential', credential.id),
      ('origin', 'https://other.example', origin.toString()),
      ('remote_id', '200', identity.remoteId),
    ]) {
      db.execute('UPDATE agent_credentials SET $column=?', [changed]);
      final edited = (await store.listCredentials(credential.agentId)).single;
      await expectLater(store.accessCredential(edited), rejected);
      db.execute('UPDATE agent_credentials SET $column=?', [previous]);
    }

    db.execute('''
      INSERT INTO agent_credentials
      SELECT 'agent-b', id, label, origin, remote_id, handle, revision,
          token_revision, token_ciphertext, paused, platform
      FROM agent_credentials WHERE agent_id='agent-a'
    ''');
    final copied = (await store.listCredentials('agent-b')).single;
    expect(copied.id, credential.id);
    await expectLater(store.accessCredential(copied), rejected);

    final inlineCiphertext = db.select(
      'SELECT token_ciphertext FROM agent_accounts WHERE id=?',
      [inline.id],
    ).single['token_ciphertext'];
    db.execute(
      'UPDATE agent_credentials SET token_ciphertext=? WHERE agent_id=?',
      [inlineCiphertext, credential.agentId],
    );
    await expectLater(store.accessCredential(credential), rejected);
    await expectLater(store.accessToken(bound), rejected);
    db.execute(
      'UPDATE agent_credentials SET token_ciphertext=? WHERE agent_id=?',
      [original, credential.agentId],
    );
    expect(await store.accessToken(bound), token);

    final rotated = await saveCredential(
      store,
      replace: credential,
      accessToken: 'fixture-credential-next',
    );
    db.execute(
      'UPDATE agent_credentials SET token_ciphertext=? WHERE agent_id=?',
      [original, credential.agentId],
    );
    await expectLater(store.accessCredential(rotated), rejected);
    await expectLater(
      store.accessToken((await store.account(bound.agentId, bound.id))!),
      rejected,
    );
  });

  test('缺失或跨 Agent 引用保持账号可管理，禁止借用其他 Agent 的令牌', () async {
    final store = open();
    final credential = await saveCredential(store);
    final other = await saveCredential(
      store,
      agentId: 'agent-b',
      accessToken: 'fixture-credential-library',
    );
    final bound = await bind(store, credential);
    raw().execute('UPDATE agent_accounts SET credential_id=? WHERE id=?', [
      other.id,
      bound.id,
    ]);
    expect(() => store.checkCurrent(bound), rejected);
    final missing = (await store.listAccounts(bound.agentId)).single;
    expect(missing.credentialAvailable, isFalse);
    expect(missing.credentialLabel, isNull);
    await expectLater(store.accessToken(missing), rejected);
    await store.setPaused(missing, true);
    final paused = (await store.account(bound.agentId, bound.id))!;
    expect(paused.paused, isTrue);
    final rebound = await bind(store, credential, replace: paused);
    expect(rebound.paused, isTrue);
    expect(rebound.credentialAvailable, isTrue);
    expect(rebound.credentialId, credential.id);
    await store.revoke(rebound);
    expect(await store.listAccounts(bound.agentId), isEmpty);
    expect(await store.accessCredential(credential), token);
    expect(await store.accessCredential(other), 'fixture-credential-library');
  });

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

  test('确认后验证一次并持久保存凭据、账号和原会话活动', () async {
    final client = _CardSocial(origin, token, identity);
    var store = createStore();
    bool isActive(String agentId) =>
        agentId == 'agent-a' || agentId == 'agent-b';
    var accounts = OxAgentAccountsService(
      store,
      isAgentActive: isActive,
      client: client,
    );
    addTearDown(() => accounts.dispose());

    final connected = await confirmConnection(accounts);
    expect(client.verifications, 1);
    expect(vault.wrapCalls, 1);
    expect(connected.origin, origin);
    expect(connected.label, '植物园');
    expect(connected.identity.remoteId, identity.remoteId);
    final credentialId = connected.credentialId;
    expect(credentialId, isNotNull);
    accounts.dispose();
    store = createStore();
    accounts = OxAgentAccountsService(
      store,
      isAgentActive: isActive,
      client: client,
    );

    final dashboard = await accounts.dashboard('agent-a');
    final account = dashboard.accounts.single;
    expect(account.id, connected.id);
    expect(account.credentialId, credentialId);
    expect(account.credentialLabel, account.label);
    expect(account.credentialAvailable, isTrue);
    expect(account.allowAutomation, isFalse);
    final event = dashboard.activity.single;
    expect(event.action, OxAgentAccountAction.connect);
    expect(event.actor, OxAgentAccountActor.user);
    expect(event.result, OxAgentAccountResult.succeeded);
    expect(event.sessionId, 'conversation-1');
    expect(event.atMs, clock.millisecondsSinceEpoch);
    final credential = (await accounts.credentialsFor('agent-a')).single;
    expect(credential.id, credentialId);
    expect(credential.identity.remoteId, identity.remoteId);
    expect(await accounts.credentialsFor('agent-b'), isEmpty);
    expect(
      await accounts.available('agent-b', OxAgentAccountActor.agent),
      isEmpty,
    );
    expect(
      await accounts.available('agent-a', OxAgentAccountActor.workflow),
      isEmpty,
    );

    final db = raw();
    final credentialRow = db.select('SELECT * FROM agent_credentials').single;
    expect(credentialRow['token_ciphertext'], startsWith(oxVaultPrefix));
    final accountRow = db.select('SELECT * FROM agent_accounts').single;
    expect(accountRow['credential_id'], credentialId);
    expect(accountRow['token_ciphertext'], isNull);
    expect(
      utf8.decode(
        await File('$path/accounts.sqlite3').readAsBytes(),
        allowMalformed: true,
      ),
      isNot(contains(token)),
    );

    final unwrapCalls = vault.unwrapCalls;
    accounts.checkAccountCurrent(account);
    expect(vault.unwrapCalls, unwrapCalls);
    final timeline = await accounts.readHome(
      agentId: 'agent-a',
      accountId: account.id,
      sessionId: 'conversation-1',
      actor: OxAgentAccountActor.agent,
      limit: 2,
      checkCurrent: () {},
    );
    expect(timeline.posts.single.id, '102');
    expect(client.reads, 1);
    final saved = await accounts.saveDraft(
      agentId: 'agent-a',
      accountId: account.id,
      sessionId: 'conversation-1',
      draftId: 'draft-1',
      actor: OxAgentAccountActor.agent,
      text: text,
      visibility: OxAgentPostVisibility.followers,
      checkCurrent: () {},
    );
    expect((await accounts.reviewDraft('agent-a', saved.id)).text, text);

    await accounts.setCredentialPaused(credential, true);
    expect(() => accounts.checkAccountCurrent(account), rejected);
    expect(
      await accounts.available('agent-a', OxAgentAccountActor.agent),
      isEmpty,
    );
    final paused = (await accounts.credentialsFor('agent-a')).single;
    await accounts.setCredentialPaused(paused, false);
    final resumed = (await accounts.available(
      'agent-a',
      OxAgentAccountActor.agent,
    )).single;
    accounts.checkAccountCurrent(resumed);
    await accounts.revokeCredential(
      (await accounts.credentialsFor('agent-a')).single,
    );
    expect(() => accounts.checkAccountCurrent(resumed), rejected);
    expect(
      await accounts.available('agent-a', OxAgentAccountActor.agent),
      isEmpty,
    );
    expect(await accounts.credentialsFor('agent-a'), isEmpty);
    expect(
      db
          .select('SELECT token_ciphertext FROM agent_credentials')
          .single['token_ciphertext'],
      isNull,
    );
  });

  test('缺少授权项或别名包含访问令牌时不会发送验证请求', () async {
    final store = createStore();
    final client = _CardSocial(origin, token, identity);
    final accounts = OxAgentAccountsService(
      store,
      isAgentActive: (_) => true,
      client: client,
    );
    addTearDown(accounts.dispose);
    await expectLater(
      confirmConnection(accounts, allowRead: false, allowDrafts: false),
      rejected,
    );
    await expectLater(confirmConnection(accounts, label: token), rejected);
    expect(client.verifications, 0);
    expect(vault.wrapCalls, 0);
    await expectNoAccountRows(store);
  });

  test('验证返回期间移除 Agent 时不会保存授权', () async {
    final store = createStore();
    final client = _CardSocial(origin, token, identity);
    var active = true;
    client.beforeVerifyReturn = () => active = false;
    final accounts = OxAgentAccountsService(
      store,
      isAgentActive: (_) => active,
      client: client,
    );
    addTearDown(accounts.dispose);
    await expectLater(confirmConnection(accounts), rejected);
    expect(client.verifications, 1);
    expect(vault.wrapCalls, 0);
    await expectNoAccountRows(store);
  });

  test('凭据加密期间离开原会话时不会写入账号、凭据和活动', () async {
    final store = createStore();
    final client = _CardSocial(origin, token, identity);
    final accounts = OxAgentAccountsService(
      store,
      isAgentActive: (_) => true,
      client: client,
    );
    addTearDown(accounts.dispose);
    final started = vault.wrapStarted = Completer<void>();
    final gate = vault.wrapGate = Completer<void>();
    var current = true;
    final operation = expectLater(
      confirmConnection(
        accounts,
        checkCurrent: () {
          if (!current) throw StateError('操作会话已变更');
        },
      ),
      rejected,
    );
    await started.future;
    current = false;
    gate.complete();
    await operation;
    await expectNoAccountRows(store);
  });

  test('提交前确认失效时回滚账号、凭据和活动', () async {
    var current = true;
    final store = createStore(
      now: () {
        current = false;
        return clock;
      },
    );
    final accounts = OxAgentAccountsService(
      store,
      isAgentActive: (_) => true,
      client: _CardSocial(origin, token, identity),
    );
    addTearDown(accounts.dispose);
    await expectLater(
      confirmConnection(
        accounts,
        checkCurrent: () {
          if (!current) throw StateError('操作会话已变更');
        },
      ),
      rejected,
    );
    await expectNoAccountRows(store);
  });

  test('密钥失败和 SQLite 活动写入失败都允许重新确认保存', () async {
    final store = createStore();
    final client = _CardSocial(origin, token, identity);
    final accounts = OxAgentAccountsService(
      store,
      isAgentActive: (_) => true,
      client: client,
    );
    addTearDown(accounts.dispose);
    vault.failWrap = true;
    await expectLater(confirmConnection(accounts), rejected);
    await expectNoAccountRows(store);
    vault.failWrap = false;

    final db = raw();
    db.execute('''
      CREATE TRIGGER reject_connection BEFORE INSERT ON account_activity
      BEGIN SELECT RAISE(ABORT, 'fixture-connection-failure'); END;
    ''');
    await expectLater(confirmConnection(accounts), rejected);
    await expectNoAccountRows(store);
    db.execute('DROP TRIGGER reject_connection');

    final account = await confirmConnection(
      accounts,
      label: '',
      allowDrafts: false,
    );
    expect(account.label, identity.handle);
    expect(account.allowRead, isTrue);
    expect(account.allowDrafts, isFalse);
    expect(await store.accessToken(account), token);
    expect(
      (await accounts.credentialsFor('agent-a')).single.id,
      account.credentialId,
    );
    expect(
      (await accounts.dashboard('agent-a')).activity.single.sessionId,
      'conversation-1',
    );
  });
}

String _sealFixture(_Vault vault, List<Object> fields, String value) =>
    vault.encodeForCurrentDevice(
      jsonEncode({'version': 1, 'context': jsonEncode(fields), 'value': value}),
    );

void _createVersion1Fixture(Database db) {
  db.execute('''
    CREATE TABLE agent_accounts(
      agent_id TEXT NOT NULL,
      id TEXT NOT NULL,
      label TEXT NOT NULL,
      origin TEXT NOT NULL,
      remote_id TEXT NOT NULL,
      handle TEXT NOT NULL,
      revision INTEGER NOT NULL CHECK(revision>0),
      token_revision INTEGER NOT NULL CHECK(token_revision>0 AND token_revision<=revision),
      token_ciphertext TEXT,
      paused INTEGER NOT NULL CHECK(paused IN (0,1)),
      allow_read INTEGER NOT NULL CHECK(allow_read IN (0,1)),
      allow_drafts INTEGER NOT NULL CHECK(allow_drafts IN (0,1)),
      allow_automation INTEGER NOT NULL CHECK(allow_automation IN (0,1)),
      PRIMARY KEY(agent_id, id)
    ) STRICT;

    CREATE TABLE account_drafts(
      agent_id TEXT NOT NULL,
      id TEXT NOT NULL,
      account_id TEXT NOT NULL,
      account_label TEXT NOT NULL,
      origin TEXT NOT NULL,
      account_remote_id TEXT NOT NULL,
      account_revision INTEGER NOT NULL CHECK(account_revision>0),
      visibility TEXT NOT NULL CHECK(visibility IN ('followers','unlisted','public')),
      actor TEXT NOT NULL CHECK(actor IN ('user','agent','workflow')),
      session_id TEXT NOT NULL,
      created_at_ms INTEGER NOT NULL,
      ciphertext TEXT,
      state TEXT NOT NULL DEFAULT 'pending'
        CHECK(state IN ('pending','sending','failed','uncertain','published')),
      attempt INTEGER NOT NULL DEFAULT 0 CHECK(attempt>=0),
      sending_at_ms INTEGER,
      detail TEXT,
      remote_id TEXT,
      CHECK(state!='sending' OR (sending_at_ms IS NOT NULL AND ciphertext IS NOT NULL)),
      PRIMARY KEY(agent_id, id),
      FOREIGN KEY(agent_id, account_id) REFERENCES agent_accounts(agent_id, id)
    ) STRICT;
    CREATE INDEX draft_recent ON account_drafts(agent_id, created_at_ms DESC);
    CREATE INDEX draft_sending ON account_drafts(agent_id, sending_at_ms) WHERE state='sending';

    CREATE TABLE account_activity(
      id INTEGER PRIMARY KEY,
      agent_id TEXT NOT NULL,
      account_id TEXT NOT NULL,
      account_label TEXT NOT NULL,
      action TEXT NOT NULL,
      actor TEXT NOT NULL,
      result TEXT NOT NULL,
      at_ms INTEGER NOT NULL,
      detail TEXT,
      remote_id TEXT,
      session_id TEXT,
      draft_id TEXT,
      attempt INTEGER,
      FOREIGN KEY(agent_id, account_id) REFERENCES agent_accounts(agent_id, id),
      FOREIGN KEY(agent_id, draft_id) REFERENCES account_drafts(agent_id, id)
    ) STRICT;
    CREATE INDEX activity_recent ON account_activity(agent_id, at_ms DESC, id DESC);
  ''');
  db.userVersion = 1;
}

class _Vault extends SyntheticKeyedVault {
  int wrapCalls = 0;
  int unwrapCalls = 0;
  Completer<void>? unwrapStarted;
  Completer<void>? unwrapGate;

  @override
  Future<Map<String, String>> wrapBatch(Map<String, String> entries) {
    wrapCalls++;
    return super.wrapBatch(entries);
  }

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

class _CardSocial implements OxAgentSocialClient {
  _CardSocial(this.expectedOrigin, this.expectedToken, this.identity);

  final Uri expectedOrigin;
  final String expectedToken;
  final OxAgentSocialIdentity identity;
  void Function()? beforeVerifyReturn;
  int verifications = 0;
  int reads = 0;

  @override
  Future<OxAgentSocialIdentity> verify(
    Uri origin,
    String accessToken, {
    void Function()? checkCurrent,
  }) async {
    checkCurrent?.call();
    expect(origin, expectedOrigin);
    expect(accessToken, expectedToken);
    verifications++;
    beforeVerifyReturn?.call();
    return identity;
  }

  @override
  Future<List<OxAgentPublicPost>> readHome(
    Uri origin,
    String accessToken, {
    required int limit,
    void Function()? checkCurrent,
  }) async {
    checkCurrent?.call();
    expect(origin, expectedOrigin);
    expect(accessToken, expectedToken);
    expect(limit, 2);
    reads++;
    return const [
      OxAgentPublicPost(
        id: '102',
        author: 'garden',
        text: '温室已经开放。',
        createdAt: '2026-01-01T08:00:00Z',
      ),
    ];
  }

  @override
  Future<String> publish(
    Uri origin,
    String accessToken, {
    required String text,
    required OxAgentPostVisibility visibility,
    required String idempotencyKey,
    void Function()? checkCurrent,
  }) => throw UnsupportedError('未请求发布');
}
