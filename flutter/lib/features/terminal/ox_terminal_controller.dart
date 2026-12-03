import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/services/ox_terminal_service.dart';
import 'package:orionekox/core/services/terminal_features/ox_terminal_history_store.dart';

enum OxModifierState { off, oneshot, locked }

enum OxTerminalCursorStyle { block, bar }

typedef _TerminalGrid = ({int rows, int columns});

/// 与 TerminalPty.key / OxTerminalScreen 键值表完全对齐的特殊功能键码。
abstract final class OxPtyKeyCode {
  static const int enter = 1;
  static const int tab = 2;
  static const int backspace = 3;
  static const int escape = 4;
  static const int arrowUp = 5;
  static const int arrowDown = 6;
  static const int arrowLeft = 7;
  static const int arrowRight = 8;
  static const int insert = 9;
  static const int forwardDelete = 10;
  static const int home = 11;
  static const int end = 12;
  static const int pageUp = 13;
  static const int pageDown = 14;
  static const int functionBase = 256;

  static const int modShift = 1;
  static const int modAlt = 2;
  static const int modCtrl = 4;
}

class OxPtySessionEntry {
  OxPtySessionEntry({
    required this.id,
    required this.name,
    required this.shell,
    required this.cwd,
    this.pid = -1,
    this.alive = false,
    this.exitCode,
    this.errorMessage,
    this.frame,
    this.scrollOffset = 0,
    this.occupiedByAgentName,
  }) : _frameScrollOffset = scrollOffset;

  final String id;
  String name;
  String shell;
  String cwd;
  int pid;
  bool alive;
  int? exitCode;
  String? errorMessage;
  OxTerminalFrame? frame;
  OxTerminalFrame? _historyFrame;
  int scrollOffset;
  int _frameScrollOffset;
  int lastScrollTotal = 0;
  int frameEpoch = 0;
  _TerminalGrid? _appliedGrid;
  _TerminalGrid? _failedGrid;
  ({_TerminalGrid grid, Future<void> done})? _viewportWork;
  String? occupiedByAgentName;
  bool directIme = false;
  bool get starting => pid < 0 && exitCode == null && errorMessage == null;
  bool get viewingLiveFrame => scrollOffset == 0 && _frameScrollOffset == 0;

  void _setFrame(OxTerminalFrame frame, {required int scroll}) {
    this.frame = frame;
    _appliedGrid ??= (rows: frame.rows, columns: frame.columns);
    if (scroll == 0 && !frame.alternate) _historyFrame = frame;
    _frameScrollOffset = scroll;
    lastScrollTotal = frame.scrollTotal;
  }

  OxTerminalHistoryEntry? historySnapshot() {
    final live = _historyFrame ?? frame;
    if (live == null || live.alternate) return null;
    final text = live.extractPlainText().trimRight();
    if (text.trim().isEmpty) return null;
    final bytes = utf8.encode(text);
    var start = (bytes.length - OxTerminalHistoryEntry.outputByteLimit)
        .clamp(0, bytes.length);
    while (start < bytes.length && (bytes[start] & 0xc0) == 0x80) {
      start++;
    }
    return OxTerminalHistoryEntry(
      id: 'session_$id',
      command: '',
      sessionId: id,
      screenTitle: name,
      output: start == 0 ? text : const Utf8Decoder().convert(bytes, start),
      outputTruncated: start > 0,
      exitCode: exitCode ?? -1,
      at: DateTime.now().toUtc().toIso8601String(),
    );
  }
}

class OxTerminalController extends ChangeNotifier {
  OxTerminalController({
    OxTerminalBridge? bridge,
    this.configuredSecret = '',
    this.defaultShell = '/system/bin/sh',
    this.onSessionEnded,
    this.archiveUntrackedSessions = false,
  }) : _bridge =
           bridge ??
           MethodChannelOxTerminalBridge(
             owner: defaultShell == 'ox-container' ? 'ubuntu' : 'main',
           ) {
    _eventSub = _bridge.events.listen(_onBridgeEvent);
  }

  final OxTerminalBridge _bridge;
  final String configuredSecret;
  final String defaultShell;
  final void Function(OxTerminalHistoryEntry)? onSessionEnded;
  final bool archiveUntrackedSessions;
  StreamSubscription<OxTerminalEvent>? _eventSub;

