import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sqlite3/sqlite3.dart';

import '../credentials/ox_credential_vault.dart';
import 'ox_agent_account_models.dart';

class OxAgentAccountStore extends ChangeNotifier {
  OxAgentAccountStore(
    String? statePath, {
    OxVaultClient? vault,
    Future<String> Function()? resolveDirectory,
    DateTime Function()? now,
  }) : _vault = vault ?? OxPlatformVaultClient(),
       _resolveDirectory =
           resolveDirectory ?? (() => _defaultDirectory(statePath)),
       _now = now ?? DateTime.now;

  static const _storage = MethodChannel('orionekox/storage');
  static const _unavailable = OxAgentAccountException('本机账号存储暂不可用，请重试。');
  static const _accountChanged = OxAgentAccountException('账号已变更或移除，请刷新后重试。');
  static const _identityChanged = OxAgentAccountException(
    '新令牌对应的实例或账号与原账号不一致。',
  );
  static const _credentialChanged = OxAgentAccountException('凭据已变更或撤回，请刷新后重试。');
  static const _credentialPaused = OxAgentAccountException('凭据已暂停，请恢复后重试。');
  static const _credentialMismatch = OxAgentAccountException(
    '请选择属于当前 Agent、实例和 Mastodon 账号的凭据。',
  );
  static const _grantUnavailable = OxAgentAccountException('账号已暂停或未开放此项授权。');
  static const _draftChanged = OxAgentAccountException('草稿已变更，请重新打开草稿。');
  static const _draftUnavailable = OxAgentAccountException('草稿已丢弃或当前无法查看。');
  static const _invalidContent = OxAgentAccountException('无法验证本机加密内容。');
  static const _encryptionFailed = OxAgentAccountException(
    '无法加密账号数据，请检查本机密钥后重试。',
  );
  static const _interrupted = '发布未收到回执，请到账号实例核对。';
  static const _publishTimeout = Duration(seconds: 90);
  static final _remotePostId = RegExp(r'[A-Za-z0-9._:~-]{1,160}');
  static final _readCount = RegExp(r'^read_count=([0-9]|1[0-2])$');
  static const _details = {
    'permission_denied': '当前账号未开放此项授权。',
    'session_changed': '操作会话已变更。',
    'connection_failed': '连接实例失败。',
    'remote_rejected': '实例拒绝了请求。',
    'auth_expired': '实例拒绝了当前令牌，请检查账号授权。',
    'rate_limited': '实例请求频率受限，请稍后重试。',
    'invalid_response': '实例返回的结果无法验证。',
  };

  final OxVaultClient _vault;
  final Future<String> Function() _resolveDirectory;
  final DateTime Function() _now;
  Database? _db;
  Future<Database>? _opening;
  bool _disposed = false;

  int get _time => _now().millisecondsSinceEpoch;

  Future<OxAgentAccountsDashboard> dashboard(String agentId) async {
    _checkId(agentId);
    final db = await _database();
    return _write(db, () {
      final at = _time;
      final expired = db.select(
        '''
        SELECT * FROM account_drafts
        WHERE agent_id=? AND state='sending' AND sending_at_ms<=?
        ''',
        [agentId, at - _publishTimeout.inMilliseconds],
      );
      for (final row in expired) {
        db.execute(
          '''
          UPDATE account_drafts SET state='uncertain', detail=?
          WHERE agent_id=? AND id=?
          ''',
          [_interrupted, agentId, row['id']],
        );
        _draftActivity(
          db,
          row,
          OxAgentAccountAction.publish,
          OxAgentAccountResult.uncertain,
          at,
          detail: _interrupted,
        );
      }
      final view = (
        accounts: _accounts(db, agentId),
        drafts: List<OxAgentAccountDraft>.unmodifiable(
          db
              .select(
                '''
                SELECT * FROM account_drafts WHERE agent_id=?
                ORDER BY created_at_ms DESC, rowid DESC
                ''',
                [agentId],
              )
              .map(_draft),
        ),
        activity: List<OxAgentAccountActivity>.unmodifiable(
          db
              .select(
                '''
                SELECT * FROM account_activity WHERE agent_id=?
                ORDER BY at_ms DESC, id DESC
                ''',
                [agentId],
              )
              .map(_readActivity),
        ),
      );
      return (view, expired.isNotEmpty);
    });
  }

  Future<List<OxAgentAccountActivity>> activityForDay(
    String agentId, {
    required int startMs,
    required int endMs,
  }) async {
    _checkId(agentId);
    _checkActive();
    if (endMs <= startMs) return const [];
    final db = await _database();
    _checkActive();
    return _sql(
      () => List<OxAgentAccountActivity>.unmodifiable(
        db
            .select(
              '''
              SELECT * FROM account_activity
              WHERE agent_id=? AND at_ms>=? AND at_ms<?
              ORDER BY at_ms DESC, id DESC
              ''',
              [agentId, startMs, endMs],
            )
            .map(_readActivity),
      ),
    );
  }

  Future<OxAgentAccountActivityDetail?> activityById(
    String agentId,
    int id,
  ) async {
    _checkId(agentId);
    final db = await _database();
    _checkActive();
    return _sql(
      () => _transaction(db, () {
        final row = db.select(
          'SELECT * FROM account_activity WHERE agent_id=? AND id=?',
          [agentId, id],
        ).firstOrNull;
        if (row == null) return null;
        final activity = _readActivity(row);
        final draftId = activity.draftId;
        if (draftId == null) return (activity: activity, draft: null);
        final draft = db
            .select(
              '''
          SELECT id, agent_id, account_id, account_label, platform, visibility, state,
            created_at_ms, attempt, detail, remote_id
          FROM account_drafts
          WHERE agent_id=? AND id=? AND account_id=? AND ciphertext IS NOT NULL
          ''',
              [agentId, draftId, row['account_id']],
            )
            .firstOrNull;
        return (
          activity: activity,
          draft: draft == null ? null : _draft(draft, hasContent: true),
        );
      }, write: false),
    );
  }

  Future<List<OxAgentAccount>> listAccounts(String agentId) async {
    _checkId(agentId);
    final db = await _database();
    _checkActive();
    return _sql(() => _accounts(db, agentId));
  }

