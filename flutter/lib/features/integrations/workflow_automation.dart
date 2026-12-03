part of 'workflow_runtime.dart';

/// 同一套到期判断供当前界面、桌面定时器和 Android 系统作业调用。
class OxWorkflowAutomation {
  OxWorkflowAutomation(this.runtime);
  final OxWorkflowRuntime runtime;
  static const _channel = MethodChannel('orionekox/workflows');
  bool _closed = false, _attached = false, _hasUi = false;
  Timer? _timer;
  String? scheduleError, noticeState;
  int? _armed, _armedLocal;
  int _jobRetryAfter = 0;
  bool _configured = false;
  void Function()? showUi;
  void Function(OxChatTaskRef)? openChat;
  String? _pendingOpen;
  final _batches = <String, Set<String>>{};
  final _noticeStatus = <String, String>{};
  final _pendingNotices = <Future<void>>{};
  final _scheduledNotices = <String>{};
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
    runtime.chat.onHumanTurnAccepted = (owner) {
      try {
        final current = runtime._current;
        if (current?.trigger == 'idle' &&
            current!.agent == owner.agent &&
            current.session == owner.session) {
          runtime.cancel(current.id);
        }
        store.humanTurn(owner.agent, session: owner.session);
        runtime._scheduleChanged();
        runtime._wake();
        unawaited(rearm());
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
            final batch = _batches[tag];
            for (final id in batch?.toList() ?? <String>[]) {
              final run = store.run(id);
              if (run?.status == OxWorkflowStatus.queued &&
                  (run?.publication != null ||
                      run?.trigger == OxWorkflowTrigger.once.name ||
                      run?.trigger == OxWorkflowTrigger.idle.name)) {
                batch!.remove(id);
              } else {
                runtime._stop(id, OxWorkflowStatus.interrupted, '系统已停止本次后台作业。');
              }
            }
            _onRunChanged();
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
      _drainScheduledNotices();
    }
  }

  String? get _composing {
    final chat = runtime.chat;
    return chat.currentDraft.isNotEmpty || chat.pendingAttachments.isNotEmpty ||
            chat.currentQuote != null
        ? chat.activeSessionId
        : null;
  }

