import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show Random;
import 'dart:typed_data' show BytesBuilder, Uint8List;

import 'package:crypto/crypto.dart' show sha256;

import '../agents/ox_agent_task_stage.dart';
import 'harness_attachment.dart';
import 'harness_connection_code.dart';
import 'harness_continuations.dart';
import 'harness_digest.dart';
import 'harness_ndjson.dart';
import 'harness_private_address.dart';
import 'harness_sessions.dart';
import 'harness_terminal.dart';
import 'harness_types.dart';

part 'harness_pairing.dart';
part 'harness_gui_activity.dart';
part 'harness_gui_handoff.dart';
part 'harness_native_transport.dart';
part 'harness_watch.dart';

typedef _AttachmentProgress = void Function(
  OxHarnessAttachmentStage stage,
  int sentBytes,
);
typedef _AttachmentUpload = ({
  File file,
  int bytes,
  _AttachmentProgress? progress,
});
typedef _VerifiedTerminalRoute = ({
  OxHarnessConnectionConfig config,
  OxHarnessTerminalSettings settings,
});

/// Harness 桥接的 HTTP 客户端。
///
/// 只负责把规范化事件搬进聊天：没有本地模型调用，也没有本地 compact。
/// 桥接缺失或不可达时按失败上报，不能显示成成功的一轮。
class OxHarnessTransport {
  OxHarnessTransport({
    this.connectTimeout = const Duration(seconds: 10),
    this.turnReadTimeout = const Duration(seconds: 900),
    this.compactReadTimeout = const Duration(seconds: 300),
    this.healthReadTimeout = const Duration(seconds: 15),
    this.requestReadTimeout = const Duration(seconds: 30),
    this.uploadReadTimeout = const Duration(seconds: 120),
    this.contextReadTimeout = const Duration(seconds: 20),
    this.stagingDirectory,
    this.resolveContainer,
    this.resolveDesktop,
  });

  final Duration connectTimeout;
  final Duration turnReadTimeout;
  final Duration compactReadTimeout;
  final Duration healthReadTimeout;
  final Duration requestReadTimeout;
  final Duration uploadReadTimeout;
  final Duration contextReadTimeout;

  /// 附件暂存目录；为空时由调用方在发起前提供。
  final Directory? stagingDirectory;