  final List<OxPtySessionEntry> _sessions = <OxPtySessionEntry>[];
  int _activeIndex = -1;
  int _inputEpoch = 0;
  Future<void>? _bottomFrame;
  int? _imeRequestedEpoch;
  int _sessionSeq = 0;
  bool _disposed = false;
  bool _closeAfterDispose = true;
  bool _attached = false;
  Future<bool>? _attaching;
  final _exitsDuringAttach = <String, int>{};
  String? _attachError;
  String? get attachError => _attachError;
  bool _needsPowerShell = false;
  bool get needsPowerShell => _needsPowerShell;

  MethodChannelOxTerminalBridge? get _native => switch (_bridge) {
    MethodChannelOxTerminalBridge bridge when bridge.isPlatformSupported =>
      bridge,
    _ => null,
  };
  _TerminalGrid _viewport = (rows: 24, columns: 80);

  bool _displayPaused = false;
  bool _shortcutCollapsed = false;
  OxTerminalCursorStyle _cursorStyle = OxTerminalCursorStyle.block;
  double _fontSize = 13.0;
  int _historyLines = 5000;

  OxModifierState _ctrlState = OxModifierState.off;
  OxModifierState _altState = OxModifierState.off;
  DateTime? _lastCtrlTap;
  DateTime? _lastAltTap;

  final List<String> _shortcutKeys = <String>[
    'Esc',
    'Tab',
    'Ctrl',
    'Alt',
    '←',
    '↓',
    '↑',
    '→',
    'Ctrl+C',
    '粘贴',
    'Home',
    'End',
    'PgUp',
    'PgDn',
  ];

  bool get isPlatformSupported => _bridge.isPlatformSupported;
  String get unsupportedReason => _bridge.unsupportedReason;
  List<OxPtySessionEntry> get sessions =>
      List<OxPtySessionEntry>.unmodifiable(_sessions);
  int get activeIndex => _activeIndex;
  int get inputEpoch => _inputEpoch;
  bool get displayPaused => _displayPaused;
  bool get shortcutCollapsed => _shortcutCollapsed;
  OxTerminalCursorStyle get cursorStyle => _cursorStyle;
  double get fontSize => _fontSize;
  OxModifierState get ctrlState => _ctrlState;
  OxModifierState get altState => _altState;
  List<String> get shortcutKeys => List<String>.unmodifiable(_shortcutKeys);

  OxPtySessionEntry? get activeSession =>
      (_activeIndex >= 0 && _activeIndex < _sessions.length)
      ? _sessions[_activeIndex]
      : null;

  String? get activeOccupiedByAgentName => activeSession?.occupiedByAgentName;
  bool get viewportResizeFailed {
    final session = activeSession;
    return session != null && session.alive && session._failedGrid == _viewport;
  }

  Future<bool> restoreRunning() {
    final bridge = _native;
    if (_disposed) return Future.value(false);
    if (_attached || bridge == null) return Future.value(true);
    return _attaching ??= _restoreRunning(bridge).whenComplete(() {
      _attaching = null;
      _exitsDuringAttach.clear();
    });
  }

  Future<bool> _restoreRunning(MethodChannelOxTerminalBridge bridge) async {
    try {
      final entries = await bridge.runningSessions();
      if (_disposed) return false;
      for (final item in entries) {
        final process = item.process;
        final entry = OxPtySessionEntry(
          id: process.sessionId,
          name: item.name,
          shell: process.shell,
          cwd: process.cwd,
          pid: process.pid,
          alive:
              item.alive && !_exitsDuringAttach.containsKey(process.sessionId),
          exitCode: _exitsDuringAttach[process.sessionId] ?? item.exitCode,
          occupiedByAgentName: item.agent,
        );
        _sessions.add(entry);
        if (item.selected) _activeIndex = _sessions.length - 1;
        final seq = int.tryParse(process.sessionId.split('_').last) ?? 0;
        if (seq > _sessionSeq) _sessionSeq = seq;
      }
      _attached = true;
      _attachError = null;
      if (entries.isNotEmpty) {
        if (_activeIndex < 0) _activeIndex = _sessions.length - 1;
        _renewInputBinding();
        notifyListeners();
        try {
          await _refreshActiveFrame();
        } on PlatformException {
          // 等待下一帧，已接回的句柄仍然有效。
        }
      }
      return !_disposed;
    } on MissingPluginException {
      // 旧平台桥没有进程内接回接口，沿用原有创建行为。
      _attached = true;
      return !_disposed;
    } on PlatformException {
      if (!_disposed) {
        _attachError = '无法读取已有终端，请重试。';
        notifyListeners();
      }
      return false;
    }
  }

