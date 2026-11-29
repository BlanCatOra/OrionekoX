import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:orionekox/core/services/credentials/ox_credential_vault.dart';
import 'package:orionekox/core/services/credentials/ox_mcp_oauth_models.dart';

import 'ox_mcp_connector_presets.dart';

enum OxMcpTransport { stdio, streamableHttp }

/// MCP 服务的地址、凭据和本机授权。
class OxMcpServerConfig {
  const OxMcpServerConfig({
    required this.id,
    required this.name,
    this.description = '',
    required this.command,
    this.transport = OxMcpTransport.stdio,
    this.endpoint = '',
    this.presetId = '',
    this.arguments = const <String>[],
    this.headers = const <String, String>{},
    this.env = const <String, String>{},
    this.oauth,
    bool oauthRequired = false,
    this.enabled = true,
    this.launchGrant = '',
    this.agentIds = const {},
  }) : _oauthRequired = oauthRequired;

  /// 稳定标识，用于增删改与去重。
  final String id;

  /// 展示名。
  final String name;

  /// 能力说明。
  final String description;

  /// 启动命令。
  final String command;
  final OxMcpTransport transport;
  final String endpoint;
  final String presetId;

  /// 启动参数。
  final List<String> arguments;

  /// 远端 HTTP 鉴权头（持久化时经 OxVault 加密存储）。
  final Map<String, String> headers;

  /// 本地子进程环境变量凭据（持久化时经 OxVault 加密存储）。
  final Map<String, String> env;
  final OxMcpOAuthGrant? oauth;
  final bool _oauthRequired;
  bool get usesOAuth => _oauthRequired || oauth != null;

  /// 是否启用；停用的服务器不会被启动。
  final bool enabled;
  final String launchGrant;
  final Set<String> agentIds;

  bool get usesHttp => transport == OxMcpTransport.streamableHttp;

  Uri? get remoteUri => usesHttp ? parseRemoteEndpoint(endpoint) : null;

  OxMcpConnectorPreset? get connectorPreset {
    final preset = OxMcpConnectorPreset.fromId(presetId);
    return preset != null && remoteUri == Uri.parse(preset.endpoint)
        ? preset
        : null;
  }

  bool get hasTarget {
    if (!usesHttp) return !usesOAuth && command.trim().isNotEmpty;
    final uri = remoteUri;
    if (uri == null) return false;
    if (usesOAuth && !_validOAuthTarget) return false;
    return canConnectRemote(uri, connectionHeaders);
  }

  bool get _validOAuthTarget => oauth != null && oauth!.valid &&
      connectorPreset == oauth!.preset &&
      !headers.keys.any((key) => key.toLowerCase() == 'authorization');

  Map<String, String> get connectionHeaders => _validOAuthTarget
      ? {...headers, 'Authorization': 'Bearer ${oauth!.accessToken}'}
      : headers;

  bool get approved =>
      enabled && launchGrant.isNotEmpty && agentIds.isNotEmpty && hasTarget;

  bool sameTarget(OxMcpServerConfig other) =>
      transport == other.transport &&
      (usesHttp
          ? endpoint == other.endpoint
          : command == other.command && listEquals(arguments, other.arguments));

  static bool sameStoredTarget(Map left, Map right) {
    final a = left['transport'] ?? OxMcpTransport.stdio.name;
    final b = right['transport'] ?? OxMcpTransport.stdio.name;
    if (a != b) return false;
    return switch (a) {
      'streamableHttp' => left['endpoint'] == right['endpoint'],
      'stdio' =>
        left['command'] == right['command'] &&
            jsonEncode(left['arguments'] ?? []) ==
                jsonEncode(right['arguments'] ?? []),
      _ => false,
    };
  }

  static bool sameStoredOAuthBinding(Map left, Map right) {
    Set<String> owners(Map row) => switch (row['agentIds']) {
      final List values => values.whereType<String>().toSet(),
      _ => const {},
    };

    return left['authMode'] == 'oauth' && right['authMode'] == 'oauth' &&
        left['presetId'] == right['presetId'] && sameStoredTarget(left, right) &&
        setEquals(owners(left), owners(right));
  }

  bool sameProgram(OxMcpServerConfig other) =>
      sameTarget(other) &&
      mapEquals(env, other.env) &&
      mapEquals(headers, other.headers) &&
      usesOAuth == other.usesOAuth &&
      (oauth?.sameCredential(other.oauth) ?? other.oauth == null);
  bool sameGrant(OxMcpServerConfig other) =>
      launchGrant == other.launchGrant &&
      enabled == other.enabled &&
      setEquals(agentIds, other.agentIds) &&
      sameProgram(other);