  Future<void> decidePermission(
    OxHarnessConnectionConfig config, {
    required String sessionId,
    required String approvalId,
    required bool allow,
  }) async {
    if (!RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(sessionId) ||
        !RegExp(r'^[a-f0-9]{32}$').hasMatch(approvalId)) {
      throw OxHarnessException('审批标识无效');
    }
    const maxApprovalWait = Duration(seconds: 8);
    final timeout = requestReadTimeout < maxApprovalWait
        ? requestReadTimeout
        : maxApprovalWait;
    final client = HttpClient()
      ..connectionTimeout = connectTimeout < timeout ? connectTimeout : timeout;
    try {
      final response = await _open(
        client,
        config,
        '/v1/sessions/$sessionId/permissions/$approvalId',
        'POST',
        timeout,
        body: {'decision': allow ? 'allow_once' : 'reject'},
        followRedirects: false,
      );
      final raw = await _readAll(response, timeout);
      if (response.statusCode == 409) {
        throw OxHarnessException('审批已结束或已收到其他决定。');
      }
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw const OxHarnessException('主机拒绝提交审批。请检查当前连接的设备授权。');
      }
      final decoded = response.statusCode == 200 ? jsonDecode(raw) : null;
      if (decoded is! Map || decoded['ok'] != true) {
        throw OxHarnessException('审批提交失败 HTTP ${response.statusCode}');
      }
    } finally {
      client.close(force: true);
    }
  }

  final Future<({String endpoint, String token})> Function()? resolveContainer;

  final Future<({String endpoint, String token})> Function(String cwd)? resolveDesktop;

  Future<OxHarnessConnectionConfig> _networkConfig(
    OxHarnessConnectionConfig config,
    HttpClient client,
  ) async {
    if (!config.usesManagedHost) {
      bool useDirect(Uri? uri) {
        final address = uri == null ? null : InternetAddress.tryParse(uri.host);
        return address != null &&
            (address.isLoopback || isOxPrivateHarnessAddress(address));
      }

      if (useDirect(Uri.tryParse(config.normalizedEndpoint))) {
        client.findProxy = (uri) =>
            useDirect(uri) ? 'DIRECT' : HttpClient.findProxyFromEnvironment(uri);
      }
      return config;
    }
    final ({String endpoint, String token}) connection;
    if (config.usesDesktop) {
      final resolver = resolveDesktop;
      if (resolver == null) throw OxHarnessException('此连接需要 Linux 桌面端。');
      connection = await resolver(config.cwd);
    } else {
      final resolver = resolveContainer;
      if (resolver == null) throw OxHarnessException('当前平台没有 Ubuntu 容器');
      connection = await resolver();
    }
    final uri = Uri.tryParse(connection.endpoint);
    if (uri == null ||
        uri.scheme != 'http' ||
        uri.host != '127.0.0.1' ||
        uri.userInfo.isNotEmpty ||
        !uri.hasPort ||
        uri.path.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        connection.token.isEmpty) {
      throw OxHarnessException('本机 Host 返回了无效的桥接地址');
    }
    client.findProxy = (_) => 'DIRECT';
    return config.copyWith(
      endpoint: connection.endpoint,
      token: connection.token,
      authType: 'bearer',
      keyPool: const <String>[],
      customHeaders: const <String, String>{},
    );
  }

  /// 最近一次 done 携带的上下文，按「归属 + 连接指纹」区分。
  final Map<String, Map<String, dynamic>> _lastContext =
      <String, Map<String, dynamic>>{};

  /// 最近一次 compact 时间，按连接指纹区分。
  final Map<String, DateTime> _lastCompactAt = <String, DateTime>{};

  static const int _maxBodyBytes = 1000000;
  static const _kiroTransport = 'acp-stdio';
  static const _kiroLoginMessage = '请在主机终端运行 kiro-cli login，完成登录后重试。';
  static const _kiroSessionMissing = '主机已找不到原 Kiro CLI 会话。请新建会话。';

  /// 读取主机 PATH 中的 CLI 标识。旧主机缺少清单接口时返回 null。
  Future<List<String>?> installedBackends(
    OxHarnessConnectionConfig config, {
    OxHarnessCall? call,
  }) async => (await _discoverBackends(config, call: call))?.backends;

  Future<OxHarnessBackendDiscovery?> discoverBackends(
    OxHarnessConnectionConfig config, {
    OxHarnessCall? call,
  }) => _discoverBackends(config, call: call, includeDiagnostics: true);

  Future<OxHarnessBackendDiscovery?> _discoverBackends(
    OxHarnessConnectionConfig config, {
    OxHarnessCall? call,
    bool includeDiagnostics = false,
  }) async {
    final result = await _hostList(
      config,
      'backends',
      'CLI 清单',
      call: call,
      headers: includeDiagnostics
          ? const {'X-Ox-Backend-Diagnostics': '1'}
          : const {},
    );
    if (result == null) return null;
    final visible = {
      for (final id in oxHarnessBridgeBackends)
        if (id != 'fake' &&
            id != 'generic' &&
            (id != oxKiroHarnessBackend || !config.usesContainer))
          id,
    };
    final diagnostics = <OxHarnessBackendIssue>[];
    final rows = result.diagnostics;
    if (includeDiagnostics && rows is List) {
      final seen = <String>{};
      final version = RegExp(
        r'^v?\d{1,9}(?:\.\d{1,9}){1,3}(?:[-+][A-Za-z0-9.-]{1,30})?$',
      );
      String field(Object? value) =>
          value is String && value.trim() == value && version.hasMatch(value)
          ? value
          : '';
      int? boundedInt(Object? value, int min, int max) =>
          value is int && value >= min && value <= max ? value : null;
      for (final row in rows.take(64)) {
        if (row case {
          'backend': final String backend,
          'state': final String state,
        } when visible.contains(backend) &&
            const {
              'unsupported_version',
              'startup_failed',
              'login_required',
            }.contains(state) &&
            seen.add(backend)) {
          final reportedReason = row['reason'];
          final reason = state == 'startup_failed' &&
                  reportedReason is String &&
                  const {
                    'timeout',
                    'not_executable',
                    'shell_launcher',
                    'cannot_start',
                    'signal',
                    'exit',
                  }.contains(reportedReason)
              ? reportedReason
              : '';
          diagnostics.add(
            OxHarnessBackendIssue(
              backend: backend,
              state: state,
              version: field(row['version']),
              minimumVersion: field(row['minimumVersion']),
              reason: reason,
              exitCode: reason == 'exit'
                  ? boundedInt(row['exitCode'], -0x80000000, 0xffffffff)
                  : null,
              signal: reason == 'signal'
                  ? boundedInt(row['signal'], 1, 127)
                  : null,
            ),
          );
        }
      }
    }
    return OxHarnessBackendDiscovery(
      backends: [for (final id in visible) if (result.entries.contains(id)) id],
      diagnostics: diagnostics,
    );
  }

  Future<List<String>?> workspaces(
    OxHarnessConnectionConfig config, {
    required OxHarnessCall call,
  }) async {
    final list = await _hostList(config, 'workspaces', '工作目录', call: call);
    final paths = list?.entries;
    if (paths == null) return null;
    final absolute = RegExp(r'^(?:/|[A-Za-z]:[\\/]|\\\\[^\\]+\\[^\\]+)');
    final control = RegExp(r'[\x00-\x1f\x7f]');
    if (paths.any((p) => !absolute.hasMatch(p) || control.hasMatch(p))) {
      throw OxHarnessException('主机返回的工作目录格式无效。');
    }
    return paths.toSet().toList();
  }

  Future<({List<String> entries, Object? diagnostics})?> _hostList(
    OxHarnessConnectionConfig config,
    String resource,
    String label, {
    OxHarnessCall? call,
    Map<String, String> headers = const {},
  }) async {
    final client = HttpClient()..connectionTimeout = connectTimeout;
    try {
      final response = await _open(
        client,
        config,
        '/v1/$resource',
        'GET',
        healthReadTimeout,
        call: call,
        followRedirects: false,
        headers: headers,
      );
      final status = response.statusCode;
      if (status == 404 || status == 405 || status == 501) return null;
      if (status == 401 || status == 403) {
        throw OxHarnessException('主机拒绝访问，请检查鉴权设置（HTTP $status）。');
      }
      if (status == HttpStatus.tooManyRequests) {
        throw const OxHarnessException('主机正忙，请稍后重试。');
      }
      if (status != 200) throw OxHarnessException('读取$label失败（HTTP $status）。');
      final body = jsonDecode(await _readAll(response, healthReadTimeout, call: call));
      if (body is! Map || body['ok'] != true) throw const FormatException();
      final entries = body[resource];
      if (entries is! List || entries.any((v) => v is! String)) {
        throw const FormatException();
      }
      return (entries: entries.cast<String>(), diagnostics: body['diagnostics']);
    } on OxHarnessException {
      rethrow;
    } on FormatException {
      throw OxHarnessException('主机返回的$label格式无效。');
    } catch (error) {
      throw OxHarnessException(_describe(error));
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, String>?> modelCatalog(
    OxHarnessConnectionConfig config, {
    required OxHarnessCall call,
  }) async {
    if (!oxHarnessCatalogBackends.contains(config.harness)) return null;
    final client = HttpClient()..connectionTimeout = connectTimeout;
    try {
      final response = await _open(
        client, config, '/v1/backends/${config.harness}/models', 'POST',
        healthReadTimeout, call: call, followRedirects: false,
        body: {'cwd': config.cwd},
      );
      final status = response.statusCode;
      if (status == 404 || status == 405 || status == 422 || status == 501) return null;
      if (status != 200) {
        final reason = switch (status) {
          400 => '请检查工作目录及主机允许的路径。',
          401 || 403 => '请检查主机鉴权设置。',
          409 => '请先在主机安装所选 CLI。',
          429 => '主机正在读取其他模型清单，请稍后重试。',
          502 => 'CLI 未返回可读取的模型清单，可手动填写模型。',
          504 => 'CLI 读取模型超时。',
          _ => '请在主机检查所选 CLI 的模型配置。',
        };
        throw OxHarnessException('模型清单读取失败（HTTP $status）。$reason');
      }
      final body = jsonDecode(await _readAll(response, healthReadTimeout,
          call: call, maxBytes: 8 * 1024 * 1024));
      if (body is! Map || body['ok'] != true ||
          body['backend'] != config.harness || body['models'] is! List) {
        throw const FormatException();
      }
      final rows = body['models'] as List;
      if (rows.length > 4096) throw const FormatException();
      final models = <String, String>{};
      for (final row in rows) {
        if (row is! Map) throw const FormatException();
        final id = row['id'];
        final label = row['label'];
        if (id is! String || id.isEmpty || id.length > 400 ||
            label is! String || label.isEmpty || label.length > 400) {
          throw const FormatException();
        }
        models.putIfAbsent(id, () => label);
      }
      return models;
    } on OxHarnessException {
      rethrow;
    } on FormatException {
      throw OxHarnessException('主机返回的模型清单格式无效。');
    } catch (error) {
      throw OxHarnessException(_describe(error));
    } finally {
      client.close(force: true);
    }
  }

  /// 探测桥接，并把这次握手实际谈成的能力一起交回。
  Future<OxHarnessHealthResult> health(
    OxHarnessConnectionConfig config, {
    OxHarnessCall? call,
    void Function(String)? onConnection,
  }) => _readHealth(config, probeStartup: true, call: call, onConnection: onConnection);

  Future<OxHarnessHealthResult> _readHealth(
    OxHarnessConnectionConfig config, {
    required bool probeStartup,
    OxHarnessCall? call,
    void Function(String)? onConnection,
  }) async {
    if (!config.isConfigured) {
      return OxHarnessHealthResult(
        ok: false,
        message: '未填写桥接地址',
        capability: OxHarnessCapability.unconfigured(config.harness),
      );
    }
    final kiro = config.harness == oxKiroHarnessBackend;
    if (kiro && config.usesContainer) {
      const message = '请选用本机桌面或远端主机上的 Kiro CLI。';
      return OxHarnessHealthResult(
        ok: false,
        message: message,
        capability: OxHarnessCapability.failed(config.harness, message),
      );
    }
    final client = HttpClient()..connectionTimeout = connectTimeout;
    try {
      final response = await _open(
        client,
        config,
        '/v1/health',
        'GET',
        healthReadTimeout,
        headers: {
          'X-Ox-Health-Harness': Uri.encodeComponent(config.harness),
          if (probeStartup) 'X-Ox-Health-Auth': 'status'
          else 'X-Ox-Health-Probe': 'capabilities',
        },
        call: call,
        followRedirects: call == null && !kiro,
        onConnection: onConnection,
      );
      final code = response.statusCode;
      final raw = await _readAll(response, healthReadTimeout, call: call);
      if (code == 401) {
        return OxHarnessHealthResult(
          ok: false,
          message: '桥接拒绝访问（401，检查令牌）',
          capability: OxHarnessCapability.failed(config.harness, '401 令牌被拒'),
        );
      }
      if (code != 200) {
        return OxHarnessHealthResult(
          ok: false,
          message: 'HTTP $code · ${oxHarnessClip(raw, 200)}',
          capability: OxHarnessCapability.failed(config.harness, 'HTTP $code'),
        );
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return OxHarnessHealthResult(
          ok: false,
          message: '桥接返回内容不是 JSON 对象',
          capability: OxHarnessCapability.failed(config.harness, '返回格式无效'),
        );
      }
      final body = Map<String, dynamic>.from(decoded);
      final version = body['version']?.toString() ?? '?';
      final harnesses = body['harnesses'];
      final handshake = harnesses is Map
          ? (harnesses[config.harness] is Map
                ? Map<String, dynamic>.from(harnesses[config.harness] as Map)
                : null)
          : null;
      final label = oxHarnessLabel(config.harness);
      if (handshake == null) {
        return OxHarnessHealthResult(
          ok: false,
          message: '桥接 $version 不认识 $label',
          capability: OxHarnessCapability.failed(
            config.harness,
            '桥接不认识 $label',
          ),
        );
      }
      final found = handshake['found'] == true;
      final binaryVersion = handshake['version']?.toString() ?? '';
      final startup = handshake['startup'];
      final startupState = startup is Map ? startup['state'] : null;
      if (startup is Map && startupState == 'failed') {
        final reason = startup['reason'];
        final exitCode = startup['exitCode'];
        final signal = startup['signal'];
        final detail = reason == 'unsupported_version' && kiro
            ? '版本暂不可用。${_kiroMinimumVersionNotice(startup['minimumVersion'])}'
            : oxHarnessStartupFailureDetail(
                reason is String ? reason : '',
                exitCode: exitCode is int ? exitCode : null,
                signal: signal is int ? signal : null,
              );
        final message = '$label $detail';
        return OxHarnessHealthResult(
          ok: false, message: message,
          capability: OxHarnessCapability.failed(config.harness, message),
        );
      }
      if (!found) {
        final message = switch (startupState) {
          'unconfirmed' when kiro =>
            '未能确认 Kiro CLI 版本。请在主机终端运行 kiro-cli --version。',
          _ when kiro => '主机 PATH 中找不到 kiro-cli。请核对 CLI 路径后重试。',
          _ => '后端未安装',
        };
        return OxHarnessHealthResult(
          ok: false,
          message: kiro ? message : '桥接 $version · $label 未安装',
          capability: OxHarnessCapability.failed(config.harness, message),
        );
      }
      if (kiro && handshake['transport'] != _kiroTransport) {
        const message = '主机未确认支持 Kiro CLI ACP。请更新 Ox Host 后重试。';
        return OxHarnessHealthResult(
          ok: false,
          message: message,
          capability: OxHarnessCapability.failed(config.harness, message),
        );
      }
      final authentication = OxHarnessAuthentication.fromReport(
        handshake['authentication'],
      );
      if (kiro && authentication == OxHarnessAuthentication.signedOut) {
        return OxHarnessHealthResult(
          ok: false,
          message: _kiroLoginMessage,
          capability: OxHarnessCapability(
            harness: config.harness,
            state: OxHarnessCapabilityState.failed,
            authentication: authentication,
            error: _kiroLoginMessage,
          ),
        );
      }
      final caps = handshake['capabilities'];
      final modes = caps is Map ? caps['sessionPermissionModes'] : null;
      final requested = config.requestsOpenCodeApproval;
      if (requested &&
          (modes is! List || !modes.contains(oxOpenCodeApprovalMode))) {
        const notice = '当前 Host 未确认支持按会话审批工具，请更新本机桥接。';
        return OxHarnessHealthResult(
          ok: false,
          message: notice,
          capability: OxHarnessCapability.failed(config.harness, notice),
        );
      }
      final memoryContext = body['memory_context'] is int && body['memory_context'] == 1;
      final legacyReady = startup == null &&
          (binaryVersion.isNotEmpty || config.harness == 'fake');
      final kiroUnverified =
          kiro && authentication != OxHarnessAuthentication.signedIn;
      if ((startupState != 'ready' && !legacyReady) || kiroUnverified) {
        final code = startup is Map ? startup['exitCode'] : null;
        final note = kiroUnverified && startupState == 'ready'
            ? '请在主机终端运行 kiro-cli whoami 核对登录状态。'
            : code is int
            ? '$label 已发现，版本检查返回 $code。可发送一条消息验证。'
            : '$label 已发现，当前 Host 未报告 CLI 的启动结果。';
        return OxHarnessHealthResult(
          ok: false,
          message: note,
          capability: OxHarnessCapability(
            harness: config.harness,
            state: OxHarnessCapabilityState.discovered,
            authentication: kiro
                ? authentication
                : OxHarnessAuthentication.unknown,
            memoryContext: memoryContext,
            discoveryNote: note,
          ),
        );
      }
      final transport = requested ? 'acp' : handshake['transport']?.toString() ?? '';
      final suffix = <String>[
        if (binaryVersion.isNotEmpty) binaryVersion else '已安装',
        if (transport.isNotEmpty) transport,
      ].join(' · ');
      return OxHarnessHealthResult(
        ok: true,
        message: '桥接 $version · $label $suffix',
        capability: OxHarnessCapability.ready(
          config.harness,
          handshake,
          sessionApprovals: requested,
          memoryContext: memoryContext,
          hostPlatform: switch (body['host_platform']) {
            final String value when const {'windows', 'linux', 'android'}.contains(value) => value,
            _ => '',
          },
        ),
      );
    } on OxHarnessCancelledException {
      rethrow;
    } catch (error) {
      final message = _describe(error);
      return OxHarnessHealthResult(
        ok: false,
        message: message,
        capability: OxHarnessCapability.failed(config.harness, message),
      );
    } finally {
      client.close(force: true);
    }
  }

  static String _kiroMinimumVersionNotice(Object? minimum) {
    final version =
        minimum is String &&
            minimum.length <= 24 &&
            RegExp(r'^\d+\.\d+\.\d+$').hasMatch(minimum)
        ? minimum
        : null;
    return version == null
        ? '请在主机更新 Kiro CLI 后重试。'
        : '请在主机将 Kiro CLI 更新至 $version 或更高版本。';
  }

  /// 创建桥接会话。
  Future<OxHarnessSessionInfo> createSession(
    OxHarnessConnectionConfig config, {
    String system = '',
    OxHarnessCall? call,
    void Function()? checkHostContext,
  }) async {
    if (config.harness == oxKiroHarnessBackend && config.usesContainer) {
      throw const OxHarnessException('请选用本机桌面或远端主机上的 Kiro CLI。');
    }
    final client = HttpClient()..connectionTimeout = connectTimeout;
    try {
      final body = <String, dynamic>{
        'harness': config.harness,
        if (config.requestsOpenCodeApproval) 'permission_mode': oxOpenCodeApprovalMode,
        if (config.cwd.trim().isNotEmpty) 'cwd': config.cwd.trim(),
        if (config.model.trim().isNotEmpty) 'model': config.model.trim(),
        if (config.agent.trim().isNotEmpty) 'agent': config.agent.trim(),
        if (config.usesDesktop)
          'provider_profile': ?config.nonDefaultProviderProfile,
        if (system.trim().isNotEmpty) 'system': system,
      };
      final response = await _open(
        client,
        config,
        '/v1/sessions',
        'POST',
        requestReadTimeout,
        body: body,
        call: call,
        followRedirects: config.harness != oxKiroHarnessBackend,
        beforeBody: checkHostContext == null ? null : (_) => checkHostContext(),
      );
      call?.throwIfCancelled();
      final code = response.statusCode;
      final raw = await _readAll(response, requestReadTimeout, call: call);
      if (code != 200 && code != 201) {
        throw OxHarnessException(
          '创建 Harness 会话失败 HTTP $code: ${oxHarnessClip(raw, 600)}',
        );
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        throw OxHarnessException('桥接未返回会话');
      }
      final session = decoded['session'];
      if (session is! Map) {
        throw OxHarnessException('桥接未返回会话');
      }
      final info = _sessionReceipt(config, session);
      if (info.sessionId.isEmpty) {
        throw OxHarnessException('桥接会话 id 为空');
      }
      return info;
    } finally {
      client.close(force: true);
    }
  }

  /// 读取桥接会话状态；会话不存在返回 null。
  Future<OxHarnessSessionInfo?> readSession(
    OxHarnessConnectionConfig config,
    String bridge, {
    OxHarnessCall? call,
    bool verifyContinuation = false,
    void Function(String)? onConnection,
  }) async {
    final client = HttpClient()..connectionTimeout = connectTimeout;
    try {
      final response = await _open(
        client,
        config,
        '/v1/sessions/$bridge',
        'GET',
        requestReadTimeout,
        call: call,
        followRedirects:
            !verifyContinuation && config.harness != oxKiroHarnessBackend,
        onConnection: onConnection,
      );
      call?.throwIfCancelled();
      final code = response.statusCode;
      if (code == 404) return null;
      if (code != 200) {
        final message = '读取桥接会话失败 HTTP $code';
        if (verifyContinuation && _retryableTurnStatus(code)) {
          throw _HarnessReplayRouteUnavailable(message);
        }
        if (verifyContinuation && _replayRouteUnavailable(code)) {
          throw _HarnessReplayDisconnected(message);
        }
        throw OxHarnessException(message);
      }
      final raw = await _readAll(response, requestReadTimeout, call: call, strict: verifyContinuation);
      final decoded = jsonDecode(raw);
      final session = decoded is Map ? decoded['session'] : null;
      if (verifyContinuation && (decoded is! Map || decoded['ok'] != true || session is! Map ||
          session['session_id'] != bridge || session['harness'] != config.harness ||
          session['native_session'] is! String)) {
        throw OxHarnessException('主机返回的会话与当前桥接或后端不匹配。');
      }
      if (session is! Map &&
          !config.requestsOpenCodeApproval &&
          config.harness != oxKiroHarnessBackend) {
        return null;
      }
      if (verifyContinuation &&
          session is Map &&
          session['terminal_sync'] == true &&
          ['cwd', 'model', 'agent'].any((key) => session[key] is! String)) {
        throw OxHarnessException('主机未返回完整的电脑会话设置。');
      }
      return _sessionReceipt(config, session, expectedId: bridge);
    } finally {
      client.close(force: true);
    }
  }

  Future<OxHarnessContinuationPage> readContinuationPage(
    OxHarnessConnectionConfig config,
    String owner, {
    required String bridge,
    required String nativeSession,
    required int after,
    OxHarnessCall? call,
    OxHarnessTerminalSettings? terminal,
  }) async {
    String? connection;
    String? localProjectDirectory = config.usesDesktop ? terminal?.info.cwd : null;
    void verifyConnection(String current) {
      if (connection != null && connection != current) {
        throw OxHarnessException('主机连接已改变，请重新读取电脑会话。');
      }
      connection = current;
    }

    Future<void> verifySession() async {
      final info = await readSession(
        config,
        bridge,
        call: call,
        verifyContinuation: true,
        onConnection: verifyConnection,
      );
      if (info == null ||
          info.sessionId != bridge ||
          info.harness != config.harness ||
          info.nativeSession != nativeSession) {
        throw OxHarnessException('原电脑会话已失效或后端不匹配，请核对会话。');
      }
      if (terminal != null &&
          (OxHarnessTerminalSettings.fromSession(config, info).receipt != terminal.receipt ||
              info.continuityKey != terminal.info.continuityKey)) {
        throw OxHarnessException('电脑会话的设置已改变，请重新预览。');
      }
      if (config.usesDesktop) localProjectDirectory = info.cwd;
    }

    if (terminal == null) await verifySession();
    final client = HttpClient()..connectionTimeout = connectTimeout;
    try {
      final response = await _open(
        client,
        config,
        '/v1/sessions/$bridge/continuations?after=$after',
        'GET',
        requestReadTimeout,
        call: call,
        followRedirects: false,
        onConnection: verifyConnection,
      );
      call?.throwIfCancelled();
      final binding = config.memoryBinding, harness = config.harness;
      if (response.statusCode == HttpStatus.notFound) {
        // 先区分旧版没有分页端点和在两次请求之间失效的桥接会话。
        await verifySession();
        return OxHarnessContinuationPage.unsupported(
          owner: owner,
          binding: binding,
          bridge: bridge,
          nativeSession: nativeSession,
          after: after,
        );
      }
      if (response.statusCode != HttpStatus.ok) {
        throw OxHarnessException('读取电脑接续记录失败（HTTP ${response.statusCode}）。');
      }
      final raw = await _readAll(
        response,
        requestReadTimeout,
        call: call,
        maxBytes: 3 * 1024 * 1024,
        strict: true,
      );
      final page = await OxHarnessContinuationPage.decode(
        raw,
        owner: owner,
        binding: binding,
        bridge: bridge,
        nativeSession: nativeSession,
        harness: harness,
        after: after,
        localProjectDirectory: localProjectDirectory,
      );
      if (terminal != null) await verifySession();
      call?.throwIfCancelled();
      return page;
    } finally {
      client.close(force: true);
    }
  }

  Future<OxHarnessTerminalSettings> readTerminalSettings(
    OxHarnessConnectionConfig config,
    String bridge, {
    OxHarnessCall? call,
  }) async {
    final info = await readSession(config, bridge, call: call, verifyContinuation: true);
    if (info == null) throw OxHarnessException('电脑会话不存在或已被删除（HTTP 404）。');
    return OxHarnessTerminalSettings.fromSession(config, info);
  }

  Future<OxHarnessTerminalSettings> readBoundSettings(
    OxHarnessConnectionConfig config,
    OxHarnessConversation record, {
    OxHarnessCall? call,
    bool endpointVerified = false,
  }
  ) async {
    if (record.terminalReconnected && !endpointVerified) {
      await verifyTerminalHost(config, record.terminalHostKey, call: call ?? OxHarnessCall());
    }
    final info = await readSession(config, record.bridge, call: call, verifyContinuation: true);
    if (info == null) {
      throw OxHarnessException(config.usesContainer
          ? 'Ubuntu 中找不到已接入的 CLI 会话（HTTP 404）。'
          : '原电脑会话不存在（HTTP 404）。');
    }
    if (record.terminalHostKey.isNotEmpty &&
        info.continuityKey != record.terminalHostKey) {
      throw const _HarnessReplayDisconnected('当前地址未通过原电脑的身份验证。');
    }
    return record.nativeAdopted
        ? OxHarnessTerminalSettings.fromNative(config, info)
        : OxHarnessTerminalSettings.fromSession(config, info);
  }

  Future<void> verifyTerminalHost(
    OxHarnessConnectionConfig config,
    String expectedKey, {
    required OxHarnessCall call,
    bool guiRoute = false,
  }) async {
    final token = config.pairedDeviceToken;
    if (token == null) {
      throw OxHarnessException('请在新地址使用电脑上的一次性配对码。');
    }
    final endpoint = oxHarnessPairedRouteEndpoint(config.normalizedEndpoint);
    if (endpoint == null) {
      throw OxHarnessException('请选择可信局域网 IP 或有效的 HTTPS 地址。');
    }
    final nonce = _secureHex(32);
    final message = 'ox-host-continuity-v1:$nonce:$token:$endpoint';
    final client = HttpClient()..connectionTimeout = connectTimeout;
    try {
      final response = await _open(
        client, config, '/v1/host-identity?nonce=$nonce', 'GET', healthReadTimeout,
        call: call, followRedirects: false,
      );
      if (response.statusCode == 401 || response.statusCode == 403) {
        if (guiRoute) {
          throw const OxGuiDeviceAccessDenied('请核对已配对的项目和设备凭据。');
        }
        throw const _HarnessReplayDisconnected('新地址拒绝此设备凭据。请重新配对。');
      }
      if (response.statusCode != 200) {
        final message = '新地址无法核验电脑身份（HTTP ${response.statusCode}）。';
        if (_retryableTurnStatus(response.statusCode)) {
          if (guiRoute) throw OxGuiConnectionInterrupted(message);
          throw _HarnessReplayRouteUnavailable(message);
        }
        throw OxHarnessException(message);
      }
      final raw = await _readAll(response, healthReadTimeout, call: call, maxBytes: 1024, strict: true);
      call.throwIfCancelled();
      if (jsonDecode(raw) case {'ok': true, 'proof': final String proof}
          when _verifiesHostSignature(expectedKey, proof, message)) {
        return;
      }
      throw const _HarnessReplayDisconnected('新地址的 Host 身份与原电脑不同。');
    } finally {
      client.close(force: true);
    }
  }

  Future<OxHarnessTerminalSettings> verifyTerminalReplayRoute(
    OxHarnessConnectionConfig candidate,
    OxHarnessConversation source, {
    required String cwd,
    required String model,
    required OxHarnessCall call,
  }) async {
    await verifyTerminalHost(candidate, source.requireReconnectionHost(candidate), call: call);
    final settings = await readBoundSettings(candidate, source, call: call, endpointVerified: true);
    final info = settings.info;
    if (settings.receipt != source.terminalReceipt || info.nativeSession != source.nativeSession ||
        info.cwd != cwd || info.model != model) {
      throw const OxHarnessException('备用地址未确认原项目和原生会话。请核对电脑的共享项目。');
    }
    return settings;
  }

  _TerminalReplayRouting? _terminalReplayRouting(
    OxHarnessConnectionConfig source,
    OxHarnessSessions sessions,
    OxHarnessConversation? record,
    OxHarnessTurnCallbacks callbacks,
    void Function() verifyOwner,
  ) {
    if (source.usesManagedHost || record == null || record.terminalReplayRoute == null) return null;
    final saved = record.terminalReplayRoute!;
    Future<void> checkSaved() async {
      final current = await sessions.read(record.owner, source);
      if (current.terminalReplayRoute != saved ||
          !current.hasTerminalSettings(source, record.terminalAgent) ||
          current.bridge != record.bridge || current.nativeSession != record.nativeSession ||
          current.terminalHostKey != record.terminalHostKey || current.terminalReceipt != record.terminalReceipt ||
          current.nativeAdopted != record.nativeAdopted) {
        throw const _HarnessReplayDisconnected('备用连接设置已改变。请在「更换电脑连接」中核对地址。');
      }
    }

    final routing = _TerminalReplayRouting(
      source,
      verifyOwner: verifyOwner,
      checkSaved: checkSaved,
      verifyPrimary: (call) async {
        final settings = await readBoundSettings(source, record, call: call);
        if (settings.receipt != record.terminalReceipt || settings.info.nativeSession != record.nativeSession) {
          throw const _HarnessReplayDisconnected('电脑会话设置已改变，请核验原连接。');
        }
      },
      verifyBackup: (call) async {
        try {
          await checkSaved();
          final route = await sessions.openTerminalReplayRoute(record, source, saved);
          call.throwIfCancelled();
          final settings = await verifyTerminalReplayRoute(
            route.config, record, cwd: route.cwd, model: route.model, call: call,
          );
          await checkSaved();
          return (config: route.config, settings: settings);
        } on _HarnessReplayRouteUnavailable {
          rethrow;
        } on OxHarnessException catch (error) {
          throw _HarnessReplayDisconnected('备用连接核验失败。${error.message}');
        } on FormatException {
          throw const _HarnessReplayDisconnected('备用连接返回的核验信息无效。请检查电脑的共享地址。');
        }
      },
    );
    callbacks.onPermissionSender?.call(({required sessionId, required approvalId, required allow}) async {
      verifyOwner();
      final route = routing.active;
      if (sessionId != record.bridge || route == null) {
        throw const OxHarnessException('请在原轮次重新接通后处理审批。');
      }
      await routing.checkSavedRoute(route);
      verifyOwner();
      if (!identical(route, routing.active)) {
        throw const OxHarnessException('连接已切换。请核对当前审批后重试。');
      }
      await decidePermission(route, sessionId: sessionId, approvalId: approvalId, allow: allow);
    });
    return routing;
  }

  static bool _verifiesHostSignature(String key, String proof, String message) {
    if (!isOxHarnessHostPublicKey(key) ||
        proof.length != 512 ||
        !RegExp(r'^[a-f0-9]{512}$').hasMatch(proof)) {
      return false;
    }
    final modulus = BigInt.parse(key, radix: 16);
    final signature = BigInt.parse(proof, radix: 16);
    if (signature >= modulus) return false;
    // EMSA-PKCS1-v1_5 encoding for SHA-256, RFC 8017 §9.2.
    final digestInfo = '3031300d060960864801650304020105000420'
        '${sha256.convert(utf8.encode(message))}';
    final encoded = '0001${'ff' * 202}00$digestInfo';
    final verified = signature.modPow(BigInt.from(65537), modulus);
    return verified.toRadixString(16).padLeft(512, '0') == encoded;
  }

  OxHarnessSessionInfo _sessionReceipt(
    OxHarnessConnectionConfig config,
    Object? session, {
    String? expectedId,
  }) {
    final kiro = config.harness == oxKiroHarnessBackend;
    final transport = kiro
        ? _kiroTransport
        : (config.requestsOpenCodeApproval ? 'acp' : null);
    if (transport != null &&
        (session is! Map ||
            session['harness'] != config.harness ||
            session['transport'] != transport ||
            (kiro && session['interactivePermissions'] != true) ||
            session['session_id'] is! String ||
            !RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(session['session_id'] as String) ||
            (expectedId != null && session['session_id'] != expectedId))) {
      final message = kiro
          ? '主机未确认此 Kiro CLI 会话的 ACP 工具审批。请核对主机版本后重试。'
          : '本机 Host 未确认这个会话使用 OpenCode ACP，消息尚未发送。';
      throw OxHarnessException(message);
    }
    return OxHarnessSessionInfo.fromJson(Map<String, dynamic>.from(session as Map));
  }

  /// 发起一轮请求。
  ///
  /// 返回的句柄可以取消；[OxHarnessTurnHandle.done] 在本轮结束（完成、失败或
  /// 取消）时完成，不携带错误，错误通过回调上报。
  OxHarnessTurnHandle turn({
    required OxHarnessConnectionConfig config,
    required OxHarnessSessions sessions,
    required String owner,
    required String userId,
    required List<OxHarnessHistoryRow> rows,
    required OxHarnessTurnCallbacks callbacks,
    String system = '',
    String? systemTemplate,
    Map<String, OxHarnessAttachmentsForRow> attachments =
        const <String, OxHarnessAttachmentsForRow>{},
    Directory? staging,
  }) {
    final call = OxHarnessCall();
    final completer = Completer<void>();
    unawaited(
      _runTurn(
        call: call,
        config: config,
        sessions: sessions,
        owner: owner,
        userId: userId,
        rows: rows,
        callbacks: callbacks,
        system: system,
        systemTemplate: systemTemplate,
        attachments: attachments,
        staging: staging ?? stagingDirectory,
      ).whenComplete(() {
        if (!completer.isCompleted) completer.complete();
      }),
    );
    return OxHarnessTurnHandle(call, completer.future);
  }

  Future<void> _runTurn({
    required OxHarnessCall call,
    required OxHarnessConnectionConfig config,
    required OxHarnessSessions sessions,
    required String owner,
    required String userId,
    required List<OxHarnessHistoryRow> rows,
    required OxHarnessTurnCallbacks callbacks,
    required String system,
    required String? systemTemplate,
    required Map<String, OxHarnessAttachmentsForRow> attachments,
    required Directory? staging,
  }) async {
    String? retryAttempt;
    String? preparedTerminalAttempt;
    var usingBackup = false;
    var submissionStarted = false;
    final kiro = config.harness == oxKiroHarnessBackend;
    try {
      if (!config.isConfigured) {
        throw OxHarnessException('Harness 桥接地址未配置');
      }
      OxHarnessTerminalSettings? terminal;
      _TerminalReplayRouting? routing;
      var sendRoute = config;
      final adopted = OxHarnessTerminalPreview.isTerminalOwner(owner);
      final checkHostContext = adopted ? null : callbacks.checkHostContext;
      String? boundAgent;
      void verifyOwner() {
        call.throwIfCancelled();
        if (adopted && (boundAgent == null || callbacks.terminalAgentId?.call() != boundAgent)) {
          throw OxHarnessException('原 CLI 会话的 Agent 归属已改变。');
        }
      }

      Future<bool> useBackup(Object error) async {
        final routes = routing;
        if (routes == null || usingBackup || !_temporaryRouteFailure(error)) return false;
        verifyOwner();
        usingBackup = true;
        final verified = await routes.verifyBackup(call);
        verifyOwner();
        sendRoute = verified.config;
        terminal = verified.settings;
        return true;
      }

      if (adopted) {
        final record = await sessions.read(owner, config);
        boundAgent = callbacks.terminalAgentId?.call();
        if (!record.hasTerminalSettings(config, boundAgent)) {
          throw OxHarnessException('原 CLI 会话的绑定或 Agent 连接已改变，请核对原对话。');
        }
        routing = _terminalReplayRouting(config, sessions, record, callbacks, verifyOwner);
        try {
          final settings = await readBoundSettings(config, record, call: call);
          if (settings.receipt != record.terminalReceipt || settings.info.nativeSession != record.nativeSession) {
            throw OxHarnessException('原 CLI 会话或运行设置已改变，无法继续发送。');
          }
          terminal = settings;
        } catch (error) {
          if (!await useBackup(error)) rethrow;
        }
        verifyOwner();
      }
      final readMemory = adopted ? null : callbacks.provideMemory;
      final initialMemory = readMemory?.call();
      var memorySupported = false;
      String? memoryConnection;
      if (initialMemory?.enabled ?? false) {
        final capability = await _readHealth(
          config,
          probeStartup: false,
          call: call,
          onConnection: (binding) => memoryConnection = binding,
        );
        memorySupported = capability.capability.memoryContext;
        if (!memorySupported) {
          callbacks.onStatus?.call(
            'memory_unavailable',
            '当前桥接未确认支持会话记忆，本轮未共享记忆。',
          );
        }
      }
      final prepareMemory = callbacks.prepareMemory;
      if (memorySupported && prepareMemory != null) await prepareMemory(call);
      while (true) {
        submissionStarted = false;
        call.throwIfCancelled();
        checkHostContext?.call();
        final latestMemory = readMemory?.call();
        if (latestMemory?.notice case final notice?) {
          callbacks.onStatus?.call('memory_unavailable', notice);
        }
        final memory = memorySupported
            ? latestMemory
            : latestMemory?.withoutSharing();
        final prepared = await sessions.prepare(
          owner: owner,
          config: config,
          rows: rows,
          userId: userId,
          system: system,
          systemTemplate: systemTemplate,
          memory: memory,
          retryAttempt: retryAttempt,
        );
        if (adopted) preparedTerminalAttempt = prepared.attempt;
        var bridge = prepared.bridge;
        if (adopted && bridge != terminal!.info.sessionId) throw OxHarnessException('原电脑会话已失效。');
        if (bridge.isEmpty) {
          final created = await createSession(
            config,
            system: system,
            call: call,
            checkHostContext: checkHostContext,
          );
          bridge = created.sessionId;
          await sessions.bind(
            owner: owner,
            config: config,
            userId: userId,
            attempt: prepared.attempt,
            bridge: bridge,
            nativeSession: created.nativeSession,
          );
        }
        call.throwIfCancelled();

        // 重用审批会话前核对实际传输；附件也要确认宿主会话仍然存在。
        if (!adopted &&
            ((prepared.bridge.isNotEmpty &&
                    (config.requestsOpenCodeApproval || kiro)) ||
                prepared.inputRowIds.any(attachments.containsKey))) {
          final existing = await readSession(config, bridge, call: call);
          // Kiro 的原生续聊由 Host 在原会话中执行。桥接失效时保留原归属。
          if (existing == null && kiro) {
            throw const OxHarnessException(_kiroSessionMissing);
          }
          if (existing == null && retryAttempt == null) {
            await sessions.expired(
              owner: owner,
              config: config,
              expected: bridge,
              attempt: prepared.attempt,
            );
            retryAttempt = prepared.attempt;
            continue;
          }
          if (existing == null) {
            throw OxHarnessException('桥接会话不可用 HTTP 404');
          }
        }

        // Kiro 的创建与读取回执都已确认 ACP 工具审批。
        final interactive =
            terminal?.interactivePermissions ??
            (kiro || oxHarnessPermissionBackends.contains(config.harness));
        final requestId = config.usesContainer ? null : _secureHex(16);
        final body = <String, dynamic>{
          'text': prepared.prompt,
          'timeout': 600,
          if (interactive) 'interactive_permissions': true,
          if (!config.usesContainer) 'resume_event_stream': true,
        };
        final current = <OxHarnessAttachment>[];
        final history = <String, OxHarnessAttachment>{};
        for (final rowId in prepared.inputRowIds) {
          final load = attachments[rowId];
          if (load == null) continue;
          final files = await load();
          call.throwIfCancelled();
          for (final file in files) {
            file.verifyOwnership(owner: owner, rowId: rowId);
            if (rowId == userId) {
              current.add(file);
            } else {
              history[file.id] = file;
            }
          }
        }
        OxHarnessAttachment.checkTurn(
          current.map((file) => (kind: file.kind, bytes: file.bytes)),
        );
        if (history.length > OxHarnessAttachment.historyLimit) {
          throw OxHarnessException('本次同步的历史附件超过 1024 个，请使用新会话。');
        }
        final pendingAttachments = [...history.values, ...current];
        if (current.isNotEmpty) {
          body['attachments'] = [for (final file in current) file.toReference()];
        }
        if (history.isNotEmpty) {
          body['history_attachments'] = [for (final file in history.values) file.toReference()];
        }
        if (prepared.memory.isNotEmpty) {
          body['memory_context'] = {
            'records': [for (final record in prepared.memory) record.toJson()],
          };
        }

        final onSubmission = config.usesManagedHost
            ? null
            : callbacks.onSubmissionChanged;
        final durableRequestId = onSubmission == null ? null : requestId;
        var client = HttpClient()..connectionTimeout = connectTimeout;
        OxHarnessConnectionConfig? responseRoute;
        String? replayId;
        String? turnConnection;
        var requestStaged = false;
        Future<void> Function()? verifySendRoute() => usingBackup
            ? () => routing!.checkSavedRoute(sendRoute)
            : null;
        try {
          Future<HttpClientResponse> submit() => _open(
            client,
            sendRoute,
            '/v1/sessions/$bridge/turns',
            'POST',
            routing != null && turnReadTimeout > _replayHeartbeatTimeout
                ? _replayHeartbeatTimeout : turnReadTimeout,
            body: {...body, 'terminal_receipt': ?terminal?.wireReceipt},
            headers: {
              if (config.usesDesktop && !adopted) _guiOwnerTurnHeader: '1',
            },
            turnRequestId: requestId,
            call: call,
            onConnection: (binding) {
              final ownerBinding = usingBackup ? config.memoryBinding : binding;
              if (turnConnection != null && ownerBinding != turnConnection) {
                throw const OxHarnessException('Ubuntu 桥接已更改，请重新发送。');
              }
              turnConnection = ownerBinding;
            },
            followRedirects: !adopted && !interactive && prepared.memory.isEmpty,
            verifyRoute: verifySendRoute(),
            beforeBody: (binding) {
              checkHostContext?.call();
              if (adopted) {
                verifyOwner();
              } else if (memory != null) {
                if (prepared.memory.isNotEmpty && binding != memoryConnection) {
                  throw OxHarnessException(
                    '桥接连接已更改，本轮未共享记忆。请重新发送。',
                  );
                }
                final current = readMemory!.call();
                final effective = memorySupported
                    ? current
                    : current.withoutSharing();
                if (!memory.matches(effective)) {
                  throw OxHarnessException(
                    '会话记忆授权或内容已变更，请重新发送。',
                  );
                }
              }
              onSubmission?.call(bridge, requestId, prepared.attempt, turnConnection!);
              routing?.connected(sendRoute);
              submissionStarted = true;
            },
          );

          Future<HttpClientResponse> prepareAndSubmit() async {
            for (final (index, file) in pendingAttachments.indexed) {
              verifyOwner();
              await _upload(
                config: sendRoute,
                bridge: bridge,
                file: file,
                callbacks: callbacks,
                call: call,
                staging: staging,
                terminal: terminal,
                verifyOwner: verifyOwner,
                verifyRoute: verifySendRoute(),
                progress: _attachmentObserver(
                  file,
                  index: index + 1,
                  count: pendingAttachments.length,
                  callback: callbacks.onAttachmentProgress,
                  verifyActive: verifyOwner,
                ),
              );
            }
            if (durableRequestId != null && !requestStaged) {
              await sessions.stageReplayRequest(
                owner: owner,
                config: config,
                userId: userId,
                attempt: prepared.attempt,
                bridge: bridge,
                requestId: durableRequestId,
              );
              requestStaged = true;
              verifyOwner();
            }
            return submit();
          }

          HttpClientResponse? submitted;
          Object? submissionError;
          try {
            try {
              submitted = await prepareAndSubmit();
            } catch (error) {
              if (submissionStarted || !await useBackup(error)) rethrow;
              client.close(force: true);
              client = HttpClient()..connectionTimeout = connectTimeout;
              submitted = await prepareAndSubmit();
            }
          } on IOException catch (error) {
            submissionError = error;
          } on TimeoutException catch (error) {
            submissionError = error;
          }
          if (requestId != null &&
              submissionStarted &&
              (submissionError != null ||
                  (submitted!.redirects.isEmpty &&
                      _retryableTurnStatus(submitted.statusCode)))) {
            if (submissionError != null) client.close(force: true);
            routing?.pause();
            callbacks.onReconnectingChanged?.call(true);
            try {
              final recovered = await _recoverTurnReceipt(
                config,
                bridge: bridge,
                requestId: requestId,
                binding: turnConnection!,
                call: call,
                reportFailure: adopted && durableRequestId != null,
                routing: routing,
              );
              if (recovered != null) {
                client.close(force: true);
                client = recovered.client;
                submitted = recovered.response;
                responseRoute = recovered.route;
                submissionError = null;
                verifyOwner();
              }
            } finally {
              callbacks.onReconnectingChanged?.call(false);
            }
          }
          if (submissionError != null) throw submissionError;
          var response = submitted!;
          String? conflictDetail;
          if (config.usesContainer && prepared.bridge.isNotEmpty) {
            // 上一轮关闭连接后，CLI 可能仍在释放会话。只重试明确拒收的请求。
            const delays = [
              Duration(milliseconds: 200),
              Duration(milliseconds: 400),
              Duration(milliseconds: 800),
              Duration(seconds: 1),
            ];
            for (final delay in delays) {
              if (response.statusCode != HttpStatus.conflict) break;
              conflictDetail = await _readAll(
                response,
                turnReadTimeout,
                call: call,
              );
              if (!_isSessionBusy(response.statusCode, conflictDetail)) break;
              await _waitToRetry(delay, call);
              response = await submit();
              conflictDetail = null;
            }
          }
          final code = response.statusCode;
          call.throwIfCancelled();
          if (code == 404 && adopted) {
            throw OxHarnessException('原电脑会话不存在（HTTP 404）。');
          }
          if (code == 404 && kiro) {
            throw const OxHarnessException(_kiroSessionMissing);
          }
          if (code == 404 && retryAttempt == null) {
            await sessions.expired(
              owner: owner,
              config: config,
              expected: bridge,
              attempt: prepared.attempt,
            );
            retryAttempt = prepared.attempt;
            continue;
          }
          if (code != 200) {
            if (usingBackup && code == HttpStatus.unauthorized) {
              throw OxHarnessException(_backupAuthorizationRejected.message);
            }
            final detail =
                conflictDetail ?? (adopted
                  ? await _readRejection(response, requestReadTimeout, call: call)
                  : await _readAll(response, turnReadTimeout, call: call));
            if (_isSessionBusy(code, detail)) {
              throw OxHarnessException(_sessionBusyMessage);
            }
            final notice = adopted ? _claudeSessionNotice(detail, config) : null;
            if (notice != null) throw OxHarnessException(notice);
            if (usingBackup && code == HttpStatus.forbidden) {
              throw OxHarnessException('备用连接拒绝本轮请求（HTTP $code）。${oxHarnessClip(detail, 600)}');
            }
            throw OxHarnessException(
              '桥接 HTTP $code: ${oxHarnessClip(detail, 600)}',
            );
          }

          replayId = _turnReplayId(response);
          if (replayId == null) {
            onSubmission?.call(bridge, null, prepared.attempt, turnConnection!);
          }

          final onReplay = callbacks.onReplayConfirmed;
          if (replayId != null && onReplay != null && !config.usesContainer) {
            if (!config.usesManagedHost) {
              await sessions.confirmReplay(
                owner: owner,
                config: config,
                userId: userId,
                attempt: prepared.attempt,
                bridge: bridge,
                turn: replayId,
                requestId: durableRequestId,
              );
              call.throwIfCancelled();
            }
            onReplay(
              bridge,
              replayId,
              prepared.attempt,
              turnConnection!,
            );
          }
          await _consumeTurn(
            client,
            config,
            response,
            bridge: bridge,
            replayId: replayId,
            boundNativeSession: terminal?.info.nativeSession,
            connection: turnConnection,
            sessions: sessions,
            owner: owner,
            userId: userId,
            attempt: prepared.attempt,
            call: call,
            callbacks: callbacks,
            routing: routing,
            responseRoute: responseRoute ?? sendRoute,
          );
          return;
        } finally {
          routing?.pause();
          client.close(force: true);
          final stopId = replayId ?? (submissionStarted ? requestId : null);
          if (call.shouldStopRemote && stopId != null) {
            call.trackStopReceipt(
              _stopRemoteTurn(
                config,
                bridge,
                stopId,
                turnConnection,
                byRequest: replayId == null,
                routing: routing,
              ),
            );
          }
        }
      }
    } catch (error) {
      if (!submissionStarted && preparedTerminalAttempt != null) {
        try {
          await sessions.discardUnsubmittedTerminalTurn(
            owner: owner, config: config, userId: userId, attempt: preparedTerminalAttempt,
          );
        } on Exception {
          if (!call.isCancelled) {
            callbacks.onError('${_describe(error)} 本地发送记录未能更新。');
          }
          return;
        }
      }
      if (!call.isCancelled && error is! OxHarnessCancelledException) {
        if (usingBackup && !submissionStarted && (_temporaryRouteFailure(error) || error is TlsException)) {
          callbacks.onError('备用连接暂不可用。${_describe(error)}');
        } else {
          _reportTurnError(callbacks, error);
        }
      }
    }
  }

  OxHarnessTurnHandle resume({
    required OxHarnessConnectionConfig config,
    required OxHarnessSessions sessions,
    required OxHarnessReplay replay,
    required OxHarnessTurnCallbacks callbacks,
    required bool Function() stillOwned,
  }) {
    final call = OxHarnessCall();
    Future<void> read() async {
      var client = HttpClient()..connectionTimeout = connectTimeout;
      var turn = replay.turn;
      var verified = false;
      _TerminalReplayRouting? routing;
      try {
        if (config.usesManagedHost || config.memoryBinding != replay.connection) {
          throw OxHarnessException('桥接连接已更改，无法续接原远端轮次。');
        }
        if (!stillOwned()) throw OxHarnessCancelledException();
        final requestId = replay.requestId;
        final record = await sessions.read(replay.owner, config);
        final terminal = OxHarnessTerminalPreview.isTerminalOwner(replay.owner);
        if (terminal && !record.hasTerminalSettings(config, replay.agent)) {
          throw OxHarnessException('电脑会话绑定已改变，无法恢复原轮次。');
        }
        if (!record.matchesReplay(replay)) {
          throw OxHarnessException('远端轮次与当前会话的记录不匹配。');
        }
        verified = !terminal;
        routing = _terminalReplayRouting(
          config, sessions, terminal ? record : null, callbacks,
          () {
            call.throwIfCancelled();
            if (!stillOwned()) throw OxHarnessCancelledException();
          },
        );
        call.throwIfCancelled();
        if (terminal && routing == null &&
            (await readBoundSettings(config, record, call: call)).receipt !=
                record.terminalReceipt) {
          throw const _HarnessReplayDisconnected('电脑会话设置已改变，请核验原连接。');
        }
        if (!stillOwned()) throw OxHarnessCancelledException();
        verified = routing == null;

        HttpClientResponse? response;
        OxHarnessConnectionConfig? responseRoute;
        if (requestId != null) {
          final recovered = (await _recoverTurnReceipt(
            config,
            bridge: replay.bridge,
            requestId: requestId,
            binding: replay.connection,
            call: call,
            reportFailure: true,
            routing: routing,
          ))!;
          client.close(force: true);
          client = recovered.client;
          response = recovered.response;
          responseRoute = recovered.route;
          if (!stillOwned()) throw OxHarnessCancelledException();
          final confirmedTurn = _turnReplayId(response)!;
          await sessions.confirmReplay(
            owner: replay.owner,
            config: config,
            userId: replay.user,
            attempt: replay.attempt,
            bridge: replay.bridge,
            turn: confirmedTurn,
            requestId: requestId,
          );
          turn = confirmedTurn;
          call.throwIfCancelled();
          if (!stillOwned()) throw OxHarnessCancelledException();
          callbacks.onReplayConfirmed?.call(
            replay.bridge, turn, replay.attempt, replay.connection,
          );
          callbacks.onReconnectingChanged?.call(false);
        }
        await _consumeTurn(
          client,
          config,
          response,
          bridge: replay.bridge,
          replayId: turn,
          boundNativeSession: terminal ? record.nativeSession : null,
          replay: replay,
          connection: replay.connection,
          sessions: sessions,
          owner: replay.owner,
          userId: replay.user,
          attempt: replay.attempt,
          call: call,
          callbacks: callbacks,
          routing: routing,
          responseRoute: responseRoute,
        );
      } catch (error) {
        if (!call.isCancelled) _reportTurnError(callbacks, error);
      } finally {
        routing?.pause();
        client.close(force: true);
        if ((verified || routing?.lastActive != null) && call.shouldStopRemote) {
          call.trackStopReceipt(
            _stopRemoteTurn(
              config,
              replay.bridge,
              turn.isEmpty ? replay.requestId! : turn,
              replay.connection,
              byRequest: turn.isEmpty,
              routing: routing,
            ),
          );
        }
      }
    }

    return OxHarnessTurnHandle(call, read(), resuming: true);
  }

  Future<void> _consumeTurn(
    HttpClient client,
    OxHarnessConnectionConfig config,
    HttpClientResponse? response, {
    required String bridge,
    required String? replayId,
    required String? boundNativeSession,
    OxHarnessReplay? replay,
    required String? connection,
    required OxHarnessSessions sessions,
    required String owner,
    required String userId,
    required String attempt,
    required OxHarnessCall call,
    required OxHarnessTurnCallbacks callbacks,
    _TerminalReplayRouting? routing,
    OxHarnessConnectionConfig? responseRoute,
  }) async {
    // done 与 error 都先记下来，等流结束、持久化完成后再上报终态：
    // 先报 done 再因为回执写盘失败报 error，会让上层看到两个终态。
    String? pendingNative;
    final received = replayId == null ? null : StringBuffer();
    String doneText = '';
    String doneNative = '';
    String? streamError;
    OxHarnessTurnMetrics? terminalMetrics;
    final checkpoint = replay?.seen ?? 0;

    final stream = OxHarnessEventStream(
      sessionId: bridge,
      sequenced: replayId != null,
      callbacks: OxHarnessTurnCallbacks(
        onText: received == null
            ? callbacks.onText
            : (piece) {
                received.write(piece);
                callbacks.onText?.call(piece);
              },
        onHeartbeat: callbacks.onHeartbeat,
        onSequence: callbacks.onSequence,
        onEvent: callbacks.onEvent,
        onToolCall: callbacks.onToolCall,
        onToolResult: callbacks.onToolResult,
        onStatus: callbacks.onStatus,
        onAttachment: callbacks.onAttachment,
        onTurnMetrics: (metrics) => terminalMetrics = metrics,
        onContext: (ctx) {
          rememberContext(config, ctx, owner: owner);
          callbacks.onContext?.call(ctx);
        },
        onSession: callbacks.onSession,
        onError: (message) {
          streamError ??= message;
        },
        onDone: (text, native) {
          doneText = text;
          doneNative = native;
        },
      ),
      // 原生会话标识的持久化纳入本轮：写失败按一次错误终态处理，
      // 不再用 unawaited 把异常漏到轮次之外。
      onNativeSession: (native) {
        pendingNative = native;
      },
    );

    await _readTurnEvents(
      client,
      config,
      response,
      bridge: bridge,
      replayId: replayId,
      binding: connection,
      stream: stream,
      call: call,
      onReconnectingChanged: callbacks.onReconnectingChanged,
      onResponseOrigin: boundNativeSession == null
          ? null
          : callbacks.onResponseOrigin,
      routing: routing,
      responseRoute: responseRoute,
    );
    // 取消会强制断开连接，此时流是被我们自己关掉的，不能判成断流。
    call.throwIfCancelled();
    if (!stream.isFinished) stream.close();
    call.throwIfCancelled();

    final done = stream.outcome == OxHarnessStreamOutcome.done;
    if (done && stream.lastSequence < checkpoint) {
      callbacks.onError('远端事件未包含本地已收到的内容。');
      return;
    }

    // 先把本轮应等待的持久化做完，再向上层发终态。
    final nativeToSave = pendingNative;
    if (nativeToSave != null && nativeToSave.isNotEmpty) {
      await sessions.nativeId(
        owner: owner,
        config: config,
        bridge: bridge,
        nativeSession: nativeToSave,
        userId: userId,
        attempt: attempt,
      );
    }
    call.throwIfCancelled();

    if (done) {
      final receipt = await sessions.generated(
        owner: owner,
        config: config,
        userId: userId,
        attempt: attempt,
        bridge: bridge,
        text: doneText.isNotEmpty ? doneText : received?.toString() ?? '',
        replayTurn: replay == null ? null : replayId,
      );
      call.throwIfCancelled();
      final metrics = terminalMetrics;
      if (metrics != null) callbacks.onTurnMetrics?.call(metrics);
      if (receipt != null && (replay == null || receipt.owner == replay.agent)) {
        callbacks.onMemoryReceipt?.call(receipt);
      }
      callbacks.onDone(
        doneText,
        doneNative.isNotEmpty ? doneNative : boundNativeSession ?? '',
      );
      return;
    }
    final failure = streamError ?? 'Harness 事件流在 done 之前结束';
    if (replayId != null && stream.outcome == OxHarnessStreamOutcome.truncated) {
      throw _HarnessReplayRouteUnavailable(failure);
    }
    final retry = callbacks.onTerminalRetry;
    if (stream.terminalRetry &&
        boundNativeSession != null &&
        replayId != null &&
        stream.lastSequence >= checkpoint &&
        retry != null) {
      await sessions.releaseFailedTerminalInput(
        owner: owner, config: config, userId: userId,
        attempt: attempt, bridge: bridge, turn: replayId,
      );
      call.throwIfCancelled();
      retry(failure);
      return;
    }
    callbacks.onError(failure);
    return;
  }

  Future<void> _readTurnEvents(
    HttpClient initialClient,
    OxHarnessConnectionConfig config,
    HttpClientResponse? initial, {
    required String bridge,
    required String? replayId,
    required String? binding,
    required OxHarnessEventStream stream,
    required OxHarnessCall call,
    required void Function(bool reconnecting)? onReconnectingChanged,
    required void Function(String origin, bool viaBackup)? onResponseOrigin,
    _TerminalReplayRouting? routing,
    OxHarnessConnectionConfig? responseRoute,
  }) async {
    void acceptRoute(OxHarnessConnectionConfig route) {
      call.throwIfCancelled();
      routing?.connected(route);
      if (onResponseOrigin == null || route.usesManagedHost) return;
      final origin = parseOxRemoteHarnessEndpoint(route.normalizedEndpoint)?.origin;
      if (origin != null) {
        onResponseOrigin(origin, routing != null && !identical(route, routing.source));
      }
    }

    HttpClientResponse? response = initial;
    if (initial != null) acceptRoute(responseRoute ?? config);
    Object? connectionError;
    final readTimeout = replayId != null && turnReadTimeout > _replayHeartbeatTimeout
        ? _replayHeartbeatTimeout
        : turnReadTimeout;
    final outage = Stopwatch();
    var delay = Duration.zero;
    while (true) {
      call.throwIfCancelled();
      var client = initialClient;
      Timer? reconnectDeadline;
      try {
        if (response == null) {
          if (replayId == null) break;
          routing?.pause();
          if (!outage.isRunning) {
            outage
              ..reset()
              ..start();
            delay = Duration.zero;
            onReconnectingChanged?.call(true);
          }
          if (delay >= _reconnectWindow - outage.elapsed) break;
          await _waitToRetry(delay, call);
          delay = _nextReplayDelay(delay);
          final remaining = _reconnectWindow - outage.elapsed;
          if (remaining <= Duration.zero) break;
          final timeout = remaining < _reconnectTimeout
              ? remaining
              : _reconnectTimeout;
          final reconnectClient = HttpClient()..connectionTimeout = timeout;
          client = reconnectClient;
          reconnectDeadline = Timer(
            remaining,
            () => reconnectClient.close(force: true),
          );
          final after = stream.resetInputForReconnect();
          final resumed = await _getReplay(
            client,
            config,
            '/v1/sessions/$bridge/turns/$replayId?after=$after',
            timeout,
            call: call,
            binding: binding,
            routing: routing,
          );
          final status = resumed.response.statusCode;
          if (status == HttpStatus.ok &&
              _turnReplayId(resumed.response) == replayId) {
            response = resumed.response;
            acceptRoute(resumed.route);
          } else {
            await _checkReplayInterrupted(resumed.response, timeout, call);
            final failure = OxHarnessException(
              switch (status) {
                HttpStatus.notFound || HttpStatus.conflict =>
                  '远端轮次或早期事件已过期，无法续接。',
                _ => '无法续接原远端轮次（HTTP $status）。',
              },
            );
            if (_retryableTurnStatus(status)) {
              connectionError = _HarnessReplayRouteUnavailable(failure.message);
              routing?.retryOtherRoute();
              continue;
            }
            if (_replayRouteUnavailable(status)) {
              if (!identical(resumed.route, config)) throw _backupAuthorizationRejected;
              if (routing != null) throw _primaryReplayAuthorizationRejected;
              throw _HarnessReplayDisconnected(failure.message);
            }
            throw failure;
          }
        }
        connectionError = null;
        await _readStream(
          response,
          readTimeout,
          call: call,
          onChunk: (chunk) {
            stream.addBytes(chunk);
            // 等到完整事件或心跳，才结束本次重连计时。
            if (outage.isRunning && chunk.contains(0x0a)) {
              reconnectDeadline?.cancel();
              outage.stop();
              onReconnectingChanged?.call(false);
            }
            return !stream.isFinished;
          },
        );
        if (stream.isFinished || replayId == null) return;
        if (outage.isRunning) routing?.retryOtherRoute();
      } on _HarnessReplayRouteUnavailable catch (error) {
        connectionError = error;
        routing?.retryOtherRoute();
      } on IOException catch (error) {
        connectionError = error;
        if (outage.isRunning) routing?.retryOtherRoute();
      } on TimeoutException catch (error) {
        connectionError = error;
        if (outage.isRunning) routing?.retryOtherRoute();
      } finally {
        reconnectDeadline?.cancel();
        client.close(force: true);
      }
      if (replayId == null) break;
      response = null;
    }
    if (routing != null && outage.isRunning) throw _pairedReplayUnavailable;
    if (connectionError != null) throw connectionError;
  }

  static const _reconnectWindow = Duration(seconds: 30);
  static const _reconnectTimeout = Duration(seconds: 4);
  static const _replayHeartbeatTimeout = Duration(seconds: 8);
  static const _backupAuthorizationRejected = _HarnessReplayDisconnected(
    '备用连接的设备授权已失效。请在「更换电脑连接」中重新配对备用地址。',
  );
  static const _primaryReplayAuthorizationRejected = _HarnessReplayDisconnected(
    '主连接拒绝续收授权。请检查原设备的配对状态。',
  );
  static const _pairedReplayUnavailable = _HarnessReplayRouteUnavailable(
    '主连接和备用连接暂未接通。请检查网络后点「继续接收」。',
  );

  static Duration _nextReplayDelay(Duration delay) => switch (delay) {
    Duration.zero => const Duration(milliseconds: 350),
    const Duration(milliseconds: 350) => const Duration(seconds: 1),
    _ => const Duration(seconds: 2),
  };

  static bool _retryableTurnStatus(int status) =>
      status == HttpStatus.requestTimeout ||
      status == HttpStatus.badGateway ||
      status == HttpStatus.serviceUnavailable ||
      status == HttpStatus.gatewayTimeout;

  static bool _temporaryRouteFailure(Object error) =>
      error is _HarnessReplayRouteUnavailable ||
      error is SocketException ||
      error is HttpException ||
      error is TimeoutException;

  static bool _replayRouteUnavailable(int status) =>
      _retryableTurnStatus(status) ||
      status == HttpStatus.unauthorized ||
      status == HttpStatus.forbidden;

  static String? _turnReplayId(HttpClientResponse response) {
    final id = response.headers.value('x-ox-turn-id');
    return id != null &&
            response.redirects.isEmpty &&
            RegExp(r'^[a-f0-9]{32}$').hasMatch(id)
        ? id
        : null;
  }

  static String _secureHex(int bytes) {
    final random = Random.secure();
    return List.generate(
      bytes,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  // POST 结果不明时，只查询 Host 已受理的轮次。
  Future<({HttpClient client, HttpClientResponse response, OxHarnessConnectionConfig route})?> _recoverTurnReceipt(
    OxHarnessConnectionConfig config, {
    required String bridge,
    required String requestId,
    required String binding,
    required OxHarnessCall call,
    bool reportFailure = false,
    _TerminalReplayRouting? routing,
  }) async {
    final outage = Stopwatch()..start();
    var delay = Duration.zero;
    while (delay < _reconnectWindow - outage.elapsed) {
      await _waitToRetry(delay, call);
      delay = _nextReplayDelay(delay);
      final remaining = _reconnectWindow - outage.elapsed;
      if (remaining <= Duration.zero) break;
      final timeout = remaining < _reconnectTimeout
          ? remaining
          : _reconnectTimeout;
      final client = HttpClient()..connectionTimeout = timeout;
      var accepted = false;
      try {
        final resumed = await _getReplay(
          client,
          config,
          '/v1/sessions/$bridge/turn-requests/$requestId?after=0',
          timeout,
          call: call,
          binding: binding,
          routing: routing,
        );
        final response = resumed.response;
        if (response.statusCode == HttpStatus.ok &&
            _turnReplayId(response) != null) {
          accepted = true;
          routing?.connected(resumed.route);
          return (client: client, response: response, route: resumed.route);
        }
        await _checkReplayInterrupted(response, timeout, call);
        if (!_retryableTurnStatus(response.statusCode)) {
          if (reportFailure) {
            final status = response.statusCode;
            if (_replayRouteUnavailable(status)) {
              if (!identical(config, resumed.route)) throw _backupAuthorizationRejected;
              if (routing != null) throw _primaryReplayAuthorizationRejected;
              throw _HarnessReplayDisconnected(
                '主机拒绝核对原提交（HTTP $status）。请检查连接授权。',
              );
            }
            throw OxHarnessException(switch (status) {
              HttpStatus.notFound => '主机未找到原提交（HTTP 404）。原消息已保留。',
              HttpStatus.conflict => '原轮次的早期事件已过期。原消息已保留。',
              HttpStatus.ok => '主机未返回有效的轮次回执。原消息已保留。',
              _ => '无法核对原提交（HTTP $status）。原消息已保留。',
            });
          }
          return null;
        }
        routing?.retryOtherRoute();
      } on _HarnessReplayRouteUnavailable {
        routing?.retryOtherRoute();
      } on IOException {
        routing?.retryOtherRoute();
      } on TimeoutException {
        routing?.retryOtherRoute();
      } finally {
        if (!accepted) client.close(force: true);
      }
    }
    if (reportFailure) {
      if (routing != null) throw _pairedReplayUnavailable;
      throw const _HarnessReplayRouteUnavailable('暂时无法向主机确认原提交。原消息已保留。');
    }
    return null;
  }

  Future<void> _checkReplayInterrupted(
    HttpClientResponse response,
    Duration timeout,
    OxHarnessCall call,
  ) async {
    if (response.statusCode != HttpStatus.gone) return;
    try {
      final body = await _readAll(
        response,
        timeout,
        call: call,
        maxBytes: 4096,
        strict: true,
      );
      if (jsonDecode(body) case {'ok': false, 'code': 'turn_interrupted'}) {
        throw const OxHarnessTurnInterruptedException();
      }
    } on FormatException {
      // 网关也可能返回 HTTP 410。按普通 HTTP 错误上报。
    }
  }

  Future<({HttpClientResponse response, OxHarnessConnectionConfig route})> _getReplay(
    HttpClient client,
    OxHarnessConnectionConfig config,
    String path,
    Duration timeout, {
    required OxHarnessCall call,
    required String? binding,
    required _TerminalReplayRouting? routing,
  }) async {
    final watch = Stopwatch()..start();
    final route = await routing?.verifyForReplay(call, timeout) ?? config;
    final remaining = timeout - watch.elapsed;
    if (remaining <= Duration.zero) throw TimeoutException('核验连接超时。');
    final expected = identical(route, config) ? binding : route.memoryBinding;
    final response = await _open(
      client, route, path, 'GET', remaining, call: call, followRedirects: false,
      onConnection: (current) => _checkReplayConnection(expected, current),
    ).timeout(remaining);
    return (response: response, route: route);
  }

  static Future<void> _waitToRetry(
    Duration delay,
    OxHarnessCall call,
  ) async {
    final ready = Completer<void>();
    final timer = Timer(delay, ready.complete);
    final hook = call.attachCancelHook(() {
      timer.cancel();
      if (!ready.isCompleted) ready.complete();
    });
    try {
      await ready.future;
      call.throwIfCancelled();
    } finally {
      call.detachCancelHook(hook);
    }
  }

  static void _checkReplayConnection(String? expected, String current) {
    if (current != expected) {
      throw OxHarnessException('桥接连接已更改，无法续接原远端轮次。');
    }
  }

  Future<OxHarnessStopResult> _stopRemoteTurn(
    OxHarnessConnectionConfig config,
    String bridge,
    String replayId,
    String? binding, {
    bool byRequest = false,
    _TerminalReplayRouting? routing,
  }) async {
    final path =
        '/v1/sessions/$bridge/${byRequest ? 'turn-requests' : 'turns'}/$replayId';
    const timeout = _reconnectTimeout;
    Future<_StopRouteResult> stopRoute(OxHarnessConnectionConfig route) async {
      final client = HttpClient()
        ..connectionTimeout = connectTimeout < timeout ? connectTimeout : timeout;
      Future<_StopRouteResult> requestStop() async {
        await routing?.checkSavedRoute(route);
        final response = await _open(
          client,
          route,
          path,
          'DELETE',
          timeout,
          followRedirects: false,
          onConnection: (current) => _checkReplayConnection(
            identical(route, config) ? binding : route.memoryBinding, current,
          ),
        );
        final status = response.statusCode;
        if (_retryableTurnStatus(status)) {
          return _StopRouteResult.unavailable;
        }
        if (status != HttpStatus.ok &&
            status != HttpStatus.conflict &&
            status != HttpStatus.gone) {
          return _StopRouteResult.rejected;
        }
        final body = await _readAll(
          response, timeout, maxBytes: 4096, strict: true,
        );
        return switch ((status, jsonDecode(body))) {
          (HttpStatus.ok, {'ok': true}) => _StopRouteResult.accepted,
          (HttpStatus.conflict, {'ok': false, 'code': 'turn_already_finished'}) =>
            _StopRouteResult.alreadyFinished,
          (HttpStatus.gone, {'ok': false, 'code': 'turn_interrupted'}) =>
            _StopRouteResult.interrupted,
          _ => _StopRouteResult.rejected,
        };
      }

      try {
        return await requestStop().timeout(timeout);
      } catch (error) {
        return _temporaryRouteFailure(error)
            ? _StopRouteResult.unavailable
            : _StopRouteResult.rejected;
      } finally {
        client.close(force: true);
      }
    }

    final route = routing?.lastActive ?? config;
    var result = await stopRoute(route);
    if (result == _StopRouteResult.unavailable && routing != null) {
      try {
        final alternate = await routing.verifyRoute(
          OxHarnessCall(),
          timeout,
          backup: identical(route, config),
        );
        result = await stopRoute(alternate);
      } catch (_) {
        return OxHarnessStopResult.unconfirmed;
      }
    }
    return switch (result) {
      _StopRouteResult.accepted => OxHarnessStopResult.accepted,
      _StopRouteResult.alreadyFinished => OxHarnessStopResult.alreadyFinished,
      _StopRouteResult.interrupted => OxHarnessStopResult.interrupted,
      _ => OxHarnessStopResult.unconfirmed,
    };
  }

  /// 查询上下文。
  ///
  /// [owner] 是对话归属：上下文缓存按「归属 + 连接指纹」区分，两个对话
  /// 即使共用同一连接也不会互相覆盖。
  Future<OxHarnessContextResult> context(
    OxHarnessConnectionConfig config,
    String bridge, {
    String owner = '',
  }) async {
    if (!config.isConfigured) {
      return const OxHarnessContextResult(ok: false, message: '未填写桥接地址');
    }
    if (bridge.isEmpty) {
      return const OxHarnessContextResult(ok: false, message: '暂无私聊会话，请先发一条消息');
    }
    final client = HttpClient()..connectionTimeout = connectTimeout;
    try {
      final response = await _open(
        client,
        config,
        '/v1/sessions/$bridge/context',
        'GET',
        contextReadTimeout,
      );
      final code = response.statusCode;
      final raw = await _readAll(response, contextReadTimeout);
      if (code != 200) {
        return OxHarnessContextResult(
          ok: false,
          message: 'HTTP $code · ${oxHarnessClip(raw, 200)}',
        );
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return const OxHarnessContextResult(ok: false, message: '上下文返回格式无效');
      }
      final ctx = decoded['context'];
      if (ctx is! Map || ctx.isEmpty) {
        return const OxHarnessContextResult(
          ok: false,
          message: '暂无上下文数据，请先发一条消息',
        );
      }
      final context = Map<String, dynamic>.from(ctx);
      _lastContext[contextKey(config, owner)] = context;
      return OxHarnessContextResult(
        ok: true,
        message: summarizeContext(context),
        context: context,
      );
    } catch (error) {
      return OxHarnessContextResult(ok: false, message: _describe(error));
    } finally {
      client.close(force: true);
    }
  }

  /// 运行后端原生 compact。
  Future<String> compact(
    OxHarnessConnectionConfig config,
    String bridge, {
    String? terminalReceipt,
    bool sourceBound = false,
  }) async {
    if (!config.isConfigured || !oxHarnessSupports(config.harness)) {
      return 'transport-not-connected';
    }
    if (bridge.isEmpty) return 'no active private harness session';
    final client = HttpClient()..connectionTimeout = connectTimeout;
    try {
      final response = await _open(
        client,
        config,
        '/v1/sessions/$bridge/compact',
        'POST',
        compactReadTimeout,
        body: {'terminal_receipt': ?terminalReceipt},
        followRedirects: !sourceBound && terminalReceipt == null,
      );
      final code = response.statusCode;
      final raw = await _readAll(response, compactReadTimeout);
      final label = oxHarnessLabel(config.harness);
      final notice = sourceBound ? _claudeSessionNotice(raw, config) : null;
      if (notice != null) return notice;
      if (code != 200) {
        if (_isSessionBusy(code, raw)) return _sessionBusyMessage;
        return '「$label」compact 请求失败：HTTP $code · '
            '${oxHarnessClip(raw, 600)}';
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return '「$label」compact 返回格式无效';
      }
      if (decoded['ok'] == true) {
        return '「$label」原生压缩完成：'
            '${oxHarnessClip(decoded['result']?.toString(), 2000)}';
      }
      return '「$label」原生压缩失败：'
          '${oxHarnessClip(decoded['error']?.toString() ?? '未知错误', 1200)}';
    } catch (error) {
      return '「${oxHarnessLabel(config.harness)}」compact 请求失败：'
          '${_describe(error)}';
    } finally {
      client.close(force: true);
    }
  }

  /// 后端是否报告该对话需要压缩上下文。
  ///
  /// 同一对话 60 秒内只提示一次，避免连续轮次重复触发；不同对话各自计时。
  bool shouldCompact(OxHarnessConnectionConfig config, {String owner = ''}) {
    final key = contextKey(config, owner);
    final ctx = _lastContext[key];
    if (ctx == null || ctx['should_compact'] != true) return false;
    final last = _lastCompactAt[key];
    final now = DateTime.now();
    if (last != null && now.difference(last) < const Duration(seconds: 60)) {
      return false;
    }
    _lastCompactAt[key] = now;
    return true;
  }

  /// 记录 done 携带的上下文。
  void rememberContext(
    OxHarnessConnectionConfig config,
    Map<String, dynamic> ctx, {
    String owner = '',
  }) {
    _lastContext[contextKey(config, owner)] = ctx;
  }

  /// 上下文键：对话归属与连接指纹共同决定。
  ///
  /// 只按连接指纹取键会让同一连接下的两个对话互相覆盖上下文与压缩提示。
  String contextKey(OxHarnessConnectionConfig config, String owner) =>
      '$owner\u0000${config.binding}';

  /// 一行上下文摘要。
  static String summarizeContext(Map<String, dynamic> ctx) {
    final buffer = StringBuffer();
    final prompt = _firstLong(<dynamic>[ctx['prompt_tokens']]);
    final budget = _firstLong(<dynamic>[ctx['context_budget']]);
    if (prompt >= 0 && budget > 0) {
      buffer.write('$prompt / $budget tok');
    } else {
      final usage = ctx['usage'];
      if (usage is Map) {
        final input = _firstLong(<dynamic>[
          usage['input_tokens'],
          usage['inputTokens'],
          usage['input'],
        ]);
        final output = _firstLong(<dynamic>[
          usage['output_tokens'],
          usage['outputTokens'],
          usage['output'],
        ]);
        if (input >= 0 || output >= 0) {
          buffer.write(
            'in ${input < 0 ? 0 : input} · out ${output < 0 ? 0 : output}',
          );
        }
      }
    }
    if (ctx.containsKey('should_compact')) {
      if (buffer.isNotEmpty) buffer.write(' · ');
      buffer.write(ctx['should_compact'] == true ? '建议 compact' : '无需 compact');
    }
    return buffer.isEmpty ? '已读取，Harness 未提供 token 统计' : buffer.toString();
  }

  static int _firstLong(List<dynamic> values) {
    for (final value in values) {
      if (value is num) return value.toInt();
      if (value is String) {
        final parsed = int.tryParse(value);
        if (parsed != null) return parsed;
      }
    }
    return -1;
  }

  _AttachmentProgress? _attachmentObserver(
    OxHarnessAttachment file, {
    required int index,
    required int count,
    required void Function(OxHarnessAttachmentProgress)? callback,
    required void Function() verifyActive,
  }) {
    if (callback == null) return null;
    return (stage, sentBytes) {
      verifyActive();
      callback((
        name: file.name,
        index: index,
        count: count,
        sentBytes: sentBytes,
        totalBytes: file.bytes,
        stage: stage,
      ));
      verifyActive();
    };
  }

  Future<void> _upload({
    required OxHarnessConnectionConfig config,
    required String bridge,
    required OxHarnessAttachment file,
    required OxHarnessTurnCallbacks callbacks,
    required OxHarnessCall call,
    required Directory? staging,
    OxHarnessTerminalSettings? terminal,
    required void Function() verifyOwner,
    Future<void> Function()? verifyRoute,
    required _AttachmentProgress? progress,
  }) async {
    final path = '/v1/sessions/$bridge/attachments/${file.id}';
    progress?.call(OxHarnessAttachmentStage.checking, 0);

    // 已经上传过的附件直接复用回执，避免重复传输。
    final existingClient = HttpClient()..connectionTimeout = connectTimeout;
    try {
      final existing = await _open(
        existingClient,
        config,
        path,
        'GET',
        requestReadTimeout,
        call: call,
        followRedirects: terminal == null,
      );
      final code = existing.statusCode;
      call.throwIfCancelled();
      if (code == 200) {
        final raw = await _readAll(existing, requestReadTimeout, call: call);
        final decoded = jsonDecode(raw);
        final receipt = decoded is Map ? decoded['attachment'] : null;
        OxHarnessAttachment.verifyReceipt(
          receipt is Map ? Map<String, dynamic>.from(receipt) : null,
          file,
        );
        progress?.call(OxHarnessAttachmentStage.ready, 0);
        return;
      }
      if (code != 404 && code != 409) {
        final message = '读取桥接附件回执失败（HTTP $code）。';
        if (terminal != null && _retryableTurnStatus(code)) {
          throw _HarnessReplayRouteUnavailable(message);
        }
        throw OxHarnessException(message);
      }
    } finally {
      existingClient.close(force: true);
    }

    call.throwIfCancelled();
    final directory = staging;
    if (directory == null) {
      throw OxHarnessException('附件暂存目录未就绪，未继续发送');
    }
    final staged = await file.stage(directory, checkCancelled: call.throwIfCancelled);
    final client = HttpClient()..connectionTimeout = connectTimeout;
    // 取消资源在建立连接前登记：等待上传响应期间取消也能立即断开。
    Object? token;
    try {
      token = call.attachCancelHook(() => client.close(force: true));
      callbacks.onStatus?.call('uploading', '正在传输附件：${file.name}');
      final network = await _networkConfig(config, client);
      call.throwIfCancelled();
      final request = await client.putUrl(
        Uri.parse('${network.normalizedEndpoint}$path'),
      );
      if (verifyRoute != null) await verifyRoute();
      verifyOwner();
      if (config.usesManagedHost || terminal != null) request.followRedirects = false;
      if (terminal?.wireReceipt case final stamp?) request.headers.set('X-Ox-Terminal-Receipt', stamp);
      request.headers.set(
        HttpHeaders.contentTypeHeader,
        'application/octet-stream',
      );
      request.headers.set('X-Ox-SHA256', file.sha256);
      request.headers.set('X-Ox-Name', file.encodedName);
      request.headers.set('X-Ox-Mime', file.mime);
      request.headers.set('X-Ox-Kind', file.kind);
      request.headers.set('X-Ox-Source', file.source);
      network.authHeaders().forEach(request.headers.set);
      request.contentLength = file.bytes;
      await _writeAttachment(
        request,
        (file: staged, bytes: file.bytes, progress: progress),
        call: call,
      );
      final response = await request.close().timeout(uploadReadTimeout);
      call.throwIfCancelled();
      final code = response.statusCode;
      if (terminal != null && _retryableTurnStatus(code)) {
        throw _HarnessReplayRouteUnavailable('桥接附件传输失败（HTTP $code）。');
      }
      final raw = terminal != null && code >= 300
          ? await _readRejection(response, uploadReadTimeout, call: call)
          : await _readAll(response, uploadReadTimeout, call: call);
      call.throwIfCancelled();
      if (code != 200 && code != 201) {
        if (code == 501 || code == 405) {
          throw OxHarnessException('当前桥接尚不支持附件流式传输，请更新所连接的桥接程序；原附件已保留。');
        }
        throw OxHarnessException(
          '桥接附件传输失败 HTTP $code：${oxHarnessClip(raw, 300)}',
        );
      }
      final decoded = jsonDecode(raw);
      final receipt = decoded is Map ? decoded['attachment'] : null;
      OxHarnessAttachment.verifyReceipt(
        receipt is Map ? Map<String, dynamic>.from(receipt) : null,
        file,
      );
      progress?.call(OxHarnessAttachmentStage.ready, file.bytes);
    } catch (error) {
      if (call.isCancelled) throw OxHarnessCancelledException();
      rethrow;
    } finally {
      if (token != null) call.detachCancelHook(token);
      client.close(force: true);
      if (await staged.exists()) await staged.delete();
    }
  }

  Future<void> _writeAttachment(
    HttpClientRequest request,
    _AttachmentUpload upload, {
    required OxHarnessCall? call,
    List<int>? prefix,
    Duration? writeTimeout,
  }) async {
    final progress = upload.progress;
    if (progress != null) {
      request.bufferOutput = false;
      progress(OxHarnessAttachmentStage.sending, 0);
    }
    if (prefix != null) request.add(prefix);
    if (progress == null) {
      final writing = request.addStream(upload.file.openRead());
      await (writeTimeout == null ? writing : writing.timeout(writeTimeout));
      return;
    }

    final elapsed = Stopwatch()..start();
    Future<T> withinWriteTimeout<T>(Future<T> operation) => writeTimeout == null
        ? operation
        : operation.timeout(writeTimeout - elapsed.elapsed);
    final cursor = StreamIterator<List<int>>(upload.file.openRead());
    var sent = 0;
    try {
      while (await withinWriteTimeout(cursor.moveNext())) {
        call?.throwIfCancelled();
        final chunk = cursor.current;
        if (chunk.length > upload.bytes - sent) {
          throw const OxHarnessException('暂存附件的大小已改变，请重新选择发送。');
        }
        request.add(chunk);
        // HttpClient 的写缓冲关闭后，每片 flush 等待连接完成写入。
        await withinWriteTimeout(request.flush());
        sent += chunk.length;
        progress(OxHarnessAttachmentStage.sending, sent);
      }
    } finally {
      await cursor.cancel();
    }
    if (sent != upload.bytes) {
      throw const OxHarnessException('暂存附件的大小已改变，请重新选择发送。');
    }
    progress(OxHarnessAttachmentStage.awaitingReceipt, sent);
  }

  /// 发起一次请求并等待响应头。
  ///
  /// 取消资源在建立连接之前就登记：等待响应头期间取消能立刻断开连接，
  /// 不必等服务端放行。返回的响应体读取由调用方用 [_readAll] 或
  /// [_readStream] 完成，两者都带读取超时。
  Future<HttpClientResponse> _open(
    HttpClient client,
    OxHarnessConnectionConfig config,
    String path,
    String method,
    Duration readTimeout, {
    Map<String, dynamic>? body,
    _AttachmentUpload? upload,
    Map<String, String> headers = const {},
    String? turnRequestId,
    OxHarnessCall? call,
    bool followRedirects = true,
    void Function(String)? onConnection,
    Future<void> Function()? verifyRoute,
    void Function(String)? beforeBody,
  }) async {
    final token = call?.attachCancelHook(() => client.close(force: true));
    try {
      final network = await _networkConfig(config, client);
      call?.throwIfCancelled();
      onConnection?.call(network.memoryBinding);
      final uri = Uri.parse('${network.normalizedEndpoint}$path');
      final request = await client.openUrl(method, uri);
      if (config.usesManagedHost || !followRedirects) request.followRedirects = false;
      request.headers.set(
        HttpHeaders.acceptHeader,
        'application/x-ndjson, application/json',
      );
      request.headers.contentType = ContentType.json;
      headers.forEach(request.headers.set);
      network.authHeaders().forEach((name, value) {
        if (name.toLowerCase() != _guiOwnerTurnHeader) {
          request.headers.set(name, value);
        }
      });
      if (turnRequestId != null) {
        request.headers.set('X-Ox-Turn-Request-Id', turnRequestId);
      }
      if (body != null) {
        if (verifyRoute != null) await verifyRoute();
        call?.throwIfCancelled();
        beforeBody?.call(network.memoryBinding);
        final encoded = utf8.encode(jsonEncode(body));
        if (upload == null) {
          request.contentLength = encoded.length;
          request.add(encoded);
        } else {
          request.headers.contentType = ContentType.binary;
          request.headers.set('X-Ox-Input-Bytes', encoded.length);
          request.contentLength = encoded.length + upload.bytes;
          await _writeAttachment(
            request,
            upload,
            call: call,
            prefix: encoded,
            writeTimeout: uploadReadTimeout,
          );
        }
      }
      final response = await request.close().timeout(readTimeout);
      call?.throwIfCancelled();
      return response;
    } catch (error) {
      // 取消导致的连接关闭按取消处理，不伪装成网络错误。
      if (call != null && call.isCancelled) {
        throw OxHarnessCancelledException();
      }
      rethrow;
    } finally {
      if (token != null) call?.detachCancelHook(token);
    }
  }

  /// 读取完整响应正文，带读取超时。
  ///
  /// 超时会关闭连接并抛出 [TimeoutException]，由调用方转成一次错误终态。
  Future<String> _readAll(
    HttpClientResponse response,
    Duration readTimeout, {
    OxHarnessCall? call,
    int maxBytes = _maxBodyBytes,
    bool strict = false,
    String sizeError = '主机返回的接续数据超过读取上限。',
  }) async {
    final buffer = BytesBuilder(copy: false);
    await _readStream(
      response,
      readTimeout,
      call: call,
      onChunk: (chunk) {
        if (strict && chunk.length > maxBytes - buffer.length) {
          throw OxHarnessException(sizeError);
        }
        buffer.add(chunk);
        return buffer.length <= maxBytes;
      },
    );
    return utf8.decode(buffer.takeBytes(), allowMalformed: !strict);
  }

  Future<String> _readRejection(
    HttpClientResponse response,
    Duration timeout, {
    required OxHarnessCall call,
  }) async {
    try {
      return await _readAll(response, timeout, call: call);
    } catch (error) {
      if (_temporaryRouteFailure(error)) return '';
      rethrow;
    }
  }

  /// 逐片读取响应体，每片之间按 [readTimeout] 计空闲超时。
  ///
  /// 只要还有有效分片到达就继续接收；空闲超过阈值即关闭连接并抛出
  /// [TimeoutException]。取消时抛 [OxHarnessCancelledException]。
  ///
  /// 用单订阅加显式队列：在流上直接挂 timeout 只能覆盖「等下一片」的
  /// 间隔，且超时后无法与正常读完区分。
  Future<void> _readStream(
    HttpClientResponse response,
    Duration readTimeout, {
    required bool Function(List<int> chunk) onChunk,
    OxHarnessCall? call,
  }) async {
    final pending = <List<int>>[];
    Completer<void>? signal;
    Object? terminal;
    var ended = false;

    void wake() {
      final current = signal;
      signal = null;
      if (current != null && !current.isCompleted) current.complete();
    }

    final subscription = response.listen(
      (chunk) {
        if (ended) return;
        pending.add(chunk);
        wake();
      },
      onError: (Object error, StackTrace stackTrace) {
        if (ended) return;
        terminal = error;
        ended = true;
        wake();
      },
      onDone: () {
        if (ended) return;
        ended = true;
        wake();
      },
      cancelOnError: false,
    );

    Object? cancelToken;
    try {
      cancelToken = call?.attachCancelHook(() {
        ended = true;
        wake();
      });
      while (true) {
        call?.throwIfCancelled();
        if (pending.isNotEmpty) {
          final chunk = pending.removeAt(0);
          if (!onChunk(chunk)) return;
          continue;
        }
        if (ended) {
          final error = terminal;
          if (error != null) throw error;
          return;
        }
        final waiter = Completer<void>();
        signal = waiter;
        await waiter.future.timeout(
          readTimeout,
          onTimeout: () {
            throw TimeoutException('桥接读取超时', readTimeout);
          },
        );
      }
    } finally {
      if (cancelToken != null) call?.detachCancelHook(cancelToken);
      await subscription.cancel();
    }
  }

  static const _sessionBusyMessage = '此会话正在执行另一项操作，请等待完成后重试。';

  static bool _isSessionBusy(int status, String body) {
    if (status != 409) return false;
    try {
      final decoded = jsonDecode(body);
      return decoded is Map && decoded['code'] == 'session_busy';
    } on FormatException {
      return false;
    }
  }

  static void _reportTurnError(OxHarnessTurnCallbacks callbacks, Object error) {
    if (error is OxHarnessTurnInterruptedException) {
      (callbacks.onReplayInterrupted ?? callbacks.onError)(error.message);
      return;
    }
    final temporary = _temporaryRouteFailure(error);
    final notify = callbacks.onReplayDisconnected;
    final message = _describe(error);
    if (notify != null &&
        (temporary || error is _HarnessReplayDisconnected || error is TlsException)) {
      notify(message, temporary: temporary);
    } else {
      callbacks.onError(message);
    }
  }

  static String _describe(Object error) {
    if (error is OxHarnessException) return error.message;
    if (error is TlsException) {
      return '无法与 Harness 主机建立 HTTPS 安全连接。请核对地址的协议和主机名，并检查证书是否有效且受设备信任。';
    }
    if (error is SocketException) {
      if (error.message.startsWith('Failed host lookup:')) {
        return '无法解析 Harness 主机名，请检查地址拼写和设备的 DNS 设置。';
      }
      return '无法连接 Harness 主机，请检查地址和网络后重试。';
    }
    if (error is TimeoutException) {
      return '桥接请求超时';
    }
    if (error is HttpException) {
      return 'Harness 主机连接中断，请确认主机在线后重试。';
    }
    if (error is FormatException) {
      return '桥接返回内容无法解析（${error.message}）';
    }
    return error.toString();
  }
}

class _HarnessReplayDisconnected extends OxHarnessException {
  const _HarnessReplayDisconnected(super.message);
}

class _HarnessReplayRouteUnavailable extends _HarnessReplayDisconnected {
  const _HarnessReplayRouteUnavailable(super.message);
}

enum _StopRouteResult {
  accepted,
  alreadyFinished,
  interrupted,
  rejected,
  unavailable,
}

/// 单轮发送与续收的连接选择。本机游标和提交编号归属原连接。
class _TerminalReplayRouting {
  _TerminalReplayRouting(this.source, {
    required this.verifyOwner,
    required this.checkSaved,
    required this.verifyPrimary,
    required this.verifyBackup,
  });

  final OxHarnessConnectionConfig source;
  final void Function() verifyOwner;
  final Future<void> Function() checkSaved;
  final Future<void> Function(OxHarnessCall) verifyPrimary;
  final Future<_VerifiedTerminalRoute> Function(OxHarnessCall) verifyBackup;
  bool _tryBackup = false;
  OxHarnessConnectionConfig? active, lastActive;

  void pause() => active = null;

  void connected(OxHarnessConnectionConfig route) {
    active = lastActive = route;
    _tryBackup = !identical(route, source);
  }

  void retryOtherRoute() => _tryBackup = !_tryBackup;

  Future<void> checkSavedRoute(OxHarnessConnectionConfig route) async {
    if (!identical(route, source)) await checkSaved();
  }

  Future<OxHarnessConnectionConfig> verifyRoute(
    OxHarnessCall check,
    Duration timeout, {
    required bool backup,
  }) {
    Future<OxHarnessConnectionConfig> verify() async {
      if (backup) return (await verifyBackup(check)).config;
      await verifyPrimary(check);
      return source;
    }

    return verify().timeout(timeout, onTimeout: () {
      check.cancel();
      throw TimeoutException('核验电脑连接超时。');
    });
  }

  Future<OxHarnessConnectionConfig> verifyForReplay(OxHarnessCall call, Duration timeout) async {
    verifyOwner();
    final check = OxHarnessCall();
    final hook = call.attachCancelHook(check.cancel);
    try {
      final route = await verifyRoute(check, timeout, backup: _tryBackup);
      verifyOwner();
      return route;
    } finally {
      call.detachCancelHook(hook);
    }
  }
}