  Future<OxPtySessionEntry?> openInitialSession({String? name}) async {
    if (!await restoreRunning() || _disposed) return null;
    return activeSession ?? await createNewSession(name: name);
  }

  Future<void> _remember(OxPtySessionEntry entry) async {
    final bridge = _native;
    if (bridge == null || _disposed) return;
    try {
      await bridge.updateSession(
        entry.id,
        entry.name,
        entry.occupiedByAgentName,
        activeSession == entry,
      );
    } on MissingPluginException {
      return;
    } on PlatformException {
      // 会话可在更新标签之前结束。
      return;
    }
  }

  /// 重命名指定终端会话。
  void renameSession(int index, String newName) {
    if (_disposed || index < 0 || index >= _sessions.length) return;
    final trimmed = newName.trim();
    if (trimmed.isEmpty || _sessions[index].name == trimmed) return;
    _sessions[index].name = trimmed;
    unawaited(_remember(_sessions[index]));
    notifyListeners();
  }

  /// 重命名当前活动终端会话。
  void renameActiveSession(String newName) {
    if (_activeIndex < 0) return;
    renameSession(_activeIndex, newName);
  }

  /// 标记或释放正在占用终端会话的 Agent 名称（传入 null 表示释放）。
  void setSessionOccupiedBy(String sessionId, String? agentName) {
    if (_disposed) return;
    final idx = _sessions.indexWhere((s) => s.id == sessionId);
    if (idx < 0) return;
    final normalized = agentName?.trim();
    final next = (normalized == null || normalized.isEmpty) ? null : normalized;
    if (_sessions[idx].occupiedByAgentName == next) return;
    _sessions[idx].occupiedByAgentName = next;
    unawaited(_remember(_sessions[idx]));
    notifyListeners();
  }

  /// 标记或释放当前活动终端的 Agent 占用状态。
  void setActiveOccupiedBy(String? agentName) {
    final s = activeSession;
    if (s == null) return;
    setSessionOccupiedBy(s.id, agentName);
  }

  /// 判断当前终端屏幕是否出现密码提示且用户已配置凭据。
  bool get isPasswordActionAvailable {
    if (configuredSecret.isEmpty) return false;
    final s = activeSession;
    if (s == null || !s.alive || s.frame == null) return false;
    final text = s.frame!.extractPlainText().toLowerCase();
    return text.contains('password') ||
        text.contains('passphrase') ||
        text.contains('密码');
  }

  void _onBridgeEvent(OxTerminalEvent event) {
    final idx = _sessions.indexWhere((s) => s.id == event.sessionId);
    if (idx < 0) {
      if (_attaching != null && event is OxTerminalExitEvent) {
        _exitsDuringAttach[event.sessionId] = event.status;
      }
      if (archiveUntrackedSessions && event is OxTerminalExitEvent) {
        if (event.history case final history?) onSessionEnded?.call(history);
      }
      return;
    }
    final session = _sessions[idx];

    if (event is OxTerminalFrameEvent) {
      if (_displayPaused) return;
      final incoming = event.frame;
      if (!incoming.alternate) session._historyFrame = incoming;
      if (incoming.alternate) session.scrollOffset = 0;
      if (session.scrollOffset > 0) {
        final delta = incoming.scrollTotal > session.lastScrollTotal
            ? incoming.scrollTotal - session.lastScrollTotal
            : 0;
        session.scrollOffset = (session.scrollOffset + delta).clamp(
          0,
          incoming.history,
        );
        session.lastScrollTotal = incoming.scrollTotal;
        if (session.scrollOffset > 0) {
          unawaited(_fetchSessionFrame(session));
          return;
        }
      }
      session.frameEpoch += 1;
      session._setFrame(incoming, scroll: 0);
      if (idx == _activeIndex) {
        notifyListeners();
      }
    } else if (event is OxTerminalExitEvent) {
      session.alive = false;
      session.exitCode = event.status;
      if (event.history case final history?) {
        onSessionEnded?.call(history);
      } else {
        _recordHistory(session);
      }
      notifyListeners();
    } else if (event is OxTerminalErrorEvent) {
      session.errorMessage = event.message;
      notifyListeners();
    }
  }