  Future<OxAgentAccount?> account(String agentId, String id) async {
    _checkId(agentId);
    _checkId(id);
    final db = await _database();
    _checkActive();
    return _sql(() => _activeAccount(_accountRow(db, agentId, id)));
  }

  Future<List<OxAgentCredential>> listCredentials(String agentId) async {
    _checkId(agentId);
    final db = await _database();
    _checkActive();
    return _sql(
      () => List<OxAgentCredential>.unmodifiable(
        db
            .select(
              '''
              SELECT * FROM agent_credentials
              WHERE agent_id=? AND token_ciphertext IS NOT NULL ORDER BY rowid
              ''',
              [agentId],
            )
            .map(_readCredential),
      ),
    );
  }

  Future<OxAgentCredential> saveCredential({
    required String agentId,
    required String label,
    required Uri origin,
    required OxAgentSocialIdentity identity,
    required String accessToken,
    OxAgentCredential? replace,
    OxAgentAccountPlatform platform = OxAgentAccountPlatform.mastodon,
    void Function()? checkCurrent,
  }) async {
    final credential = _prepareCredential(
      agentId: agentId,
      label: label,
      origin: origin,
      identity: identity,
      accessToken: accessToken,
      replace: replace,
      platform: platform,
    );
    _checkCallback(checkCurrent);
    final db = await _database();
    _checkCallback(checkCurrent);
    if (replace != null) {
      if (replace.agentId != agentId ||
          replace.origin != origin ||
          replace.platform != platform ||
          replace.identity.remoteId != identity.remoteId) {
        throw _identityChanged;
      }
      _sql(() => _requireCredentialCurrent(db, replace));
    }
    final ciphertext = await _sealCredentialToken(credential, accessToken);
    return _write(db, () {
      _checkCallback(checkCurrent);
      if (replace == null) {
        _insertCredential(db, credential, ciphertext);
      } else {
        _requireCredentialCurrent(db, replace);
        db.execute(
          '''
          UPDATE agent_credentials SET revision=?, token_revision=?, token_ciphertext=?
          WHERE agent_id=? AND id=?
          ''',
          [
            credential.revision,
            credential.revision,
            ciphertext,
            agentId,
            credential.id,
          ],
        );
        _advanceLinkedAccounts(db, credential);
      }
      return (credential, true);
    });
  }

  void checkCredentialCurrent(
    OxAgentCredential credential, {
    bool requireAvailable = false,
  }) {
    final db = _db;
    if (db == null) throw _unavailable;
    _sql(
      () => _requireCredentialCurrent(
        db,
        credential,
        requireAvailable: requireAvailable,
      ),
    );
  }

  Future<String> accessCredential(
    OxAgentCredential credential, {
    void Function()? checkCurrent,
  }) async {
    _checkCallback(checkCurrent);
    final db = await _database();
    _checkCallback(checkCurrent);
    final snapshot = _sql(() => _readCredentialToken(db, credential));
    final token = await _unseal(snapshot.context, snapshot.ciphertext);
    _checkCallback(checkCurrent);
    if (_sql(() => _readCredentialToken(db, credential)) != snapshot) {
      throw _credentialChanged;
    }
    return token;
  }

  Future<void> setCredentialPaused(
    OxAgentCredential credential,
    bool paused, {
    void Function()? checkCurrent,
  }) => _changeCredentialState(
    credential,
    paused: paused,
    checkCurrent: checkCurrent,
  );

  Future<void> revokeCredential(
    OxAgentCredential credential, {
    void Function()? checkCurrent,
  }) => _changeCredentialState(
    credential,
    paused: true,
    revoke: true,
    checkCurrent: checkCurrent,
  );

  Future<void> _changeCredentialState(
    OxAgentCredential credential, {
    required bool paused,
    bool revoke = false,
    void Function()? checkCurrent,
  }) async {
    _checkCallback(checkCurrent);
    final db = await _database();
    _write(db, () {
      _checkCallback(checkCurrent);
      _requireCredentialCurrent(db, credential);
      if (!revoke && credential.paused == paused) return (null, false);
      db.execute(
        '''
        UPDATE agent_credentials SET revision=revision+1, paused=?,
          token_ciphertext=CASE WHEN ? THEN NULL ELSE token_ciphertext END
        WHERE agent_id=? AND id=?
        ''',
        [_bit(paused), _bit(revoke), credential.agentId, credential.id],
      );
      _advanceLinkedAccounts(db, credential);
      return (null, true);
    });
  }

  Future<OxAgentAccount> saveAccount({
    required String agentId,
    required Uri origin,
    required String label,
    required OxAgentSocialIdentity identity,
    String? accessToken,
    OxAgentCredential? credential,
    required bool allowRead,
    required bool allowDrafts,
    required bool allowAutomation,
    OxAgentAccount? replace,
    OxAgentAccountPlatform platform = OxAgentAccountPlatform.mastodon,
    void Function()? checkCurrent,
  }) async {
    _checkId(agentId);
    _checkId(label);
    _checkIdentity(origin, identity);
    if (platform.supportsPublishing
        ? (accessToken == null) == (credential == null)
        : accessToken != null ||
              allowRead ||
              (platform != OxAgentAccountPlatform.custom &&
                  origin != Uri.https(platform.host))) {
      throw const OxAgentAccountException('请选择一种账号授权方式。');
    }
    if (accessToken != null) _checkAccessToken(accessToken);
    if (credential != null &&
        (credential.agentId != agentId || credential.platform != platform ||
            credential.origin != origin ||
            credential.identity.remoteId != identity.remoteId)) {
      throw _credentialMismatch;
    }
    _checkCallback(checkCurrent);
    final db = await _database();
    _checkCallback(checkCurrent);
    if (replace != null) {
      if (replace.agentId != agentId ||
          replace.platform != platform ||
          replace.origin != origin ||
          replace.identity.remoteId != identity.remoteId) {
        throw _identityChanged;
      }
      _sql(() => _requireCurrent(db, replace));
    }
    final id = replace?.id ?? _newId();
    final revision = (replace?.revision ?? 0) + 1;
    final account = OxAgentAccount(
      id: id,
      agentId: agentId,
      label: replace?.label ?? label,
      origin: origin,
      identity: replace?.identity ?? identity,
      revision: revision,
      paused: replace?.paused ?? false,
      allowRead: allowRead,
      allowDrafts: allowDrafts,
      allowAutomation: allowAutomation,
      credentialId: credential?.id,
      credentialLabel: credential?.label,
      platform: platform,
    );
    final ciphertext = accessToken == null
        ? null
        : await _seal(_tokenContext(account, revision), accessToken);
    return _write(db, () {
      _checkCallback(checkCurrent);
      if (credential != null) {
        _requireCredentialCurrent(db, credential, requireAvailable: true);
      }
      if (replace == null) {
        _insertAccount(db, account, ciphertext);
      } else {
        _requireCurrent(db, replace);
        db.execute(
          '''
          UPDATE agent_accounts SET revision=?, token_revision=?, token_ciphertext=?,
            allow_read=?, allow_drafts=?, allow_automation=?, credential_id=?
          WHERE agent_id=? AND id=?
          ''',
          [
            revision,
            revision,
            ciphertext,
            _bit(allowRead),
            _bit(allowDrafts),
            _bit(allowAutomation),
            credential?.id,
            agentId,
            id,
          ],
        );
      }
      _recordConnection(db, account, replacing: replace != null);
      return (account, true);
    });
  }

