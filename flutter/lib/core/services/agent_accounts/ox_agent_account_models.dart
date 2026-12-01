import 'package:flutter/foundation.dart';

enum OxAgentAccountPlatform {
  mastodon('Mastodon', ''),
  github('GitHub', 'github.com'),
  wechat('微信', 'weixin.qq.com'),
  douyin('抖音', 'www.douyin.com'),
  x('X', 'x.com'),
  bluesky('Bluesky', 'bsky.app'),
  discord('Discord', 'discord.com'),
  gitlab('GitLab', 'gitlab.com'),
  reddit('Reddit', 'www.reddit.com'),
  slack('Slack', 'slack.com'),
  custom('自定义网站', '');

  const OxAgentAccountPlatform(this.label, this.host);

  final String label;
  final String host;
  bool get supportsPublishing => this == mastodon;

  String labelForOrigin(Uri? origin) =>
      origin != null && (this == custom || supportsPublishing)
          ? origin.host
          : label;
}

enum OxAgentPostVisibility {
  followers('private', '仅关注者'),
  unlisted('unlisted', '未列出'),
  public('public', '公开');

  const OxAgentPostVisibility(this.wire, this.label);

  final String wire;
  final String label;
}

enum OxAgentDraftState {
  pending,
  sending,
  failed,
  uncertain,
  published,
  discarded,
}

enum OxAgentAccountAction {
  connect('连接账号'),
  reauthorize('更新令牌'),
  permissions('更新授权'),
  pause('暂停账号'),
  resume('恢复账号'),
  revoke('移除账号'),
  home('阅读关注流'),
  draft('保存发帖草稿'),
  publish('发布帖子'),
  discard('丢弃草稿');

  const OxAgentAccountAction(this.label);

  final String label;
}

enum OxAgentAccountResult { succeeded, rejected, uncertain }

enum OxAgentAccountActor {
  user('你'),
  agent('Agent'),
  workflow('工作流');

  const OxAgentAccountActor(this.label);

  final String label;
}

class OxAgentAccountException implements Exception {
  const OxAgentAccountException(this.message);

  final String message;

  @override
  String toString() => message;
}

class OxAgentSocialException extends OxAgentAccountException {
  const OxAgentSocialException(
    super.message, {
    this.uncertain = false,
    this.code,
  });

  final bool uncertain;
  final String? code;
}

class OxAgentSocialIdentity {
  const OxAgentSocialIdentity({required this.remoteId, required this.handle});

  final String remoteId;
  final String handle;
}

class OxAgentCredential {
  const OxAgentCredential({
    required this.id,
    required this.agentId,
    required this.label,
    required this.origin,
    required this.identity,
    required this.revision,
    required this.paused,
    this.platform = OxAgentAccountPlatform.mastodon,
  });

  final String id;
  final String agentId;
  final String label;
  final Uri origin;
  final OxAgentSocialIdentity identity;
  final int revision;
  final bool paused;
  final OxAgentAccountPlatform platform;
}

class OxAgentAccount {
  const OxAgentAccount({
    required this.id,
    required this.agentId,
    required this.label,
    required this.origin,
    required this.identity,
    required this.revision,
    required this.paused,
    required this.allowRead,
    required this.allowDrafts,
    required this.allowAutomation,
    this.credentialId,
    this.credentialLabel,
    this.credentialAvailable = true,
    this.platform = OxAgentAccountPlatform.mastodon,
  });

  final String id;
  final String agentId;
  final String label;
  final Uri origin;
  final OxAgentSocialIdentity identity;
  final int revision;
  final bool paused;
  final bool allowRead;
  final bool allowDrafts;
  final bool allowAutomation;
  final String? credentialId;
  final String? credentialLabel;
  final bool credentialAvailable;
  final OxAgentAccountPlatform platform;
}

class OxAgentAccountDraft {
  const OxAgentAccountDraft({
    required this.id,
    required this.agentId,
    required this.accountId,
    required this.accountLabel,
    required this.visibility,
    required this.state,
    required this.createdAtMs,
    required this.attempt,
    this.detail,
    this.remoteId,
    this.platform = OxAgentAccountPlatform.mastodon,
  });

