import 'dart:convert';

import 'package:orionekox/core/services/agents/ox_prompt_profile_receipt.dart';
import 'package:orionekox/core/services/memory/ox_harness_memory.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_receipt.dart';

import 'harness_digest.dart';

class OxHarnessBackendIssue {
  const OxHarnessBackendIssue({
    required this.backend,
    required this.state,
    this.version = '',
    this.minimumVersion = '',
    this.reason = '',
    this.exitCode,
    this.signal,
  });

  final String backend, state, version, minimumVersion, reason;
  final int? exitCode, signal;
}

String oxHarnessStartupFailureDetail(String reason, {int? exitCode, int? signal}) =>
    switch (reason) {
      'timeout' => '版本检查超时，请在主机终端确认 CLI 能正常启动。',
      'not_executable' => '当前文件无法执行，请检查执行权限。',
      'shell_launcher' => '仅找到 Windows 启动脚本（.cmd、.bat 或 .ps1）。'
          '请在主机修复 CLI 安装，补全程序文件后重试。',
      'cannot_start' => '无法启动，请检查安装包架构及所需的解释器或运行库。',
      'signal' when signal != null => '启动时被信号 $signal 终止，请在主机终端检查安装。',
      'exit' when exitCode != null => '启动时退出（退出码 $exitCode），请在主机终端检查安装。',
      _ => '启动失败，请在主机终端检查安装。',
    };

class OxHarnessBackendDiscovery {
  const OxHarnessBackendDiscovery({
    required this.backends,
    this.diagnostics = const [],
  });

  final List<String> backends;
  final List<OxHarnessBackendIssue> diagnostics;
}

/// Harness 桥接调用失败时抛出的异常。
///
/// 消息直接面向使用者：说明发生了什么、当前保留了什么、下一步可以做什么。
class OxHarnessException implements Exception {
  const OxHarnessException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 请求被本地取消。取消不是失败，调用方不应把它当成错误事件上报。
class OxHarnessCancelledException extends OxHarnessException {
  OxHarnessCancelledException() : super('Harness 请求已取消');
}

/// 主机已受理轮次，但没有保存完成事件。
class OxHarnessTurnInterruptedException extends OxHarnessException {
  const OxHarnessTurnInterruptedException()
    : super('主机未保存原回复的完成事件。已接收的内容已保留。');
}

/// Harness 连接的实际能力状态。
///
/// 与「后端理论上支持什么」的静态声明分开记录：这里只认本次握手真实返回的
/// 字段，握手没说的能力一律按不支持处理。
enum OxHarnessCapabilityState {
  /// 没填桥接地址。
  unconfigured,

  /// 填了地址但还没探测。
  unprobed,

  /// Host 发现了 CLI，启动结果仍待确认。
  discovered,

  /// 探测成功。
  ready,

  /// 探测失败。
  failed,
}

enum OxHarnessAuthentication {
  unknown('主机 CLI 登录状态未知'),
  signedIn('主机 CLI 账号已登录'),
  signedOut('主机 CLI 账号未登录'),
  apiKey('主机 CLI 使用 API key'),
  token('主机 CLI 使用访问令牌'),
  external('主机 CLI 使用外部认证');

  const OxHarnessAuthentication(this.label);
  final String label;

  static OxHarnessAuthentication fromReport(Object? value) => switch (value) {
    'signed_in' => signedIn,
    'signed_out' => signedOut,
    'api_key' => apiKey,
    'token' => token,
    'external' => external,
    _ => unknown,
  };
}

/// 一次探测谈成的能力。
class OxHarnessCapability {
  const OxHarnessCapability({
    required this.harness,
    required this.state,
    this.protocolVersion = '',
    this.compact = 'none',
    this.resume = false,
    this.nonTextEvents = false,
    this.memoryContext = false,
    this.hostPlatform = '',
    this.interactivePermissions = false,
    this.authentication = OxHarnessAuthentication.unknown,
    this.discoveryNote = '',
    this.error = '',
  });

  /// 没配置。
  factory OxHarnessCapability.unconfigured(String harness) =>
      OxHarnessCapability(
        harness: harness,
        state: OxHarnessCapabilityState.unconfigured,
      );

  /// 配置了但没探测。
  factory OxHarnessCapability.unprobed(String harness) => OxHarnessCapability(
        harness: harness,
        state: OxHarnessCapabilityState.unprobed,
      );

  /// 探测失败。
  factory OxHarnessCapability.failed(String harness, String error) =>
      OxHarnessCapability(
        harness: harness,
        state: OxHarnessCapabilityState.failed,
        error: error,
      );