  Future<OxPtySessionEntry?> createNewSession({
    String? name,
    String? shell,
    String? cwd,
    String? ubuntuStartupCommand,
  }) async {
    if (_disposed || !_bridge.isPlatformSupported) return null;
    if (!_attached && _native != null && !await restoreRunning()) return null;
    if (_disposed) return null;
    _sessionSeq += 1;
    final id =
        'pty_${_native?.owner ?? 'main'}_${DateTime.now().microsecondsSinceEpoch}_$_sessionSeq';
    final previous = activeSession?.id;
    final sessionShell = shell ?? defaultShell;
    final entry = OxPtySessionEntry(
      id: id,
      name: name ?? 'tty$_sessionSeq',
      shell: sessionShell,
      cwd: cwd ?? '',
    );
    _sessions.add(entry);
    _activeIndex = _sessions.length - 1;
    _renewInputBinding();
    notifyListeners();

    final spawnGrid = _viewport;
    try {
      final info = await _bridge.createSession(
        sessionId: id,
        shell: sessionShell,
        cwd: cwd,
        ubuntuStartupCommand: ubuntuStartupCommand,
        rows: spawnGrid.rows,
        columns: spawnGrid.columns,
        history: _historyLines,
      );
      if (_disposed || !_sessions.any((s) => s.id == id)) {
        if (!_disposed || _closeAfterDispose) await _bridge.closeSession(id);
        return null;
      }
      unawaited(_remember(entry));
      entry.pid = info.pid;
      entry.shell = info.shell;
      entry.cwd = info.cwd;
      entry.alive = entry.exitCode == null;
      entry.errorMessage = null;
      entry._appliedGrid = spawnGrid;
      _needsPowerShell = false;
      if (entry.alive &&
          identical(entry, activeSession) &&
          spawnGrid != _viewport) {
        await _resizeActiveFrame(entry, readFrame: false);
      }
      final initialFrameEpoch = ++entry.frameEpoch;
      final initialFrame = _disposed || !_sessions.contains(entry)
          ? null
          : await _bridge.getFrame(id);
      if (_disposed || !_sessions.any((s) => s.id == id)) {
        if (!_disposed || _closeAfterDispose) await _bridge.closeSession(id);
        return null;
      }
      if (initialFrame != null &&
          entry.frameEpoch == initialFrameEpoch &&
          entry.scrollOffset == 0) {
        entry._setFrame(initialFrame, scroll: 0);
      }
      notifyListeners();
      return entry;
    } catch (e) {
      if (_disposed || !_sessions.any((s) => s.id == id)) return null;
      if (e is PlatformException && e.code == 'PWSH_REQUIRED') {
        _needsPowerShell = true;
        _removeEntry(entry, fallback: previous);
        notifyListeners();
        if (cwd != null) rethrow;
        return null;
      }
      if (cwd != null && entry.pid < 0) {
        _removeEntry(entry, fallback: previous);
        rethrow;
      }
      entry.alive = false;
      entry.errorMessage = e is PlatformException ? (e.message ?? e.code) : '$e';
      notifyListeners();
      return entry;
    }
  }

  void _renewInputBinding() {
    _inputEpoch++;
    _bottomFrame = null;
    _ctrlState = OxModifierState.off;
    _altState = OxModifierState.off;
    _lastCtrlTap = null;
    _lastAltTap = null;
  }

  bool takeImeRequest(int epoch) {
    if (_imeRequestedEpoch != epoch) return false;
    _imeRequestedEpoch = null;
    return true;
  }

  void toggleDirectIme() {
    final session = activeSession;
    if (_disposed || session == null || !session.alive) return;
    session.directIme = !session.directIme;
    _renewInputBinding();
    _imeRequestedEpoch = _inputEpoch;
    notifyListeners();
  }

