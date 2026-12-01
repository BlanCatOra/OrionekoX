import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:orionekox/core/services/ox_mcp_process_service.dart';
import 'package:orionekox/core/services/tools/ox_mcp_server_config.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';

import 'ox_mcp_connector_presets.dart';

Object? _orderedJson(Object? value) {
  if (value is Map<String, dynamic>) {
    final keys = value.keys.toList()..sort();
    return {for (final key in keys) key: _orderedJson(value[key])};
  }
  if (value is List) return value.map(_orderedJson).toList();
  return value;
}

/// 当前安装已授权的 MCP 连接。工具名称绑定生成其声明的连接与清单版本。
class OxMcpChatTools {
  OxMcpChatTools(
    this.registry, {
    required this.configs,
    required this.onChanged,
    this.blockReason,
    OxMcpLauncher? launch,
  }) : _launch = launch ?? _launchLocal;

  final OxToolRegistry registry;
  final List<OxMcpServerConfig> Function() configs;
  final void Function() onChanged;
  final String? Function(String id)? blockReason;
  final OxMcpLauncher _launch;
  final _sessions = <String, OxMcpCatalog>{};

  static Future<Process> _launchLocal(
    String command,
    List<String> args,
    Map<String, String> env,
  ) {
    if (Platform.isAndroid) {
      return Process.start(
        command,
        args,
        environment: env,
        includeParentEnvironment: false,
      );
    }
    if (Platform.isLinux || Platform.isWindows || Platform.isMacOS) {
      return OxMcpProcessService.launchDesktop(command, args, env);
    }
    throw UnsupportedError('此平台无法启动本地 MCP 服务');
  }

  static Future<OxMcpLaunchCommand> _prepareUbuntu(
    String command,
    List<String> args,
    Map<String, String> env,
  ) async {
    if (env.keys.any(
      (key) => key.startsWith('PROOT_') || key.startsWith('LD_'),
    )) {
      throw const FormatException('Android 容器保留 PROOT_ 和 LD_ 启动变量');
    }
    const channel = MethodChannel('orionekox/container');
    try {
      final launch = await channel.invokeMapMethod<String, dynamic>(
        'prepareMcpStdio',
        {'command': command, 'arguments': args},
      );
      final argv = (launch!['command'] as List).cast<String>();
      final base = Map<String, String>.from(launch['environment'] as Map);
      return (
        command: argv.first,
        arguments: argv.skip(1).toList(),
        environment: <String, String>{...base, ...env},
      );
    } on PlatformException catch (e) {
      throw StateError(e.message ?? 'Ubuntu 启动失败');
    }
  }

  OxMcpCatalog? catalog(String id) => _sessions[id];
  OxMcpServerConfig? _config(String id) =>
      configs().where((c) => c.id == id).firstOrNull;
  bool get hasApproved => configs().any((c) => c.approved);
  bool hasOwner(String owner) =>
      configs().any((c) => c.approved && c.agentIds.contains(owner));

  List<OxMcpCatalog> promptServers(String owner) =>
      _sessions.values.where((entry) => canReadPrompts(entry, owner)).toList();

  List<OxMcpCatalog> resourceServers(String owner) => _sessions.values
      .where((entry) => canReadResources(entry, owner))
      .toList();

  bool canReadPrompts(OxMcpCatalog entry, String owner) =>
      entry.process.supportsPrompts && _canRead(entry, owner);

  bool canReadResources(OxMcpCatalog entry, String owner) =>
      entry.process.supportsResources && _canRead(entry, owner);

  bool _canRead(OxMcpCatalog entry, String owner) {
    final config = _config(entry.config.id);
    return identical(_sessions[entry.config.id], entry) &&
        config != null &&
        config.approved &&
        config.agentIds.contains(owner) &&
        config.sameGrant(entry.config) &&
        blockReason?.call(config.id) == null &&
        entry.process.status == OxMcpProcessStatus.running;
  }

  bool available(OxToolSpec spec, String owner) {
    if (spec.source != OxToolSource.mcp) return true;
    final session = _sessions[spec.server];
    return blockReason?.call(spec.server) == null &&
        session != null &&
        session.ready &&
        session.matches(spec) &&
        session.config.agentIds.contains(owner) &&
        (_config(spec.server)?.sameGrant(session.config) ?? false);
  }

