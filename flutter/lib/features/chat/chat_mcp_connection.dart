part of 'chat_runtime_state.dart';

enum OxChatMcpConnectionStatus {
  waiting,
  connecting,
  connected,
  cancelled,
  failed,
  expired,
  revoked,
  disabled,
}

String _mcpProposalSummary(OxChatMcpConnectionStatus? status) =>
    switch (status) {
      OxChatMcpConnectionStatus.connected => 'MCP 已连接，已读取工具目录',
      OxChatMcpConnectionStatus.cancelled => 'MCP 连接已取消',
      OxChatMcpConnectionStatus.failed => 'MCP 连接未就绪',
      OxChatMcpConnectionStatus.expired => 'MCP 连接提议已过期',
      OxChatMcpConnectionStatus.revoked => 'MCP 授权已变更',
      OxChatMcpConnectionStatus.disabled => 'MCP 连接已停用',
      _ => '已读取 MCP 连接清单',
    };

/// 聊天记录只保留连接标识、授权摘要和处理结果。
class OxChatMcpConnection {
  const OxChatMcpConnection._({
    required this.status,
    required this.agentId,
    this.preset,
    this.connectionId,
    this._grant,
  });

  final OxChatMcpConnectionStatus status;
  final String agentId;
  final OxMcpConnectorPreset? preset;
  final String? connectionId;
  final String? _grant;

  Map<String, dynamic> toJson() => {
    'status': status.name,
    'agent': agentId,
    'preset': ?preset?.name,
    'connection_id': ?connectionId,
    'grant_digest': ?_grant,
  };

  static final _digest = RegExp(r'^[a-f0-9]{64}$');

  static OxChatMcpConnection? read(Object? raw) {
    if (raw is! Map) return null;
    final status = OxChatMcpConnectionStatus.values.asNameMap()[raw['status']];
    final preset = OxMcpConnectorPreset.values.asNameMap()[raw['preset']];
    final id = raw['connection_id'];
    final agent = raw['agent'];
    final grant = raw['grant_digest'];
    if (status == null ||
        agent is! String ||
        agent.isEmpty ||
        agent.length > 256 ||
        (id != null &&
            (id is! String || !OxMcpConnectTool.validConnectionId(id))) ||
        (status == OxChatMcpConnectionStatus.connected &&
            (id == null || grant is! String || !_digest.hasMatch(grant)))) {
      return null;
    }
    return OxChatMcpConnection._(
      status: status,
      agentId: agent,
      preset: preset,
      connectionId: id as String?,
      grant: status == OxChatMcpConnectionStatus.connected
          ? grant as String
          : null,
    );
  }
}

class OxPendingMcpConnection {
  OxPendingMcpConnection._({
    required this._owner,
    required this._reply,
    required this._entry,
    required this._checkCurrent,
    required this._recordReady,
    required this._confirmed,
    this.preset,
    this.connection,
  });

  final OxToolContext _owner;
  final OxChatMessage _reply;
  final _RoundToolCall _entry;
  final void Function() _checkCurrent;
  final void Function(_McpConnectionResult) _recordReady;
  final bool _confirmed;
  final OxMcpConnectorPreset? preset;
  final OxMcpServerConfig? connection;
  final _completion = Completer<String>();
  late final Timer _timeout;
  int? _selectionRevision;

  String get sessionId => _owner.sessionId;
  String get agentId => _owner.agentId;
  String get replyId => _reply.id;
  String get callId => _entry.trace.callId;
}

typedef _McpConnectionResult = ({
  String id,
  String grant,
  List<String> tools,
  OxToolRegistration registration,
  bool confirmed,
});

typedef OxChatMcpConnectionView = ({
  String name,
  String detail,
  String accountLabel,
  String workspaceLabel,
  OxChatMcpConnectionStatus status,
  OxPendingMcpConnection? pending,
});

typedef _ReadyMcpCatalog = ({OxMcpServerConfig config, List<String> tools});

extension OxChatMcpConnections on OxChatRuntimeController {
  OxPendingMcpConnection? get pendingMcpConnection {
    final pending = _pendingMcpConnection;
    return pending != null &&
            activeSessionId == pending.sessionId &&
            activeSession.agentId == pending.agentId
        ? pending
        : null;
  }