  final String id;
  final String agentId;
  final String accountId;
  final String accountLabel;
  final OxAgentPostVisibility visibility;
  final OxAgentDraftState state;
  final int createdAtMs;
  final int attempt;
  final String? detail;
  final String? remoteId;
  final OxAgentAccountPlatform platform;
}

class OxAgentAccountActivity {
  const OxAgentAccountActivity({
    required this.id,
    required this.accountLabel,
    required this.action,
    required this.result,
    required this.actor,
    required this.atMs,
    this.detail,
    this.remoteId,
    this.sessionId,
    this.draftId,
  });

  final int id;
  final String accountLabel;
  final OxAgentAccountAction action;
  final OxAgentAccountResult result;
  final OxAgentAccountActor actor;
  final int atMs;
  final String? detail;
  final String? remoteId;
  final String? sessionId;
  final String? draftId;
}

typedef OxAgentAccountActivityDetail = ({
  OxAgentAccountActivity activity,
  OxAgentAccountDraft? draft,
});

typedef OxAgentAccountsDashboard = ({
  List<OxAgentAccount> accounts,
  List<OxAgentAccountDraft> drafts,
  List<OxAgentAccountActivity> activity,
});

typedef OxAgentDraftReview = ({
  OxAgentAccount? account,
  OxAgentAccountDraft draft,
  String text,
});

class OxAgentPublicPost {
  const OxAgentPublicPost({
    required this.id,
    required this.author,
    required this.text,
    required this.createdAt,
    this.sensitive = false,
    this.contentWarning,
  });

  final String id;
  final String author;
  final String text;
  final String createdAt;
  final bool sensitive;
  final String? contentWarning;

  Map<String, Object> toJson() => {
    'id': id,
    'author': author,
    'text': text,
    'createdAt': createdAt,
    if (sensitive) 'sensitive': true,
    'contentWarning': ?contentWarning,
  };
}

abstract interface class OxAgentSocialClient {
  Future<OxAgentSocialIdentity> verify(
    Uri origin,
    String accessToken, {
    void Function()? checkCurrent,
  });

  Future<List<OxAgentPublicPost>> readHome(
    Uri origin,
    String accessToken, {
    required int limit,
    void Function()? checkCurrent,
  });

  Future<String> publish(
    Uri origin,
    String accessToken, {
    required String text,
    required OxAgentPostVisibility visibility,
    required String idempotencyKey,
    void Function()? checkCurrent,
  });
}

abstract interface class OxAgentAccounts implements Listenable {
  Future<OxAgentAccountsDashboard> dashboard(String agentId);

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
  });

  Future<void> updatePermissions(
    OxAgentAccount account, {
    required bool allowRead,
    required bool allowDrafts,
    required bool allowAutomation,
  });

  Future<void> setPaused(OxAgentAccount account, bool paused);

  Future<void> revoke(OxAgentAccount account);

  Future<OxAgentDraftReview> reviewDraft(String agentId, String draftId);

  Future<OxAgentAccountDraft> publish(OxAgentDraftReview review);

  Future<void> discardDraft(OxAgentAccountDraft draft);
}

abstract interface class OxAgentCredentials implements Listenable {
  Future<List<OxAgentCredential>> credentialsFor(String agentId);

  Future<OxAgentCredential> createMastodonCredential({
    required String agentId,
    required String label,
    required String instance,
    required String accessToken,
    void Function()? checkCurrent,
  });

  Future<OxAgentCredential> rotateMastodonCredential(
    OxAgentCredential credential,
    String accessToken, {
    void Function()? checkCurrent,
  });

  Future<void> setCredentialPaused(OxAgentCredential credential, bool paused);

  Future<void> revokeCredential(OxAgentCredential credential);

  Future<OxAgentAccount> connectWithCredential({
    required String agentId,
    required OxAgentCredential credential,
    required String label,
    required bool allowRead,
    required bool allowDrafts,
    required bool allowAutomation,
    OxAgentAccount? replace,
    void Function()? checkCurrent,
  });
}