  /// 审批绑定已授权的连接与工具定义，工具清单重建时可沿用相同定义。
  String? approvalFingerprint(OxToolSpec spec, String owner) {
    final config = _config(spec.server);
    if (config == null ||
        !config.approved ||
        !config.agentIds.contains(owner)) {
      return null;
    }
    return sha256
        .convert(
          utf8.encode(
            jsonEncode([
              config.id,
              config.launchGrant,
              spec.remoteName,
              spec.description,
              _orderedJson(spec.inputSchema),
            ]),
          ),
        )
        .toString();
  }

  Future<void>? prepare(String owner, {Set<String> skip = const {}}) {
    final pending = <Future<bool>>[];
    for (final config in configs()) {
      if (!config.approved ||
          !config.agentIds.contains(owner) ||
          skip.contains(config.id) ||
          blockReason?.call(config.id) != null) {
        continue;
      }
      final s = _sessions[config.id];
      if (s == null ||
          (!s.ready &&
              s.error == null &&
              s.process.status != OxMcpProcessStatus.crashed)) {
        pending.add(connect(config.id));
      }
    }
    return pending.isEmpty ? null : Future.wait(pending).then((_) {});
  }

  Future<bool> connect(String id, {bool retry = false}) {
    final config = _config(id);
    if (config == null || !config.approved || blockReason?.call(id) != null) {
      return Future.value(false);
    }
    var entry = _sessions[id];
    if (entry != null &&
        (!config.sameGrant(entry.config) ||
            (retry &&
                (entry.error != null ||
                    entry.process.status == OxMcpProcessStatus.crashed ||
                    entry.process.status == OxMcpProcessStatus.stopped)))) {
      _drop(id);
      entry = null;
    }
    if (entry == null) {
      late final OxMcpCatalog created;
      void connectionChanged() {
        if (identical(_sessions[id], created)) onChanged();
      }

      final process = config.usesHttp
          ? OxMcpProcessService.remote(
              endpoint: config.remoteUri!,
              headers: config.connectionHeaders,
              onChanged: connectionChanged,
            )
          : OxMcpProcessService(
              command: config.command,
              arguments: config.arguments,
              environment: config.env,
              launch: _launch,
              prepare: Platform.isAndroid ? _prepareUbuntu : null,
              onChanged: connectionChanged,
            );
      created = OxMcpCatalog(config, process);
      _sessions[id] = entry = created;
    }
    final session = entry;
    if (!retry && session.ready) return Future.value(true);
    if (!retry && session.error != null) return Future.value(false);
    return session.pending ??= _load(session)
        .whenComplete(() => session.pending = null);
  }