  Future<OxAgentAccount> saveAccountWithNewCredential({
    required String agentId,
    required String sessionId,
    required Uri origin,
    required String label,
    required OxAgentSocialIdentity identity,
    required String accessToken,
    required bool allowRead,
    required bool allowDrafts,
    void Function()? checkCurrent,
  }) async {
    _checkId(sessionId);
    if (!allowRead && !allowDrafts) {
      throw const OxAgentAccountException('请选择至少一项账号授权。');
    }
    final credential = _prepareCredential(
      agentId: agentId,
      label: label,
      origin: origin,
      identity: identity,
      accessToken: accessToken,
    );
    final account = OxAgentAccount(
      id: _newId(),
      agentId: agentId,
      label: label,
      origin: origin,
      identity: identity,
      revision: 1,
      paused: false,
      allowRead: allowRead,
      allowDrafts: allowDrafts,
      allowAutomation: false,
      credentialId: credential.id,
      credentialLabel: credential.label,
    );
    _checkCallback(checkCurrent);
    final db = await _database();
    _checkCallback(checkCurrent);
    final ciphertext = await _sealCredentialToken(credential, accessToken);
    return _write(db, () {
      _checkCallback(checkCurrent);
      _insertCredential(db, credential, ciphertext);
      _insertAccount(db, account, null);
      _recordConnection(db, account, sessionId: sessionId);
      _checkCallback(checkCurrent);
      return (account, true);
    });
  }

  Future<void> updatePermissions(
    OxAgentAccount account, {
    required bool allowRead,
    required bool allowDrafts,
    required bool allowAutomation,
  }) => _changeAccount(account, OxAgentAccountAction.permissions, (db) {
    if (account.allowRead == allowRead &&
        account.allowDrafts == allowDrafts &&
        account.allowAutomation == allowAutomation) {
      return false;
    }
    db.execute(
      '''
      UPDATE agent_accounts SET revision=revision+1,
        allow_read=?, allow_drafts=?, allow_automation=?
      WHERE agent_id=? AND id=?
      ''',
      [
        _bit(allowRead),
        _bit(allowDrafts),
        _bit(allowAutomation),
        account.agentId,
        account.id,
      ],
    );
    return true;
  });

  Future<void> setPaused(OxAgentAccount account, bool paused) => _changeAccount(
    account,
    paused ? OxAgentAccountAction.pause : OxAgentAccountAction.resume,
    (db) {
      if (account.paused == paused) return false;
      db.execute(
        '''
        UPDATE agent_accounts SET revision=revision+1, paused=?
        WHERE agent_id=? AND id=?
        ''',
        [_bit(paused), account.agentId, account.id],
      );
      return true;
    },
  );

  Future<void> revoke(OxAgentAccount account) =>
      _changeAccount(account, OxAgentAccountAction.revoke, (db) {
        db.execute(
          '''
          UPDATE agent_accounts SET revision=revision+1, token_ciphertext=NULL,
            credential_id=NULL, local_active=0, paused=1, allow_read=0, allow_drafts=0, allow_automation=0
          WHERE agent_id=? AND id=?
          ''',
          [account.agentId, account.id],
        );
        return true;
      });

  Future<void> _changeAccount(
    OxAgentAccount account,
    OxAgentAccountAction action,
    bool Function(Database) change,
  ) async {
    final db = await _database();
    _write(db, () {
      _requireCurrent(db, account);
      if (!change(db)) return (null, false);
      _addActivity(
        db,
        agentId: account.agentId,
        accountId: account.id,
        label: account.label,
        action: action,
        actor: OxAgentAccountActor.user,
        result: OxAgentAccountResult.succeeded,
        at: _time,
      );
      return (null, true);
    });
  }

  void checkCurrent(OxAgentAccount account) {
    final db = _db;
    if (db == null) throw _unavailable;
    _sql(() => _requireCurrent(db, account));
  }

  Future<String> accessToken(
    OxAgentAccount account, {
    void Function()? checkCurrent,
  }) async {
    _checkCallback(checkCurrent);
    final db = await _database();
    _checkCallback(checkCurrent);
    final snapshot = _sql(() => _readAccountToken(db, account));
    final token = await _unseal(snapshot.context, snapshot.ciphertext);
    _checkCallback(checkCurrent);
    if (_sql(() => _readAccountToken(db, account)) != snapshot) {
      throw _accountChanged;
    }
    return token;
  }

