import 'dart:async';
import 'dart:convert';
import 'package:orionekox/core/services/tools/ox_agent_contact_tool.dart';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_documents.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/harness/harness_digest.dart';
import 'package:orionekox/core/services/ox_notification_sync_service.dart';
import 'package:orionekox/core/services/tools/ox_schedule_follow_up_tool.dart';
import 'package:orionekox/core/services/workflows/ox_follow_up_source.dart';
import 'package:orionekox/core/services/workflows/ox_workflow_store.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

part 'workflow_automation.dart';
part 'workflow_intention.dart';
part 'workflow_follow_up.dart';
part 'workflow_publication.dart';

class OxWorkflowTodayOverview {
  const OxWorkflowTodayOverview({this.active = const [], this.next});

  final List<OxWorkflowTodayRun> active;
  final OxWorkflowTodaySchedule? next;

  OxWorkflowTodayRun? get current => active.firstOrNull;
}

class OxWorkflowTodayRun {
  const OxWorkflowTodayRun({
    required this.id,
    required this.name,
    required this.status,
    required this.sessionId,
    this.startedAt,
    this.isFollowUp = false,
  });

  final String id, name, sessionId;
  final OxWorkflowStatus status;
  final bool isFollowUp;

  /// 已开始的运行取开始时间，排队中的运行取登记时间。
  final DateTime? startedAt;
}

class OxWorkflowTodaySchedule {
  const OxWorkflowTodaySchedule({
    required this.id,
    required this.name,
    required this.scheduledAt,
    this.isFollowUp = false,
  });

  final String id, name;
  final DateTime scheduledAt;
  final bool isFollowUp;
}

class OxWorkflowRuntime extends ChangeNotifier {
  OxWorkflowRuntime(
    this.store,
    this.chat, {
    this.timeout = const Duration(minutes: 5),
  });
  final OxWorkflowStore store;
  final OxChatRuntimeController chat;
  final Duration timeout;
  late final automation = OxWorkflowAutomation(this);
  // Keep the read revision only while the originating user message exists.
  final _contactReads = Expando<String>();
  late final OxAgentContactBinding _contactBinding = (
    available: (agent, session) => store.ownedContact(agent, session) != null,
    execute: _executeContact, feedback: _contactFeedback,
  );
  void Function()? _cancelIntention;
  late final _reminderWriter = scheduleOnce;
  late final _followUpWriter = scheduleFollowUp;
  late final _followUpReader = OxFollowUpReader(readWorkspace: (agent, path) async {
    return _followUpWorkspace(agent, path)?.content;
  });
  late final _publications = _WorkflowPublications(this);
  bool _headless = false, _jobAuthorized = false;
  String? _storageError, _targetError;
  String? get storageError =>
      _targetError ?? _publications.error ?? _storageError;
  bool _closed = false, _scheduled = false, _started = false, _waiting = false;
  OxWorkflowRun? _current;
  String? _observingFollowUp;
  Timer? _deadline, _ownershipTimer;
  bool _ownsRunner = false;
  Map<String, String> _sessionOwners = {};
  Set<String> _availableAgents = {};
  int _selectedIndex = -1;
  final _detached = <({String agent, String session})>{};
  final _unavailable = <String>{};
  Timer? _targetRetry;

  OxWorkflowTodayOverview todayOverview(
    String agentId, {
    required DateTime now,
  }) {
    if (chat.appProviders?.activeAgentById(agentId) == null) {
      return const OxWorkflowTodayOverview();
    }
    final sessions = {
      for (final session in chat.sessions)
        if (session.agentId == agentId) session.id,
    };
    if (sessions.isEmpty) return const OxWorkflowTodayOverview();
    final runs = store.activeRunsForAgent(
      agentId,
      sessions: sessions,
      now: now,
    );
    final active = List<OxWorkflowTodayRun>.unmodifiable(
      runs.map((run) {
        final started = run.startedMs ?? run.createdMs;
        return OxWorkflowTodayRun(
          id: run.id,
          name: run.name,
          status: run.status,
          isFollowUp: run.followUp != null,
          sessionId: run.session!,
          startedAt: started == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(started),
        );
      }),
    );
    final next = store.nextScheduledRuleForAgent(
      agentId,
      sessions: sessions,
      now: now,
    );
    return OxWorkflowTodayOverview(
      active: active,
      next: next == null
          ? null
          : OxWorkflowTodaySchedule(
              id: next.id,
              name: next.name,
              scheduledAt: DateTime.fromMillisecondsSinceEpoch(next.nextMs!),
              isFollowUp: next.followUp != null,
            ),
    );
  }