  Future<String> _requestMcpConnection({
    required OxMcpConnectRequest request,
    required _RoundToolCall entry,
    required OxToolContext owner,
    required OxChatMessage reply,
    required OxProviderConfig recipient,
    required String? model,
    required bool confirmed,
    required void Function() checkCurrent,
    required void Function(_McpConnectionResult) recordReady,
    required void Function(Iterable<String>) recordListed,
  }) async {
    final app = _appProviders!;
    void check() {
      checkCurrent();
      _checkUserQuestionRecipient(
        providers: app,
        owner: owner,
        recipient: recipient,
        model: model,
      );
      if (!_matchesMcpTrace(reply, entry)) {
        throw const FormatException('此 MCP 提议已过期。');
      }
    }

    check();
    final connections = app.mcpServers
        .where(
          (config) =>
              config.approved &&
              config.agentIds.contains(owner.agentId) &&
              OxMcpConnectTool.validConnectionId(config.id),
        )
        .toList(growable: false);
    if (request.action == OxMcpConnectAction.list) {
      recordListed(connections.map((config) => config.id));
      return jsonEncode({
        'status': 'listed',
        'presets': [
          for (final preset in OxMcpConnectorPreset.values)
            {'id': preset.name, 'name': preset.label},
        ],
        'connections': [
          for (final config in connections)
            {
              'id': config.id,
              'name': config.name,
              'connected': _mcpCatalogReady(app, config),
            },
        ],
      });
    }
    final connection = request.connectionId != null
        ? connections
              .where((config) => config.id == request.connectionId)
              .singleOrNull
        : request.preset == null
        ? null
        : connections
              .where((config) => config.connectorPreset == request.preset)
              .firstOrNull;
    if (request.connectionId != null && connection == null) {
      throw const OxToolExecutionError('此 Agent 没有对应的已授权 MCP 连接。');
    }
    if (_pendingMcpConnection != null || _pendingUserQuestion != null) {
      throw const OxToolExecutionError('上一项聊天请求仍在等待处理。');
    }

    final pending = OxPendingMcpConnection._(
      owner: owner,
      reply: reply,
      entry: entry,
      checkCurrent: check,
      recordReady: recordReady,
      confirmed: confirmed,
      preset: request.preset,
      connection: connection,
    );
    _pendingMcpConnection = pending;
    pending._timeout = Timer(
      const Duration(minutes: 10),
      () => _settleMcpConnection(pending, OxChatMcpConnectionStatus.expired),
    );
    _markMcpConnection(pending, OxChatMcpConnectionStatus.waiting);
    _persistSafely();
    _notifySafely();
    final output = await pending._completion.future;
    check();
    return output;
  }

  bool _matchesMcpTrace(OxChatMessage reply, _RoundToolCall entry) {
    final trace = reply.toolChain.elementAtOrNull(entry.traceIndex);
    return trace != null &&
        trace.id == entry.trace.id &&
        trace.callId == entry.trace.callId &&
        trace.toolName == OxMcpConnectTool.name &&
        trace.mcpLabel.isEmpty;
  }

  static OxMcpServerConfig? _mcpConfig(OxAppProviders? app, String? id) =>
      app?.mcpServers.where((row) => row.id == id).singleOrNull;

  static String _mcpGrant(OxMcpServerConfig config) =>
      OxHarnessDigest.sha256Hex(config.launchGrant);

  static bool _mcpCatalogReady(OxAppProviders app, OxMcpServerConfig config) {
    final catalog = app.mcpChatTools.catalog(config.id);
    return catalog != null &&
        catalog.ready &&
        catalog.config.sameGrant(config) &&
        app.mcpChatTools.blockReason?.call(config.id) == null;
  }

  static _ReadyMcpCatalog? _readyMcpCatalog(
    OxAppProviders app,
    String owner,
    String id,
    String sessionId,
  ) {
    final config = _mcpConfig(app, id);
    final agent = app.activeAgentById(owner);
    if (agent == null ||
        !agent.allowsAppToolCalls ||
        config == null ||
        !config.approved ||
        !config.agentIds.contains(owner) ||
        !_mcpCatalogReady(app, config)) {
      return null;
    }
    return (
      config: config,
      tools:
          app
              .toolsForAgent(agent, sessionId: sessionId)
              .where(
                (tool) => tool.source == OxToolSource.mcp && tool.server == id,
              )
              .map((tool) => tool.name)
              .toList()
            ..sort(),
    );
  }

