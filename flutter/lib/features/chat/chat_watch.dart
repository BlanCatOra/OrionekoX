part of 'chat_runtime_state.dart';

/// 分享只使用 Host 已确认且仍归属本机 Agent 的轮次。观看码仅保存在此次进程中。
extension OxChatTurnWatch on OxChatRuntimeController {
  OxHarnessReplay? get _liveWatchReplay => _harnessReplay ?? _desktopWatchReplay;

  bool _ownsWatchReply(OxHarnessReplay replay) {
    if (_disposed || replay.turn.isEmpty || !_matchesReplayOwner(replay)) {
      return false;
    }
    return messagesOf(replay.owner).any(
      (row) =>
          !row.isUser &&
          row.id == replay.reply &&
          row.turnId == replay.user &&
          (row.remoteOrigin.isNotEmpty || replay.watchSourceBinding.isNotEmpty) &&
          row.backend != 'fake' &&
          row._activitySource == null &&
          !row.fromTranscript,
    );
  }

  // 轮次完成后，Host 的回放还可观看 60 秒。只保留本进程收到的完成回执。
  void _retainCompletedWatch() {
    final replay = _liveWatchReplay;
    if (replay == null || !_ownsWatchReply(replay)) return;
    final key = (replay.owner, replay.reply);
    _finishedWatches.remove(key)?.timer.cancel();
    if (_finishedWatches.length >= 24) {
      _forgetFinishedWatch(_finishedWatches.keys.first);
    }
    const window = Duration(seconds: 60);
    final until = DateTime.now().add(window);
    _finishedWatches[key] = (
      replay: replay,
      until: until,
      timer: Timer(window, () {
        _forgetFinishedWatch(key);
        _notifySafely();
      }),
    );
    final issued = _watchCodes[key];
    if (issued != null && issued.code.expiresAt.isAfter(until)) {
      _watchCodes[key] = (
        replay: replay,
        code: (code: issued.code.code, expiresAt: until),
        endpoint: issued.endpoint,
      );
    }
  }

  void _forgetFinishedWatch((String, String) key) {
    _finishedWatches.remove(key)?.timer.cancel();
    _watchCodes.remove(key);
  }

  OxHarnessReplay? _watchable(String session, String reply) {
    final live = _liveWatchReplay;
    if (live != null &&
        live.owner == session &&
        live.reply == reply &&
        _ownsWatchReply(live)) {
      return live;
    }
    final recent = _finishedWatches[(session, reply)];
    if (recent == null ||
        !DateTime.now().isBefore(recent.until) ||
        !_ownsWatchReply(recent.replay)) {
      return null;
    }
    return recent.replay;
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
    final replay = _liveWatchReplay;
    if (replay != null &&
        replay.owner == activeSessionId &&
        _ownsWatchReply(replay)) {
      return replay.reply;
    }
    return _finishedWatches.keys
        .where(
          (key) =>
              key.$1 == activeSessionId && _watchable(key.$1, key.$2) != null,
        )
        .lastOrNull
        ?.$2;
  }

  OxWatchCode? issuedWatchCode(String session, String reply) {
    _pruneWatchCodes();
    return _watchCodes[(session, reply)]?.code;
  }

  Uri? issuedWatchEndpoint(String session, String reply) =>
      _watchCodes[(session, reply)]?.endpoint;

  bool canIssueWatch(String session, String reply) =>
      _watchable(session, reply) != null;
  bool hasWatchRequest(String session, String reply) =>
      _watchRequests.contains((session, reply));

  Future<void> issueWatchCode(String session, String reply) async {
    final replay = _watchable(session, reply);
    if (replay == null) throw const OxWatchException('本轮已结束或连接已变更。');
    final owner = sessions.firstWhere((row) => row.id == replay.owner);
    final config = harnessConfigForSession(owner)!;
    final key = (session, reply);
    if (!_watchRequests.add(key)) return;
    _notifySafely();
    try {
      final providers = _appProviders!;
      Uri? endpoint;
      if (config.usesDesktop) {
        final status = await providers.desktopHarnessHost?.shareStatus(config.cwd);
        endpoint = status?.endpoint;
        if (endpoint == null) {
          throw const OxWatchException('请在「设备 → 从手机连接」开启此项目的共享。');
        }
        if (!identical(_watchable(session, reply), replay)) {
          throw const OxWatchException('本轮的归属或连接已变更。');
        }
      }
      final code = await _harnessService.issueWatch(config, replay);
      if (!identical(_watchable(session, reply), replay)) {
        throw const OxWatchException('本轮的归属或连接已变更。');
      }
      _pruneWatchCodes();
      final until = _finishedWatches[key]?.until;
      _watchCodes[key] = (
        replay: replay,
        code: until != null && until.isBefore(code.expiresAt)
            ? (code: code.code, expiresAt: until)
            : code,
        endpoint: endpoint,
      );
    } on OxWatchException catch (error) {
      if (error.expired) _forgetFinishedWatch(key);
      rethrow;
    } finally {
      _watchRequests.remove(key);
      _notifySafely();
    }
  }

  Future<void> revokeWatchCode(String session, String reply) async {
    final key = (session, reply);
    _pruneWatchCodes();
    final replay = _watchCodes[key]?.replay ?? _watchable(session, reply);
    if (replay == null) throw const OxWatchException('本轮已结束或连接已变更。');
    final owner = sessions.firstWhere((row) => row.id == replay.owner);
    final config = harnessConfigForSession(owner)!;
    if (!_watchRequests.add(key)) return;
    _notifySafely();
    try {
      await _harnessService.revokeWatch(config, replay);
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