  bool _acquire() {
    if (_ownsRunner) return true;
    if (!store.acquireRunner()) {
      _ownershipTimer ??= Timer.periodic(
        const Duration(seconds: 1),
        (_) => _wake(),
      );
      return false;
    }
    _ownershipTimer?.cancel();
    _ownershipTimer = null;
    _ownsRunner = true;
    return true;
  }

  Future<void> initialize({
    Future<String?> Function()? readLegacy,
    bool headless = false,
  }) async {
    if (_started) return;
    _headless = headless;
    _started = true;
    chat.appProviders?.onWorkflowBackupRestored = _backupRestored;
    chat.appProviders?.agentContact = _contactBinding;
    chat.appProviders?.onScheduleReminder = _reminderWriter;
    chat.appProviders?.onScheduleFollowUp = _followUpWriter;
    chat.appProviders?.addListener(_onAgentsChanged);
    chat.addListener(_onChatChanged);
    try {
      _readOwners();
      _checkStoredTargets();
      if (_acquire()) _recover();
      _publications.attach();
      _wake();
      if (readLegacy != null || Platform.isAndroid) {
        final raw =
            await (readLegacy?.call() ??
                const MethodChannel('orionekox/storage')
                    .invokeMethod<String>('getLegacyWorkflows'));
        if (_closed) return;
        if (raw != null && raw.isNotEmpty) {
          await store.importJavaInstallation(raw);
        }
      }
    } on MissingPluginException {
      // 桌面宿主没有旧 Android 偏好。
    } catch (error) {
      if (_targetError == null) _storageError = '无法读取工作流：$error';
    }
    if (!_closed) notifyListeners();
  }

  void _backupRestored(Map<String, dynamic>? state) {
    if (_closed) return;
    if (state != null) chat.refreshWorkflowSessions(state);
    _readOwners();
    _checkStoredTargets();
    _publications.collect();
    unawaited(automation.rearm(force: true));
    notifyListeners();
  }

  void _recover() {
    for (final run in store.openRuns()) {
      if (run.status == OxWorkflowStatus.queued) continue;
      if (run.followUp != null) {
        if (_completeSavedFollowUp(run)) continue;
        if (_headless && run.trigger == 'manual') continue;
        if (run.followUpDigest != null && _current == null &&
            (run.startedMs ?? 0) + timeout.inMilliseconds >
                DateTime.now().millisecondsSinceEpoch) {
          _current = run;
          _armDeadline(run);
        } else {
          store.finish(
            run.id,
            OxWorkflowStatus.interrupted,
            detail: '上次检查中断，未保存更新。',
          );
        }
        continue;
      }
      final task = _task(run);
      final reply = chat.notificationMessage(task);
      if (chat.runningNotificationTask == task) {
        // Harness 可恢复同一宿主回执，继续观察原有轮次。
        _current = run;
        _armDeadline(run);
      } else if (reply == null ||
          !_recordTerminal(run, reply, recovering: true)) {
        chat.cancelWorkflowTurn(task);
        store.finish(
          run.id,
          OxWorkflowStatus.interrupted,
          text: _body(reply),
          detail: '上次运行中断，未收到完整的会话回执。',
        );
      }
    }
  }

  OxWorkflowRun start(String id) {
    _applyTargetChanges();
    final rule = store.rule(id);
    if (rule != null &&
        rule.session != null &&
        chat.appProviders?.activeAgentById(rule.agent) == null) {
      throw StateError('所属 Agent 不可用，请先恢复 Agent。');
    }
    final run = store.enqueue(id);
    notifyListeners();
    _wake();
    return run;
  }