  bool _checkPendingMcpConnection() {
    final pending = _pendingMcpConnection;
    if (pending == null) return false;
    try {
      pending._checkCurrent();
      if (pending._selectionRevision case final revision?
          when revision != sessionSelectionRevision || multiSelect) {
        _settleMcpConnection(pending, OxChatMcpConnectionStatus.expired);
        return false;
      }
      if (pending.connection case final original?) {
        final live = _mcpConfig(_appProviders, original.id);
        if (live != null &&
            !live.enabled &&
            live.agentIds.contains(pending.agentId)) {
          _settleMcpConnection(pending, OxChatMcpConnectionStatus.disabled);
          return false;
        }
        if (live == null ||
            !live.approved ||
            !live.agentIds.contains(pending.agentId) ||
            (pending._selectionRevision == null && !live.sameGrant(original))) {
          _settleMcpConnection(pending, OxChatMcpConnectionStatus.revoked);
          return false;
        }
      }
      return true;
    } on Exception {
      _settleMcpConnection(pending, OxChatMcpConnectionStatus.expired);
      return false;
    }
  }

  bool _ownsMcpAction(OxPendingMcpConnection request, int revision) =>
      !_disposed &&
      !multiSelect &&
      sessionSelectionRevision == revision &&
      identical(pendingMcpConnection, request) &&
      _checkPendingMcpConnection();

  /// 由聊天卡片的操作打开一次授权流程，返回前再次核对目录与调用归属。
  Future<bool> connectMcpFromChat(
    OxPendingMcpConnection request, {
    required int selectionRevision,
    required Future<OxMcpServerConfig?> Function(bool Function() stillCurrent)
    authorize,
  }) async {
    bool current() => _ownsMcpAction(request, selectionRevision);
    if (!current() || request._selectionRevision != null) return false;
    request._selectionRevision = selectionRevision;
    _markMcpConnection(request, OxChatMcpConnectionStatus.connecting);
    _persistSafely();
    _notifySafely();
    try {
      final granted = await authorize(current);
      if (!current()) {
        _settleMcpConnection(request, OxChatMcpConnectionStatus.expired);
        return false;
      }
      if (granted == null) {
        _settleMcpConnection(request, OxChatMcpConnectionStatus.cancelled);
        return true;
      }
      final expected = request.connection;
      final app = _appProviders!;
      final ready =
          OxMcpConnectTool.validConnectionId(granted.id) &&
              (expected == null || granted.id == expected.id) &&
              (request.preset == null ||
                  granted.connectorPreset == request.preset)
          ? _readyMcpCatalog(app, request.agentId, granted.id, request.sessionId)
          : null;
      if (ready == null || !ready.config.sameGrant(granted)) {
        _settleMcpConnection(request, OxChatMcpConnectionStatus.failed);
        return false;
      }
      _settleMcpConnection(
        request,
        OxChatMcpConnectionStatus.connected,
        ready: ready,
      );
      return true;
    } catch (_) {
      if (current()) {
        _settleMcpConnection(request, OxChatMcpConnectionStatus.failed);
      }
      return false;
    }
  }

  bool cancelMcpFromChat(
    OxPendingMcpConnection request, {
    required int selectionRevision,
  }) {
    if (!_ownsMcpAction(request, selectionRevision)) return false;
    _settleMcpConnection(request, OxChatMcpConnectionStatus.cancelled);
    return true;
  }

  void _clearMcpConnection({OxChatMessage? onlyReply}) {
    final pending = _pendingMcpConnection;
    if (pending != null &&
        (onlyReply == null || identical(pending._reply, onlyReply))) {
      _settleMcpConnection(
        pending,
        OxChatMcpConnectionStatus.cancelled,
        publish: false,
      );
    }
  }

  void _markMcpConnection(
    OxPendingMcpConnection request,
    OxChatMcpConnectionStatus status, {
    OxMcpServerConfig? verified,
  }) {
    final reply = request._reply;
    if (!_matchesMcpTrace(reply, request._entry)) return;
    final index = request._entry.traceIndex;
    reply.toolChain[index] = reply.toolChain[index].copyWith(
      mcpConnection: OxChatMcpConnection._(
        status: status,
        agentId: request.agentId,
        preset: request.preset,
        connectionId: verified?.id ?? request.connection?.id,
        grant: verified == null ? null : _mcpGrant(verified),
      ),
    );
  }

  void _settleMcpConnection(
    OxPendingMcpConnection request,
    OxChatMcpConnectionStatus status, {
    _ReadyMcpCatalog? ready,
    bool publish = true,
  }) {
    if (!identical(_pendingMcpConnection, request)) return;
    _pendingMcpConnection = null;
    request._timeout.cancel();
    _markMcpConnection(request, status, verified: ready?.config);
    if (ready != null) {
      request._recordReady((
        id: ready.config.id,
        grant: _mcpGrant(ready.config),
        tools: ready.tools,
        registration: request._entry.registration!,
        confirmed: request._confirmed,
      ));
    }
    request._completion.complete(
      jsonEncode({
        'status': status.name,
        'preset_id': ?request.preset?.name,
        'connection_id': ?ready?.config.id,
        if (ready != null) 'tool_count': ready.tools.length,
        if (ready != null)
          'tools_available': ready.tools.take(40).toList(growable: false),
      }),
    );
    if (publish) {
      _persistSafely();
      _notifySafely();
    }
  }