  /// 探测成功：能力只从握手结果取，缺省按不支持。
  factory OxHarnessCapability.ready(
    String harness,
    Map<String, dynamic>? handshake, {
    bool memoryContext = false,
    bool sessionApprovals = false,
    String hostPlatform = '',
  }) {
    var protocolVersion = '';
    var compact = 'none';
    var resume = false;
    var nonTextEvents = false;
    var interactivePermissions = sessionApprovals;
    if (handshake != null) {
      final version = handshake['protocolVersion'];
      if (version is String) protocolVersion = version;
      final caps = handshake['capabilities'];
      final advertisedCompact = caps is Map ? caps['compact'] : null;
      if ((advertisedCompact ?? handshake['supportsCompact'] ??
          handshake['compact']) == true) {
        compact = 'harness';
      }
      if (caps is Map) {
        resume = caps['resume'] == true;
        nonTextEvents = caps['nonTextEvents'] == true;
        interactivePermissions = sessionApprovals || caps['interactivePermissions'] == true;
      }
    }
    return OxHarnessCapability(
      harness: harness,
      state: OxHarnessCapabilityState.ready,
      protocolVersion: protocolVersion,
      authentication:
          const {'codex', 'claude', oxKiroHarnessBackend}.contains(harness)
          ? OxHarnessAuthentication.fromReport(handshake?['authentication'])
          : OxHarnessAuthentication.unknown,
      compact: compact,
      resume: resume,
      nonTextEvents: nonTextEvents,
      memoryContext: memoryContext,
      hostPlatform: hostPlatform,
      interactivePermissions: interactivePermissions,
    );
  }

  final String harness;
  final OxHarnessCapabilityState state;
  final OxHarnessAuthentication authentication;

  /// 探测到的协议版本；未知为空串。
  final String protocolVersion;

  /// 实际可用的 compact 通道：`harness` / `none`。
  final String compact;

  /// 实际能续轮。
  final bool resume;

  /// 实际能收非文本事件。
  final bool nonTextEvents;

  /// 连接支持有界的本地记忆上下文。
  final bool memoryContext;

  /// 主机握手报告的运行平台。
  final String hostPlatform;

  /// 当前配置请求的工具审批可由 Ox 接收。
  final bool interactivePermissions;

  /// Host 已发现 CLI，但尚未确认启动时的说明。
  final String discoveryNote;

  /// 失败原因；成功为空串。
  final String error;

  /// 能不能真的发一轮。
  bool get usable => state == OxHarnessCapabilityState.ready;