  OxWorkflowRule save({
    OxWorkflowRule? original,
    required String name,
    required String agent,
    required String? session,
    required String prompt,
    required OxWorkflowTrigger trigger,
    int minutes = 0,
    bool enabled = true,
    bool grantContact = false,
    int maxContacts = 1,
    OxContactMode mode = OxContactMode.interval,
    bool earlyContact = false,
  }) {
    _applyTargetChanges();
    if (!chat.sessions.any((s) => s.id == session && s.agentId == agent) ||
        chat.appProviders?.activeAgentById(agent) == null) {
      throw StateError('所属 Agent 或会话已不可用。');
    }
    final rule = store.save(
      original: original,
      name: name,
      agent: agent,
      session: session,
      prompt: prompt,
      trigger: trigger,
      minutes: minutes,
      enabled: enabled,
      grantContact: grantContact, maxContacts: maxContacts, mode: mode,
      earlyContact: earlyContact,
      existingPublications: _publications.existing,
    );
    if (original != null && original.revision == rule.revision) return rule;
    final current = _current;
    if (current?.trigger == OxWorkflowTrigger.idle.name &&
        current!.rule == rule.id) {
      _stop(current.id, OxWorkflowStatus.cancelled, '主动联系设置已修改。');
    }
    unawaited(automation.rearm());
    notifyListeners();
    return rule;
  }

  OxWorkflowRule scheduleOnce({
    required String name,
    required String agent,
    required String session,
    required String prompt,
    required DateTime at,
    String? sourceKey,
  }) {
    if (_closed || _headless) {
      throw StateError('请打开应用后预约提醒。');
    }
    _applyTargetChanges();
    if (chat.appProviders?.activeAgentById(agent) == null ||
        !chat.sessions.any((value) => value.id == session && value.agentId == agent)) {
      throw StateError('所属 Agent 或会话已不可用。');
    }
    final rule = store.scheduleOnce(
      name: name,
      agent: agent,
      session: session,
      prompt: prompt,
      at: at,
      sourceKey: sourceKey,
    );
    unawaited(automation.rearm());
    notifyListeners();
    return rule;
  }

  void remove(OxWorkflowRule rule) {
    store.remove(rule);
    unawaited(automation.rearm());
    notifyListeners();
  }

  OxChatTaskRef _task(OxWorkflowRun run) => (
    agent: run.agent,
    session: run.session!,
    turn: run.questionId,
    message: run.replyId,
  );

  bool hasContactNotice(OxChatTaskRef task) {
    final run = _current;
    return run != null && run.trigger == OxWorkflowTrigger.idle.name &&
        _task(run) == task;
  }

  OxChatTaskRef? chatTarget(OxWorkflowRun run) {
    if (run.session == null) return null;
    final task = _task(run);
    return chat.notificationMessage(task) == null ? null : task;
  }

  String? _body(OxChatMessage? reply) => reply == null
      ? null
      : (reply.rawMarkdown.isNotEmpty ? reply.rawMarkdown : reply.text);

  void cancel(String id) => _stop(id, OxWorkflowStatus.cancelled, '用户取消了这次运行。');

  void _stop(String id, OxWorkflowStatus status, String reason) {
    final run = store.run(id);
    if (run == null || !run.status.active) return;
    final task = _task(run);
    if (_completeSavedFollowUp(run) || store.finish(
      id,
      status,
      text: _body(chat.notificationMessage(task)),
      detail: reason,
    )) {
      chat.cancelWorkflowTurn(task);
      if (_current?.id == id) _release();
      notifyListeners();
      _wake();
    }
  }

  void _armDeadline(OxWorkflowRun run) {
    _ownershipTimer ??= Timer.periodic(
      const Duration(seconds: 1),
      (_) => _wake(),
    );
    _deadline?.cancel();
    final since = run.startedMs ?? DateTime.now().millisecondsSinceEpoch;
    final left = Duration(
      milliseconds:
          since +
          timeout.inMilliseconds -
          DateTime.now().millisecondsSinceEpoch,
    );
    _deadline = Timer(
      left,
      () => _stop(run.id, OxWorkflowStatus.interrupted, '运行超时，已停止本轮。'),
    );
  }

