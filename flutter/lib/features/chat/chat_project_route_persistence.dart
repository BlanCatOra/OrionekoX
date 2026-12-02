part of 'chat_runtime_state.dart';

extension _DesktopProjectRoutePersistence on OxChatRuntimeController {
  static const _snapshotVersion = 1;

  // 旧版重建会话行时保留顶层状态。
  Map<String, dynamic>? _projectRouteSnapshots(Map<String, dynamic> messages) {
    final entries = <String, dynamic>{};
    for (final session in sessions) {
      final route = session._projectBinding;
      if (session.usesDesktopSettings ||
          session._protectsNamedDesktopHistory ||
          (route == null && !session._initialProjectRoutePending)) {
        continue;
      }
      final base = _projectRouteBaseBinding(session.agentId);
      if (base == null) continue;
      entries[session.id] = {
        'agent': session.agentId,
        'agentBinding': base,
        'historyDigest': _projectRouteHistory(session, messages[session.id]),
        if (route != null) 'route': route.toJson() else 'initial': true,
      };
    }
    if (entries.isEmpty) return null;
    _hasProjectRouteSnapshots = true;
    return {'version': _snapshotVersion, 'sessions': entries};
  }

  ({List<OxChatSessionMeta> sessions, bool rewriteRoutes})
  _readSessionsWithProjectRoutes(
    List<dynamic> raw,
    Map<String, dynamic> state,
  ) {
    final rows = raw.whereType<Map<String, dynamic>>().toList();
    final restored = rows.map(OxChatSessionMeta.fromJson).toList();
    final snapshots = state[OxPersistenceService.desktopProjectRoutesKey];
    if (snapshots
        case {'version': _snapshotVersion, 'sessions': final Map entries}
        when _appProviders != null) {
      _hasProjectRouteSnapshots = true;
      final messages = state['chatMessages'];
      final ids = <String>{};
      final duplicates = <String>{};
      for (final session in restored) {
        if (!ids.add(session.id)) duplicates.add(session.id);
      }
      var rewrite = entries.keys.any((id) => !ids.contains(id));
      for (final (index, session) in restored.indexed) {
        final row = rows[index];
        if (!entries.containsKey(session.id) ||
            row.containsKey('desktopProjectRoute') ||
            row.containsKey('initialProjectRoutePending')) {
          continue;
        }
        // 旧版重写会话行后，恢复路由或移除已失效的兼容记录。
        rewrite = true;
        final history = messages is Map ? messages[session.id] : null;
        if (session.usesDesktopSettings ||
            duplicates.contains(session.id) ||
            row['id'] != session.id ||
            row['agentId'] != session.agentId) {
          continue;
        }
        final snapshot = entries[session.id];
        if (snapshot
            case {
              'agent': final String agent,
              'agentBinding': final String base,
              'historyDigest': final String digest,
            }
            when session.agentId == agent &&
                _projectRouteBaseBinding(agent) == base &&
                _projectRouteHistory(session, history) == digest) {
          session._projectBinding = _DesktopProjectChatBinding.read(
            snapshot['route'],
          );
          session._initialProjectRoutePending =
              session.id == 's_main' &&
              session._projectBinding == null &&
              snapshot['initial'] == true;
        }
      }
      return (sessions: restored, rewriteRoutes: rewrite);
    }
    return (sessions: restored, rewriteRoutes: false);
  }

  String? _projectRouteBaseBinding(String owner) {
    final providers = _appProviders;
    final agent = providers?.activeAgentById(owner);
    return agent == null
        ? null
        : providers!.resolveHarnessConfig(agent).binding;
  }

  // 旧版在请求 CLI 前保存轮次。轮次标识、后端与原生会话变化后，
  // 继续使用旧版写入的聊天记录和 Agent 配置。
  String _projectRouteHistory(OxChatSessionMeta session, Object? history) =>
      OxHarnessDigest.sha256Hex(
        jsonEncode([
          session.updatedAt,
          session.modelOverride,
          session.transcriptDigest,
          if (history is List)
            for (final row in history.whereType<Map>())
              if (row['inputSource'] != OxChatInputSource.followUp.name)
                [
                  row['id'],
                  row['isUser'],
                  row['turnId'],
                  row['backend'],
                  row['model'],
                  row['nativeSession'],
                  row['remoteOrigin'],
                ],
        ]),
      );
}
