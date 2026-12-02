part of 'chat_runtime_state.dart';

class _DesktopProjectChatBinding {
  const _DesktopProjectChatBinding(
    this.route, {
    required this.cwd,
    this.harnessAgent = '',
    this.approvalOwner = '',
    this.compactCommand = '',
  });

  final OxDesktopProjectRoute route;
  final String cwd, harnessAgent, approvalOwner, compactCommand;

  OxHarnessConnectionConfig get connection => OxHarnessConnectionConfig(
    harness: route.backend,
    endpoint: oxDesktopHarnessEndpoint,
    cwd: cwd,
    model: route.model,
    agent: harnessAgent,
    providerProfile: route.profile == oxHarnessDefaultProviderProfile
        ? ''
        : route.profile,
    openCodeApprovalOwner: approvalOwner,
    compactCommand: compactCommand,
  );

  Map<String, String> toJson() => {
    ...route.toJson(),
    'cwd': cwd,
    if (harnessAgent.isNotEmpty) 'harnessAgent': harnessAgent,
    if (approvalOwner.isNotEmpty) 'approvalOwner': approvalOwner,
    if (compactCommand.isNotEmpty) 'compactCommand': compactCommand,
  };

  static _DesktopProjectChatBinding? read(Object? raw) {
    final route = OxDesktopProjectRoute.read(raw);
    if (route == null || raw is! Map || raw['cwd'] is! String) return null;
    final cwd = raw['cwd'] as String;
    if (cwd.isEmpty) return null;
    return _DesktopProjectChatBinding(
      route,
      cwd: cwd,
      harnessAgent: raw['harnessAgent'] is String
          ? raw['harnessAgent'] as String
          : '',
      approvalOwner: raw['approvalOwner'] is String
          ? raw['approvalOwner'] as String
          : '',
      compactCommand: raw['compactCommand'] is String
          ? raw['compactCommand'] as String
          : '',
    );
  }
}

extension OxChatProjectRoutes on OxChatRuntimeController {
  /// GUI 创建会话时读取项目规则。续聊读取会话保存的配置。
  Future<OxChatSessionMeta?> createInteractiveSession(
    String title, {
    String? agentId,
    String? routeName,
    String? expectedProjectDirectory,
    bool Function()? stillCurrent,
  }) async {
    final providers = _appProviders;
    final owner = agentId ?? providers?.currentAgentId ?? 'ox';
    final agent = providers?.activeAgentById(owner);
    final host = providers?.desktopHarnessHost;
    final revision = sessionSelectionRevision;
    final base = agent == null ? null : providers!.resolveHarnessConfig(agent);
    _DesktopProjectChatBinding? binding;
    bool current() =>
        !_disposed &&
        identical(_appProviders, providers) &&
        sessionSelectionRevision == revision &&
        stillCurrent?.call() != false;

    if (host != null &&
        base != null &&
        base.usesDesktop &&
        oxHarnessSupports(base.harness)) {
      binding = await _readProjectBinding(
        host,
        base,
        current: current,
        routeName: routeName,
        expectedDirectory: expectedProjectDirectory,
      );
      if (!current()) return null;
      final liveAgent = providers!.activeAgentById(owner);
      if (liveAgent == null ||
          providers.resolveHarnessConfig(liveAgent).memoryBinding !=
              base.memoryBinding) {
        throw const OxHarnessException('项目连接已更改，请重新创建会话。');
      }
    } else if (routeName != null) {
      throw const OxHarnessException('请选择使用本机 Harness 的 Agent。');
    }
    if (!current()) return null;
    return _createSession(title, agentId: owner, projectBinding: binding);
  }

  /// 用会话保存的本机配置继续对应的 Harness 对话。
  OxHarnessConnectionConfig? harnessConfigForSession(
    OxChatSessionMeta session,
  ) {
    final providers = _appProviders;
    final agent = providers?.activeAgentById(session.agentId);
    if (providers == null || agent == null) return null;
    return session._projectBinding?.connection ??
        (providers.agentUsesHarness(agent)
            ? providers.resolveHarnessConfig(agent)
            : null);
  }

  Future<_DesktopProjectChatBinding?> _readProjectBinding(
    OxDesktopHarnessHost host,
    OxHarnessConnectionConfig base, {
    required bool Function() current,
    String? routeName,
    String? expectedDirectory,
  }) async {
    final cwd = await host.projectDirectory(base.cwd);
    if (!current()) return null;
    if (expectedDirectory != null && cwd != expectedDirectory) {
      throw const OxHarnessException('项目工作目录已更改，请重新选择路由。');
    }
    final OxDesktopProjectRoute? route;
    try {
      route = await host.resolveProjectRoute(cwd, name: routeName);
    } on OxDesktopProjectRoutesUnsupported {
      if (routeName != null) rethrow;
      return null;
    }
    if (route == null) return null;
    final sameBackend = route.backend == base.harness;
    return _DesktopProjectChatBinding(
      route,
      cwd: cwd,
      harnessAgent: sameBackend ? base.agent : '',
      approvalOwner: sameBackend ? base.openCodeApprovalOwner : '',
      compactCommand: sameBackend ? base.compactCommand : '',
    );
  }

  Future<bool> _prepareInitialProjectRoute(
    OxChatSessionMeta session,
    OxDesktopHarnessHost host,
    OxHarnessConnectionConfig base, {
    bool Function()? inputIsCurrent,
  }) async {
    final operation = Object();
    final owner = session.agentId;
    final selection = sessionSelectionRevision;
    final draft = _drafts[session.id];
    final files = List.of(
      _pendingAttachments[session.id] ?? const <OxChatAttachment>[],
    );
    bool current() =>
        !_disposed &&
        identical(_activeOperationToken, operation) &&
        selection == sessionSelectionRevision &&
        inputIsCurrent?.call() != false &&
        sessions.contains(session) &&
        session.agentId == owner &&
        _drafts[session.id] == draft &&
        listEquals(
          _pendingAttachments[session.id] ?? const <OxChatAttachment>[],
          files,
        ) &&
        messagesOf(session.id).every((row) => row.isCardGreeting);

    _activeOperationToken = operation;
    var ready = false;
    try {
      _prepareSend(operation, session.id, projectRoute: true);
      if (!current()) return false;
      final prior = await _harnessService.sessions.read(session.id, base);
      if (!current()) return false;
      final binding =
          prior.bridge.isNotEmpty ||
              prior.nativeSession.isNotEmpty ||
              prior.pending != null
          ? null
          : await _readProjectBinding(host, base, current: current);
      if (!current()) return false;
      if (harnessConfigForSession(session)?.memoryBinding !=
          base.memoryBinding) {
        throw const OxHarnessException('项目连接已更改，请核对后重试。');
      }
      session._projectBinding = binding;
      session._initialProjectRoutePending = false;
      if (!_persistSafely()) {
        session._projectBinding = null;
        session._initialProjectRoutePending = true;
        throw const OxHarnessException('无法保存项目会话配置，请检查应用存储后重试。');
      }
      ready = true;
      return true;
    } on Exception catch (error) {
      if (current()) {
        _setSessionError(
          session.id,
          error is OxHarnessException ? error.message : '无法读取项目会话，请检查本机存储后重试。',
        );
      }
      return false;
    } finally {
      _releaseOperation(operation);
      _endSendPreparation(operation);
      if (!ready) _notifySafely();
    }
  }
}