  Future<OxAgentAccountDraft> saveDraft({
    required OxAgentAccount account,
    required String id,
    required String text,
    required OxAgentPostVisibility visibility,
    required OxAgentAccountActor actor,
    required String sessionId,
    void Function()? checkCurrent,
  }) async {
    _checkId(id);
    _checkId(sessionId);
    if (text.trim().isEmpty) throw const OxAgentAccountException('请输入草稿正文。');
    _checkCallback(checkCurrent);
    final db = await _database();
    _checkCallback(checkCurrent);
    final previous = _sql(() {
      _requireDraftGrant(db, account, actor);
      return _draftReplay(db, account, id);
    });
    if (previous != null) return previous;

    final at = _time;
    final fields = <String, Object>{
      'agent_id': account.agentId,
      'id': id,
      'account_id': account.id,
      'account_label': account.label,
      'origin': account.origin.toString(),
      'account_remote_id': account.identity.remoteId,
      'account_revision': account.revision,
      'visibility': visibility.name,
      'actor': actor.name,
      'session_id': sessionId,
      'created_at_ms': at,
      'platform': account.platform.name,
    };
    final ciphertext = await _seal(_draftContext(fields), text);
    return _write(db, () {
      _checkCallback(checkCurrent);
      _requireDraftGrant(db, account, actor);
      final replay = _draftReplay(db, account, id);
      if (replay != null) return (replay, false);
      db.execute(
        '''
        INSERT INTO account_drafts(
          agent_id, id, account_id, account_label, origin, account_remote_id,
          account_revision, visibility, actor, session_id, created_at_ms, platform, ciphertext
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ''',
        [...fields.values, ciphertext],
      );
      _addActivity(
        db,
        agentId: account.agentId,
        accountId: account.id,
        label: account.label,
        action: OxAgentAccountAction.draft,
        actor: actor,
        result: OxAgentAccountResult.succeeded,
        at: at,
        sessionId: sessionId,
        draftId: id,
      );
      return (_draft(_requireDraft(db, account.agentId, id)), true);
    });
  }

  Future<OxAgentDraftReview> reviewDraft(String agentId, String draftId) async {
    _checkId(agentId);
    _checkId(draftId);
    final db = await _database();
    _checkActive();
    final row = _sql(() => _requireDraft(db, agentId, draftId));
    final text = await _draftText(row);
    _checkActive();
    return _sql(
      () => _transaction(db, () {
        final latest = _unchangedDraftContent(db, row);
        final account = _activeAccount(
          _accountRow(db, agentId, latest['account_id'] as String),
        );
        return (account: account, draft: _draft(latest), text: text);
      }, write: false),
    );
  }

  Future<OxAgentAccountDraft> beginPublish(OxAgentDraftReview review) async {
    final account = review.account;
    final draft = review.draft;
    if (account == null ||
        !account.platform.supportsPublishing ||
        account.agentId != draft.agentId ||
        account.id != draft.accountId) {
      throw _accountChanged;
    }
    final db = await _database();
    _checkActive();
    final row = _sql(() {
      _requireDraftGrant(db, account, OxAgentAccountActor.user);
      final row = _requireDraft(db, draft.agentId, draft.id);
      _checkPublishDraft(row, draft, account);
      return row;
    });
    if (await _draftText(row) != review.text) throw _draftChanged;
    return _write(db, () {
      _requireDraftGrant(db, account, OxAgentAccountActor.user);
      final latest = _unchangedDraftContent(db, row);
      _checkPublishDraft(latest, draft, account);
      db.execute(
        '''
        UPDATE account_drafts SET state='sending', attempt=attempt+1,
          sending_at_ms=?, detail=NULL, remote_id=NULL
        WHERE agent_id=? AND id=?
        ''',
        [_time, draft.agentId, draft.id],
      );
      return (_draft(_requireDraft(db, draft.agentId, draft.id)), true);
    });
  }

  Future<OxAgentAccountDraft> finishPublish(
    OxAgentAccountDraft claim, {
    required OxAgentAccountResult result,
    String? detail,
    String? remoteId,
  }) async {
    if (claim.state != OxAgentDraftState.sending) throw _draftChanged;
    final invalidReceipt =
        result == OxAgentAccountResult.succeeded &&
        (remoteId == null ||
            _remotePostId.matchAsPrefix(remoteId)?.end != remoteId.length);
    final outcome = invalidReceipt ? OxAgentAccountResult.uncertain : result;
    final reason = invalidReceipt ? 'invalid_response' : detail;
    final state = switch (outcome) {
      OxAgentAccountResult.succeeded => OxAgentDraftState.published,
      OxAgentAccountResult.rejected => OxAgentDraftState.failed,
      OxAgentAccountResult.uncertain => OxAgentDraftState.uncertain,
    };
    final postId = outcome == OxAgentAccountResult.succeeded ? remoteId : null;
    final message = switch (outcome) {
      OxAgentAccountResult.succeeded => null,
      OxAgentAccountResult.rejected => _details[reason] ?? '实例未发布此草稿。',
      OxAgentAccountResult.uncertain => _details[reason] ?? _interrupted,
    };
    final db = await _database();
    return _write(db, () {
      final row = _requireDraft(db, claim.agentId, claim.id);
      final current = _draft(row);
      if (!_sameDraftAttempt(current, claim)) throw _draftChanged;
      final previousState = row['state'];
      if (previousState == state.name && row['remote_id'] == postId) {
        return (current, false);
      }
      // 超时只记录当前未知结果。同次尝试的迟到回执仍可结算。
      final awaitingReceipt =
          previousState == OxAgentDraftState.sending.name ||
          (previousState == OxAgentDraftState.uncertain.name &&
              row['sending_at_ms'] != null);
      if (!awaitingReceipt) throw _draftChanged;
      db.execute(
        '''
        UPDATE account_drafts SET state=?, sending_at_ms=NULL, detail=?, remote_id=?
        WHERE agent_id=? AND id=?
        ''',
        [state.name, message, postId, claim.agentId, claim.id],
      );
      _draftActivity(
        db,
        row,
        OxAgentAccountAction.publish,
        outcome,
        _time,
        detail: message,
        remoteId: postId,
      );
      return (_draft(_requireDraft(db, claim.agentId, claim.id)), true);
    });
  }

  Future<void> discardDraft(OxAgentAccountDraft draft) async {
    final db = await _database();
    _write(db, () {
      final row = _requireDraft(db, draft.agentId, draft.id);
      final current = _draft(row);
      if (!_sameDraftAttempt(current, draft)) throw _draftChanged;
      if (current.state == OxAgentDraftState.discarded) return (null, false);
      if (current.state != draft.state ||
          (current.state != OxAgentDraftState.pending &&
              current.state != OxAgentDraftState.failed &&
              current.state != OxAgentDraftState.uncertain)) {
        throw _draftChanged;
      }
      db.execute(
        'UPDATE account_drafts SET ciphertext=NULL WHERE agent_id=? AND id=?',
        [draft.agentId, draft.id],
      );
      _draftActivity(
        db,
        row,
        OxAgentAccountAction.discard,
        OxAgentAccountResult.succeeded,
        _time,
      );
      return (null, true);
    });
  }