  /// 给界面和诊断用的一行摘要。
  String get summary {
    final label = oxHarnessLabel(harness);
    switch (state) {
      case OxHarnessCapabilityState.unconfigured:
        return '$label：未配置';
      case OxHarnessCapabilityState.unprobed:
        return '$label：已配置，未探测';
      case OxHarnessCapabilityState.discovered:
        return discoveryNote;
      case OxHarnessCapabilityState.failed:
        return '$label：连接失败（$error）';
      case OxHarnessCapabilityState.ready:
        final version = protocolVersion.isEmpty ? '未知' : protocolVersion;
        final features = <String>[
          '$label：就绪',
          '协议 $version',
          if (resume) '可续聊',
          if (compact == 'harness') '支持 compact',
          if (nonTextEvents) '工具事件',
          if (interactivePermissions) '可在 Ox 中审批工具',
        ];
        return features.join(' · ');
    }
  }
}

/// 后端标识到显示名的映射，与原生实现保持一致。
const Map<String, String> oxHarnessLabels = <String, String>{
  'api': 'API 直连',
  'oxlinux': 'OxLinux',
  'claude': 'Claude Code',
  'opencode': 'OpenCode',
  'agy': 'Antigravity',
  'codex': 'Codex',
  'grok': 'Grok Build',
  oxKiroHarnessBackend: 'Kiro CLI',
  'commandcode': 'CommandCode',
  'openclaw': 'OpenClaw',
  'hermes': 'Hermes',
  'codebuddy': 'CodeBuddy',
  'dsh': 'DeepSeek Harness',
  'pi': 'Pi',
  'device': '其他设备 Agent',
  'generic': '通用 Harness',
  'lan': '局域网服务',
  'fake': 'Fake (tests)',
};

const String oxContainerHarnessEndpoint = 'ox-container://local';
const String oxDesktopHarnessEndpoint = 'ox-desktop://local';
const String oxKiroHarnessBackend = 'kiro';

const oxReadOnlyNativeClis = {'grok'};

/// 可按工作目录浏览已有会话的原生 CLI。
const oxBrowsableNativeClis = <String, String>{
  'claude': 'Claude Code',
  'agy': 'AGY',
  'codex': 'Codex',
  'grok': 'Grok Build',
  'opencode': 'OpenCode',
  'pi': 'Pi',
};

/// 取后端显示名，未知标识原样返回。
String oxHarnessLabel(String? harness) {
  if (harness == null || harness.isEmpty) return 'API 直连';
  return oxHarnessLabels[harness] ?? harness;
}

/// 能走宿主桥接的后端。
///
/// `api`（OpenAI 直连）、`lan`（内网服务）、`oxlinux`（容器 shell）与
/// `device`（需传输层）各有通道，不走桥接。
const Set<String> oxHarnessBridgeBackends = <String>{
  'claude',
  'commandcode',
  'opencode',
  'agy',
  'codex',
  'grok',
  oxKiroHarnessBackend,
  'openclaw',
  'hermes',
  'codebuddy',
  'dsh',
  'pi',
  'generic',
  'fake',
};

/// 支持从 CLI 查询模型目录的后端。
const oxHarnessCatalogBackends = {'agy', 'claude', 'codex', 'grok', 'opencode', 'pi'};

/// 会在聊天请求中接收工具审批的后端。
const oxHarnessPermissionBackends = {'agy', 'codex', 'dsh', 'grok', 'hermes', 'opencode'};

/// CLI 的交互登录参数，用于终端入口和连接状态提示。
const oxHarnessLoginArguments = <String, String>{
  'codex': 'login --device-auth',
  'claude': 'auth login',
  'grok': 'login --device-auth',
  'opencode': 'auth login',
  'agy': 'acp --login',
};

/// 该后端能不能走宿主桥接。
bool oxHarnessSupports(String? harness) =>
    harness != null && oxHarnessBridgeBackends.contains(harness);

/// OpenCode 使用 Ox 作为工具审批端时的会话协议值。
const oxOpenCodeApprovalMode = 'ox-approval';

const oxHarnessDefaultProviderProfile = 'official';

/// 一次 Harness 连接的配置。
///
/// 连接指纹包含后端、地址、令牌、工作目录、模型、agent 名与非默认 Provider 配置。
/// 其中任一项改变都视为新连接，旧会话游标不再复用。
class OxHarnessConnectionConfig {
  const OxHarnessConnectionConfig({
    required this.harness,
    required this.endpoint,
    this.token = '',
    this.authType = 'bearer',
    this.headerName = '',
    this.customHeaders = const <String, String>{},
    this.keyPool = const <String>[],
    this.cwd = '',
    this.model = '',
    this.agent = '',
    this.providerProfile = '',
    this.compactCommand = '',
    this.openCodeApprovalOwner = '',
  });

  final String harness;

  /// 用户填写的桥接地址，可省略协议头。
  final String endpoint;

  /// bearer / header 使用的令牌。
  final String token;

  /// bearer / header / custom / none。
  final String authType;

  /// header 鉴权使用的请求头名。
  final String headerName;

  /// custom 鉴权直接展开的请求头。
  final Map<String, String> customHeaders;

  /// 多 key 池，非空时按顺序轮换。
  final List<String> keyPool;

  /// 桥接侧工作目录。
  final String cwd;

  /// 桥接侧模型名。
  final String model;

  /// 桥接侧 agent 名。
  final String agent;

  /// 桌面 Host 启动 CLI 时使用的 Provider 配置。
  final String providerProfile;

  String? get nonDefaultProviderProfile => switch (providerProfile) {
    '' || oxHarnessDefaultProviderProfile => null,
    _ => providerProfile,
  };

  /// 用户配置的 compact 命令模板。
  ///
  /// 只在「未配置桥接地址」时生效：已配置地址时走桥接的 `/compact` 端点，
  /// 与原生 `OxHarnessAdapter.requestCompact` 一致。模板里的 `{session}`
  /// 与 `{cwd}` 会被替换。
  final String compactCommand;

  /// 选择本机 OpenCode 工具审批的 Agent 标识。
  final String openCodeApprovalOwner;

  bool get requestsOpenCodeApproval =>
      usesManagedHost && harness == 'opencode' && openCodeApprovalOwner.isNotEmpty;

  /// 是否已经填写桥接地址。
  bool get isConfigured => endpoint.trim().isNotEmpty;

  bool get usesContainer => endpoint == oxContainerHarnessEndpoint;
  bool get usesDesktop => endpoint == oxDesktopHarnessEndpoint;
  bool get usesManagedHost => usesContainer || usesDesktop;

