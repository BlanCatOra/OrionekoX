part of 'chat_runtime_state.dart';

/// 分享只使用 Host 已确认且仍归属本机 Agent 的轮次。观看码仅保存在此次进程中。
extension OxChatTurnWatch on OxChatRuntimeController {
  bool _ownsWatchReply(OxHarnessReplay replay) {
    if (_disposed || !_matchesReplayOwner(replay)) return false;
    return messagesOf(replay.owner).any(
      (row) =>
          !row.isUser &&
          row.id == replay.reply &&
          row.turnId == replay.user &&
          row.remoteOrigin.isNotEmpty &&
          row.backend != 'fake' &&
          row._activitySource == null &&
          !row.fromTranscript,
    );
  }

  OxHarnessReplay? _liveWatch(String session, String reply) {
    final replay = _harnessReplay;
    return replay != null &&
            replay.owner == session &&
            replay.reply == reply &&
            _ownsWatchReply(replay)
        ? replay
        : null;
  }

  void _pruneWatchCodes() {
    final now = DateTime.now();
    _watchCodes.removeWhere(
      (_, value) =>
          !now.isBefore(value.code.expiresAt) || !_ownsWatchReply(value.replay),
    );
  }

  Iterable<(String, String)> get issuedWatchReplies {
    _pruneWatchCodes();
    return _watchCodes.keys.toList();
  }

  String? get currentWatchReply {
    final replay = _harnessReplay;
    if (replay != null &&
        replay.owner == activeSessionId &&
        _ownsWatchReply(replay)) {
      return replay.reply;
    }
    return null;
  }

  OxWatchCode? issuedWatchCode(String session, String reply) {
    _pruneWatchCodes();
    return _watchCodes[(session, reply)]?.code;
  }

  bool canIssueWatch(String session, String reply) =>
      _liveWatch(session, reply) != null;
  bool hasWatchRequest(String session, String reply) =>
      _watchRequests.contains((session, reply));

  Future<void> issueWatchCode(String session, String reply) async {
    final replay = _liveWatch(session, reply);
    if (replay == null) throw const OxWatchException('本轮已结束或连接已变更。');
    final key = (session, reply);
    if (!_watchRequests.add(key)) return;
    _notifySafely();
    try {
      final agent = _appProviders!.activeAgentById(replay.agent)!;
      final code = await _harnessService.issueWatch(
        _appProviders.resolveHarnessConfig(agent),
        replay,
      );
      if (!_ownsWatchReply(replay)) {
        throw const OxWatchException('本轮的归属或连接已变更。');
      }
      _pruneWatchCodes();
      _watchCodes[key] = (replay: replay, code: code);
    } finally {
      _watchRequests.remove(key);
      _notifySafely();
    }
  }

  Future<void> revokeWatchCode(String session, String reply) async {
    final key = (session, reply);
    _pruneWatchCodes();
    final replay = _watchCodes[key]?.replay ?? _liveWatch(session, reply);
    if (replay == null) throw const OxWatchException('本轮已结束或连接已变更。');
    if (!_watchRequests.add(key)) return;
    _notifySafely();
    try {
      final agent = _appProviders!.activeAgentById(replay.agent)!;
      await _harnessService.revokeWatch(
        _appProviders.resolveHarnessConfig(agent),
        replay,
      );
      _watchCodes.remove(key);
    } on OxWatchException catch (error) {
      if (error.expired) _watchCodes.remove(key);
      rethrow;
    } finally {
      _watchRequests.remove(key);
      _notifySafely();
    }
  }
}
