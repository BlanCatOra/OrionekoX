import 'package:flutter/foundation.dart';

import 'ox_agent_account_models.dart';
import 'ox_agent_account_store.dart';
import 'ox_mastodon_client.dart';

class OxAgentAccountsService extends ChangeNotifier
    implements OxAgentAccounts, OxAgentCredentials {
  OxAgentAccountsService(
    this._store, {
    required this._isAgentActive,
    OxAgentSocialClient? client,
  }) : _client = client ?? OxMastodonClient() {
    _store.addListener(notifyListeners);
  }

  final OxAgentAccountStore _store;
  final OxAgentSocialClient _client;
  final bool Function(String agentId) _isAgentActive;
  bool _disposed = false;

  @override
  Future<OxAgentAccountsDashboard> dashboard(String agentId) {
    _requireAgent(agentId);
    return _store.dashboard(agentId);
  }

  Future<List<OxAgentAccountActivity>> activityForDay(
    String agentId, {
    required int startMs,
    required int endMs,
  }) async {
    _requireAgent(agentId);
    final activity = await _store.activityForDay(
      agentId,
      startMs: startMs,
      endMs: endMs,
    );
    _requireAgent(agentId);
    return activity;
  }

  Future<OxAgentAccountActivityDetail?> activityById(
    String agentId,
    String activityId,
  ) async {
    _requireAgent(agentId);
    final id = int.tryParse(activityId, radix: 10);
    if (id == null || id.toString() != activityId) return null;
    final activity = await _store.activityById(agentId, id);
    _requireAgent(agentId);
    return activity;
  }

  @override
  Future<List<OxAgentCredential>> credentialsFor(String agentId) async {
    _requireAgent(agentId);
    final credentials = await _store.listCredentials(agentId);
    _requireAgent(agentId);
    return credentials;
  }

  Future<OxAgentCredential> saveLocalCredential({
    required String agentId,
    required OxAgentAccountPlatform platform,
    required String handle,
    required String label,
    required String secret,
    String serviceAddress = '',
    OxAgentCredential? replace,
    required VoidCallback checkCurrent,
  }) {
    final identity = _localIdentity(platform, handle);
    final alias = _connectionLabel(label, secret);
    return _store.saveCredential(
      agentId: agentId,
      platform: platform,
      origin: localOrigin(platform, address: serviceAddress),
      identity: identity,
      label: alias.isEmpty ? identity.handle : alias,
      accessToken: secret,
      replace: replace,
      checkCurrent: () {
        _requireAgent(agentId);
        checkCurrent();
      },
    );
  }

  Future<OxAgentAccount> saveLocalAccount({
    required String agentId,
    required OxAgentAccountPlatform platform,
    required String handle,
    required String label,
    required bool allowDrafts,
    String serviceAddress = '',
    OxAgentCredential? credential,
    OxAgentAccount? replace,
    required VoidCallback checkCurrent,
  }) {
    final identity = _localIdentity(platform, handle);
    final alias = _connectionLabel(label, '');
    return _store.saveAccount(
      agentId: agentId,
      platform: platform,
      origin: localOrigin(platform, address: serviceAddress),
      label: alias.isEmpty ? identity.handle : alias,
      identity: identity,
      allowRead: false,
      allowDrafts: allowDrafts,
      allowAutomation: allowDrafts && (replace?.allowAutomation ?? false),
      credential: credential,
      replace: replace,
      checkCurrent: () {
        _requireAgent(agentId);
        checkCurrent();
      },
    );
  }

  static Uri localOrigin(OxAgentAccountPlatform platform, {String address = ''}) {
    if (platform == OxAgentAccountPlatform.custom) {
      return OxMastodonClient.instanceOrigin(address.trim());
    }
    return Uri.https(platform.host);
  }

  static OxAgentSocialIdentity _localIdentity(OxAgentAccountPlatform platform, String handle) {
    final id = handle.trim();
    if (platform.supportsPublishing || id.isEmpty || id.length > 120 ||
        id.contains(RegExp(r'[\x00-\x1F\x7F]'))) {
      throw const OxAgentAccountException('请输入有效的单行账号标识。');
    }
    return OxAgentSocialIdentity(remoteId: id, handle: id);
  }

  @override
  Future<OxAgentCredential> createMastodonCredential({
    required String agentId,
    required String label,
    required String instance,
    required String accessToken,
    void Function()? checkCurrent,
  }) async {
    final origin = OxMastodonClient.instanceOrigin(instance.trim());
    final token = accessToken.trim();
    final alias = _connectionLabel(label, token);

    void ensureCurrent() {
      _requireAgent(agentId);
      checkCurrent?.call();
    }

    ensureCurrent();
    final identity = await _client.verify(
      origin,
      token,
      checkCurrent: ensureCurrent,
    );
    ensureCurrent();
    return _store.saveCredential(
      agentId: agentId,
      label: alias.isEmpty ? identity.handle : alias,
      origin: origin,
      identity: identity,
      accessToken: token,
      checkCurrent: ensureCurrent,
    );
  }

  Future<OxAgentAccount> connectAndSaveMastodonCredential({
    required String agentId,
    required String sessionId,
    required String instance,
    required String label,
    required String accessToken,
    required bool allowRead,
    required bool allowDrafts,
    void Function()? checkCurrent,
  }) async {
    if (!allowRead && !allowDrafts) {
      throw const OxAgentAccountException('请选择至少一项账号授权。');
    }
    final origin = OxMastodonClient.instanceOrigin(instance.trim());
    final token = accessToken.trim();
    final alias = _connectionLabel(label, token);

    void ensureCurrent() {
      _requireAgent(agentId);
      checkCurrent?.call();
    }

    ensureCurrent();
    final identity = await _client.verify(
      origin,
      token,
      checkCurrent: ensureCurrent,
    );
    ensureCurrent();
    return _store.saveAccountWithNewCredential(
      agentId: agentId,
      sessionId: sessionId,
      origin: origin,
      label: alias.isEmpty ? identity.handle : alias,
      identity: identity,
      accessToken: token,
      allowRead: allowRead,
      allowDrafts: allowDrafts,
      checkCurrent: ensureCurrent,
    );
  }

  void checkAccountCurrent(OxAgentAccount account) {
    _requireAgent(account.agentId);
    _store.checkCurrent(account);
  }

  @override
  Future<OxAgentCredential> rotateMastodonCredential(
    OxAgentCredential credential,
    String accessToken, {
    void Function()? checkCurrent,
  }) async {
    if (credential.platform != OxAgentAccountPlatform.mastodon) {
      throw const OxAgentAccountException('请从凭据库更新这条凭据。');
    }
    final token = accessToken.trim();
    _connectionLabel(credential.label, token);

    void ensureCurrent() {
      _requireAgent(credential.agentId);
      checkCurrent?.call();
      _store.checkCredentialCurrent(credential);
    }

    ensureCurrent();
    final identity = await _client.verify(
      credential.origin,
      token,
      checkCurrent: ensureCurrent,
    );
    ensureCurrent();
    if (identity.remoteId != credential.identity.remoteId) {
      throw const OxAgentAccountException('令牌对应另一个 Mastodon 账号。');
    }
    return _store.saveCredential(
      agentId: credential.agentId,
      label: credential.label,
      origin: credential.origin,
      identity: identity,
      accessToken: token,
      replace: credential,
      checkCurrent: ensureCurrent,
    );
  }

  @override
  Future<void> setCredentialPaused(OxAgentCredential credential, bool paused) {
    _requireAgent(credential.agentId);
    return _store.setCredentialPaused(
      credential,
      paused,
      checkCurrent: () => _requireAgent(credential.agentId),
    );
  }

  @override
  Future<void> revokeCredential(OxAgentCredential credential) {
    _requireAgent(credential.agentId);
    return _store.revokeCredential(
      credential,
      checkCurrent: () => _requireAgent(credential.agentId),
    );
  }

  @override
  Future<OxAgentAccount> connectWithCredential({
    required String agentId,
    required OxAgentCredential credential,
    required String label,
    required bool allowRead,
    required bool allowDrafts,
    required bool allowAutomation,
    OxAgentAccount? replace,
    void Function()? checkCurrent,
  }) async {
    if (credential.platform != OxAgentAccountPlatform.mastodon) {
      throw const OxAgentAccountException('请选择 Mastodon 凭据。');
    }
    if (credential.agentId != agentId) {
      throw const OxAgentAccountException('请选用当前 Agent 的凭据。');
    }
    if (replace != null &&
        (replace.agentId != agentId ||
            replace.origin != credential.origin ||
            replace.identity.remoteId != credential.identity.remoteId)) {
      throw const OxAgentAccountException('请选用同一实例和账号的凭据。');
    }
    _checkPermissions(allowRead, allowDrafts, allowAutomation);

    void ensureAgent() {
      _requireAgent(agentId);
      checkCurrent?.call();
    }

    void ensureCurrent() {
      ensureAgent();
      _store.checkCredentialCurrent(credential, requireAvailable: true);
      if (replace != null) _store.checkCurrent(replace);
    }

    final token = await _store.accessCredential(
      credential,
      checkCurrent: ensureAgent,
    );
    final alias = _connectionLabel(label, token);
    ensureCurrent();
    final identity = await _client.verify(
      credential.origin,
      token,
      checkCurrent: ensureCurrent,
    );
    ensureCurrent();
    if (identity.remoteId != credential.identity.remoteId) {
      throw const OxAgentAccountException('凭据对应的账号已变更。');
    }
    return _store.saveAccount(
      agentId: agentId,
      origin: credential.origin,
      label: alias.isEmpty ? identity.handle : alias,
      identity: identity,
      credential: credential,
      allowRead: allowRead,
      allowDrafts: allowDrafts,
      allowAutomation: allowAutomation,
      replace: replace,
      checkCurrent: ensureCurrent,
    );
  }

  @override
  Future<OxAgentAccount> connect({
    required String agentId,
    required String instance,
    required String label,
    required String accessToken,
    required bool allowRead,
    required bool allowDrafts,
    required bool allowAutomation,
    OxAgentAccount? replace,
    void Function()? checkCurrent,
  }) async {
    final origin = OxMastodonClient.instanceOrigin(instance.trim());
    final token = accessToken.trim();
    final alias = _connectionLabel(label, token);
    if (replace != null &&
        (replace.agentId != agentId || !replace.platform.supportsPublishing || replace.origin != origin)) {
      throw const OxAgentAccountException('请在原实例为同一账号更新令牌。');
    }
    _checkPermissions(allowRead, allowDrafts, allowAutomation);

    void ensureCurrent() {
      _requireAgent(agentId);
      checkCurrent?.call();
      if (replace != null) _store.checkCurrent(replace);
    }

    ensureCurrent();
    final identity = await _client.verify(
      origin,
      token,
      checkCurrent: ensureCurrent,
    );
    ensureCurrent();
    if (replace != null && replace.identity.remoteId != identity.remoteId) {
      throw const OxAgentAccountException('令牌对应另一个 Mastodon 账号。');
    }
    return _store.saveAccount(
      agentId: agentId,
      origin: origin,
      label: alias.isEmpty ? identity.handle : alias,
      identity: identity,
      accessToken: token,
      allowRead: allowRead,
      allowDrafts: allowDrafts,
      allowAutomation: allowAutomation,
      replace: replace,
      checkCurrent: ensureCurrent,
    );
  }

  @override
  Future<void> updatePermissions(
    OxAgentAccount account, {
    required bool allowRead,
    required bool allowDrafts,
    required bool allowAutomation,
  }) {
    _requireAgent(account.agentId);
    if (allowRead && !account.platform.supportsPublishing) {
      throw const OxAgentAccountException('此账号支持保存草稿。');
    }
    _checkPermissions(allowRead, allowDrafts, allowAutomation);
    return _store.updatePermissions(
      account,
      allowRead: allowRead,
      allowDrafts: allowDrafts,
      allowAutomation: allowAutomation,
    );
  }

  @override
  Future<void> setPaused(OxAgentAccount account, bool paused) {
    _requireAgent(account.agentId);
    return _store.setPaused(account, paused);
  }

  @override
  Future<void> revoke(OxAgentAccount account) {
    _requireAgent(account.agentId);
    return _store.revoke(account);
  }

  @override
  Future<OxAgentDraftReview> reviewDraft(String agentId, String draftId) {
    _requireAgent(agentId);
    return _store.reviewDraft(agentId, draftId);
  }

  @override
  Future<void> discardDraft(OxAgentAccountDraft draft) {
    _requireAgent(draft.agentId);
    return _store.discardDraft(draft);
  }

  @override
  Future<OxAgentAccountDraft> publish(OxAgentDraftReview review) async {
    final account = review.account;
    final draft = review.draft;
    _requireAgent(draft.agentId);
    if (account == null ||
        !account.platform.supportsPublishing ||
        account.paused ||
        !account.credentialAvailable ||
        !account.allowDrafts) {
      throw const OxAgentAccountException('账号当前无法发布，请检查授权。');
    }
    final current = await _store.reviewDraft(draft.agentId, draft.id);
    _requireAgent(draft.agentId);
    if (current.account?.id != account.id ||
        current.account?.revision != account.revision ||
        current.draft.attempt != draft.attempt ||
        current.draft.state != draft.state ||
        current.draft.visibility != draft.visibility ||
        current.text != review.text) {
      throw const OxAgentAccountException('草稿或账号已更新，请重新预览。');
    }
    final claim = await _store.beginPublish(current);

    void ensureCurrent() {
      _requireAgent(account.agentId);
      _store.checkCurrent(account);
    }

    var reachingService = false;
    final String statusId;
    try {
      final token = await _store.accessToken(
        account,
        checkCurrent: ensureCurrent,
      );
      ensureCurrent();
      reachingService = true;
      statusId = await _client.publish(
        account.origin,
        token,
        text: current.text,
        visibility: claim.visibility,
        idempotencyKey: claim.id,
        checkCurrent: ensureCurrent,
      );
    } on OxAgentSocialException catch (error) {
      return _store.finishPublish(
        claim,
        result: error.uncertain
            ? OxAgentAccountResult.uncertain
            : OxAgentAccountResult.rejected,
        detail: error.code,
      );
    } on OxAgentAccountException {
      return _store.finishPublish(
        claim,
        result: OxAgentAccountResult.rejected,
        detail: 'session_changed',
      );
    } catch (_) {
      return _store.finishPublish(
        claim,
        result: reachingService
            ? OxAgentAccountResult.uncertain
            : OxAgentAccountResult.rejected,
        detail: 'connection_failed',
      );
    }

    return _store.finishPublish(
      claim,
      result: OxAgentAccountResult.succeeded,
      remoteId: statusId,
    );
  }

  Future<List<OxAgentAccount>> available(
    String agentId,
    OxAgentAccountActor actor,
  ) async {
    _requireAgent(agentId);
    final accounts = await _store.listAccounts(agentId);
    _requireAgent(agentId);
    return accounts.where((account) => _granted(account, actor)).toList();
  }

  Future<({OxAgentAccount account, List<OxAgentPublicPost> posts})> readHome({
    required String agentId,
    required String accountId,
    required String sessionId,
    required OxAgentAccountActor actor,
    required int limit,
    required void Function() checkCurrent,
  }) async {
    final account = await _ownedAccount(agentId, accountId);
    if (!account.platform.supportsPublishing) {
      throw const OxAgentAccountException('此账号支持保存草稿。');
    }

    void ensureCurrent() {
      _requireAgent(agentId);
      checkCurrent();
      _store.checkCurrent(account);
    }

    final List<OxAgentPublicPost> posts;
    try {
      ensureCurrent();
      if (!account.credentialAvailable) {
        throw const OxAgentSocialException(
          '账号的凭据不可用，请恢复或更换凭据。',
          code: 'permission_denied',
        );
      }
      if (!_granted(account, actor) || !account.allowRead) {
        throw const OxAgentSocialException(
          '请在账号页查看关注流及工作流授权。',
          code: 'permission_denied',
        );
      }
      final token = await _store.accessToken(
        account,
        checkCurrent: ensureCurrent,
      );
      posts = await _client.readHome(
        account.origin,
        token,
        limit: limit,
        checkCurrent: ensureCurrent,
      );
      ensureCurrent();
    } catch (error) {
      if (!_disposed) {
        await _store.recordHome(
          account,
          actor: actor,
          sessionId: sessionId,
          result: OxAgentAccountResult.rejected,
          detail: error is OxAgentSocialException
              ? error.code
              : 'session_changed',
        );
      }
      rethrow;
    }
    await _store.recordHome(
      account,
      actor: actor,
      sessionId: sessionId,
      result: OxAgentAccountResult.succeeded,
      detail: 'read_count=${posts.length}',
    );
    ensureCurrent();
    return (account: account, posts: posts);
  }

  Future<OxAgentAccountDraft> saveDraft({
    required String agentId,
    required String accountId,
    required String sessionId,
    required String draftId,
    required OxAgentAccountActor actor,
    required String text,
    required OxAgentPostVisibility visibility,
    required void Function() checkCurrent,
  }) async {
    final account = await _toolAccount(agentId, accountId, actor);
    if (!account.allowDrafts) {
      throw const OxAgentAccountException('请在账号页允许准备发帖草稿。');
    }
    final maximum = account.platform.supportsPublishing ? 500 : 8000;
    if (text.trim().isEmpty ||
        text.runes.length > maximum ||
        text.contains('\x00')) {
      throw OxAgentAccountException('请输入 1 到 $maximum 字的草稿正文。');
    }
    return _store.saveDraft(
      account: account,
      id: draftId,
      text: text,
      visibility: visibility,
      actor: actor,
      sessionId: sessionId,
      checkCurrent: () {
        _requireAgent(agentId);
        checkCurrent();
      },
    );
  }

  Future<OxAgentAccount> _toolAccount(
    String agentId,
    String id,
    OxAgentAccountActor actor,
  ) async {
    final account = await _ownedAccount(agentId, id);
    if (!_granted(account, actor)) {
      throw const OxAgentAccountException('该账号当前未授权此项操作。');
    }
    return account;
  }

  Future<OxAgentAccount> _ownedAccount(String agentId, String id) async {
    _requireAgent(agentId);
    final account = await _store.account(agentId, id);
    _requireAgent(agentId);
    if (account == null) {
      throw const OxAgentAccountException('找不到当前 Agent 的账号。');
    }
    return account;
  }

  static bool _granted(OxAgentAccount account, OxAgentAccountActor actor) =>
      !account.paused &&
      account.credentialAvailable &&
      (account.allowRead || account.allowDrafts) &&
      (actor != OxAgentAccountActor.workflow || account.allowAutomation);

  static String _connectionLabel(String label, String token) {
    final alias = label.trim();
    if (alias.length > 60 ||
        alias.contains(RegExp(r'[\x00-\x1F\x7F]')) ||
        (token.isNotEmpty && alias.contains(token))) {
      throw const OxAgentAccountException('请输入不超过 60 字的单行别名。');
    }
    return alias;
  }

  static void _checkPermissions(bool read, bool draft, bool workflow) {
    if (workflow && !read && !draft) {
      throw const OxAgentAccountException('请先选择允许工作流使用的能力。');
    }
  }

  void _requireAgent(String id) {
    if (_disposed || !_isAgentActive(id)) {
      throw const OxAgentAccountException('该 Agent 当前不可用。');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _store.removeListener(notifyListeners);
    _store.dispose();
    super.dispose();
  }
}