  void _checkMcpConnectionResults({
    required OxAppProviders providers,
    required OxToolContext owner,
    required _SseConversation conversation,
    required String? model,
  }) {
    _checkUserQuestionRecipient(
      providers: providers,
      owner: owner,
      recipient: conversation.imageRecipient!,
      model: model,
    );
    for (final id in conversation.mcpListedConnections) {
      final config = _mcpConfig(providers, id);
      if (config == null ||
          !config.approved ||
          !config.agentIds.contains(owner.agentId)) {
        throw const FormatException('MCP 连接清单已变更，请重新查询。');
      }
    }
    final registry = providers.toolRegistry;
    for (final result in conversation.mcpConnectionResults) {
      final name = result.registration.name;
      final catalog = _readyMcpCatalog(providers, owner.agentId, result.id, owner.sessionId);
      if (registry.byName(name)?.registration != result.registration ||
          registry.denyReason(name) != null ||
          providers.toolExecutor.agentDenyReason?.call(name, owner) != null ||
          (!result.confirmed && providers.toolNeedsConfirmation(owner.agentId, name, sessionId: owner.sessionId)) ||
          catalog == null ||
          _mcpGrant(catalog.config) != result.grant ||
          !listEquals(catalog.tools, result.tools)) {
        throw const FormatException('MCP 连接或工具授权已变更，请重新连接。');
      }
    }
  }

  OxChatMcpConnectionView? mcpConnectionViewFor(
    OxChatMessage reply,
    OxToolCallTrace trace,
  ) {
    final saved = trace.mcpConnection;
    if (saved == null) return null;
    final pending = pendingMcpConnection;
    final isThisRequest =
        pending != null &&
        identical(pending._reply, reply) &&
        pending._entry.trace.id == trace.id &&
        pending.callId == trace.callId;
    final app = _appProviders;
    final owns =
        activeSession.agentId == saved.agentId &&
        _sessionMessages[activeSessionId]?.contains(reply) == true &&
        app?.activeAgentById(saved.agentId) != null;
    final config = owns ? _mcpConfig(app, saved.connectionId) : null;
    final withinScope = config?.agentIds.contains(saved.agentId) == true;
    final name =
        saved.preset?.label ?? (withinScope ? config!.name : '连接 MCP 服务');
    var status = saved.status;
    if (status == OxChatMcpConnectionStatus.connected) {
      status = switch ((config, withinScope)) {
        (null, _) || (_, false) => OxChatMcpConnectionStatus.revoked,
        (final config?, true) when !config.enabled =>
          OxChatMcpConnectionStatus.disabled,
        (final config?, true)
            when !config.approved || _mcpGrant(config) != saved._grant =>
          OxChatMcpConnectionStatus.revoked,
        (final config?, true) when app?.mcpOAuthFailure(config.id)?.reauthorize == true =>
          OxChatMcpConnectionStatus.expired,
        (final config?, true) when !_mcpCatalogReady(app!, config) =>
          app.mcpChatTools.catalog(config.id)?.error != null
              ? OxChatMcpConnectionStatus.failed
              : OxChatMcpConnectionStatus.expired,
        _ => OxChatMcpConnectionStatus.connected,
      };
    } else if (!isThisRequest &&
        (status == OxChatMcpConnectionStatus.waiting ||
            status == OxChatMcpConnectionStatus.connecting)) {
      status = OxChatMcpConnectionStatus.expired;
    }
    final count = config == null
        ? null
        : app?.mcpChatTools.catalog(config.id)?.tools.length;
    final oauth = status == OxChatMcpConnectionStatus.connected ? config?.oauth : null;
    final detail = switch ((status, count)) {
      (OxChatMcpConnectionStatus.connected, final tools?) => '$tools 项工具',
      (OxChatMcpConnectionStatus.failed, _) => '未能读取可用工具目录。',
      (OxChatMcpConnectionStatus.expired, _)
          when saved.status == OxChatMcpConnectionStatus.connected =>
        '本轮曾读取工具目录，当前连接尚未就绪。',
      _ => '',
    };
    return (
      name: name,
      detail: detail,
      accountLabel: oauth?.accountLabel ?? '',
      workspaceLabel: oauth?.workspaceLabel ?? '',
      status: status,
      pending: isThisRequest ? pending : null,
    );
  }
}