  void switchSession(int index) {
    if (_disposed ||
        index < 0 ||
        index >= _sessions.length ||
        index == _activeIndex) {
      return;
    }
    final session = _sessions[index];
    _activeIndex = index;
    unawaited(_remember(session));
    _renewInputBinding();
    notifyListeners();
    unawaited(_resizeActiveFrame(session));
  }

  Future<bool> closeSession(int index) async {
    if (_disposed || index < 0 || index >= _sessions.length) return false;
    final target = _sessions[index];
    if (_native case final native?) {
      final result = await native.closeWithHistory(target.id);
      if (_disposed || !result.closed) return false;
      if (result.history case final history?) onSessionEnded?.call(history);
      return _removeEntry(target, archiveVisibleFrame: !result.captured);
    }
    final closed = await _bridge.closeSession(target.id);
    if (_disposed || !closed) return false;
    return _removeEntry(target, archiveVisibleFrame: true);
  }

  bool _removeEntry(
    OxPtySessionEntry target, {
    String? fallback,
    bool archiveVisibleFrame = false,
  }) {
    final prevActiveId = activeSession?.id;
    final currentIdx = _sessions.indexWhere((s) => s.id == target.id);
    if (currentIdx < 0) return false;
    if (archiveVisibleFrame) _recordHistory(target);
    _sessions.removeAt(currentIdx);
    if (_sessions.isEmpty) {
      _activeIndex = -1;
      _renewInputBinding();
    } else if (prevActiveId != null && prevActiveId != target.id) {
      final keptIdx = _sessions.indexWhere((s) => s.id == prevActiveId);
      _activeIndex = keptIdx >= 0 ? keptIdx : 0;
    } else {
      final preferred = _sessions.indexWhere((s) => s.id == fallback);
      _activeIndex = preferred >= 0
          ? preferred
          : currentIdx.clamp(0, _sessions.length - 1);
      _renewInputBinding();
      unawaited(_remember(_sessions[_activeIndex]));
      unawaited(_resizeActiveFrame(_sessions[_activeIndex]));
    }
    notifyListeners();
    return true;
  }

  Future<void> stopActiveSession() async {
    final s = activeSession;
    if (s == null || !s.alive) return;
    final stopped = await _bridge.stopSession(s.id);
    if (stopped && !_disposed && _sessions.contains(s) && s.alive) {
      s.alive = false;
      _recordHistory(s);
      notifyListeners();
    }
  }

  void _recordHistory(OxPtySessionEntry session) {
    final notify = onSessionEnded;
    if (notify == null) return;
    final snapshot = session.historySnapshot();
    if (snapshot != null) notify(snapshot);
  }

  Future<List<OxTerminalHistoryEntry>> readHistory() async {
    final native = await _native?.readLiveHistory();
    if (_disposed) return const [];
    if (native != null) return native;
    await restoreRunning();
    return _sessions.map((session) => session.historySnapshot()).nonNulls.toList();
  }

  Future<void> updateViewportGrid(int rows, int columns) async {
    if (_disposed) return;
    _viewport = (rows: rows.clamp(2, 300), columns: columns.clamp(2, 512));
    final session = activeSession;
    if (session == null || !session.alive) return;
    if (session._appliedGrid == _viewport &&
        session._failedGrid == null &&
        session._viewportWork == null) {
      return;
    }
    await _resizeActiveFrame(session);
  }

  bool _ownsViewport(OxPtySessionEntry session, _TerminalGrid grid) =>
      !_disposed && identical(session, activeSession) && _viewport == grid;

  Future<void> _resizeActiveFrame(
    OxPtySessionEntry session, {
    bool readFrame = true,
  }) async {
    final grid = _viewport;
    if (!_ownsViewport(session, grid)) return;
    while (session._viewportWork != null) {
      final pending = session._viewportWork!;
      await pending.done;
      // 同一尺寸共用在途结果，期间经过的中间尺寸不再发送。
      if (pending.grid == grid || !_ownsViewport(session, grid)) return;
    }
    final done = _syncViewport(session, grid, readFrame: readFrame)
        .whenComplete(() {
          session._viewportWork = null;
        });
    session._viewportWork = (grid: grid, done: done);
    await done;
  }