  Future<bool> _load(OxMcpCatalog entry) async {
    final cfg = entry.config;
    entry.error = null;
    try {
      if (!await entry.process.start()) return false;
      final revision = entry.process.catalogRevision;
      final rows = await entry.process.listTools();
      if (!identical(_sessions[cfg.id], entry)) return false;
      // Gmail 的公开目录需要用已授权的只读请求核对凭据。
      if (cfg.remoteUri?.host ==
          Uri.parse(OxMcpConnectorPreset.gmail.endpoint).host) {
        if (!rows.any((row) => row['name'] == 'list_labels')) {
          throw const OxMcpProtocolException('Gmail 未提供读取标签的工具');
        }
        final proof = await entry.process.callTool('list_labels', const {});
        if (proof.isError) {
          throw const OxMcpProtocolException('Gmail 拒绝读取邮件标签，请检查令牌及权限');
        }
        if (!identical(_sessions[cfg.id], entry)) return false;
      }
      if (revision != entry.process.catalogRevision) {
        throw const OxMcpProtocolException('工具清单在读取时已更新，请重新读取');
      }
      final previous = {
        for (final tool in registry.tools)
          if (tool.source == OxToolSource.mcp && tool.server == cfg.id)
            tool.remoteName: tool,
      };
      final tools = <OxToolSpec>[];
      for (final row in rows) {
        final name = row['name'] as String;
        final schema = Map<String, dynamic>.of(
          row['inputSchema'] as Map<String, dynamic>,
        );
        final description = row['description'] is String
            ? row['description'] as String
            : '';
        final safe = name.replaceAll(RegExp('[^a-zA-Z0-9_-]'), '_');
        final digest = sha256
            .convert(
              utf8.encode(
                jsonEncode([
                  cfg.id,
                  entry.generation,
                  revision,
                  name,
                  description,
                  _orderedJson(schema),
                ]),
              ),
            )
            .toString()
            .substring(0, 24);
        final wire = 'mcp_${safe.substring(0, min(32, safe.length))}_$digest';
        tools.add(
          OxToolSpec(
            name: wire,
            remoteName: name,
            description: description,
            source: OxToolSource.mcp,
            server: cfg.id,
            packageName: _config(cfg.id)?.name ?? cfg.name,
            inputSchema: schema,
            policy: previous[name]?.policy == OxToolPolicy.deny
                ? OxToolPolicy.deny
                : OxToolPolicy.ask,
            enabled: previous[name]?.enabled ?? true,
          ),
        );
      }
      for (final tool in previous.values) {
        registry.remove(tool.name);
      }
      for (final tool in tools) {
        registry.upsert(tool);
      }
      entry.tools = {for (final t in tools) t.name: t};
      entry.listRevision = revision;
      return true;
    } catch (e) {
      if (identical(_sessions[cfg.id], entry)) {
        entry.listRevision = -1;
        entry.error = e.toString();
      }
      return false;
    } finally {
      if (identical(_sessions[cfg.id], entry)) onChanged();
    }
  }

  Future<({bool isError, String content})> call(
    OxToolSpec spec,
    Map<String, dynamic> args,
    String agentId, {
    OxMcpElicitationHandler? onElicitation,
    void Function()? checkCurrent,
    Future<void>? cancelled,
  }) async {
    if (!available(spec, agentId)) {
      throw StateError('这项工具的连接或 Agent 授权已更改');
    }
    final entry = _sessions[spec.server]!;
    void check() {
      checkCurrent?.call();
      if (!_canRead(entry, agentId)) {
        throw const FormatException('这项工具的连接或 Agent 授权已更改。');
      }
    }

    check();
    final result = await entry.process.callTool(
      spec.remoteName,
      args,
      checkCurrent: check,
      onElicitation: onElicitation,
      cancelled: cancelled,
    );
    check();
    return result;
  }

  void configurationChanged() {
    for (final id in _sessions.keys.toList()) {
      final current = _config(id);
      if (current == null ||
          !current.approved ||
          !current.sameGrant(_sessions[id]!.config)) {
        _drop(id);
      }
    }
    final ids = configs().map((c) => c.id).toSet();
    for (final spec in registry.tools) {
      if (spec.source == OxToolSource.mcp && !ids.contains(spec.server)) {
        registry.remove(spec.name);
      }
    }
  }

  void _drop(String id) {
    final removed = _sessions.remove(id);
    if (removed != null) unawaited(removed.process.stop());
  }

  void dispose() {
    for (final id in _sessions.keys.toList()) {
      _drop(id);
    }
  }
}

class OxMcpCatalog {
  OxMcpCatalog(this.config, this.process);
  final OxMcpServerConfig config;
  final OxMcpProcessService process;
  final String generation = OxMcpServerConfig.newGrant();
  Map<String, OxToolSpec> tools = {};
  bool matches(OxToolSpec spec) {
    final published = tools[spec.name];
    return published != null &&
        published.remoteName == spec.remoteName &&
        published.description == spec.description &&
        (identical(published.inputSchema, spec.inputSchema) ||
            jsonEncode(_orderedJson(published.inputSchema)) ==
                jsonEncode(_orderedJson(spec.inputSchema)));
  }

  int listRevision = -1;
  Future<bool>? pending;
  String? error;
  bool get ready =>
      process.status == OxMcpProcessStatus.running &&
      listRevision == process.catalogRevision;
  String? get failure => error ?? process.lastError;
}
