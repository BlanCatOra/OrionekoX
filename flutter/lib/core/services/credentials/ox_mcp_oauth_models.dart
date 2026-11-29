import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../tools/ox_mcp_connector_presets.dart';

typedef OxMcpOAuthJson = Future<Map<String, dynamic>> Function(
  Uri url, {
  Map<String, String>? form,
  Map<String, String>? headers,
});

typedef OxMcpOAuthPresent = Future<void> Function(Uri uri, {String? userCode});

class OxMcpOAuthError implements Exception {
  const OxMcpOAuthError(this.message, {this.reauthorize = false});

  final String message;
  final bool reauthorize;

  @override
  String toString() => message;
}

class OxMcpOAuthOperation {
  OxMcpOAuthOperation({bool Function()? stillCurrent})
    : _stillCurrent = stillCurrent;

  final bool Function()? _stillCurrent;
  final _cancel = Completer<void>();

  bool get isCancelled => _cancel.isCompleted || _stillCurrent?.call() == false;
  Future<void> get cancelled => _cancel.future;

  void cancel() {
    if (!_cancel.isCompleted) _cancel.complete();
  }

  void check() {
    if (isCancelled) {
      cancel();
      throw const OxMcpOAuthError('授权操作已取消。');
    }
  }
}

/// 与 MCP 连接绑定的授权。序列化结果由本机凭据库加密。
class OxMcpOAuthGrant {
  const OxMcpOAuthGrant({
    required this.preset,
    required this.clientId,
    required this.accessToken,
    required this.accountId,
    required this.accountLabel,
    this.clientSecret = '',
    this.refreshToken = '',
    this.workspaceId = '',
    this.workspaceLabel = '',
    this.expiresAt,
    this.refreshExpiresAt,
    this.scopes = const [],
    this.platformAccount = false,
    this.redirectUri,
  });

  final OxMcpConnectorPreset preset;
  final String clientId, clientSecret, accessToken, refreshToken;
  final String accountId, accountLabel, workspaceId, workspaceLabel;
  final DateTime? expiresAt, refreshExpiresAt;
  final List<String> scopes;
  final bool platformAccount;
  final Uri? redirectUri;

  static final _token = RegExp(r'^[\x21-\x7e]{1,8192}$');
  static final _control = RegExp(r'[\x00-\x1f\x7f]');

  bool get valid =>
      (clientId.isNotEmpty || platformAccount) &&
      (!platformAccount || preset == OxMcpConnectorPreset.gmail) &&
      _token.hasMatch(accessToken) &&
      (refreshToken.isEmpty || _token.hasMatch(refreshToken)) &&
      accountId.trim().isNotEmpty &&
      accountLabel.trim().isNotEmpty &&
      [
        clientId,
        clientSecret,
        accountId,
        accountLabel,
        workspaceId,
        workspaceLabel,
      ].every((value) => value.length <= 512 && !_control.hasMatch(value)) &&
      scopes.length <= 96 &&
      scopes.every(
        (scope) =>
            scope.isNotEmpty &&
            scope.length <= 256 &&
            !_control.hasMatch(scope),
      ) &&
      (preset != OxMcpConnectorPreset.slack ||
          (clientSecret.isNotEmpty &&
              workspaceId.isNotEmpty &&
              validSlackRedirect(redirectUri)));

  static bool validSlackRedirect(Uri? uri) =>
      uri != null &&
      uri.scheme == 'https' &&
      uri.host.isNotEmpty &&
      !uri.authority.contains('@') &&
      !uri.hasQuery &&
      !uri.hasFragment;

  bool sameAccount(OxMcpOAuthGrant other) =>
      preset == other.preset &&
      accountId == other.accountId &&
      workspaceId == other.workspaceId;

  bool sameRegistration(OxMcpOAuthGrant other) =>
      preset == other.preset &&
      clientId == other.clientId &&
      clientSecret == other.clientSecret &&
      redirectUri == other.redirectUri &&
      platformAccount == other.platformAccount;

  bool sameCredential(OxMcpOAuthGrant? other) =>
      other != null &&
      sameAccount(other) &&
      sameRegistration(other) &&
      accessToken == other.accessToken &&
      refreshToken == other.refreshToken &&
      expiresAt?.millisecondsSinceEpoch ==
          other.expiresAt?.millisecondsSinceEpoch &&
      refreshExpiresAt?.millisecondsSinceEpoch ==
          other.refreshExpiresAt?.millisecondsSinceEpoch &&
      accountLabel == other.accountLabel &&
      workspaceLabel == other.workspaceLabel &&
      listEquals(scopes, other.scopes);

  Map<String, String> toSecretMap() => {
    'preset': preset.name,
    'clientId': clientId,
    'clientSecret': clientSecret,
    'accessToken': accessToken,
    'refreshToken': refreshToken,
    'accountId': accountId,
    'accountLabel': accountLabel,
    'workspaceId': workspaceId,
    'workspaceLabel': workspaceLabel,
    if (expiresAt case final at?)
      'expiresAt': at.millisecondsSinceEpoch.toString(),
    if (refreshExpiresAt case final at?)
      'refreshExpiresAt': at.millisecondsSinceEpoch.toString(),
    if (platformAccount) 'platformAccount': 'true',
    if (redirectUri case final uri?) 'redirectUri': uri.toString(),
    'scopes': jsonEncode(scopes),
  };

  static OxMcpOAuthGrant? fromSecretMap(Map<String, String> secret) {
    final preset = OxMcpConnectorPreset.fromId(secret['preset'] ?? '');
    if (preset == null) return null;

    DateTime? date(String key) {
      final value = secret[key];
      if (value == null) return null;
      final ms = int.tryParse(value);
      if (ms == null || ms <= 0 || ms > 32503680000000) {
        throw const FormatException('凭据时间无效');
      }
      return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
    }

    try {
      final rawScopes = jsonDecode(secret['scopes'] ?? '[]');
      if (rawScopes is! List || rawScopes.any((value) => value is! String))
        return null;
      final grant = OxMcpOAuthGrant(
        preset: preset,
        clientId: secret['clientId'] ?? '',
        clientSecret: secret['clientSecret'] ?? '',
        accessToken: secret['accessToken'] ?? '',
        refreshToken: secret['refreshToken'] ?? '',
        accountId: secret['accountId'] ?? '',
        accountLabel: secret['accountLabel'] ?? '',
        workspaceId: secret['workspaceId'] ?? '',
        workspaceLabel: secret['workspaceLabel'] ?? '',
        expiresAt: date('expiresAt'),
        refreshExpiresAt: date('refreshExpiresAt'),
        scopes: List<String>.unmodifiable(rawScopes.cast<String>()),
        platformAccount: secret['platformAccount'] == 'true',
        redirectUri: secret['redirectUri'] == null
            ? null
            : Uri.parse(secret['redirectUri']!),
      );
      return grant.valid ? grant : null;
    } on FormatException {
      return null;
    }
  }
}