  Future<void> _syncViewport(
    OxPtySessionEntry session,
    _TerminalGrid grid, {
    required bool readFrame,
  }) async {
    try {
      if (session.alive && session._appliedGrid != grid) {
        await _bridge.resize(session.id, rows: grid.rows, columns: grid.columns);
        if (_disposed || !_sessions.contains(session)) return;
        session._appliedGrid = grid;
      }
      if (!_ownsViewport(session, grid)) return;
      if (readFrame) await _fetchSessionFrame(session);
      if (_ownsViewport(session, grid) && session._failedGrid != null) {
        session._failedGrid = null;
        notifyListeners();
      }
    } on PlatformException {
      if (_ownsViewport(session, grid) && session.alive && session._failedGrid != grid) {
        session._failedGrid = grid;
        notifyListeners();
      }
    }
  }

  Future<void> scrollByLines(int deltaLines) async {
    final s = activeSession;
    final frame = s?.frame;
    if (s == null || frame == null || frame.alternate) return;
    final next = (s.scrollOffset + deltaLines).clamp(0, frame.history);
    if (next == s.scrollOffset) return;
    s.scrollOffset = next;
    await _refreshActiveFrame();
  }

  Future<void> scrollToBottom() {
    final s = activeSession;
    if (s == null || s.scrollOffset == 0) {
      return _bottomFrame ?? Future<void>.value();
    }
    s.scrollOffset = 0;
    // 连续输入一起等待同一帧，按键仍按输入顺序送入 PTY。
    late final Future<void> pending;
    pending = _refreshActiveFrame().whenComplete(() {
      if (identical(_bottomFrame, pending)) _bottomFrame = null;
    });
    _bottomFrame = pending;
    return pending;
  }

  Future<void> _refreshActiveFrame() async {
    final s = activeSession;
    if (s == null) return;
    await _fetchSessionFrame(s);
  }

  Future<void> _fetchSessionFrame(OxPtySessionEntry s) async {
    if (_disposed || _displayPaused || !_bridge.isPlatformSupported) return;
    final targetId = s.id;
    final requestedScroll = s.scrollOffset;
    final reqEpoch = ++s.frameEpoch;
    final OxTerminalFrame? latest;
    try {
      latest = await _bridge.getFrame(targetId, scroll: requestedScroll);
    } on PlatformException {
      if (_disposed || !_sessions.contains(s)) return;
      rethrow;
    }
    if (_disposed || _displayPaused || latest == null) return;
    final idx = _sessions.indexWhere((item) => item.id == targetId);
    if (idx < 0) return;
    final currentEntry = _sessions[idx];
    if (currentEntry.frameEpoch != reqEpoch ||
        currentEntry.scrollOffset != requestedScroll) {
      return;
    }
    currentEntry.scrollOffset = latest.alternate
        ? 0
        : requestedScroll.clamp(0, latest.history);
    currentEntry._setFrame(latest, scroll: currentEntry.scrollOffset);
    if (idx == _activeIndex) {
      notifyListeners();
    }
  }

  int _takeModifiers() {
    var mask = 0;
    if (_altState != OxModifierState.off) mask |= OxPtyKeyCode.modAlt;
    if (_ctrlState != OxModifierState.off) mask |= OxPtyKeyCode.modCtrl;
    final oneShot =
        _ctrlState == OxModifierState.oneshot ||
        _altState == OxModifierState.oneshot;
    if (_ctrlState == OxModifierState.oneshot) {
      _ctrlState = OxModifierState.off;
      _lastCtrlTap = null;
    }
    if (_altState == OxModifierState.oneshot) {
      _altState = OxModifierState.off;
      _lastAltTap = null;
    }
    if (oneShot) notifyListeners();
    return mask;
  }

  void tapModifier(String mod) {
    final now = DateTime.now();
    OxModifierState next(OxModifierState current, DateTime? previous) {
      if (current == OxModifierState.off) return OxModifierState.oneshot;
      if (current == OxModifierState.oneshot &&
          previous != null &&
          now.difference(previous).inMilliseconds < 360) {
        return OxModifierState.locked;
      }
      return OxModifierState.off;
    }

    if (mod == 'Ctrl') {
      _ctrlState = next(_ctrlState, _lastCtrlTap);
      _lastCtrlTap = _ctrlState == OxModifierState.oneshot ? now : null;
    } else if (mod == 'Alt') {
      _altState = next(_altState, _lastAltTap);
      _lastAltTap = _altState == OxModifierState.oneshot ? now : null;
    } else {
      return;
    }
    notifyListeners();
  }