  Future<void> recordHome(
    OxAgentAccount account, {
    required OxAgentAccountActor actor,
    required String sessionId,
    required OxAgentAccountResult result,
    String? detail,
  }) async {
    _checkId(sessionId);
    final db = await _database();
    _write(db, () {
      if (result == OxAgentAccountResult.succeeded) {
        _requireCurrent(db, account);
        _requireGrant(account, actor, account.allowRead);
      } else {
        final row = _accountRow(db, account.agentId, account.id);
        if (row == null || !_sameAccountIdentity(row, account)) {
          throw _accountChanged;
        }
      }
      final count = _readCount.firstMatch(detail ?? '')?.group(1);
      final message = switch (result) {
        OxAgentAccountResult.succeeded =>
          count == null ? null : '返回 $count 条帖子。',
        OxAgentAccountResult.rejected => _details[detail] ?? '未读取关注流。',
        OxAgentAccountResult.uncertain => _details[detail] ?? '读取关注流的结果未知。',
      };
      _addActivity(
        db,
        agentId: account.agentId,
        accountId: account.id,
        label: account.label,
        action: OxAgentAccountAction.home,
        actor: actor,
        result: result,
        at: _time,
        detail: message,
        sessionId: sessionId,
      );
      return (null, true);
    });
  }

  static void _requireDraftGrant(
    Database db,
    OxAgentAccount account,
    OxAgentAccountActor actor,
  ) {
    _requireCurrent(db, account);
    _requireGrant(account, actor, account.allowDrafts);
  }

  static void _requireGrant(
    OxAgentAccount account,
    OxAgentAccountActor actor,
    bool allowed,
  ) {
    if (account.paused ||
        !account.credentialAvailable ||
        !allowed ||
        (actor == OxAgentAccountActor.workflow && !account.allowAutomation)) {
      throw _grantUnavailable;
    }
  }

  static const _accountSelect = '''
    SELECT a.*, c.label AS credential_label, c.token_revision AS credential_token_revision,
      c.token_ciphertext AS credential_ciphertext,
      CASE WHEN a.local_active=1 THEN 1
        WHEN a.credential_id IS NULL THEN a.token_ciphertext IS NOT NULL
        ELSE c.token_ciphertext IS NOT NULL AND c.paused=0
      END AS credential_available
    FROM agent_accounts a
    LEFT JOIN agent_credentials c ON c.agent_id=a.agent_id AND c.id=a.credential_id
      AND c.origin=a.origin AND c.remote_id=a.remote_id AND c.platform=a.platform
    ''';

  static void _insertAccount(
    Database db,
    OxAgentAccount account,
    String? ciphertext,
  ) => db.execute(
    '''
    INSERT INTO agent_accounts(
      agent_id, id, label, origin, remote_id, handle, revision,
      token_revision, token_ciphertext, paused, allow_read,
      allow_drafts, allow_automation, credential_id, platform, local_active
    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?, ?, ?, ?, ?)
    ''',
    [
      account.agentId,
      account.id,
      account.label,
      account.origin.toString(),
      account.identity.remoteId,
      account.identity.handle,
      account.revision,
      account.revision,
      ciphertext,
      _bit(account.allowRead),
      _bit(account.allowDrafts),
      _bit(account.allowAutomation),
      account.credentialId,
      account.platform.name,
      _bit(!account.platform.supportsPublishing),
    ],
  );

  static Row? _accountRow(Database db, String agentId, String id) => db.select(
    '$_accountSelect WHERE a.agent_id=? AND a.id=?',
    [agentId, id],
  ).firstOrNull;

  static Row _requireCurrent(Database db, OxAgentAccount account) {
    final row = _accountRow(db, account.agentId, account.id);
    if (row == null ||
        !_hasAccountTokenSource(row) ||
        !_sameAccountIdentity(row, account) ||
        row['revision'] != account.revision ||
        row['paused'] != _bit(account.paused) ||
        row['allow_read'] != _bit(account.allowRead) ||
        row['allow_drafts'] != _bit(account.allowDrafts) ||
        row['allow_automation'] != _bit(account.allowAutomation) ||
        row['credential_id'] != account.credentialId ||
        row['credential_label'] != account.credentialLabel ||
        row['credential_available'] != _bit(account.credentialAvailable)) {
      throw _accountChanged;
    }
    return row;
  }

  static bool _sameAccountIdentity(Row row, OxAgentAccount account) =>
      row['label'] == account.label &&
      row['origin'] == account.origin.toString() &&
      row['platform'] == account.platform.name &&
      row['remote_id'] == account.identity.remoteId &&
      row['handle'] == account.identity.handle;

  static List<OxAgentAccount> _accounts(Database db, String agentId) =>
      List<OxAgentAccount>.unmodifiable(
        db
            .select(
              '''
              $_accountSelect
              WHERE a.agent_id=? AND (a.token_ciphertext IS NOT NULL OR a.credential_id IS NOT NULL OR a.local_active=1)
              ORDER BY a.rowid
              ''',
              [agentId],
            )
            .map(_readAccount),
      );

  static OxAgentAccount? _activeAccount(Row? row) =>
      row == null || !_hasAccountTokenSource(row) ? null : _readAccount(row);

  static bool _hasAccountTokenSource(Row row) =>
      row['token_ciphertext'] != null || row['credential_id'] != null || row['local_active'] == 1;

  static OxAgentAccount _readAccount(Row row) => OxAgentAccount(
    id: row['id'] as String,
    agentId: row['agent_id'] as String,
    label: row['label'] as String,
    origin: Uri.parse(row['origin'] as String),
    identity: OxAgentSocialIdentity(
      remoteId: row['remote_id'] as String,
      handle: row['handle'] as String,
    ),
    revision: row['revision'] as int,
    paused: row['paused'] == 1,
    allowRead: row['allow_read'] == 1,
    allowDrafts: row['allow_drafts'] == 1,
    allowAutomation: row['allow_automation'] == 1,
    credentialId: row['credential_id'] as String?,
    credentialLabel: row['credential_label'] as String?,
    credentialAvailable: row['credential_available'] == 1,
    platform: OxAgentAccountPlatform.values.byName(row['platform'] as String),
  );

