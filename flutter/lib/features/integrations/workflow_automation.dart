part of 'workflow_runtime.dart';

/// 同一套到期判断供当前界面、桌面定时器和 Android 系统作业调用。
class OxWorkflowAutomation {
  OxWorkflowAutomation(this.runtime);
  final OxWorkflowRuntime runtime;
  static const _channel = MethodChannel('orionekox/workflows');
  bool _closed = false, _attached = false, _hasUi = false;
  Timer? _timer;
  String? scheduleError, noticeState;
  int? _armed;
  bool _configured = false;
  void Function()? showUi;
  void Function(OxChatTaskRef)? openChat;
  String? _pendingOpen;
  final _batches = <String, Set<String>>{};
  final _noticeStatus = <String, String>{};
  final _pendingNotices = <Future<void>>{};
  final _done = <String, Completer<void>>{};
  OxWorkflowStore get store => runtime.store;
  bool get _android => Platform.isAndroid;
  OxWorkflowPolicy get policy => store.policy;

  Future<void> attach({
    required bool foreground,
    void Function()? display,
  }) async {
    showUi = display ?? showUi;
    if (_attached) {
      if (foreground) await foregroundOpened();
      return;
    }
    _attached = true;
    runtime.chat.onHumanTurnAccepted = (agent) {
      try {
        store.humanTurn(agent);
      } catch (error) {
        scheduleError = '无法记录用户回复：$error';
      }
    };
    runtime.addListener(_onRunChanged);
    if (_android) {
      _channel.setMethodCallHandler((call) async {
        if (_closed) return null;
        switch (call.method) {
          case 'runDue':
            final tag = call.arguments as String;
            await _runJob(tag);
            return true;
          case 'stopDue':
            final tag = call.arguments as String;
            for (final id in _batches[tag]?.toList() ?? <String>[]) {
              runtime._stop(id, OxWorkflowStatus.interrupted, '系统已停止本次后台作业。');
            }
            return null;
          case 'showUi':
            showUi?.call();
            return null;
          case 'openRun':
            _pendingOpen = call.arguments as String?;
            deliverOpen();
            return true;
          default:
            throw MissingPluginException();
        }
      });
      try {
        final legacy = await _channel.invokeMapMethod<String, dynamic>(
          'legacyPolicy',
        );
        if (_closed) return;
        if (legacy != null && legacy.isNotEmpty) store.importJavaPolicy(legacy);
      } on MissingPluginException {
        scheduleError = '当前 Android 宿主未提供后台调度。';
      } on PlatformException catch (e) {
        scheduleError = e.message ?? '无法读取原有调度授权。';
      }
    }
    if (_closed) return;
    if (foreground) {
      await foregroundOpened();
    } else {
      await rearm();
    }
    if (_android && !_closed) {
      try {
        await _channel.invokeMethod<void>('ready');
      } on MissingPluginException {
        scheduleError = '当前 Android 宿主未提供后台调度。';
      }
    }
  }

  Future<void> foregroundOpened() async {
    if (_hasUi || _closed) return;
    _hasUi = true;
    if (runtime._headless) runtime.chat.resumeRetainedHarnessTurn();
    runtime._headless = false;
    final launch = DateTime.now().microsecondsSinceEpoch.toString();
    store.collectDue(DateTime.now(), startup: launch);
    runtime._wake();
    runtime._scheduleChanged();
    deliverOpen();
    await rearm();
  }

  void deliverOpen() {
    final id = _pendingOpen;
    if (id == null || openChat == null || _closed) return;
    _pendingOpen = null;
    final run = store.run(id);
    final target = run == null ? null : runtime.chatTarget(run);
    if (target != null) openChat!(target);
  }