  bool _matchesActiveBinding({String? expectedSessionId, int? expectedEpoch}) {
    if (_disposed) return false;
    final current = activeSession;
    if (current == null || !current.alive) return false;
    if (expectedSessionId != null && current.id != expectedSessionId) {
      return false;
    }
    if (expectedEpoch != null && _inputEpoch != expectedEpoch) return false;
    return true;
  }

  Future<void> commitTextInput(
    String text, {
    String? expectedSessionId,
    int? expectedEpoch,
  }) async {
    if (text.isEmpty ||
        !_matchesActiveBinding(
          expectedSessionId: expectedSessionId,
          expectedEpoch: expectedEpoch,
        )) {
      return;
    }
    final targetId = activeSession!.id;
    final targetEpoch = _inputEpoch;
    final modMask = _takeModifiers();
    await scrollToBottom();
    if (!_matchesActiveBinding(
      expectedSessionId: targetId,
      expectedEpoch: targetEpoch,
    )) {
      return;
    }

    if (modMask != 0 && text.runes.length == 1) {
      final codePoint = text.runes.first;
      await _bridge.sendKey(
        targetId,
        key: codePoint,
        modifiers: modMask,
        unicode: true,
      );
      return;
    }

    await _bridge.writeText(targetId, text);
  }

  Future<void> sendSpecialKey(
    int keyCode, {
    int extraModifiers = 0,
    bool unicode = false,
    String? expectedSessionId,
    int? expectedEpoch,
  }) async {
    if (!_matchesActiveBinding(
      expectedSessionId: expectedSessionId,
      expectedEpoch: expectedEpoch,
    )) {
      return;
    }
    final targetId = activeSession!.id;
    final targetEpoch = _inputEpoch;
    final modMask = _takeModifiers() | extraModifiers;
    await scrollToBottom();
    if (!_matchesActiveBinding(
      expectedSessionId: targetId,
      expectedEpoch: targetEpoch,
    )) {
      return;
    }
    await _bridge.sendKey(
      targetId,
      key: keyCode,
      modifiers: modMask,
      unicode: unicode,
    );
  }

  Future<void> pasteFromClipboard({bool Function()? isCurrent}) async {
    final s = activeSession;
    if (s == null || !s.alive) return;
    final epoch = _inputEpoch;
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    await pasteTextInput(
      data?.text ?? '',
      expectedSessionId: s.id,
      expectedEpoch: epoch,
      isCurrent: isCurrent,
    );
  }

  Future<void> pasteTextInput(
    String text, {
    required String expectedSessionId,
    required int expectedEpoch,
    bool Function()? isCurrent,
  }) async {
    if (text.isEmpty || isCurrent?.call() == false ||
        !_matchesActiveBinding(
          expectedSessionId: expectedSessionId,
          expectedEpoch: expectedEpoch,
        )) {
      return;
    }
    await scrollToBottom();
    if (isCurrent?.call() != false && _matchesActiveBinding(
      expectedSessionId: expectedSessionId,
      expectedEpoch: expectedEpoch,
    )) {
      await _bridge.pasteText(expectedSessionId, text);
    }
  }

  Future<void> fillConfiguredSecret() async {
    if (!isPasswordActionAvailable) return;
    final s = activeSession;
    if (s == null) return;
    await scrollToBottom();
    await _bridge.writeText(s.id, '$configuredSecret\r');
  }

  /// 将指定密文安全写入当前活动终端（不经剪贴板）。
  Future<void> fillSecretText(String secret, {bool appendEnter = true}) async {
    final s = activeSession;
    if (s == null || !s.alive || secret.isEmpty) return;
    await scrollToBottom();
    await _bridge.writeText(s.id, appendEnter ? '$secret\r' : secret);
  }