  void _scheduleChanged() {
    if (!_closed) notifyListeners();
  }

  Map<String, String> _owners() => {
    for (final s in chat.sessions) s.id: s.agentId,
  };
  Set<String> _agents() => {...?chat.appProviders?.agents.map((a) => a.id)};

  void _readOwners() {
    _sessionOwners = _owners();
    _availableAgents = _agents();
    _selectedIndex = chat.sessions.indexWhere(
      (s) => s.id == chat.activeSessionId,
    );
  }

  void _checkStoredTargets() {
    final targets = store.boundTargets();
    _detached.addAll(
      targets.where((t) => _sessionOwners[t.session] != t.agent),
    );
    _unavailable.addAll(
      targets.map((t) => t.agent).where((id) => !_availableAgents.contains(id)),
    );
    _applyTargetChanges();
  }

  void _onAgentsChanged() {
    final current = _agents();
    if (setEquals(_availableAgents, current)) return;
    final gone = _availableAgents.difference(current);
    _availableAgents = current;
    _unavailable.addAll(gone);
    _targetsChanged();
  }

  void _applyTargetChanges() {
    if (_detached.isEmpty && _unavailable.isEmpty) return;
    final run = _current;
    final stop =
        run != null &&
        (_unavailable.contains(run.agent) ||
            _detached.contains((agent: run.agent, session: run.session)));
    try {
      store.withdrawTargets(
        detached: _detached,
        unavailableAgents: _unavailable,
      );
    } catch (error) {
      _targetError = '无法更新工作流归属：$error';
      _targetRetry ??= Timer(const Duration(seconds: 1), () {
        _targetRetry = null;
        _targetsChanged();
      });
      rethrow;
    } finally {
      if (stop) {
        chat.cancelWorkflowTurn(_task(run));
        _release();
      }
    }
    _targetRetry?.cancel();
    _targetRetry = null;
    _targetError = null;
    _detached.clear();
    _unavailable.clear();
    _wake();
    unawaited(automation.rearm());
  }

  void _targetsChanged() {
    try {
      _applyTargetChanges();
    } catch (_) {
      // 已保留待写入的归属变化，下次执行前会重试。
    }
    notifyListeners();
  }

  void _onChatChanged() {
    final sessions = chat.sessions;
    final selected = _selectedIndex >= 0 && _selectedIndex < sessions.length
        ? sessions[_selectedIndex]
        : null;
    // 普通流式回复只需检查当前会话。增删、改绑及备份恢复时才重读归属。
    if (sessions.length != _sessionOwners.length ||
        selected?.id != chat.activeSessionId ||
        selected?.agentId != _sessionOwners[chat.activeSessionId]) {
      final current = _owners();
      final detached = {
        for (final old in _sessionOwners.entries)
          if (old.value != current[old.key])
            (agent: old.value, session: old.key),
      };
      _sessionOwners = current;
      _selectedIndex = sessions.indexWhere((s) => s.id == chat.activeSessionId);
      if (detached.isNotEmpty) {
        _detached.addAll(detached);
        _targetsChanged();
      }
    }
    if (_current != null || _waiting) _wake();
  }

  void _wake() {
    if (_scheduled || _closed) return;
    _scheduled = true;
    scheduleMicrotask(() {
      _scheduled = false;
      if (_closed) return;
      try {
        _advance();
      } catch (error) {
        if (_targetError == null) _storageError = '无法更新工作流：$error';
        notifyListeners();
      }
    });
  }