  static Uri? parseRemoteEndpoint(String value) {
    final raw = value.trim();
    if (raw.contains(RegExp(r'[\s\x00-\x1f\x7f]'))) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty ||
        uri.authority.contains('@') ||
        uri.hasFragment ||
        uri.queryParameters.keys.any(
          (key) => _credentialQueryKeys.contains(key.toLowerCase()),
        ) ||
        uri.port < 1 ||
        uri.port > 65535) {
      return null;
    }
    return uri;
  }

  static bool canConnectRemote(Uri endpoint, Map<String, String> headers) =>
      parseRemoteEndpoint(endpoint.toString()) != null &&
      validRemoteHeaders(headers) &&
      (headers.isEmpty ||
          endpoint.scheme == 'https' ||
          _isLoopback(endpoint.host));

  static bool _isLoopback(String host) =>
      host == '127.0.0.1' || host == '::1' || host == 'localhost';

  static const _credentialQueryKeys = {
    'access_token',
    'token',
    'api_key',
    'apikey',
    'authorization',
  };
  static final _headerName = RegExp(r"^[a-zA-Z0-9!#$%&'*+.^_`|~-]+$");
  static final _headerValue = RegExp(r'^[\x20-\x7e]*$');
  static const _transportHeaders = {
    'host',
    'origin',
    'content-length',
    'content-type',
    'accept',
    'connection',
    'transfer-encoding',
    'upgrade',
    'expect',
    'te',
    'trailer',
    'keep-alive',
    'proxy-authorization',
    'proxy-connection',
    'last-event-id',
    'mcp-protocol-version',
    'mcp-session-id',
    'mcp-method',
    'mcp-name',
  };

  static bool validRemoteHeaders(Map<String, String> headers) {
    final names = <String>{};
    return headers.entries.every((entry) {
      final name = entry.key.toLowerCase();
      return _headerName.hasMatch(entry.key) &&
          _headerValue.hasMatch(entry.value) &&
          !_transportHeaders.contains(name) &&
          !name.startsWith('mcp-param-') &&
          names.add(name);
    });
  }

  static String newGrant() {
    final random = Random.secure();
    return base64Url.encode(List.generate(18, (_) => random.nextInt(256)));
  }

  OxMcpServerConfig copyWith({
    String? name,
    String? description,
    String? command,
    OxMcpTransport? transport,
    String? endpoint,
    String? presetId,
    List<String>? arguments,
    Map<String, String>? headers,
    Map<String, String>? env,
    OxMcpOAuthGrant? oauth,
    bool clearOAuth = false,
    bool? enabled,
    String? launchGrant,
    Set<String>? agentIds,
  }) {
    return OxMcpServerConfig(
      id: id,
      name: name ?? this.name,
      description: description ?? this.description,
      command: command ?? this.command,
      transport: transport ?? this.transport,
      endpoint: endpoint ?? this.endpoint,
      presetId: presetId ?? this.presetId,
      arguments: arguments ?? this.arguments,
      headers: headers ?? this.headers,
      env: env ?? this.env,
      oauth: clearOAuth ? null : oauth ?? this.oauth,
      oauthRequired: !clearOAuth && usesOAuth,
      enabled: enabled ?? this.enabled,
      launchGrant: launchGrant ?? this.launchGrant,
      agentIds: agentIds ?? this.agentIds,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'description': description,
    if (usesHttp) ...{
      'transport': transport.name,
      'endpoint': endpoint,
      if (connectorPreset != null) 'presetId': presetId,
    } else ...{
      'command': command,
      'arguments': arguments,
    },
    if (headers.isNotEmpty) 'headers': headers,
    if (env.isNotEmpty) 'env': env,
    if (usesOAuth) 'authMode': 'oauth',
    if (oauth case final grant?) 'oauth': grant.toSecretMap(),
    'enabled': enabled,
    if (launchGrant.isNotEmpty) 'launchGrant': launchGrant,
    if (agentIds.isNotEmpty) 'agentIds': agentIds.toList(),
  };

  /// 从持久记录还原；字段类型异常时回退到安全默认值。
  factory OxMcpServerConfig.fromJson(Map<String, dynamic> json) {
    final rawArgs = json['arguments'];
    final rawTransport = json['transport'];
    final transport = OxMcpTransport.values
        .where((mode) => mode.name == rawTransport)
        .firstOrNull;
    return OxMcpServerConfig(
      id: _str(json, 'id', fallback: 'mcp'),
      name: _str(json, 'name', fallback: 'MCP 服务器'),
      description: _str(json, 'description'),
      command: _str(json, 'command'),
      transport: transport ?? OxMcpTransport.stdio,
      endpoint: _str(json, 'endpoint'),
      presetId: _str(json, 'presetId'),
      arguments: rawArgs is List
          ? rawArgs.whereType<String>().toList(growable: false)
          : const <String>[],
      headers: OxStateSecretCodec.decodeSecretMap(json['headers']),
      env: OxStateSecretCodec.decodeSecretMap(json['env']),
      oauth: OxMcpOAuthGrant.fromSecretMap(
        OxStateSecretCodec.decodeSecretMap(json['oauth']),
      ),
      oauthRequired: json['authMode'] == 'oauth' || json.containsKey('oauth'),
      launchGrant: rawTransport == null || transport != null
          ? _str(json, 'launchGrant')
          : '',
      agentIds: json['agentIds'] is List
          ? (json['agentIds'] as List)
                .whereType<String>()
                .where((s) => s.isNotEmpty)
                .toSet()
          : {},
      enabled: json['enabled'] is bool ? json['enabled'] as bool : true,
    );
  }

  static String _str(
    Map<String, dynamic> json,
    String key, {
    String fallback = '',
  }) {
    final value = json[key];
    return value is String ? value : fallback;
  }
}