  /// 执行自定义或内置终端快捷键序列。
  Future<void> sendCustomSequence(String sequence) async {
    switch (sequence) {
      case '\x1b':
        await sendSpecialKey(OxPtyKeyCode.escape);
      case '\t':
        await sendSpecialKey(OxPtyKeyCode.tab);
      case '\x1b[A':
        await sendSpecialKey(OxPtyKeyCode.arrowUp);
      case '\x1b[B':
        await sendSpecialKey(OxPtyKeyCode.arrowDown);
      case '\x1b[C':
        await sendSpecialKey(OxPtyKeyCode.arrowRight);
      case '\x1b[D':
        await sendSpecialKey(OxPtyKeyCode.arrowLeft);
      case '\x03':
        await sendSpecialKey(
          0x63,
          extraModifiers: OxPtyKeyCode.modCtrl,
          unicode: true,
        );
      case '\x0c':
        await sendSpecialKey(
          0x6c,
          extraModifiers: OxPtyKeyCode.modCtrl,
          unicode: true,
        );
      case '\x04':
        await sendSpecialKey(
          0x64,
          extraModifiers: OxPtyKeyCode.modCtrl,
          unicode: true,
        );
      case '\x1a':
        await sendSpecialKey(
          0x7a,
          extraModifiers: OxPtyKeyCode.modCtrl,
          unicode: true,
        );
      case '__PASTE__':
        await pasteFromClipboard();
      case '__CTRL__':
        tapModifier('Ctrl');
      case '__ALT__':
        tapModifier('Alt');
      case '__SECRET__':
        await fillConfiguredSecret();
      default:
        if (sequence.isNotEmpty) {
          final resolved = sequence
              .replaceAll(r'\n', '\r')
              .replaceAll(r'\t', '\t')
              .replaceAll(r'\e', '\x1b');
          await commitTextInput(resolved);
        }
    }
  }

  void toggleDisplayPaused() {
    _displayPaused = !_displayPaused;
    notifyListeners();
    if (!_displayPaused) {
      _refreshActiveFrame();
    }
  }

  void toggleShortcutCollapsed() {
    _shortcutCollapsed = !_shortcutCollapsed;
    notifyListeners();
  }

  void toggleCursorStyle() {
    _cursorStyle = _cursorStyle == OxTerminalCursorStyle.block
        ? OxTerminalCursorStyle.bar
        : OxTerminalCursorStyle.block;
    notifyListeners();
  }

  void applySettings({
    required double fontSize,
    required String cursor,
    required int scrollback,
  }) {
    _historyLines = scrollback.clamp(1000, 50000);
    setFontSize(fontSize);
    setCursorStyle(
      cursor == 'bar' ? OxTerminalCursorStyle.bar : OxTerminalCursorStyle.block,
    );
  }

  /// 直接设置字号，供设置页写回时同步。
  void setFontSize(double size) {
    final clamped = size.clamp(10.0, 22.0);
    if ((_fontSize - clamped).abs() < 0.01) return;
    _fontSize = clamped;
    notifyListeners();
  }

  /// 直接设置光标样式，供设置页写回时同步。
  void setCursorStyle(OxTerminalCursorStyle style) {
    if (_cursorStyle == style) return;
    _cursorStyle = style;
    notifyListeners();
  }

  void adjustFontSize(double delta) {
    _fontSize = (_fontSize + delta).clamp(10.0, 22.0);
    notifyListeners();
  }

  void reorderShortcutKey(int oldIndex, int newIndex) {
    if (oldIndex < 0 ||
        oldIndex >= _shortcutKeys.length ||
        newIndex < 0 ||
        newIndex >= _shortcutKeys.length) {
      return;
    }
    final item = _shortcutKeys.removeAt(oldIndex);
    _shortcutKeys.insert(newIndex, item);
    notifyListeners();
  }

  /// 关闭界面时允许 Android 前台服务继续持有活动 PTY。
  void detach() {
    _closeAfterDispose = _native == null;
    dispose();
  }

  @override
  void dispose() {
    _disposed = true;
    _activeIndex = -1;
    _renewInputBinding();
    _eventSub?.cancel();
    final toClose = _closeAfterDispose
        ? _sessions.toList()
        : <OxPtySessionEntry>[];
    _sessions.clear();
    for (final s in toClose) {
      // dispose 是同步的，无法 await；但必须吞掉异常，
      // 否则平台通道已卸载时会产生未捕获的 Future 异常。
      // 逐个独立捕获，避免一个失败影响其余会话的回收。
      unawaited(
        _bridge.closeSession(s.id).catchError((Object _) => false),
      );
    }
    super.dispose();
  }
}