  Future<void> _runJob(String tag) async {
    if (_batches.containsKey(tag)) return _done[tag]!.future;
    final complete = Completer<void>();
    _done[tag] = complete;
    runtime._jobAuthorized = true;
    try {
      store.collectDue(DateTime.now());
      _batches[tag] = {
        for (final run in store.openRuns())
          if (run.trigger != 'manual') run.id,
      };
      if (runtime._headless && runtime.chat.hasSavedHarnessTurn) {
        for (final id in _batches[tag]!) {
          store.finish(
            id,
            OxWorkflowStatus.skipped,
            detail: '此设备有待恢复的会话回执，请先打开应用。',
          );
        }
      }
      runtime._wake();
      _onRunChanged();
      await complete.future;
      await Future.wait(_pendingNotices.toList());
    } finally {
      _done.remove(tag);
      _batches.remove(tag);
      if (_batches.isEmpty) runtime._jobAuthorized = false;
      if (!_closed) await rearm(force: true);
    }
  }

  void _onRunChanged() {
    for (final batch in _batches.entries) {
      for (final id in batch.value.toList()) {
        final run = store.run(id);
        if (run == null || !run.status.active) batch.value.remove(id);
        if (run != null &&
            !_hasUi &&
            (run.status == OxWorkflowStatus.approval || !run.status.active) &&
            _noticeStatus[id] != run.status.name) {
          _noticeStatus[id] = run.status.name;
          final app = runtime.chat.appProviders;
          final hour = DateTime.now().hour;
          if (policy.enabled &&
              policy.allowChat &&
              app != null &&
              app.notificationsEnabled &&
              !(app.notifyQuietHours && (hour >= 23 || hour < 7)) &&
              (run.status == OxWorkflowStatus.approval
                  ? app.notifyToolApproval
                  : app.notifyTaskComplete)) {
            final posting = _notice(run);
            _pendingNotices.add(posting);
            unawaited(
              posting.whenComplete(() => _pendingNotices.remove(posting)),
            );
          }
        }
      }
      final done = _done[batch.key];
      if (batch.value.isEmpty && done != null && !done.isCompleted) {
        done.complete();
      }
    }
  }

  Future<void> _notice(OxWorkflowRun run) async {
    try {
      noticeState = await _channel.invokeMethod<String>('notice', {
        'run': run.id,
        'status': run.status.label,
      });
    } on PlatformException catch (e) {
      noticeState = e.message;
    }
    if (!_closed && noticeState != null) {
      store.recordNotice(run.id, noticeState!);
    }
  }

  Future<void> rearm({bool force = false}) async {
    if (!_attached || _closed) return;
    final next = store.nextDue();
    if (!force && _configured && _armed == next && scheduleError == null) {
      return;
    }
    _configured = true;
    _armed = next;
    _timer?.cancel();
    if (next != null && _hasUi) {
      final delay = Duration(
        milliseconds: next - DateTime.now().millisecondsSinceEpoch,
      );
      _timer = Timer(delay, () {
        store.collectDue(DateTime.now());
        runtime._wake();
        runtime._scheduleChanged();
        unawaited(rearm(force: true));
      });
    }
    if (_android) {
      try {
        await _channel.invokeMethod<void>('schedule', next);
        scheduleError = null;
      } on MissingPluginException {
        scheduleError = '当前 Android 宿主未提供后台调度。';
      } on PlatformException catch (e) {
        scheduleError = e.message ?? '系统没有接受这次调度。';
      }
    }
  }

  Future<void> updatePolicy(OxWorkflowPolicy value) async {
    store.savePolicy(value);
    if (!value.enabled || !value.allowChat) {
      for (final run in store.openRuns()) {
        if (run.trigger != 'manual') {
          runtime._stop(run.id, OxWorkflowStatus.cancelled, '自动写入会话的授权已关闭。');
        }
      }
    }
    await rearm(force: true);
    if (!_closed) runtime._scheduleChanged();
  }

  void close() {
    _closed = true;
    _timer?.cancel();
    if (!_attached) return;
    runtime.removeListener(_onRunChanged);
    runtime.chat.onHumanTurnAccepted = null;
    if (_android) _channel.setMethodCallHandler(null);
    for (final c in _done.values) {
      if (!c.isCompleted) c.complete();
    }
  }
}