  static ({String context, String? ciphertext}) _readAccountToken(
    Database db,
    OxAgentAccount account,
  ) {
    final row = _requireCurrent(db, account);
    if (account.paused || !account.credentialAvailable ||
        !account.platform.supportsPublishing) throw _grantUnavailable;
    final credentialId = account.credentialId;
    if (credentialId == null) {
      return (
        context: _tokenContext(account, row['token_revision'] as int),
        ciphertext: row['token_ciphertext'] as String?,
      );
    }
    return (
      context: _credentialTokenContext(
        agentId: account.agentId,
        id: credentialId,
        origin: account.origin,
        remoteId: account.identity.remoteId,
        tokenRevision: row['credential_token_revision'] as int,
      ),
      ciphertext: row['credential_ciphertext'] as String?,
    );
  }

  static OxAgentCredential _prepareCredential({
    required String agentId,
    required String label,
    required Uri origin,
    required OxAgentSocialIdentity identity,
    required String accessToken,
    OxAgentCredential? replace,
    OxAgentAccountPlatform platform = OxAgentAccountPlatform.mastodon,
  }) {
    _checkId(agentId);
    _checkId(label);
    _checkIdentity(origin, identity);
    _checkAccessToken(accessToken);
    final credential = OxAgentCredential(
      id: replace?.id ?? _newId(),
      agentId: agentId,
      label: replace?.label ?? label,
      origin: origin,
      identity: replace?.identity ?? identity,
      revision: (replace?.revision ?? 0) + 1,
      paused: replace?.paused ?? false,
      platform: platform,
    );
    if (credential.label.contains(accessToken) ||
        credential.identity.handle.contains(accessToken) ||
        credential.identity.remoteId.contains(accessToken)) {
      throw const OxAgentAccountException('凭据名称和账号标识须与令牌分开。');
    }
    return credential;
  }

  static void _insertCredential(
    Database db,
    OxAgentCredential credential,
    String ciphertext,
  ) => db.execute(
    '''
    INSERT INTO agent_credentials(
      agent_id, id, label, origin, remote_id, handle, revision,
      token_revision, token_ciphertext, paused, platform
    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?)
    ''',
    [
      credential.agentId,
      credential.id,
      credential.label,
      credential.origin.toString(),
      credential.identity.remoteId,
      credential.identity.handle,
      credential.revision,
      credential.revision,
      ciphertext,
      credential.platform.name,
    ],
  );

  static OxAgentCredential _readCredential(Row row) => OxAgentCredential(
    id: row['id'] as String,
    agentId: row['agent_id'] as String,
    label: row['label'] as String,
    origin: Uri.parse(row['origin'] as String),
    identity: OxAgentSocialIdentity(
      remoteId: row['remote_id'] as String,
      handle: row['handle'] as String,
    ),
    revision: row['revision'] as int,
    paused: row['paused'] == 1,
    platform: OxAgentAccountPlatform.values.byName(row['platform'] as String),
  );

  static Row _requireCredentialCurrent(
    Database db,
    OxAgentCredential credential, {
    bool requireAvailable = false,
  }) {
    final row = db.select(
      'SELECT * FROM agent_credentials WHERE agent_id=? AND id=?',
      [credential.agentId, credential.id],
    ).firstOrNull;
    if (row == null ||
        row['token_ciphertext'] == null ||
        row['revision'] != credential.revision ||
        row['label'] != credential.label ||
        row['origin'] != credential.origin.toString() ||
        row['platform'] != credential.platform.name ||
        row['remote_id'] != credential.identity.remoteId ||
        row['handle'] != credential.identity.handle ||
        row['paused'] != _bit(credential.paused)) {
      throw _credentialChanged;
    }
    if (requireAvailable && credential.paused) throw _credentialPaused;
    return row;
  }

  static ({String context, String? ciphertext}) _readCredentialToken(
    Database db,
    OxAgentCredential credential,
  ) {
    final row = _requireCredentialCurrent(
      db,
      credential,
      requireAvailable: true,
    );
    return (
      context: _credentialTokenContext(
        agentId: credential.agentId,
        id: credential.id,
        origin: credential.origin,
        remoteId: credential.identity.remoteId,
        tokenRevision: row['token_revision'] as int,
      ),
      ciphertext: row['token_ciphertext'] as String?,
    );
  }

  static void _advanceLinkedAccounts(
    Database db,
    OxAgentCredential credential,
  ) => db.execute(
    '''
        UPDATE agent_accounts SET revision=revision+1 WHERE agent_id=? AND credential_id=?
        ''',
    [credential.agentId, credential.id],
  );

  static Row _requireDraft(Database db, String agentId, String id) =>
      _draftRow(db, agentId, id) ?? (throw _draftUnavailable);

  static Row? _draftRow(Database db, String agentId, String id) => db.select(
    'SELECT * FROM account_drafts WHERE agent_id=? AND id=?',
    [agentId, id],
  ).firstOrNull;

  static OxAgentAccountDraft? _draftReplay(
    Database db,
    OxAgentAccount account,
    String id,
  ) {
    final row = _draftRow(db, account.agentId, id);
    if (row == null) return null;
    if (!_draftBelongsTo(row, account)) throw _draftChanged;
    return _draft(row);
  }

  static bool _draftBelongsTo(Row row, OxAgentAccount account) =>
      row['account_id'] == account.id &&
      row['account_label'] == account.label &&
      row['origin'] == account.origin.toString() &&
      row['platform'] == account.platform.name &&
      row['account_remote_id'] == account.identity.remoteId;

  static OxAgentAccountDraft _draft(Row row, {bool? hasContent}) =>
      OxAgentAccountDraft(
        id: row['id'] as String,
        agentId: row['agent_id'] as String,
        accountId: row['account_id'] as String,
        accountLabel: row['account_label'] as String,
        platform: OxAgentAccountPlatform.values.byName(row['platform'] as String),
        visibility: OxAgentPostVisibility.values.byName(
          row['visibility'] as String,
        ),
        state: (hasContent ?? row['ciphertext'] != null)
            ? OxAgentDraftState.values.byName(row['state'] as String)
            : OxAgentDraftState.discarded,
        createdAtMs: row['created_at_ms'] as int,
        attempt: row['attempt'] as int,
        detail: row['detail'] as String?,
        remoteId: row['remote_id'] as String?,
      );