  void _advance() {
    if (_headless && !_jobAuthorized) return;
    _applyTargetChanges();
    if (!_ownsRunner) {
      if (store.openRuns().isEmpty) return;
      if (!_acquire()) return;
      _recover();
    }
    final current = _current;
    if (current != null) {
      if (store.run(current.id)?.status.active != true) {
        chat.cancelWorkflowTurn(_task(current));
        _release();
        notifyListeners();
        _wake();
        return;
      }

      if (current.followUp != null) {
        if (_observingFollowUp != current.id && !chat.followUpWriteBusy &&
            (!_headless || automation._includedInJob(current.id))) {
          unawaited(_sendFollowUp(current));
        }
        return;
      }

      final reply = chat.notificationMessage(_task(current));
      if (reply == null) {
        if (!chat.sessions.any(
              (s) => s.id == current.session && s.agentId == current.agent,
            ) ||
            chat.appProviders?.activeAgentById(current.agent) == null) {
          _stop(current.id, OxWorkflowStatus.interrupted, '所属 Agent 或会话已不可用。');
        }
        return;
      }
      if (!_recordTerminal(current, reply)) return;
      _release();
      notifyListeners();
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    var skipped = false;
    final queued = <OxWorkflowRun>[];
    for (final run in store.openRuns().where(
      (run) =>
          run.status == OxWorkflowStatus.queued &&
          (!_headless || run.trigger != 'manual'),
    )) {
      final event = run.publication;
      final onceExpiry = run.trigger == OxWorkflowTrigger.once.name
          ? store.rule(run.rule)?.onceExpiresMs
          : null;
      if (event != null && event.expiresMs <= now) {
        skipped |= store.finish(
          run.id,
          OxWorkflowStatus.skipped,
          detail: '作品发布事件已过期。',
        );
      } else if (onceExpiry != null && onceExpiry <= now) {
        skipped |= store.finish(
          run.id,
          OxWorkflowStatus.skipped,
          detail: '一次性提醒已过期。',
        );
      } else {
        queued.add(run);
      }
    }
    if (skipped) notifyListeners();
    _waiting = queued.isNotEmpty;
    if (!_waiting) {
      _ownershipTimer?.cancel();
      _ownershipTimer = null;
      store.releaseRunner();
      _ownsRunner = false;
      return;
    }
    // 工作流不能使同一会话里仍待用户答复的工具审批过期。
    Map<String, dynamic>? committed;
    for (final next in queued) {
      if (next.followUp != null) {
        if (_headless && !automation._includedInJob(next.id)) continue;
      } else if (chat.activeOperationToken != null || chat.isCompacting ||
          chat.hasPendingApproval(next.session!)) {
        continue;
      }
      if (next.trigger == OxWorkflowTrigger.once.name &&
          (store.onceWait(next, DateTime.now()) != null ||
              (_headless && !automation._includedInJob(next.id)))) {
        continue;
      }
      if (next.publication != null) {
        if (_publications.waitingForSource(next) ||
            (_headless && !automation._includedInJob(next.id))) {
          continue;
        }
        final reason = _publications.rejection(
          next,
          () => committed ??= _publications.readState(),
        );
        if (reason != null) {
          store.finish(next.id, OxWorkflowStatus.skipped, detail: reason);
          notifyListeners();
          continue;
        }
        final wait = store.publicationWait(next, DateTime.now());
        if (wait != null) {
          if (store.recordPublicationWait(next.id, wait.reason)) {
            notifyListeners();
          }
          continue;
        }
      }
      if (_headless && next.trigger == OxWorkflowTrigger.idle.name &&
          !automation._includedInJob(next.id)) {
        continue;
      }
      if (next.trigger == OxWorkflowTrigger.idle.name &&
          automation._composing == next.session) {
        store.deferContact(next.id);
        notifyListeners();
        continue;
      }
      if (!store.claim(next.id)) {
        notifyListeners();
        continue;
      }
      _current = store.run(next.id)!;
      _armDeadline(_current!);
      notifyListeners();
      final started = _current!;
      unawaited(started.followUp == null ? _send(started) : _sendFollowUp(started));
      return;
    }
    if (store.openRuns().isEmpty) _wake();
  }

  Future<void> _send(OxWorkflowRun run) async {
    final task = _task(run);
    Object? error;
    try {
      if (run.trigger == 'idle' && store.contactMode(run.rule) != OxContactMode.interval) {
        await _checkIntention(run);
      } else {
        await chat.sendWorkflowMessage(run.message!, task, contact: run.trigger == 'idle');
      }
    } catch (failure) {
      error = failure;
    }
    if (_closed || _current?.id != run.id) return;
    final reply = chat.notificationMessage(task);
    if (reply == null || error != null) {
      final reason =
          error?.toString() ??
          (!chat.sessions.any(
                    (s) => s.id == run.session && s.agentId == run.agent,
                  ) ||
                  chat.appProviders?.activeAgentById(run.agent) == null
              ? '所属 Agent 或会话已不可用。'
              : chat.errorForSession(run.session!) ?? '未能发起本轮会话。');
      store.finish(
        run.id,
        OxWorkflowStatus.failed,
        text: _body(reply),
        detail: reason,
      );
      chat.cancelWorkflowTurn(task);
      _release();
      notifyListeners();
    }
    _wake();
  }

  bool _recordTerminal(
    OxWorkflowRun run,
    OxChatMessage reply, {
    bool recovering = false,
  }) {
    if (reply.approvalStatus == OxApprovalStatus.pending) {
      if (recovering) return false;
      if (run.status != OxWorkflowStatus.approval) {
        store.awaitingApproval(run.id, true);
        _current = store.run(run.id);
        notifyListeners();
      }
      return false;
    }
    if (reply.deliveryState == 'streaming') {
      if (run.status == OxWorkflowStatus.approval) {
        store.awaitingApproval(run.id, false);
        _current = store.run(run.id);
        notifyListeners();
      }
      return false;
    }
    var status = switch (reply.deliveryState) {
      'sent' when reply.approvalStatus == OxApprovalStatus.timeout =>
        OxWorkflowStatus.interrupted,
      'sent' => OxWorkflowStatus.succeeded,
      'interrupted' => OxWorkflowStatus.interrupted,
      _ => OxWorkflowStatus.failed,
    };
    final receiptMissing =
        (run.publication != null || run.trigger == OxWorkflowTrigger.once.name ||
            run.trigger == OxWorkflowTrigger.idle.name) &&
        status == OxWorkflowStatus.succeeded &&
        !_publications.hasSentReceipt(run, reply);
    if (receiptMissing) status = OxWorkflowStatus.interrupted;
    final emptyContact = run.trigger == OxWorkflowTrigger.idle.name &&
        status == OxWorkflowStatus.succeeded && reply.text.trim().isEmpty;
    if (emptyContact) status = OxWorkflowStatus.failed;
    store.finish(
      run.id,
      status,
      text: _body(reply),
      detail: emptyContact ? '未收到消息正文。' : receiptMissing
          ? '已收到回复，会话回执尚未保存。'
          : status == OxWorkflowStatus.succeeded
          ? ''
          : reply.harnessError.isNotEmpty
          ? reply.harnessError
          : reply.providerEndLabel ??
                (reply.approvalStatus == OxApprovalStatus.timeout
                    ? '此工具审批已过期。'
                    : chat.errorForSession(run.session!) ?? '会话未完成。'),
    );
    return true;
  }

  void _release() {
    _cancelIntention?.call();
    _cancelIntention = null;
    _deadline?.cancel();
    _deadline = null;
    _current = null;
  }

  @override
  void dispose() {
    _closed = true;
    if (chat.appProviders?.agentContact == _contactBinding) {
      chat.appProviders?.agentContact = null;
    }
    if (identical(chat.appProviders?.onScheduleReminder, _reminderWriter)) {
      chat.appProviders?.onScheduleReminder = null;
    }
    if (identical(chat.appProviders?.onScheduleFollowUp, _followUpWriter)) {
      chat.appProviders?.onScheduleFollowUp = null;
    }
    if (chat.appProviders?.onWorkflowBackupRestored == _backupRestored) {
      chat.appProviders?.onWorkflowBackupRestored = null;
    }
    automation.close();
    _publications.close();
    if (_started) {
      chat.appProviders?.removeListener(_onAgentsChanged);
      chat.removeListener(_onChatChanged);
    }
    _release();
    _targetRetry?.cancel();
    _ownershipTimer?.cancel();
    store.close();
    super.dispose();
  }
}
