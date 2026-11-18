import 'package:orionekox/core/services/credentials/ox_credential_vault.dart';

/// 一条 MCP 服务器配置。
///
/// 只描述如何启动与展示，不持有进程句柄：进程由页面按需创建与回收。
class OxMcpServerConfig {
  const OxMcpServerConfig({
    required this.id,
    required this.name,
    this.description = '',
    required this.command,
    this.arguments = const <String>[],
    this.headers = const <String, String>{},
    this.env = const <String, String>{},
    this.enabled = true,
  });

  /// 稳定标识，用于增删改与去重。
  final String id;

  /// 展示名。
  final String name;

  /// 能力说明。
  final String description;

  /// 启动命令。
  final String command;

  /// 启动参数。
  final List<String> arguments;

  /// 远端 HTTP 鉴权头（持久化时经 OxVault 加密存储）。
  final Map<String, String> headers;

  /// 本地子进程环境变量凭据（持久化时经 OxVault 加密存储）。
  final Map<String, String> env;

  /// 是否启用；停用的服务器不会被启动。
  final bool enabled;

  OxMcpServerConfig copyWith({
    String? name,
    String? description,
    String? command,
    List<String>? arguments,
    Map<String, String>? headers,
    Map<String, String>? env,
    bool? enabled,
  }) {
    return OxMcpServerConfig(
      id: id,
      name: name ?? this.name,
      description: description ?? this.description,
      command: command ?? this.command,
      arguments: arguments ?? this.arguments,
      headers: headers ?? this.headers,
      env: env ?? this.env,
      enabled: enabled ?? this.enabled,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'description': description,
        'command': command,
        'arguments': arguments,
        if (headers.isNotEmpty) 'headers': headers,
        if (env.isNotEmpty) 'env': env,
        'enabled': enabled,
      };

  /// 从持久记录还原；字段类型异常时回退到安全默认值。
  factory OxMcpServerConfig.fromJson(Map<String, dynamic> json) {
    final rawArgs = json['arguments'];
    return OxMcpServerConfig(
      id: _str(json, 'id', fallback: 'mcp'),
      name: _str(json, 'name', fallback: 'MCP 服务器'),
      description: _str(json, 'description'),
      command: _str(json, 'command'),
      arguments: rawArgs is List
          ? rawArgs.whereType<String>().toList(growable: false)
          : const <String>[],
      headers: OxStateSecretCodec.decodeSecretMap(json['headers']),
      env: OxStateSecretCodec.decodeSecretMap(json['env']),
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