  /// 复制并替换指定字段。
  OxHarnessConnectionConfig copyWith({
    String? harness,
    String? endpoint,
    String? token,
    String? authType,
    String? headerName,
    Map<String, String>? customHeaders,
    List<String>? keyPool,
    String? cwd,
    String? model,
    String? agent,
    String? providerProfile,
    String? compactCommand,
    String? openCodeApprovalOwner,
  }) {
    return OxHarnessConnectionConfig(
      harness: harness ?? this.harness,
      endpoint: endpoint ?? this.endpoint,
      token: token ?? this.token,
      authType: authType ?? this.authType,
      headerName: headerName ?? this.headerName,
      customHeaders: customHeaders ?? this.customHeaders,
      keyPool: keyPool ?? this.keyPool,
      cwd: cwd ?? this.cwd,
      model: model ?? this.model,
      agent: agent ?? this.agent,
      providerProfile: providerProfile ?? this.providerProfile,
      compactCommand: compactCommand ?? this.compactCommand,
      openCodeApprovalOwner: openCodeApprovalOwner ?? this.openCodeApprovalOwner,
    );
  }

  /// 补齐协议头并去掉尾部斜杠后的请求前缀。
  String get normalizedEndpoint {
    var base = endpoint.trim();
    if (!base.startsWith('http://') && !base.startsWith('https://')) {
      base = 'http://$base';
    }
    while (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    return base;
  }

  /// 连接指纹使用的地址形式：只去尾部斜杠，不补协议头。
  String get bindingEndpoint {
    var base = endpoint.trim();
    while (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    return base;
  }

  /// 连接指纹。同一指纹共享同一份会话记录。
  String get binding => OxHarnessDigest.sha256Hex(
        <String>[
          harness, bindingEndpoint, token, cwd, model, agent,
          if (requestsOpenCodeApproval) ...[oxOpenCodeApprovalMode, openCodeApprovalOwner],
          if (nonDefaultProviderProfile case final profile?) ...[
            'provider_profile',
            profile,
          ],
        ].join('\u0000'),
      );

  /// 记忆授权同时约束请求的鉴权配置。
  String get memoryBinding => OxHarnessDigest.sha256Hex(
    jsonEncode([
      binding,
      authType,
      headerName,
      for (final key in customHeaders.keys.toList()..sort())
        [key, customHeaders[key]],
      keyPool,
    ]),
  );

  String? get pairedDeviceToken =>
      !usesManagedHost &&
          authType == 'bearer' &&
          keyPool.isEmpty &&
          customHeaders.isEmpty &&
          token.length == 48 &&
          RegExp(r'^oxdt_[A-Za-z0-9_-]{43}$').hasMatch(token)
      ? token
      : null;

  /// 是否配置了 compact 模板。
  bool get hasCompactCommand => compactCommand.trim().isNotEmpty;

  /// 把 compact 模板里的占位符替换成实际值。
  ///
  /// 与原生 `OxHarnessAdapter.requestCompact` 一致：
  /// - `{session}` 换成当前桥接会话 id，按 shell 单引号规则转义；
  /// - `{cwd}` 固定换成 `.`（原生就是这么写的，不是换成配置里的 cwd）。
  ///
  /// 模板为空时返回空串，由调用方决定报什么错。
  String resolveCompactCommand({String session = ''}) {
    final template = compactCommand.trim();
    if (template.isEmpty) return '';
    return template
        .replaceAll('{session}', _shellQuote(session))
        .replaceAll('{cwd}', '.');
  }

  /// shell 单引号转义。
  ///
  /// 空串返回 `''`；含单引号时按 `'\''` 拼接，与原生 `shellQuote` 一致。
  static String _shellQuote(String value) {
    if (value.isEmpty) return "''";
    return "'${value.replaceAll("'", "'\\''")}'";
  }

  /// 本次请求要带的鉴权头。
  ///
  /// [rotationIndex] 用于多 key 轮换；没有 key 池时忽略。
  Map<String, String> authHeaders({int rotationIndex = 0}) {
    final type = authType.trim().toLowerCase();
    if (type == 'none') return const <String, String>{};
    final effective = _effectiveToken(rotationIndex);
    switch (type) {
      case 'header':
        if (effective.isEmpty) return const <String, String>{};
        final name = headerName.trim().isEmpty ? 'X-API-Key' : headerName.trim();
        return <String, String>{name: effective};
      case 'custom':
        return Map<String, String>.unmodifiable(customHeaders);
      case 'bearer':
      default:
        if (effective.isEmpty) return const <String, String>{};
        return <String, String>{'Authorization': 'Bearer $effective'};
    }
  }

  String _effectiveToken(int rotationIndex) {
    if (keyPool.isNotEmpty) {
      final index = rotationIndex % keyPool.length;
      return keyPool[index].trim();
    }
    return token.trim();
  }
}

/// 一条待发送的历史行。
class OxHarnessHistoryRow {
  const OxHarnessHistoryRow({
    required this.id,
    required this.role,
    required this.content,
    this.turn = '',
    this.continuationBridge = '',
    this.continuationDigest = '',
    this.finalRow = false,
  });

  /// 持久消息标识，跨重启稳定。
  final String id;

  /// user / assistant / tool / system。
  final String role;

  final String content;

  /// 从已绑定电脑会话导入时的桥接标识和原文摘要。
  final String continuationBridge, continuationDigest;

  /// 该行所属轮次标识。
  final String turn;

  /// 是否为完整回复（不是工具调用中间态）。
  final bool finalRow;

  /// 该行的内容摘要，用于判断历史是否被改写。
  String get digest => OxHarnessDigest.sha256Hex('$role\u0000$content');
}

/// 一条原始 Harness 事件。
///
/// [raw] 原样保留服务端字段与标识，持久化与回放都以此为准。
class OxHarnessEvent {
  const OxHarnessEvent(this.raw);

  final Map<String, dynamic> raw;

  String get type => _string('type');

  String? get sessionId {
    final value = raw['session_id'];
    return value is String ? value : null;
  }

  String get nativeSession => _string('native_session');

  String get text => _string('text');

  String get name => _string('name');

  String get arguments => _string('arguments');

  String get content => _string('content');

  bool get isError => raw['is_error'] == true;

  String get state => _string('state');

  String get message => _string('message');

  String get url => _string('url');

  String get kind => _string('kind');

  OxHarnessTurnMetrics? get turnMetrics {
    final metrics = raw['turn_metrics'];
    if (metrics is! Map) return null;
    int? count(String key) {
      final value = metrics[key];
      return value is int && value >= 0 ? value : null;
    }
    final input = count('input_tokens');
    final output = count('output_tokens');
    final elapsed = count('elapsed_ms');
    if (input == null && output == null && elapsed == null) return null;
    return (inputTokens: input, outputTokens: output, elapsedMs: elapsed);
  }

  Map<String, dynamic>? get context {
    final value = raw['context'];
    return value is Map ? Map<String, dynamic>.from(value) : null;
  }

  /// done 是结束边界：收到即完成本轮，不等待连接关闭。
  bool get isDone => type == 'done';

  /// error 事件结束本轮并上报失败。
  bool get isFailure => type == 'error';

  /// 需要保留原始事件并投影到工具与执行输出的类型。
  bool get isToolLike =>
      type == 'tool_call' ||
      type == 'tool_result' ||
      type == 'command_output' ||
      type == 'attachment';

  String _string(String key) {
    final value = raw[key];
    return value is String ? value : '';
  }
}

/// 健康探测结果。
class OxHarnessHealthResult {
  const OxHarnessHealthResult({
    required this.ok,
    required this.message,
    required this.capability,
  });

  final bool ok;
  final String message;
  final OxHarnessCapability capability;
}

/// 桥接会话。
final _hostPublicKey = RegExp(r'^[89a-f][0-9a-f]{510}[13579bdf]$');

bool isOxHarnessHostPublicKey(String key) =>
    key.length == 512 && _hostPublicKey.hasMatch(key);

class OxHarnessSessionInfo {
  const OxHarnessSessionInfo({
    required this.sessionId,
    this.nativeSession = '',
    this.harness = '',
    this.cwd = '',
    this.model = '',
    this.agent = '',
    this.turnCount = 0,
    this.terminalSync,
    this.nativeAdopted = false,
    this.transport = '',
    this.interactivePermissions,
    this.terminalSettings,
    this.continuityKey = '',
  });

  /// 桥接侧会话标识，形如 `oxs_<16位十六进制>`。
  final String sessionId;

  /// 后端原生会话标识，用于续轮。
  final String nativeSession;

  final String harness;
  final String cwd;
  final String model;
  final String agent;
  final int turnCount;
  final bool? terminalSync;
  final bool nativeAdopted;
  final String transport;
  final bool? interactivePermissions;
  final Map<String, dynamic>? terminalSettings;
  final String continuityKey;

  factory OxHarnessSessionInfo.fromJson(Map<String, dynamic> json) {
    return OxHarnessSessionInfo(
      sessionId: (json['session_id'] as String?)?.trim() ?? '',
      nativeSession: (json['native_session'] as String?) ?? '',
      harness: (json['harness'] as String?) ?? '',
      cwd: (json['cwd'] as String?) ?? '',
      model: (json['model'] as String?) ?? '',
      agent: (json['agent'] as String?) ?? '',
      turnCount: (json['turn_count'] as num?)?.toInt() ?? 0,
      nativeAdopted: json['native_adopted'] == true,
      transport: json['transport'] is String ? json['transport'] : '',
      interactivePermissions: json['interactivePermissions'] is bool ? json['interactivePermissions'] : null,
      terminalSync: json['terminal_sync'] is bool ? json['terminal_sync'] as bool : null,
      terminalSettings: json['terminal_settings'] is Map
          ? Map<String, dynamic>.from(json['terminal_settings'] as Map)
          : null,
      continuityKey: switch (json['continuity_public_key']) {
        final String key when isOxHarnessHostPublicKey(key) => key,
        _ => '',
      },
    );
  }
}

/// 上下文查询结果。
class OxHarnessContextResult {
  const OxHarnessContextResult({
    required this.ok,
    required this.message,
    this.context = const <String, dynamic>{},
  });

  final bool ok;
  final String message;
  final Map<String, dynamic> context;
}

/// 远端提交的收件记录。连接只保存鉴权配置的指纹。
class OxHarnessReplay {
  OxHarnessReplay({
    required this.owner,
    required this.agent,
    required this.user,
    required this.reply,
    required this.bridge,
    required this.attempt,
    required this.connection,
    this.turn = '',
    this.requestId,
    this.watchSourceBinding = '',
    this.seen = 0,
    int? lastSyncedAtMs,
    this.promptProfile,
    this.operitPrompt,
  }) : _lastSyncedAtMs = _validSyncTime(lastSyncedAtMs),
       assert(turn.isEmpty == (requestId != null));
  final String owner, agent, user, reply, bridge, turn, attempt, connection;
  // 等待 Host 确认期间使用提交编号查询。同一记录只保存一种标识。
  final String? requestId;
  // 本机观看只在当前进程内核对 Agent 配置与实际 Host 两份连接指纹。
  final String watchSourceBinding;
  final OxPromptProfileReceipt? promptProfile;
  final OxOperitPromptReceipt? operitPrompt;
  int seen;
  int? _lastSyncedAtMs;

  static const _maxDateTimeMs = 8640000000000000;

  /// 最近一次与 Host 确认同步的时间，Unix 毫秒。
  int? get lastSyncedAtMs => _lastSyncedAtMs;

  void noteSync(DateTime at) {
    final time = at.millisecondsSinceEpoch;
    if (time > (_lastSyncedAtMs ?? 0)) _lastSyncedAtMs = time;
  }

  static int? _validSyncTime(int? time) =>
      time != null && time > 0 && time <= _maxDateTimeMs ? time : null;

  /// 保留远端轮次、本机位置和同步时间，更新已核验的连接指纹。
  OxHarnessReplay rebind(String connection) => OxHarnessReplay(
    owner: owner,
    agent: agent,
    user: user,
    reply: reply,
    bridge: bridge,
    turn: turn,
    requestId: requestId,
    attempt: attempt,
    connection: connection,
    seen: seen,
    lastSyncedAtMs: lastSyncedAtMs,
    promptProfile: promptProfile,
    operitPrompt: operitPrompt,
  );

  Map<String, dynamic> toJson() => {
    'owner': owner,
    'agent': agent,
    'user': user,
    'reply': reply,
    'bridge': bridge,
    if (turn.isNotEmpty) 'turn': turn,
    'request_id': ?requestId,
    'attempt': attempt,
    'connection': connection,
    'seen': seen,
    'last_synced_at_ms': ?lastSyncedAtMs,
    if (promptProfile case final profile? when profile.hostContext)
      'prompt_profile': profile.toJson(),
    if (operitPrompt case final receipt?)
      'operit_prompt': receipt.toJson(),
  };

  static OxHarnessReplay? fromJson(Object? raw) {
    if (raw is! Map) return null;
    for (final field in [
      'owner',
      'agent',
      'user',
      'reply',
      'bridge',
      'attempt',
      'connection',
    ]) {
      if (raw[field] is! String || (raw[field] as String).isEmpty) return null;
    }
    final seen = raw['seen'];
    final turn = raw['turn'];
    final requestId = raw['request_id'];
    final id = turn ?? requestId;
    if (seen is! int ||
        seen < 0 ||
        (turn == null) == (requestId == null) ||
        (requestId != null && seen != 0) ||
        id is! String ||
        !RegExp(r'^[A-Za-z0-9_-]{1,200}$').hasMatch(raw['bridge'] as String) ||
        !RegExp(r'^[a-f0-9]{32}$').hasMatch(id) ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(raw['connection'] as String)) {
      return null;
    }
    final profile = OxPromptProfileReceipt.read(raw['prompt_profile']);
    final syncedAt = raw['last_synced_at_ms'];
    return OxHarnessReplay(
      owner: raw['owner'],
      agent: raw['agent'],
      user: raw['user'],
      reply: raw['reply'],
      bridge: raw['bridge'],
      turn: turn as String? ?? '',
      requestId: requestId as String?,
      attempt: raw['attempt'],
      connection: raw['connection'],
      seen: seen,
      lastSyncedAtMs: syncedAt is int ? syncedAt : null,
      promptProfile: profile?.hostContext == true ? profile : null,
      operitPrompt: OxOperitPromptReceipt.readHostContext(raw['operit_prompt']),
    );
  }
}

/// Host 在同一轮完成时确认的用量与执行时间。各字段可独立缺省。
typedef OxHarnessTurnMetrics = ({
  int? inputTokens,
  int? outputTokens,
  int? elapsedMs,
});

/// 单个附件的准备、传输与主机确认阶段。
enum OxHarnessAttachmentStage {
  /// 核对已有回执或准备本机副本。
  checking,

  /// 正在向连接写入附件。
  sending,

  /// 已写完附件，等待主机确认。
  awaitingReceipt,

  /// 主机已确认附件。
  ready,
}

/// 本轮中的附件名、从 1 开始的序号、附件数量和传输进度。
/// `sentBytes` 只计入本次请求写入连接的附件字节。复用主机回执时为 0。
typedef OxHarnessAttachmentProgress = ({
  String name,
  int index,
  int count,
  int sentBytes,
  int totalBytes,
  OxHarnessAttachmentStage stage,
});

/// 一轮 Harness 请求的回调。
///
/// 回调按事件到达顺序同步触发，每轮至多触发一个终态回调。
typedef OxHarnessPermissionSender = Future<void> Function({
  required String sessionId,
  required String approvalId,
  required bool allow,
});

class OxHarnessTurnCallbacks {
  const OxHarnessTurnCallbacks({
    required this.onError,
    required this.onDone,
    this.onText,
    this.onEvent,
    this.onStatus,
    this.onReconnectingChanged,
    this.onResponseOrigin,
    this.onPermissionSender,
    this.onReplayDisconnected,
    this.onReplayInterrupted,
    this.onTerminalRetry,
    this.onSubmissionChanged,
    this.onReplayConfirmed,
    this.onSequence,
    this.onHeartbeat,
    this.onAttachment,
    this.onAttachmentProgress,
    this.onContext,
    this.onTurnMetrics,
    this.onSession,
    this.onToolCall,
    this.onToolResult,
    this.prepareMemory,
    this.provideMemory,
    this.onMemoryReceipt,
    this.checkHostContext,
    this.terminalAgentId,
  });

  /// 接入的电脑会话在发送时核对当前实际归属。
  final String? Function()? terminalAgentId;

  /// 文本增量。
  final void Function(String piece)? onText;

  /// 原始事件，保留服务端标识。
  final void Function(OxHarnessEvent event)? onEvent;

  /// 工具调用投影。
  final void Function(String name, String arguments)? onToolCall;

  /// 工具结果投影。
  ///
  /// 第四个参数是可选终态：后端能区分拒绝/取消/超时时带上，
  /// 只给 isError 时由消费方按 success/isError 推导。
  final void Function(
    String name,
    String content,
    bool isError, {
    String? outcome,
  })? onToolResult;

  /// 状态变化。
  final void Function(String state, String message)? onStatus;

  /// 远端事件流断开或成功续接。
  final void Function(bool reconnecting)? onReconnectingChanged;

  /// 已接入的电脑会话收到回复流时使用的协议、主机和端口。
  final void Function(String origin, bool viaBackup)? onResponseOrigin;

  /// 审批操作使用接收本轮事件的已验证地址。
  final void Function(OxHarnessPermissionSender submit)? onPermissionSender;

  /// 传输中断后仍可用已保存的回执查询原轮次。未指定时使用 [onError]。
  /// `temporary` 表示临时网络或服务故障。
  final void Function(String message, {required bool temporary})?
  onReplayDisconnected;

  /// 主机明确返回原轮次已中断。未指定时使用 [onError]。
  final void Function(String message)? onReplayInterrupted;

  /// 原 Host 已确认本轮失败，并释放了本轮输入，可在同一会话重新发送。
  final void Function(String message)? onTerminalRetry;

  /// 发出正文前保存待确认的提交编号。无回放标识的响应传入 null。
  final void Function(
    String bridge,
    String? requestId,
    String attempt,
    String connection,
  )?
  onSubmissionChanged;

  /// 宿主已为本轮提供可重读的事件流。
  final void Function(
    String bridge,
    String turn,
    String attempt,
    String connection,
  )?
  onReplayConfirmed;

  /// 一条带序号的事件已完成投影。
  final void Function(int sequence)? onSequence;

  /// 主机已发送缓存中的全部事件并正在等待下一条。
  final void Function()? onHeartbeat;

  /// 临近发送时读取发起会话仍获准共享的记录。
  final OxHarnessMemorySnapshot Function()? provideMemory;

  /// 发出宿主系统上下文和本轮正文前核对会话及回调授权。
  final void Function()? checkHostContext;

  /// 桥接确认支持记忆后，准备当前轮次的本地语义匹配。
  final Future<void> Function(OxHarnessCall call)? prepareMemory;

  /// 完成回执保存后，在 [onDone] 前交付本轮实际共享的来源。
  final void Function(OxHarnessMemoryReceipt receipt)? onMemoryReceipt;

  /// 远端附件引用。
  final void Function(String url, String kind)? onAttachment;

  /// 发送给主机的附件进度。
  final void Function(OxHarnessAttachmentProgress)? onAttachmentProgress;

  /// done 携带的上下文。
  final void Function(Map<String, dynamic> context)? onContext;

  final void Function(OxHarnessTurnMetrics metrics)? onTurnMetrics;

  /// 原生会话标识变化。
  final void Function(String nativeSession)? onSession;

  /// 失败上报。调用方必须把它显示为失败，不能当成成功的一轮。
  final void Function(String message) onError;

  /// 本轮完成，携带最终正文与原生会话标识。
  final void Function(String text, String nativeSession) onDone;
}

/// 单轮请求的取消句柄。
///
/// 取消会立即断开本机连接，已提交的轮次另外向 Host 发送停止请求。
///
/// 一个轮次会经历多个阶段（建会话、读会话、附件回执、上传、轮次流），每个
/// 阶段各自登记自己的取消资源。登记返回令牌，释放时按令牌精确匹配：前一
/// 阶段收尾不会清掉后一阶段刚登记的 hook。
class OxHarnessCall {
  OxHarnessCall({this.onAttachmentProgress});

  /// 共享电脑对话接续时发送的附件进度。
  final void Function(OxHarnessAttachmentProgress)? onAttachmentProgress;

  bool _cancelled = false;
  bool _detached = false;
  bool get shouldStopRemote => _cancelled && !_detached;

  void detach() {
    if (_cancelled) return;
    _detached = true;
    cancel();
  }

  void Function()? _onCancel;

  Object? _hookToken;
  Future<OxHarnessStopResult>? _stopReceipt;

  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final hook = _onCancel;
    _onCancel = null;
    _hookToken = null;
    hook?.call();
  }

  void throwIfCancelled() {
    if (_cancelled) throw OxHarnessCancelledException();
  }

  void trackStopReceipt(Future<OxHarnessStopResult> receipt) {
    _stopReceipt = receipt;
  }

  /// 登记当前阶段的取消资源，返回用于精确释放的令牌。
  ///
  /// 已经取消时立即执行 hook 并抛出取消异常，调用方无需再判断。
  Object attachCancelHook(void Function() hook) {
    if (_cancelled) {
      hook();
      throw OxHarnessCancelledException();
    }
    final token = Object();
    _onCancel = hook;
    _hookToken = token;
    return token;
  }

  /// 释放自己登记的那一次。已被后续阶段替换时不做处理。
  void detachCancelHook(Object token) {
    if (!identical(_hookToken, token)) return;
    _onCancel = null;
    _hookToken = null;
  }
}

enum OxHarnessStopResult {
  notSubmitted,
  accepted,
  alreadyFinished,
  interrupted,
  unconfirmed,
}

/// 一轮请求的句柄。
class OxHarnessTurnHandle {
  OxHarnessTurnHandle(this._call, this.done, {this._resuming = false});

  final OxHarnessCall _call;
  final bool _resuming;

  /// 本轮结束（完成、失败或取消）时完成，不携带错误。
  final Future<void> done;

  bool get isCancelled => _call.isCancelled;

  void detach() => _call.detach();

  void cancel() => _call.cancel();

  /// 停止本机接收，并等待 Host 的停止回执。
  Future<OxHarnessStopResult> stopWithReceipt() async {
    cancel();
    await done;
    return await _call._stopReceipt ??
        (_resuming ? OxHarnessStopResult.unconfirmed : OxHarnessStopResult.notSubmitted);
  }
}

/// 截断长文本用于提示，保留尾部省略号。
String oxHarnessClip(String? value, int max) {
  if (value == null) return '';
  if (value.length <= max) return value;
  return '${value.substring(0, max)}…';
}