  Future<void> foregroundOpened() async {
    if (_hasUi || _closed) return;
    _hasUi = true;
    if (runtime._headless) runtime.chat.resumeRetainedHarnessTurn();
    runtime._headless = false;
    runtime._publications.collect();
    final launch = DateTime.now().microsecondsSinceEpoch.toString();
    store.collectDue(DateTime.now(), startup: launch, composing: _composing);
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
      final delayed = DateTime.now().add(const Duration(minutes: 5));
      _jobRetryAfter = delayed.millisecondsSinceEpoch;
      runtime._publications.collect();
      store.collectDue(DateTime.now(), composing: _composing);
      _batches[tag] = {
        for (final run in store.openRuns())
          if (run.trigger != 'manual' && !_runMustWait(run)) run.id,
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

  bool _runMustWait(OxWorkflowRun run) {
    if (run.status != OxWorkflowStatus.queued) return false;
    final now = DateTime.now();
    final once = run.trigger == OxWorkflowTrigger.once.name;
    final contact = run.trigger == OxWorkflowTrigger.idle.name;
    if (!once && !contact && run.publication == null) {
      return false;
    }
    if (once &&
        (store.rule(run.rule)?.onceExpiresMs ?? 0) <= now.millisecondsSinceEpoch) {
      return false;
    }
    return (once
            ? store.onceWait(run, now) != null
            : !contact && (store.publicationWait(run, now) != null ||
                runtime._publications.waitingForSource(run))) ||
        (runtime._current == null &&
            runtime.chat.activeOperationToken != null) ||
        runtime.chat.isCompacting ||
        (runtime._current == null &&
            runtime.chat.hasPendingApproval(run.session!)) ||
        (runtime._headless && runtime.chat.hasSavedHarnessTurn);
  }

  bool _includedInJob(String run) =>
      _batches.values.any((batch) => batch.contains(run));

  void _onRunChanged() {
    _drainScheduledNotices();
    for (final batch in _batches.entries) {
      for (final id in batch.value.toList()) {
        final run = store.run(id);
        if (run == null || !run.status.active || _runMustWait(run)) {
          batch.value.remove(id);
        }
        if (run != null &&
            !_hasUi &&
            run.followUp == null &&
            ((run.trigger != OxWorkflowTrigger.once.name && run.trigger != 'idle') ||
                (run.status == OxWorkflowStatus.approval && runtime.chatTarget(run) != null)) &&
            (run.status == OxWorkflowStatus.approval || !run.status.active) &&
            _noticeStatus[id] != run.status.name) {
          _noticeStatus[id] = run.status.name;
          final app = runtime.chat.appProviders;
          final hour = DateTime.now().hour;
          if ((policy.enabled ||
                  run.trigger == 'idle' && store.contactEnabled(run.rule)) &&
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
    unawaited(rearm());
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
      store.recordNotice(
        run.id,
        noticeState!,
        expectedStatus: run.trigger == OxWorkflowTrigger.once.name ? run.status : null,
      );
    }
  }

  void _drainScheduledNotices() {
    if (!_android || !_attached || _closed) return;
    for (final run in [
      ...store.pendingReminderNotices(),
      ...store.pendingContactNotices(),
      ...store.pendingFollowUpNotices(),
    ]) {
      if (!_scheduledNotices.add(run.id)) continue;
      final posting = _sendScheduledNotice(run).catchError((Object _) {
        if (!_closed) noticeState = '无法保存通知回执。';
      });
      _pendingNotices.add(posting);
      unawaited(posting.whenComplete(() {
        _scheduledNotices.remove(run.id);
        _pendingNotices.remove(posting);
      }));
    }
  }

  Future<void> _sendScheduledNotice(OxWorkflowRun run) async {
    final app = runtime.chat.appProviders;
    final rule = store.rule(run.rule);
    final now = DateTime.now();
    final task = runtime.chatTarget(run);
    final reply = task == null ? null : runtime.chat.notificationMessage(task);
    final followUp = run.followUp != null;
    final contact = run.trigger == OxWorkflowTrigger.idle.name;
    final label = contact ? '消息' : followUp ? '更新' : '提醒';
    final saved = followUp
        ? runtime._hasSavedFollowUp(run)
        : reply != null && runtime._publications.hasSentReceipt(run, reply);
    String info;
    if (rule == null || !saved) {
      info = '所属规则或会话回执已不可用';
    } else if (followUp && (!rule.enabled || run.trigger == 'manual')) {
      info = rule.enabled ? '手动检查的更新已保存到会话' : '跟进已暂停';
    } else if (contact && (!rule.enabled ||
        rule.trigger != OxWorkflowTrigger.idle || rule.agent != run.agent ||
        rule.session != run.session || store.contactCount(rule.id) == 0 ||
        !store.contactEnabled(rule.id) ||
        now.millisecondsSinceEpoch - (run.endedMs ?? 0) > 3600000)) {
      info = '消息已保存到会话，已结束通知';
    } else if (!contact && !followUp &&
        now.millisecondsSinceEpoch >= (rule.onceExpiresMs ?? 0)) {
      info = '通知时段已结束';
    } else if (!policy.enabled && !contact || !policy.allowChat ||
        app == null || !app.notificationsEnabled || !app.notifyTaskComplete) {
      info = '$label已保存到会话，通知已关闭';
    } else if (contact && _composing == run.session) {
      info = '消息已保存到会话，正在编辑时不通知';
    } else if ((contact && policy.quiet(now.hour)) ||
        (app.notifyQuietHours && (now.hour >= 23 || now.hour < 7))) {
      info = '$label已保存到会话，当前为通知免打扰时段';
    } else {
      try {
        info = await _channel.invokeMethod<String>('notice', {
          'run': run.id,
          'status': run.status.label,
          if (contact) ...{
            'proactive': true,
            'agentName': app.activeAgentById(run.agent)?.name,
          } else if (followUp) 'followUp': true else 'reminder': true,
        }) ?? '系统未返回通知回执';
      } on MissingPluginException {
        info = '系统通知通道暂不可用';
      } on PlatformException catch (error) {
        info = error.message ?? '系统通知未发送';
      }
    }
    if (!_closed) {
      store.recordNotice(run.id, info, expectedStatus: OxWorkflowStatus.succeeded);
    }
  }

  Future<void> rearm({bool force = false}) async {
    if (!_attached || _closed) return;
    final timed = store.nextDue();
    int? job, review;
    final now = DateTime.now();
    final settings = policy;
    if (settings.allowChat && (settings.enabled || store.scopedContacts > 0)) {
      for (final run in store.openRuns()) {
        if (!settings.enabled && !store.contactEnabled(run.rule)) continue;
        final event = run.publication;
        final recovery = max(
          (run.createdMs ?? now.millisecondsSinceEpoch) +
              const Duration(seconds: 30).inMilliseconds,
          _jobRetryAfter,
        );
        final expires = run.trigger == OxWorkflowTrigger.once.name &&
                run.status == OxWorkflowStatus.queued
            ? store.rule(run.rule)?.onceExpiresMs
            : null;
        if (expires != null) {
          final wait = store.onceWait(run, now);
          review = _earliest(review, wait?.reconsiderMs ?? expires);
          job = _earliest(job, wait?.reconsiderMs ?? min(recovery, expires));
        }
        if (run.trigger == OxWorkflowTrigger.idle.name &&
            run.status == OxWorkflowStatus.queued) {
          // A job can end before claiming the queued contact.
          job = _earliest(job, recovery);
        }
        if (event == null) continue;
        if (run.status == OxWorkflowStatus.queued) {
          final wait = store.publicationWait(run, now);
          review = _earliest(review, wait?.reconsiderMs ?? event.expiresMs);
          job = _earliest(
            job,
            wait?.reconsiderMs ?? min(recovery, event.expiresMs),
          );
        } else {
          job = _earliest(job, recovery);
        }
      }
    }
    final next = _earliest(timed, _android ? job : null);
    final local = _hasUi ? _earliest(timed, review) : null;
    if (!force &&
        _configured &&
        _armed == next &&
        _armedLocal == local &&
        scheduleError == null) {
      return;
    }
    _configured = true;
    _armed = next;
    _armedLocal = local;
    _timer?.cancel();
    if (local != null) {
      final delay = Duration(
        milliseconds: local - DateTime.now().millisecondsSinceEpoch,
      );
      _timer = Timer(delay, () {
        store.collectDue(DateTime.now(), composing: _composing);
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

  int? _earliest(int? a, int? b) => a == null ? b : (b == null ? a : min(a, b));

  Future<void> updatePolicy(OxWorkflowPolicy value) async {
    store.savePolicy(
      value,
      existingPublications: runtime._publications.existing,
    );
    if (!value.enabled || !value.allowChat) {
      for (final run in store.openRuns()) {
        if (run.trigger != 'manual' &&
            !(run.trigger == 'idle' && store.contactEnabled(run.rule))) {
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