  static bool _sameDraftAttempt(OxAgentAccountDraft a, OxAgentAccountDraft b) =>
      a.agentId == b.agentId &&
      a.id == b.id &&
      a.accountId == b.accountId &&
      a.accountLabel == b.accountLabel &&
      a.visibility == b.visibility &&
      a.createdAtMs == b.createdAtMs &&
      a.attempt == b.attempt;

  static void _checkPublishDraft(
    Row row,
    OxAgentAccountDraft draft,
    OxAgentAccount account,
  ) {
    final current = _draft(row);
    if (!_sameDraftAttempt(current, draft) ||
        !_draftBelongsTo(row, account) ||
        current.state != draft.state ||
        (current.state != OxAgentDraftState.pending &&
            current.state != OxAgentDraftState.failed)) {
      throw _draftChanged;
    }
  }

  Future<String> _draftText(Row row) async {
    final ciphertext = row['ciphertext'] as String?;
    if (ciphertext == null) throw _draftUnavailable;
    return _unseal(_draftContext(row), ciphertext);
  }

  static Row _unchangedDraftContent(Database db, Row snapshot) {
    final current = _requireDraft(
      db,
      snapshot['agent_id'] as String,
      snapshot['id'] as String,
    );
    if (current['ciphertext'] != snapshot['ciphertext'] ||
        _draftContext(current) != _draftContext(snapshot)) {
      throw _draftChanged;
    }
    return current;
  }

  static void _draftActivity(
    Database db,
    Row row,
    OxAgentAccountAction action,
    OxAgentAccountResult result,
    int at, {
    String? detail,
    String? remoteId,
  }) => _addActivity(
    db,
    agentId: row['agent_id'] as String,
    accountId: row['account_id'] as String,
    label: row['account_label'] as String,
    action: action,
    actor: OxAgentAccountActor.user,
    result: result,
    at: at,
    detail: detail,
    remoteId: remoteId,
    sessionId: row['session_id'] as String,
    draftId: row['id'] as String,
    attempt: row['attempt'] as int,
  );

  void _recordConnection(
    Database db,
    OxAgentAccount account, {
    bool replacing = false,
    String? sessionId,
  }) => _addActivity(
    db,
    agentId: account.agentId,
    accountId: account.id,
    label: account.label,
    action: replacing
        ? OxAgentAccountAction.reauthorize
        : OxAgentAccountAction.connect,
    actor: OxAgentAccountActor.user,
    result: OxAgentAccountResult.succeeded,
    at: _time,
    sessionId: sessionId,
  );

  static void _addActivity(
    Database db, {
    required String agentId,
    required String accountId,
    required String label,
    required OxAgentAccountAction action,
    required OxAgentAccountActor actor,
    required OxAgentAccountResult result,
    required int at,
    String? detail,
    String? remoteId,
    String? sessionId,
    String? draftId,
    int? attempt,
  }) => db.execute(
    '''
    INSERT INTO account_activity(
      agent_id, account_id, account_label, action, actor, result, at_ms,
      detail, remote_id, session_id, draft_id, attempt
    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    ''',
    [
      agentId,
      accountId,
      label,
      action.name,
      actor.name,
      result.name,
      at,
      detail,
      remoteId,
      sessionId,
      draftId,
      attempt,
    ],
  );

  static OxAgentAccountActivity _readActivity(Row row) =>
      OxAgentAccountActivity(
        id: row['id'] as int,
        accountLabel: row['account_label'] as String,
        action: OxAgentAccountAction.values.byName(row['action'] as String),
        result: OxAgentAccountResult.values.byName(row['result'] as String),
        actor: OxAgentAccountActor.values.byName(row['actor'] as String),
        atMs: row['at_ms'] as int,
        detail: row['detail'] as String?,
        remoteId: row['remote_id'] as String?,
        sessionId: row['session_id'] as String?,
        draftId: row['draft_id'] as String?,
      );

  // 令牌修订号标识当前密文。暂停与授权变更只更新账号修订号。
  static String _tokenContext(OxAgentAccount account, int revision) =>
      jsonEncode([
        'agent-account-token',
        account.agentId,
        account.id,
        revision,
        account.label,
        account.origin.toString(),
        account.identity.remoteId,
        account.identity.handle,
      ]);

  static String _credentialTokenContext({
    required String agentId,
    required String id,
    required Uri origin,
    required String remoteId,
    required int tokenRevision,
  }) => jsonEncode([
    'agent-mastodon-credential-token',
    agentId,
    id,
    tokenRevision,
    origin.toString(),
    remoteId,
  ]);

  static String _draftContext(Map<String, Object?> row) => jsonEncode([
    'agent-account-draft',
    row['agent_id'],
    row['id'],
    row['account_id'],
    row['account_label'],
    row['origin'],
    row['account_remote_id'],
    row['account_revision'],
    row['visibility'],
    row['actor'],
    row['session_id'],
    row['created_at_ms'],
  ]);

  Future<String> _sealCredentialToken(
    OxAgentCredential credential,
    String accessToken,
  ) => _seal(
    _credentialTokenContext(
      agentId: credential.agentId,
      id: credential.id,
      origin: credential.origin,
      remoteId: credential.identity.remoteId,
      tokenRevision: credential.revision,
    ),
    accessToken,
  );

  Future<String> _seal(String context, String value) async {
    final payload = jsonEncode({
      'version': 1,
      'context': context,
      'value': value,
    });
    final String? ciphertext;
    try {
      ciphertext = (await _vault.wrapBatch({context: payload}))[context];
      if (await _unseal(context, ciphertext) == value) return ciphertext!;
    } catch (_) {
      throw _encryptionFailed;
    }
    throw _encryptionFailed;
  }

  Future<String> _unseal(String context, String? ciphertext) async {
    if (ciphertext == null || !isOxVaultWrapped(ciphertext)) {
      throw _invalidContent;
    }
    try {
      final encoded = ciphertext.substring(oxVaultPrefix.length);
      final bytes = base64Decode(encoded);
      if (bytes.length < 28 || base64Encode(bytes) != encoded) {
        throw _invalidContent;
      }
      final item = (await _vault.unwrapBatch({context: ciphertext}))[context];
      if (item == null || item.status != OxUnwrapStatus.ok) {
        throw _invalidContent;
      }
      if (jsonDecode(item.value)
          case {
            'version': 1,
            'context': final String sealedContext,
            'value': final String value,
          }
          when sealedContext == context && value.trim().isNotEmpty) {
        return value;
      }
    } catch (_) {
      throw _invalidContent;
    }
    throw _invalidContent;
  }

  static String _newId() {
    final random = Random.secure();
    return base64Url.encode(List.generate(18, (_) => random.nextInt(256)));
  }

  static int _bit(bool value) => value ? 1 : 0;

  static void _checkId(String id) {
    if (id.trim().isEmpty || id.contains('\u0000')) {
      throw const OxAgentAccountException('账号记录标识无效。');
    }
  }

  static void _checkIdentity(Uri origin, OxAgentSocialIdentity identity) {
    _checkId(identity.remoteId);
    _checkId(identity.handle);
    if (origin.scheme != 'https' ||
        origin.host.isEmpty ||
        origin.userInfo.isNotEmpty ||
        origin.hasQuery ||
        origin.hasFragment ||
        (origin.path.isNotEmpty && origin.path != '/')) {
      throw const OxAgentAccountException('实例地址无效。');
    }
  }

  static void _checkAccessToken(String accessToken) {
    if (accessToken.trim().isEmpty || accessToken.contains('\u0000')) {
      throw const OxAgentAccountException('账号令牌无效。');
    }
  }

  void _checkActive() {
    if (_disposed) throw _unavailable;
  }

  void _checkCallback(void Function()? checkCurrent) {
    _checkActive();
    try {
      checkCurrent?.call();
    } on OxAgentAccountException {
      rethrow;
    } catch (_) {
      throw const OxAgentAccountException('操作会话已变更，请重新发起操作。');
    }
    _checkActive();
  }

  Future<Database> _database() async {
    _checkActive();
    if (_db case final current?) return current;
    final opening = _opening ??= _open();
    try {
      return await opening;
    } finally {
      if (identical(_opening, opening)) _opening = null;
    }
  }

  Future<Database> _open() async {
    try {
      final path = await _resolveDirectory();
      if (path.isEmpty) throw _unavailable;
      final directory = Directory(path);
      await _ensureDirectory(directory);
      _checkActive();
      final file = File.fromUri(directory.uri.resolve('accounts.sqlite3'));
      final type = FileSystemEntity.typeSync(file.path, followLinks: false);
      if (type != FileSystemEntityType.notFound &&
          type != FileSystemEntityType.file) {
        throw _unavailable;
      }
      return _db = _openDatabase(file.path);
    } on OxAgentAccountException {
      rethrow;
    } catch (_) {
      throw _unavailable;
    }
  }

  static Future<String> _defaultDirectory(String? statePath) async {
    if (Platform.isAndroid) {
      return await _storage.invokeMethod<String>('getAgentAccountsDirectory') ??
          '';
    }
    if (Platform.isLinux && statePath != null && statePath.isNotEmpty) {
      return '$statePath.agent-accounts';
    }
    throw _unavailable;
  }

  static Future<void> _ensureDirectory(Directory directory) async {
    if (!await directory.exists()) {
      final parent = await directory.parent.create(recursive: true);
      final staging = await parent.createTemp('.agent-accounts-');
      try {
        await staging.rename(directory.path);
      } on FileSystemException {
        if (!await directory.exists()) rethrow;
      } finally {
        if (await staging.exists()) await staging.delete();
      }
    }
    if (await FileSystemEntity.type(directory.path, followLinks: false) !=
            FileSystemEntityType.directory ||
        (Platform.isLinux && (await directory.stat()).mode & 0x3f != 0)) {
      throw _unavailable;
    }
  }

  static Database _openDatabase(String path) {
    final db = sqlite3.open(path);
    try {
      db.execute('PRAGMA busy_timeout=1500');
      db.execute('PRAGMA synchronous=FULL');
      db.execute('PRAGMA secure_delete=ON');
      db.execute('PRAGMA foreign_keys=ON');
      final version = db.userVersion;
      if (version < 3) {
        _transaction(db, () {
          if (db.userVersion == 0) _createVersion1(db);
          if (db.userVersion == 1) _migrateVersion1(db);
          if (db.userVersion == 2) {
            db.execute('''
              ALTER TABLE agent_accounts ADD COLUMN platform TEXT NOT NULL DEFAULT 'mastodon';
              ALTER TABLE agent_accounts ADD COLUMN local_active INTEGER NOT NULL DEFAULT 0
                CHECK(local_active IN (0, 1));
              ALTER TABLE agent_credentials ADD COLUMN platform TEXT NOT NULL DEFAULT 'mastodon';
              ALTER TABLE account_drafts ADD COLUMN platform TEXT NOT NULL DEFAULT 'mastodon';
            ''');
            db.userVersion = 3;
          }
        });
      }
      if (db.userVersion != 3) {
        throw const OxAgentAccountException('此版本无法读取本机账号存储。');
      }
      return db;
    } catch (_) {
      db.close();
      rethrow;
    }
  }

  static void _createVersion1(Database db) {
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

  static void _migrateVersion1(Database db) {
    db.execute('''
      CREATE TABLE agent_credentials(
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
        PRIMARY KEY(agent_id, id)
      ) STRICT;

      ALTER TABLE agent_accounts ADD COLUMN credential_id TEXT
        CHECK(credential_id IS NULL OR token_ciphertext IS NULL);
      CREATE INDEX credential_account_refs ON agent_accounts(agent_id, credential_id)
        WHERE credential_id IS NOT NULL;
    ''');
    db.userVersion = 2;
  }

  T _write<T>(Database db, (T, bool) Function() action) {
    _checkActive();
    final (value, changed) = _sql(() => _transaction(db, action));
    if (changed) notifyListeners();
    return value;
  }

  static T _sql<T>(T Function() action) {
    try {
      return action();
    } on SqliteException {
      throw _unavailable;
    } on FormatException {
      throw _unavailable;
    } on ArgumentError {
      throw _unavailable;
    } on TypeError {
      throw _unavailable;
    }
  }

  static T _transaction<T>(
    Database db,
    T Function() action, {
    bool write = true,
  }) {
    db.execute(write ? 'BEGIN IMMEDIATE' : 'BEGIN');
    try {
      final result = action();
      db.execute('COMMIT');
      return result;
    } finally {
      if (!db.autocommit) db.execute('ROLLBACK');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _db?.close();
    _db = null;
    super.dispose();
  }
}
