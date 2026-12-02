import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_agent_task_stage.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/services/harness/harness_gui_drafts.dart';
import 'package:orionekox/core/services/harness/harness_transport.dart'
    show OxGuiPermissionUnavailable;
import 'package:orionekox/core/services/harness/ox_gui_activity_monitor.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/settings/ox_data_usage.dart'
    show formatBytes;
import 'package:orionekox/core/widgets/ox_approval_panel.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/widgets/ox_chat_turn_status.dart';
import 'package:orionekox/features/chat/widgets/ox_live_markdown.dart'
    show buildOxReplyMarkdownTheme;
import 'package:ox_chat/ox_chat.dart' show OxEditorialMarkdown;
import 'package:ox_motion/ox_motion.dart';

import 'remote_gui_attachment_preview.dart';
import 'remote_gui_backup_connection_sheet.dart';
import 'remote_harness_agents.dart';

class OxRemoteGuiHandoffSheet extends StatefulWidget {
  const OxRemoteGuiHandoffSheet._(
    this.providers, {
    this.agentId,
    this.shareId,
    this.turnId,
  });

  final OxAppProviders providers;
  final String? agentId, shareId, turnId;

  static Future<void> show(
    BuildContext context,
    OxAppProviders providers, {
    String? agentId,
    String? shareId,
    String? turnId,
  }) => OxSheet.show<void>(
    context,
    title: '从电脑聊天继续',
    bodyHandlesScroll: true,
    child: OxRemoteGuiHandoffSheet._(
      providers,
      agentId: agentId,
      shareId: shareId,
      turnId: turnId,
    ),
  );

  @override
  State<OxRemoteGuiHandoffSheet> createState() =>
      _OxRemoteGuiHandoffSheetState();
}

typedef _ToolActivity = ({String name, bool? failed});

class _GuiApproval {
  _GuiApproval(
    this.share,
    this.turnId,
    this.id,
    this.title,
    this.detail,
    this.stream,
  );

  final OxGuiShare share;
  final String turnId, id, title, detail;
  OxHarnessCall stream;
  bool submitted = false;
  String? error;
}

enum _Disclosure { thinking, tools }

typedef _FollowedShare = ({String agentId, String shareId});

/// 重放从头开始。校验已经显示的前缀，避免重复追加或拼接两个版本。
class _GuiReplayBuffer {
  _GuiReplayBuffer(this._output, {required bool replay})
    : _previous = replay ? _output.toString() : '';

  final StringBuffer _output;
  final String _previous;
  int _checked = 0;

  bool append(String chunk) {
    var overlap = min(_previous.length - _checked, chunk.length);
    if (overlap > 0 && !_previous.startsWith(chunk.substring(0, overlap), _checked)) {
      _output
        ..clear()
        ..write(_previous.substring(0, _checked));
      _checked = _previous.length;
      overlap = 0;
    }
    _checked += overlap;
    if (overlap == chunk.length) return false;
    _output.write(chunk.substring(overlap));
    return true;
  }
}

class _OxRemoteGuiHandoffSheetState extends State<OxRemoteGuiHandoffSheet>
    with WidgetsBindingObserver {
  final _input = TextEditingController();
  final _timeline = ScrollController(keepScrollOffset: false);
  static const _focusAnchor = ValueKey('handoff-target-turn');
  final _reply = StringBuffer();
  final _thinking = StringBuffer();
  final _watchedReply = StringBuffer();
  final _tools = <_ToolActivity>[];
  String? _agentId, _notice;
  String? _turnStatus;
  int _lastProgressSequence = 0;
  OxHarnessConnectionConfig? _config;
  OxHarnessCall? _call;
  OxHarnessCall? _approvalCall;
  OxHarnessCall? _watchCall;
  _GuiApproval? _approval;
  ({String id, OxApprovalPanelState state, String? message})? _approvalOutcome;
  List<OxGuiShare>? _shares;
  OxGuiShare? _share;
  List<OxHarnessContinuation> _turns = const [];
  List<OxGuiRecentMessage> _recentMessages = const [];
  Timer? _shareExpiry;
  bool _recentOpen = false;
  int _nextAfter = 0;
  int? _sendAfter;
  OxGuiHandoffSubmission? _submission;
  OxGuiDraftAttachment? _attachment;
  OxHarnessAttachmentProgress? _attachmentProgress;
  bool _attachmentUnavailable = false;
  ValueNotifier<bool>? _previewScope;
  ValueNotifier<bool>? _backupScope;
  Listenable? _backupRoutes;
  String? _activeBackupEndpoint;
  Timer? _backupNoticeTimer;
  Object? _picker;
  bool _shareUnavailable = false;
  DateTime? _sharesReadAt, _draftUntil;
  String? _draftScope;
  Timer? _draftTimer;
  bool _draftChanged = false;
  _Disclosure? _disclosure;
  bool _sent = false;
  bool _permission = false;
  OxGuiApprovalOrigin? _permissionOrigin;
  bool _following = true;
  bool _canReturnToLatest = false;
  bool _scrollScheduled = false;
  bool _jumping = false;
  String? _focusTurnId;
  OxGuiActivitySource? _activity;
  Object? _followingChange;
  bool _historyRefreshQueued = false;
  Timer? _historyRefreshTimer;
  int _reconnectAttempts = 0;
  bool _recovering = false;
  bool _foreground = true;
  bool _quietRequest = false;
  bool _watched = false;
  String? _watchedTurnId;
  bool _watchedApproval = false;
  OxGuiApprovalOrigin? _watchedApprovalOrigin;
  _FollowedShare? _unavailableTarget;

  List<OxAgentSummary> get _agents =>
      remoteHarnessAgents(widget.providers, requireAuth: true);
  bool get _busy => _call != null;
  bool get _remoteRunning => _turns.lastOrNull?.status == 'running';
  bool get _retry => _submission != null && !_sent && !_attachmentUnavailable;
  bool get _shareAvailable =>
      !_shareUnavailable && _draftUntil?.isAfter(DateTime.now()) == true;
  bool get _hasPairedConnection => _config?.pairedDeviceToken != null;
  bool get _canEditAttachment =>
      _share?.supportsAttachment == true &&
      _shareAvailable &&
      !_busy &&
      _picker == null &&
      _submission == null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.providers.addListener(_configurationChanged);
    widget.providers.guiActivity.addListener(_activityChanged);
    _timeline.addListener(_positionChanged);
    try {
      widget.providers.guiHandoffDrafts.pruneExpired();
    } on Exception {
      // 选择对话时单独读取对应草稿。
    }
    if (widget.agentId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_openTarget());
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.providers.removeListener(_configurationChanged);
    widget.providers.guiActivity.removeListener(_activityChanged);
    _backupRoutes?.removeListener(_backupRouteChanged);
    _backupNoticeTimer?.cancel();
    _flushDraft();
    _detach();
    _previewScope?.value = false;
    _backupScope?.value = false;
    _shareExpiry?.cancel();
    _historyRefreshTimer?.cancel();
    _picker = null;
    _input.dispose();
    _timeline.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _foreground = false;
      _cancelHistoryTimer();
      _flushDraft(report: true);
      if (_watchCall != null) {
        _detachWatch();
        _watched = false;
        _clearWatchedApproval();
      }
    } else if (state == AppLifecycleState.resumed && !_foreground) {
      _foreground = true;
      if (_share != null && !_shareUnavailable) {
        if (_shareAvailable) {
          _historyRefreshQueued = true;
          _scheduleActivityRefresh(immediate: true);
        } else {
          _expireShare();
        }
      } else if (_canRetryOriginalShareList) {
        unawaited(_openTarget());
      }
    }
  }

  void _editDraft() {
    setState(() => _draftChanged = true);
    _draftTimer?.cancel();
    _draftTimer = Timer(
      const Duration(milliseconds: 450),
      () => _flushDraft(report: true),
    );
  }

  void _saveDraft(OxGuiHandoffDraft draft) {
    final scope = _draftScope;
    final until = _draftUntil;
    if (scope == null || until == null) return;
    widget.providers.guiHandoffDrafts.write(scope, draft, until);
    _draftChanged = false;
  }

  void _flushDraft({bool report = false}) {
    _draftTimer?.cancel();
    _draftTimer = null;
    if (!_draftChanged || _submission != null) return;
    try {
      _saveDraft((
        text: _input.text,
        submission: null,
        attachment: _attachment,
      ));
    } on Exception catch (error) {
      if (report && mounted) {
        setState(() {
          _notice = error is FormatException
              ? '本机草稿未保存。请缩短消息后重试。'
              : '本机草稿未保存。请检查存储空间后重试。';
        });
      }
    }
  }

  void _detach() {
    final call = _call;
    _call = null;
    _quietRequest = false;
    _attachmentProgress = null;
    call?.detach();
    _detachWatch();
    _clearApproval();
  }

  void _detachWatch() {
    final call = _watchCall;
    _watchCall = null;
    call?.detach();
  }

  void _stopWaitingForAttachment() {
    if (!_busy || _attachmentProgress == null) return;
    setState(() {
      _detach();
      _notice = '已停止等待，消息和附件已保留。';
    });
  }

  void _leaveShare() {
    _flushDraft();
    _detach();
    _previewScope?.value = false;
    _backupScope?.value = false;
    _share = null;
    _focusTurnId = null;
    _activity = null;
    _followingChange = null;
    _clearHistoryRefresh();
    _unavailableTarget = null;
    _watched = false;
    _watchedTurnId = null;
    _clearWatchedApproval();
    _watchedReply.clear();
    _draftScope = null;
    _draftUntil = null;
    _shareExpiry?.cancel();
    _shareExpiry = null;
    _shareUnavailable = false;
    _attachment = null;
    _picker = null;
    _draftChanged = false;
    _turns = const [];
    _clearRecent();
    _nextAfter = 0;
    _sendAfter = null;
    _following = true;
    _canReturnToLatest = false;
    _clearSubmission();
    _input.clear();
    _notice = null;
  }

  void _clearRecent() {
    _recentMessages = const [];
    _recentOpen = false;
  }

  void _showRecent(List<OxGuiRecentMessage> rows) {
    if (rows.isEmpty || !_shareAvailable) {
      _clearRecent();
      return;
    }
    _recentMessages = rows;
  }

  void _expireShare() {
    if (!mounted) return;
    setState(() {
      _detach();
      _invalidateShare();
      _notice = '这条共享对话已到期，请回到列表。';
    });
  }

  void _invalidateShare() {
    if (_share == null) return;
    _detachWatch();
    _watchedReply.clear();
    _clearTurnProgress();
    _clearHistoryRefresh();
    _watched = false;
    _watchedTurnId = null;
    _clearWatchedApproval();
    _turns = const [];
    _nextAfter = 0;
    _previewScope?.value = false;
    _backupScope?.value = false;
    _shareExpiry?.cancel();
    _shareUnavailable = true;
    _sendAfter = null;
    _picker = null;
    _clearRecent();
    if (_attachment != null) {
      _forgetAttachment();
      _clearSubmission();
    }
  }

  void _forgetAttachment() {
    final attachment = _attachment;
    if (attachment == null) return;
    _attachment = null;
    try {
      _saveDraft((text: _input.text, submission: null, attachment: null));
    } on Exception {
      widget.providers.guiHandoffDrafts.discardAttachment(attachment);
      _draftChanged = true;
    }
  }

  void _showShareList() {
    FocusScope.of(context).unfocus();
    setState(_leaveShare);
  }

  void _observeBackupRoute() {
    _backupRoutes?.removeListener(_backupRouteChanged);
    _backupRoutes = _hasPairedConnection
        ? widget.providers.harnessService.guiBackupRouteChanges
        : null;
    _backupRoutes?.addListener(_backupRouteChanged);
    _backupRouteChanged();
  }

  void _clearBackupNotice() {
    _activeBackupEndpoint = null;
    _backupNoticeTimer?.cancel();
    _backupNoticeTimer = null;
  }

  void _backupRouteChanged() {
    final config = _config;
    if (!mounted || config == null || !_hasPairedConnection) return;
    final endpoint = widget.providers.harnessService.activeGuiBackupEndpoint(
      config,
    );
    if (endpoint == _activeBackupEndpoint) return;
    setState(() {
      _clearBackupNotice();
      _activeBackupEndpoint = endpoint;
      if (endpoint != null) {
        _backupNoticeTimer = Timer(const Duration(seconds: 3), () {
          if (mounted) setState(() => _backupNoticeTimer = null);
        });
      }
    });
  }

  Widget _backupAction({bool enabled = true}) => OxIconButton(
    icon: Icons.link_rounded,
    semanticLabel: '备用连接',
    tooltip: '备用连接',
    onPressed: enabled ? _openGuiBackupConnection : null,
  );

  Future<void> _openGuiBackupConnection() async {
    final config = _config;
    final agentId = _agentId;
    final share = _share;
    if (config == null ||
        agentId == null ||
        !_hasPairedConnection ||
        _backupScope != null ||
        (share != null && !_shareAvailable)) {
      return;
    }
    final parentRoute = ModalRoute.of(context);
    final scope = ValueNotifier(true);
    _backupScope = scope;
    bool current() {
      if (!mounted ||
          !scope.value ||
          !identical(_backupScope, scope) ||
          _agentId != agentId ||
          !identical(_config, config) ||
          !identical(_share, share) ||
          (share != null && !_shareAvailable) ||
          widget.providers.persistence?.hasPendingUnlock == true) {
        return false;
      }
      final agent = widget.providers.activeAgentById(agentId);
      return agent != null &&
          widget.providers.resolveHarnessConfig(agent).memoryBinding ==
              config.memoryBinding;
    }

    var paired = false;
    FocusScope.of(context).unfocus();
    try {
      await OxSheet.show<void>(
        context,
        title: '备用连接',
        child: ValueListenableBuilder<bool>(
          valueListenable: scope,
          builder: (context, available, _) => available
              ? OxGuiBackupConnectionSheet(
                  source: config,
                  service: widget.providers.harnessService,
                  stillCurrent: current,
                  onPaired: () => paired = true,
                )
              : _status(context, '电脑连接或共享对话已变更，请重新打开备用连接。'),
        ),
      );
    } finally {
      final refreshList =
          paired && share == null && current() && parentRoute?.isCurrent == true;
      _backupScope = null;
      scope.dispose();
      if (refreshList) await _refreshShareList();
    }
  }

  Future<void> _openHistoryAttachment(
    OxGuiShare share,
    OxHarnessContinuation turn,
  ) async {
    final config = _config;
    final attachment = turn.attachment;
    if (_previewScope != null ||
        config == null ||
        attachment == null ||
        !identical(_share, share) ||
        !_shareAvailable ||
        !share.supportsAttachmentRead ||
        turn.status != 'completed' ||
        !_turns.contains(turn)) {
      return;
    }
    FocusScope.of(context).unfocus();
    final scope = ValueNotifier(true);
    _previewScope = scope;
    final service = widget.providers.harnessService;
    try {
      await OxSheet.show<void>(
        context,
        title: '附件预览',
        bodyHandlesScroll: true,
        child: OxRemoteGuiAttachmentPreview(
          attachment: attachment,
          scope: scope,
          isAvailable: () =>
              mounted && _shareAvailable && identical(_share, share),
          open: (call) =>
              service.openGuiAttachment(config, share, turn: turn, call: call),
          onAccessDenied: (error) {
            if (!mounted || !scope.value) return;
            setState(() {
              _invalidateShare();
              _notice = error.message;
            });
          },
        ),
      );
    } finally {
      _previewScope = null;
      scope.value = false;
      scope.dispose();
    }
  }

  void _clearSubmission() {
    _submission = null;
    _attachmentUnavailable = false;
    _sent = false;
    _clearTurnProgress();
  }

  void _clearTurnProgress() {
    _reply.clear();
    _thinking.clear();
    _tools.clear();
    _turnStatus = null;
    _lastProgressSequence = 0;
    _permission = false;
    _permissionOrigin = null;
    _clearApproval();
    _disclosure = null;
  }

  void _clearApproval() {
    final call = _approvalCall;
    _approvalCall = null;
    call?.detach();
    _approval = null;
    _approvalOutcome = null;
  }

  void _finishApproval(String id, OxApprovalPanelState state, {String? message}) {
    if (_approval?.id != id && _approvalOutcome?.id != id) return;
    setState(() {
      _clearApproval();
      _approvalOutcome = (id: id, state: state, message: message);
    });
  }

  bool _ownsApproval(_GuiApproval approval) =>
      mounted &&
      identical(approval, _approval) &&
      identical(approval.share, _share) &&
      approval.turnId == _submission?.id &&
      _shareAvailable &&
      !_sent;

  bool _canDecideApproval(_GuiApproval approval) =>
      _ownsApproval(approval) &&
      _foreground &&
      !_recovering &&
      _current(approval.stream) &&
      _approvalCall == null &&
      !approval.submitted;

  Future<void> _decideApproval(_GuiApproval approval, bool allow) async {
    final config = _config;
    if (config == null || !_canDecideApproval(approval)) return;
    final call = OxHarnessCall();
    final decisionStream = approval.stream;
    bool current() =>
        _ownsApproval(approval) &&
        identical(_approvalCall, call) &&
        !call.isCancelled;
    setState(() {
      _approvalCall = call;
      approval.error = null;
    });
    try {
      await widget.providers.harnessService.decideGuiPermission(
        config,
        approval.share,
        turnId: approval.turnId,
        approvalId: approval.id,
        allow: allow,
        call: call,
      );
      if (current()) setState(() => approval.submitted = true);
    } on OxGuiPermissionUnavailable catch (error) {
      if (current()) {
        _finishApproval(approval.id, OxApprovalPanelState.unavailable, message: error.message);
      }
    } on OxGuiShareAccessDenied catch (error) {
      if (current()) {
        setState(() {
          _detach();
          _invalidateShare();
          _notice = error.message;
        });
      }
    } on OxGuiConnectionInterrupted catch (_) {
      if (current()) {
        setState(() {
          _approvalCall = null;
          if (identical(_call, decisionStream)) {
            _call = null;
            _quietRequest = false;
            decisionStream.detach();
          }
          _connectionInterrupted();
        });
        _scheduleActivityRefresh();
      }
    } on Exception catch (error) {
      if (current()) {
        setState(() {
          approval.error = error is OxHarnessException
              ? error.message
              : '审批提交失败，请重试。';
        });
      }
    } finally {
      if (current()) setState(() => _approvalCall = null);
    }
  }

  void _receiveProgress(
    OxHarnessCall call,
    OxGuiShare share,
    String turnId,
    OxHarnessEvent event,
  ) {
    if (!_current(call) ||
        _sent ||
        !_shareAvailable ||
        !identical(_share, share) ||
        _submission?.id != turnId ||
        event.sessionId != share.id) {
      return;
    }
    if (event.raw['event_seq'] case final int seq) {
      if (seq <= _lastProgressSequence) {
        final approval = _approval;
        if (approval != null &&
            event.type == 'permission_request' &&
            event.raw['approval_id'] == approval.id &&
            !identical(approval.stream, call)) {
          setState(() => approval.stream = call);
        }
        return;
      }
      _lastProgressSequence = seq;
    }
    switch (event.type) {
      case 'status' when event.state == 'thinking' || event.state == 'working':
        if (_turnStatus != event.state || _attachmentProgress != null) {
          setState(() {
            _turnStatus = event.state;
            _attachmentProgress = null;
          });
        }
      case 'thinking':
        setState(() {
          _turnStatus = 'thinking';
          _thinking.write(event.text);
        });
      case 'tool_call':
        setState(() => _tools.add((name: event.name, failed: null)));
      case 'tool_result':
        setState(() {
          final index = _tools.indexWhere(
            (tool) => tool.name == event.name && tool.failed == null,
          );
          final result = (name: event.name, failed: event.isError);
          if (index < 0) {
            _tools.add(result);
          } else {
            _tools[index] = result;
          }
        });
      case 'permission':
        final origin = OxGuiApprovalOrigin.decode(event.raw['approval_origin']);
        if (!_permission || _permissionOrigin != origin) {
          setState(() {
            _permission = true;
            _permissionOrigin = origin;
          });
        }
      case 'permission_resolved':
        if (_permission) {
          setState(() {
            _permission = false;
            _permissionOrigin = null;
          });
        }
      case 'permission_request' when share.supportsApprovals:
        if (event.raw case {
          'approval_id': final String id,
          'title': final String title,
          'detail': final String detail,
        }) {
          final approval = _approval;
          if (approval != null && approval.id == id) {
            setState(() => approval.stream = call);
          } else if (_approvalOutcome?.id != id) {
            setState(() {
              _clearApproval();
              _permission = false;
              _permissionOrigin = null;
              _approval = _GuiApproval(share, turnId, id, title, detail, call);
            });
          }
        }
      case 'permission_answered' when share.supportsApprovals:
        if (event.raw case {
          'approval_id': final String id,
          'allowed': final bool allowed,
        }) {
          _finishApproval(id, allowed ? OxApprovalPanelState.approved : OxApprovalPanelState.rejected);
        }
      case 'permission_expired' when share.supportsApprovals:
        if (event.raw['approval_id'] case final String id) {
          _finishApproval(id, OxApprovalPanelState.expired);
        }
    }
  }

  void _positionChanged() {
    if (_jumping || !_timeline.hasClients) return;
    final position = _timeline.position;
    if (!position.hasContentDimensions) return;
    _following = position.extentAfter <= 2;
    _scheduleFollow();
  }

  void _scheduleFollow() {
    if (_scrollScheduled) return;
    _scrollScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollScheduled = false;
      if (!mounted || _share == null || !_timeline.hasClients) return;
      final position = _timeline.position;
      if (!position.hasContentDimensions) return;
      if (_following &&
          !position.isScrollingNotifier.value &&
          position.extentAfter > 0) {
        _jumping = true;
        try {
          position.jumpTo(position.maxScrollExtent);
        } finally {
          _jumping = false;
        }
      }
      final canReturn = position.extentAfter > 2;
      if (canReturn != _canReturnToLatest) {
        setState(() => _canReturnToLatest = canReturn);
      }
    });
  }

  void _returnToLatest() {
    FocusScope.of(context).unfocus();
    setState(() => _following = true);
    _scheduleFollow();
  }

  OxGuiActivitySource? _activityFor(
    String agentId,
    OxHarnessConnectionConfig config,
    OxGuiShare share,
  ) {
    final monitor = widget.providers.guiActivity;
    if (!monitor.follows(agentId, config, share.id)) return null;
    return monitor
        .sourcesFor(agentId)
        .where((row) => row.shareId == share.id)
        .firstOrNull;
  }

  List<(String, int, OxGuiActivityStatus, bool, OxAgentTaskStage?, OxGuiApprovalOrigin?)>
  _turnStates(
    OxGuiActivitySource? source,
  ) => [
    if (source?.state == OxGuiActivitySourceState.live)
      for (final turn in source!.turns)
        (turn.turnId, turn.sequence, turn.status, turn.canApprove, turn.stage, turn.approvalOrigin),
  ];

  void _activityChanged() {
    final agentId = _agentId;
    final config = _config;
    final share = _share;
    if (agentId == null || config == null || share == null) return;
    final next = _activityFor(agentId, config, share);
    final changed =
        next?.state != _activity?.state ||
        !listEquals(_turnStates(next), _turnStates(_activity));
    if (!changed) return;
    setState(() {
      _activity = next;
      if (next?.state == OxGuiActivitySourceState.unavailable &&
          !_shareUnavailable) {
        _detach();
        _invalidateShare();
        _notice = '这条共享对话已不可用。';
      } else if (next?.state == OxGuiActivitySourceState.live) {
        _historyRefreshQueued = true;
      }
    });
    _scheduleActivityRefresh();
  }

  void _cancelHistoryTimer() {
    _historyRefreshTimer?.cancel();
    _historyRefreshTimer = null;
  }

  void _clearHistoryRefresh() {
    _cancelHistoryTimer();
    _historyRefreshQueued = false;
    _recovering = false;
    _reconnectAttempts = 0;
  }

  void _connectionInterrupted() {
    _recovering = true;
    _reconnectAttempts = min(_reconnectAttempts + 1, 6);
    _historyRefreshQueued = true;
  }

  void _connectionReceived({bool progress = false}) {
    if (!_recovering && (!progress || _reconnectAttempts == 0)) return;
    setState(() {
      _recovering = false;
      if (progress) _reconnectAttempts = 0;
    });
  }

  void _scheduleActivityRefresh({bool immediate = false}) {
    if (immediate) _cancelHistoryTimer();
    if (!_historyRefreshQueued || !_foreground || _busy ||
        !_shareAvailable || _historyRefreshTimer != null) {
      return;
    }
    final delay = !immediate && _recovering
        ? Duration(milliseconds: min(12000, 500 << max(0, _reconnectAttempts - 1)))
        : Duration.zero;
    _historyRefreshTimer = Timer(delay, () {
      _historyRefreshTimer = null;
      if (!mounted || !_foreground || !_historyRefreshQueued || _busy ||
          !_shareAvailable) {
        return;
      }
      _historyRefreshQueued = false;
      unawaited(_refreshHistory(quiet: true));
    });
  }

  Future<void> _toggleToday(OxGuiShare share) async {
    final agentId = _agentId;
    final config = _config;
    if (agentId == null ||
        config == null ||
        !identical(share, _share) ||
        _followingChange != null) {
      return;
    }
    final monitor = widget.providers.guiActivity;
    final enabled = !monitor.follows(agentId, config, share.id);
    if (enabled && !_shareAvailable) return;
    final route = ModalRoute.of(context);
    final change = Object();
    bool current() =>
        mounted &&
        route?.isCurrent != false &&
        identical(_followingChange, change) &&
        _agentId == agentId &&
        identical(_config, config) &&
        identical(_share, share) &&
        (!enabled || _shareAvailable);
    setState(() => _followingChange = change);
    var saved = false;
    try {
      saved = !enabled && _shareUnavailable
          ? await monitor.remove(agentId, share.id)
          : await monitor.setFollowing(
              agentId,
              config,
              share,
              enabled: enabled,
              stillCurrent: current,
            );
    } on Exception {
      // 关注设置未保存时保留现有选项。
    } finally {
      if (mounted && identical(_followingChange, change)) {
        final failed = !saved && current();
        setState(() {
          _followingChange = null;
          if (failed) _notice = '未能更新今天的显示状态，请重试。';
        });
      }
    }
  }

  Future<void> _removeUnavailableTarget() async {
    final target = _unavailableTarget;
    if (target == null || _followingChange != null) {
      return;
    }
    final change = Object();
    setState(() => _followingChange = change);
    var removed = false;
    try {
      removed = await widget.providers.guiActivity.remove(
        target.agentId,
        target.shareId,
      );
    } on Exception {
      // 保留未能更新的关注设置。
    } finally {
      if (mounted && identical(_followingChange, change)) {
        setState(() {
          _followingChange = null;
          if (!removed) _notice = '未能更新今天的显示状态，请重试。';
        });
      }
    }
  }

  void _configurationChanged() {
    final selected = widget.providers.activeAgentById(_agentId ?? '');
    if (_config != null &&
        (selected == null ||
            widget.providers.resolveHarnessConfig(selected).memoryBinding !=
                _config!.memoryBinding)) {
      final followed = _activity;
      setState(() {
        _leaveShare();
        if (followed != null) {
          _unavailableTarget = (
            agentId: followed.agentId,
            shareId: followed.shareId,
          );
        }
        _agentId = null;
        _config = null;
        _clearBackupNotice();
        _shares = null;
        _notice = '电脑连接已更改，请重新选择远端 Agent。';
      });
      _observeBackupRoute();
    } else if (_share == null) {
      setState(() {});
    }
  }

  bool _current(OxHarnessCall call) =>
      mounted && identical(call, _call) && !call.isCancelled;

  Future<void> _request(
    Future<void> Function(OxHarnessConnectionConfig, OxHarnessCall) request,
    String fallback, {
    OxGuiDraftAttachment? uploading,
    bool quiet = false,
  }) async {
    final config = _config;
    if (_busy || config == null) return;
    late final OxHarnessCall call;
    call = OxHarnessCall(
      onAttachmentProgress: uploading == null
          ? null
          : (progress) {
              if (_current(call) && !_sent && _attachmentProgress != progress) {
                setState(() => _attachmentProgress = progress);
              }
            },
    );
    setState(() {
      _call = call;
      _quietRequest = quiet;
      if (!quiet) _notice = null;
      if (uploading != null) {
        _attachmentProgress = (
          name: uploading.name,
          index: 1,
          count: 1,
          sentBytes: 0,
          totalBytes: uploading.bytes,
          stage: OxHarnessAttachmentStage.checking,
        );
      }
    });
    try {
      await request(config, call);
    } on Exception catch (error) {
      if (_current(call) && error is OxGuiConnectionInterrupted &&
          _shareAvailable) {
        setState(_connectionInterrupted);
      } else if (_current(call) &&
          (!quiet || _recovering || error is OxGuiShareAccessDenied)) {
        setState(() {
          if (error is OxGuiShareAccessDenied) {
            _invalidateShare();
          } else if (_recovering) {
            _clearHistoryRefresh();
          }
          _notice = error is OxHarnessException ? error.message : fallback;
        });
      }
    } finally {
      if (_current(call)) {
        setState(() {
          _call = null;
          _quietRequest = false;
          _attachmentProgress = null;
        });
        _scheduleActivityRefresh();
      }
    }
  }

  bool get _canRetryOriginalShareList =>
      widget.shareId != null && widget.agentId == _agentId &&
      _agentId != null && _share == null && _shares == null && !_busy;

  Future<void> _refreshShareList() =>
      _canRetryOriginalShareList ? _openTarget() : _listShares();

  Future<void> _openTarget() async {
    final agentId = widget.agentId!;
    final agent = _agents.where((item) => item.id == agentId).firstOrNull;
    final config = agent == null
        ? null
        : widget.providers.resolveHarnessConfig(agent);
    final shareId = widget.shareId;
    if (agent == null ||
        config == null ||
        (shareId != null && config.pairedDeviceToken == null)) {
      setState(() {
        if (shareId != null) {
          _unavailableTarget = (agentId: agentId, shareId: shareId);
        }
        _notice = '此 Agent 的电脑配对已不可用。';
      });
      return;
    }
    final monitor = widget.providers.guiActivity;
    if (shareId != null &&
        !monitor.follows(agent.id, config, shareId) &&
        monitor.sourcesFor(agent.id).any((row) => row.shareId == shareId)) {
      setState(() {
        _unavailableTarget = (agentId: agentId, shareId: shareId);
        _notice = '此 Agent 的电脑配对已变更。';
      });
      return;
    }
    if (_agentId == agent.id) {
      await _listShares();
    } else {
      await _chooseAgent(agent);
    }
    if (!mounted ||
        _agentId != agent.id ||
        _config?.memoryBinding != config.memoryBinding ||
        shareId == null || _shares == null) {
      return;
    }
    final share = _shares?.where((item) => item.id == shareId).firstOrNull;
    if (share == null) {
      setState(() {
        _unavailableTarget = (agentId: agentId, shareId: shareId);
        _notice ??= '这条共享对话已不可用。';
      });
      return;
    }
    await _chooseShare(share, focusTurnId: widget.turnId);
  }

  Future<void> _chooseAgent(OxAgentSummary agent) async {
    if (_agentId == agent.id) return;
    setState(() {
      _leaveShare();
      _clearBackupNotice();
      _agentId = agent.id;
      _config = widget.providers.resolveHarnessConfig(agent);
      _shares = null;
    });
    _observeBackupRoute();
    await _listShares();
  }

  Future<void> _listShares() => _request((config, call) async {
    final shares = await widget.providers.harnessService.listGuiShares(
      config,
      call: call,
    );
    if (_current(call)) {
      setState(() {
        _shares = shares;
        _sharesReadAt = DateTime.now();
      });
    }
  }, '未能读取电脑分享的聊天，请检查连接后重试。');

  Future<void> _chooseShare(OxGuiShare share, {String? focusTurnId}) async {
    if (_busy) return;
    final agent = _agentId;
    final config = _config;
    if (agent == null || config == null) return;
    final scope = OxGuiHandoffDrafts.scope(
      agent,
      config.memoryBinding,
      share.id,
    );
    OxGuiHandoffDraft? draft;
    var draftUnavailable = false;
    try {
      draft = widget.providers.guiHandoffDrafts.read(scope);
    } on Exception {
      draftUnavailable = true;
    }
    setState(() {
      _backupScope?.value = false;
      _share = share;
      _focusTurnId = focusTurnId;
      _following = focusTurnId == null;
      _activity = _activityFor(agent, config, share);
      _unavailableTarget = null;
      _draftScope = scope;
      _draftUntil = (_sharesReadAt ?? DateTime.now()).add(
        Duration(seconds: share.expiresIn),
      );
      _input.text = draft?.text ?? '';
      _submission = draft?.submission;
      _attachment = draft?.attachment;
    });
    _shareExpiry?.cancel();
    _shareExpiry = Timer(_draftUntil!.difference(DateTime.now()), _expireShare);
    await _refreshHistory();
    if (mounted && identical(_share, share) && draftUnavailable) {
      setState(() => _notice ??= '无法读取这条对话的本机草稿。');
    }
  }

  Future<void> _refreshHistory({bool quiet = false}) async {
    final share = _share;
    if (_busy || share == null || !_shareAvailable) return;
    _cancelHistoryTimer();
    _historyRefreshQueued = false;
    final pending = _submission;
    OxHarnessAttachment? checkedAttachment;
    var refreshed = false;
    if (!quiet) setState(() => _sendAfter = null);
    var after = min(_nextAfter, pending?.after ?? _nextAfter);
    for (final turn in _turns.where((turn) => !turn.isTerminal)) {
      after = min(after, turn.seq - 1);
    }
    await _request(
      (config, call) async {
        checkedAttachment = await _readHistory(
          config,
          share,
          call,
          after: after,
          checkPendingAttachment: true,
        );
        refreshed = _current(call);
      },
      '未能读取电脑聊天历史，请检查连接后重试。',
      quiet: quiet,
    );
    if (!refreshed || !mounted || !identical(_share, share) || !_shareAvailable) {
      return;
    }
    final accepted =
        pending != null &&
        _submission == pending &&
        !_sent &&
        _turns.any(
          (turn) => turn.turnId == pending.id && turn.status == 'running',
        );
    if (!_foreground) {
      _historyRefreshQueued = true;
      return;
    }
    if (accepted && share.supportsTurnReplay) {
      unawaited(_request(
        (config, call) => _readReply(config, share, call, pending, replay: true),
        '未能读取本轮回复，请刷新历史。',
        quiet: quiet,
      ));
      return;
    }
    final watching = _readOnlyTurnId;
    if (share.supportsTurnReplay && watching != null &&
        (!_watched || _watchedTurnId != watching)) {
      unawaited(_watchTarget(share, watching));
    } else {
      _connectionReceived(progress: true);
    }
    if (accepted && !quiet && _retry) {
      unawaited(_send(checkedAttachment: checkedAttachment));
    }
  }

  String? get _readOnlyTurnId {
    final focus = _focusTurnId;
    return _turns.reversed.where((turn) =>
      !turn.isTerminal && turn.turnId != _submission?.id &&
      (focus == null || turn.turnId == focus),
    ).firstOrNull?.turnId;
  }

  void _clearWatchedApproval() {
    _watchedApproval = false;
    _watchedApprovalOrigin = null;
  }

  void _receiveWatchedApproval(OxHarnessEvent event) {
    switch (event.type) {
      case 'permission':
      case 'permission_request':
        final origin = OxGuiApprovalOrigin.decode(event.raw['approval_origin']);
        if (!_watchedApproval || _watchedApprovalOrigin != origin) {
          setState(() {
            _watchedApproval = true;
            _watchedApprovalOrigin = origin;
          });
        }
      case 'permission_resolved':
      case 'permission_answered':
      case 'permission_expired':
        if (_watchedApproval) setState(_clearWatchedApproval);
    }
  }

  Future<void> _watchTarget(OxGuiShare share, String turnId) async {
    final config = _config;
    if (config == null || !_shareAvailable) return;
    final call = OxHarnessCall();
    if (_watchedTurnId != turnId) {
      _detachWatch();
      setState(() {
        _watchedTurnId = turnId;
        _watchedReply.clear();
        _clearWatchedApproval();
      });
    }
    _watched = true;
    _watchCall = call;
    final buffer = _GuiReplayBuffer(_watchedReply, replay: true);
    bool current() =>
        mounted &&
        _foreground &&
        _shareAvailable &&
        identical(_watchCall, call) &&
        !call.isCancelled;
    try {
      final text = await widget.providers.harnessService.replayGuiShare(
        config,
        share,
        turnId: turnId,
        call: call,
        onReady: () { if (current()) _connectionReceived(); },
        onEvent: (event) { if (current()) _receiveWatchedApproval(event); },
        onText: (chunk) {
          if (current() && buffer.append(chunk)) {
            setState(() => _reconnectAttempts = 0);
          }
        },
      );
      if (!current()) return;
      setState(() {
        _watchedReply
          ..clear()
          ..write(text);
        _clearWatchedApproval();
        _recovering = false;
        _reconnectAttempts = 0;
        _historyRefreshQueued = true;
      });
      _scheduleActivityRefresh();
    } on OxGuiShareAccessDenied catch (error) {
      if (current()) {
        setState(() {
          _detach();
          _invalidateShare();
          _notice = error.message;
        });
      }
    } on OxGuiConnectionInterrupted {
      if (current()) {
        setState(() {
          _watched = false;
          _clearWatchedApproval();
          _connectionInterrupted();
        });
        _scheduleActivityRefresh();
      }
    } on Exception {
      if (current()) {
        setState(() {
          _watched = false;
          _clearWatchedApproval();
          _clearHistoryRefresh();
          _notice ??= '暂无法查看这轮的实时回复。';
        });
      }
    } finally {
      if (identical(_watchCall, call)) _watchCall = null;
    }
  }

  Future<OxHarnessAttachment?> _readHistory(
    OxHarnessConnectionConfig config,
    OxGuiShare share,
    OxHarnessCall call, {
    required int after,
    bool checkPendingAttachment = false,
  }) async {
    var cursor = after;
    List<OxGuiRecentMessage>? recent;
    final turns = _turns.where((turn) => turn.seq <= after).toList();
    while (_current(call)) {
      final page = await widget.providers.harnessService.readGuiHistory(
        config,
        share,
        after: cursor,
        call: call,
      );
      if (!_current(call)) return null;
      if (cursor == 0) recent = page.recentMessages;
      if (page.hasMore && page.nextAfter <= cursor) {
        throw OxHarnessException('电脑聊天的历史游标无效，请刷新历史。');
      }
      turns.removeWhere((turn) => turn.seq <= page.retainedAfter);
      turns.addAll(page.turns);
      if (page.hasMore) {
        cursor = page.nextAfter;
        continue;
      }
      final pending = _submission;
      final accepted = turns
          .where((turn) => turn.turnId == pending?.id)
          .firstOrNull;
      final attachment = _attachment;
      final scope = _draftScope;
      OxHarnessAttachment? checkedAttachment;
      var unavailable = _attachmentUnavailable;
      if (checkPendingAttachment &&
          pending != null &&
          attachment != null &&
          scope != null &&
          !unavailable &&
          !_sent &&
          !_handledOnComputer(accepted) &&
          !(share.supportsTurnReplay && accepted?.status == 'running')) {
        try {
          checkedAttachment = await _describeAttachment(
            scope,
            share,
            pending,
            attachment,
            call,
          );
        } on Exception {
          unavailable = true;
        }
        if (!_current(call)) return null;
      }
      setState(() {
        _turns = turns;
        final watched = _watchedTurnId;
        if (watched != null && !turns.any(
          (turn) => turn.turnId == watched && !turn.isTerminal,
        )) {
          _detachWatch();
          _watched = false;
          _watchedTurnId = null;
          _watchedReply.clear();
          _clearWatchedApproval();
        }
        if (_focusTurnId case final focus?) {
          final match = turns.where((turn) => turn.turnId == focus).firstOrNull;
          const unavailable = '这轮共享记录已不可读取。';
          if (match == null) {
            _notice = unavailable;
          } else {
            if (_notice == unavailable) _notice = null;
          }
        }
        _attachmentUnavailable = unavailable;
        if (recent case final rows?) _showRecent(rows);
        _nextAfter = page.nextAfter;
        _sendAfter = _remoteRunning ? null : page.after;
        if (pending != null) {
          _reconcileSubmission(pending, accepted, page, readAfter: after);
        }
      });
      return checkedAttachment;
    }
    return null;
  }

  bool _handledOnComputer(OxHarnessContinuation? turn) =>
      turn?.status == 'completed' || turn?.status == 'overflow';

  void _reconcileSubmission(
    OxGuiHandoffSubmission pending,
    OxHarnessContinuation? match,
    OxGuiHistoryPage page, {
    required int readAfter,
  }) {
    if (match != null && match.isTerminal) {
      if (_handledOnComputer(match)) {
        _input.clear();
        _forgetAttachment();
      } else if (_attachmentUnavailable) {
        _recoverUnavailableSubmission(pending, '电脑上的本轮未完成。');
        return;
      } else {
        _notice = '电脑上的本轮未完成，已保留输入。';
      }
      _finishDraft();
      return;
    }
    // 主机只能在 after 尚未推进时接收本轮，轮次会占用 after + 1。
    final coversSubmission =
        readAfter <= pending.after &&
        page.retainedAfter <= pending.after &&
        page.after >= pending.after;
    if (_attachmentUnavailable) {
      if (match != null) {
        _notice = '电脑已收到这条消息。请刷新查看回复。';
      } else if (coversSubmission && !_sent) {
        _recoverUnavailableSubmission(pending, '电脑尚未收到这条消息。');
      } else {
        _notice = '现有历史无法确认电脑是否收到这条消息。';
      }
    } else if (match == null &&
        !_sent &&
        coversSubmission &&
        page.after > pending.after) {
      _notice = '电脑聊天已更新，已保留输入。';
      _finishDraft();
    }
  }

  void _recoverUnavailableSubmission(
    OxGuiHandoffSubmission pending,
    String status,
  ) {
    try {
      _saveDraft((text: pending.text, submission: null, attachment: null));
    } on Exception {
      _notice = '无法更新本机草稿，请检查存储后刷新历史。';
      return;
    }
    _attachment = null;
    _clearSubmission();
    _notice = '$status正文已保留，可以重新选择附件。';
  }

  void _finishDraft() {
    _clearSubmission();
    _draftChanged = true;
    _flushDraft();
  }

  Future<void> _pickAttachment() async {
    final scope = _draftScope;
    if (!_canEditAttachment || scope == null) return;
    final picker = Object();
    final drafts = widget.providers.guiHandoffDrafts;
    bool active() => mounted && identical(_picker, picker) && _shareAvailable;
    FocusScope.of(context).unfocus();
    setState(() => _picker = picker);
    OxGuiDraftAttachment? copy;
    try {
      final result = await OxFilePickerService().pickFiles(
        allowMultiple: false,
      );
      if (!active() || result.outcome == OxPickOutcome.cancelled) return;
      if (result.files.singleOrNull case final picked?
          when result.outcome == OxPickOutcome.selected) {
        copy = await drafts.copyAttachment(scope, picked, active: active);
        if (!active()) return;
        _saveDraft((text: _input.text, submission: null, attachment: copy));
        setState(() {
          _attachment = copy;
          _notice = null;
        });
        copy = null;
      } else {
        setState(() {
          _notice = switch (result.outcome) {
            OxPickOutcome.permissionDenied => '未获得文件读取权限。',
            OxPickOutcome.overSizeLimit => '单个附件最大为 16 MiB。',
            _ => '无法选择附件，请重试。',
          };
        });
      }
    } on Exception catch (error) {
      if (active()) {
        setState(() {
          _notice = error is FormatException
              ? error.message
              : '无法保存所选附件，请检查本机存储。';
        });
      }
    } finally {
      if (copy case final unused?) drafts.discardAttachment(unused);
      if (mounted && identical(_picker, picker)) {
        setState(() => _picker = null);
      }
    }
  }

  void _removeAttachment() {
    if (!_canEditAttachment) return;
    try {
      _saveDraft((text: _input.text, submission: null, attachment: null));
      setState(() {
        _attachment = null;
        _notice = null;
      });
    } on Exception {
      setState(() => _notice = '无法更新本机草稿，请检查存储后重试。');
    }
  }

  Future<OxHarnessAttachment> _describeAttachment(
    String scope,
    OxGuiShare share,
    OxGuiHandoffSubmission submission,
    OxGuiDraftAttachment attachment,
    OxHarnessCall call,
  ) => widget.providers.guiHandoffDrafts.describeAttachment(
    scope,
    attachment,
    owner: share.id,
    messageId: submission.id,
    active: () => _current(call),
  );

  Future<void> _send({OxHarnessAttachment? checkedAttachment}) async {
    final share = _share;
    final scope = _draftScope;
    final draftAttachment = _attachment;
    final text = _submission?.text ?? _input.text;
    if (_busy ||
        _recovering ||
        _picker != null ||
        share == null ||
        scope == null ||
        !_shareAvailable ||
        _sent ||
        _attachmentUnavailable ||
        text.trim().isEmpty ||
        (draftAttachment != null && !share.supportsAttachment)) {
      return;
    }
    final after = _sendAfter;
    if (_submission == null && after == null) return;
    if (_submission == null && !OxGuiHandoffDrafts.fits(text)) {
      setState(() => _notice = '这条消息超出主机的长度上限，请缩短后发送。');
      return;
    }
    final submission =
        _submission ?? (id: _newTurnId(), text: text, after: after!);
    FocusScope.of(context).unfocus();
    await _request((config, call) async {
      var attachment = checkedAttachment;
      if (draftAttachment != null && attachment == null) {
        try {
          attachment = await _describeAttachment(
            scope,
            share,
            submission,
            draftAttachment,
            call,
          );
        } on Exception {
          if (!_current(call)) return;
          if (_submission == null) {
            throw const OxHarnessException('本机附件已不可用，请移除后重新选择。');
          }
          setState(() {
            _attachmentUnavailable = true;
            _sendAfter = null;
          });
          await _readHistory(
            config,
            share,
            call,
            after: min(_nextAfter, submission.after),
          );
          return;
        }
        if (!_current(call)) return;
      }
      if (_submission == null) {
        try {
          _saveDraft((
            text: text,
            submission: submission,
            attachment: draftAttachment,
          ));
        } on Exception {
          throw const OxHarnessException('无法在本机保存本轮。请检查存储空间后重试。');
        }
      }
      setState(() {
        _submission = submission;
        _clearTurnProgress();
        _following = true;
      });
      await _readReply(config, share, call, submission, attachment: attachment);
    }, '连接中断，已保留输入。重试会接续同一条消息。', uploading: draftAttachment);
  }

  Future<void> _readReply(
    OxHarnessConnectionConfig config,
    OxGuiShare share,
    OxHarnessCall call,
    OxGuiHandoffSubmission submission, {
    bool replay = false,
    OxHarnessAttachment? attachment,
  }) async {
    final buffer = _GuiReplayBuffer(_reply, replay: replay);
    void onText(String chunk) {
      if (_current(call) && !_sent && buffer.append(chunk)) {
        setState(() {
          _attachmentProgress = null;
          _recovering = false;
          _reconnectAttempts = 0;
        });
      }
    }

    void onEvent(OxHarnessEvent event) =>
        _receiveProgress(call, share, submission.id, event);
    final service = widget.providers.harnessService;
    final answer = replay
        ? await service.replayGuiShare(
            config,
            share,
            turnId: submission.id,
            call: call,
            onText: onText,
            onEvent: onEvent,
            onReady: () { if (_current(call)) _connectionReceived(); },
          )
        : await service.continueGuiShare(
            config,
            share,
            after: submission.after,
            turnId: submission.id,
            text: submission.text,
            call: call,
            onText: onText,
            onEvent: onEvent,
            attachment: attachment,
          );
    if (!_current(call)) return;
    setState(() {
      _clearApproval();
      _permission = false;
      _permissionOrigin = null;
      _recovering = false;
      _reconnectAttempts = 0;
      _sent = true;
      _attachmentProgress = null;
      _reply
        ..clear()
        ..write(answer);
      _input.clear();
      _forgetAttachment();
      _sendAfter = null;
    });
    try {
      await _readHistory(config, share, call, after: submission.after);
    } on OxGuiShareAccessDenied {
      rethrow;
    } on OxGuiConnectionInterrupted {
      rethrow;
    } on Exception {
      throw OxHarnessException('电脑已完成回复，请刷新历史后继续。');
    }
  }

  String _newTurnId() {
    final random = Random.secure();
    return List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  @override
  Widget build(BuildContext context) {
    final share = _share;
    return PopScope(
      onPopInvokedWithResult: (popped, _) {
        if (popped) {
          _backupScope?.value = false;
          _detach();
        }
      },
      child: share == null
          ? _chooseChat(context)
          : OxSheetBackStep(
              onBack: _showShareList,
              child: _chat(context, share),
            ),
    );
  }

  Widget _chooseChat(BuildContext context) {
    final t = OxThemeScope.of(context);
    final agents = _agents;
    final directories = oxProjectDirectoryLabels(agents.map((a) => a.harnessCwd));
    final unavailable = _unavailableTarget;
    final canStopShowing =
        unavailable != null &&
        widget.providers.guiActivity
            .sourcesFor(unavailable.agentId)
            .any((row) => row.shareId == unavailable.shareId);
    return ListView(
      primary: false,
      shrinkWrap: true,
      children: [
        Text(
          agents.isEmpty
              ? '请先在 Agent 的 Harness 连接中配对电脑。'
              : '选择远端 Agent，查看电脑分享的聊天。',
          style: t.typography.body,
        ),
        for (final agent in agents)
          OxRemoteHarnessAgentTile(
            agent: agent,
            selected: agent.id == _agentId,
            projectDirectoryLabel: directories[agent.harnessCwd.trim()] ?? '',
            onTap: () async => _chooseAgent(agent),
            trailing: agent.id == _agentId && _hasPairedConnection
                ? _backupAction()
                : null,
          ),
        if (_backupNoticeTimer != null) _status(context, '已切换到备用连接'),
        if (_busy) _status(context, '正在读取共享聊天…'),
        if (_notice case final notice?) _status(context, notice),
        if (canStopShowing)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OxButton(
              label: '停止显示',
              tone: OxButtonTone.ghost,
              size: OxButtonSize.compact,
              onPressed: _followingChange == null
                  ? _removeUnavailableTarget
                  : null,
            ),
          ),
        if (_shares?.isEmpty == true) _status(context, '电脑当前没有分享的聊天。'),
        for (final share in _shares ?? <OxGuiShare>[])
          OxListTile(
            key: ValueKey(share.id),
            title: share.title.isEmpty ? '电脑聊天' : share.title,
            subtitle: [
              oxHarnessLabel(share.harness),
              share.model,
            ].where((label) => label.isNotEmpty).join(' · '),
            onTap: _busy
                ? null
                : () async => _chooseShare(
                    share,
                    focusTurnId:
                        unavailable?.agentId == _agentId &&
                            unavailable?.shareId == share.id &&
                            share.id == widget.shareId
                        ? widget.turnId
                        : null,
                  ),
          ),
        if (_config != null && !_busy)
          Align(
            alignment: Alignment.centerLeft,
            child: OxButton(
              label: '刷新分享',
              tone: OxButtonTone.ghost,
              onPressed: _refreshShareList,
            ),
          ),
      ],
    );
  }

  String? _historyStatus(
    OxHarnessContinuation turn,
    OxGuiActivityTurn? activity,
  ) {
    if (turn.isTerminal) {
      return switch (turn.status) {
        'completed' => null,
        'overflow' => '电脑已处理，回复超出历史保存上限。',
        _ => '这轮未完成。',
      };
    }
    final stage = activity?.stage;
    final activityState = _activity?.state;
    final synced = activityState == null ||
        activityState == OxGuiActivitySourceState.live;
    return switch (activity?.status) {
      OxGuiActivityStatus.stopping => '电脑正在停止。',
      OxGuiActivityStatus.waitingForApproval ||
      OxGuiActivityStatus.completed ||
      OxGuiActivityStatus.failed ||
      OxGuiActivityStatus.stopped => null,
      _ when _recovering || !synced => null,
      _ => stage == null ? '电脑正在处理。' : '电脑${stage.label}',
    };
  }

  Widget _historyTurn(
    BuildContext context,
    OxGuiShare share,
    OxHarnessContinuation turn,
    OxGuiActivityTurn? activity,
    String watchedReply,
  ) {
    final watched = turn.turnId == _watchedTurnId && !turn.isTerminal;
    final reply = turn.assistantText.isNotEmpty
        ? turn.assistantText
        : watched
        ? watchedReply
        : '';
    final watchApproval = watched && _watchedApproval && !_recovering;
    final activityApproval =
        !_recovering &&
        activity?.status == OxGuiActivityStatus.waitingForApproval;
    final waiting = !turn.isTerminal && (watchApproval || activityApproval);
    final pendingApproval =
        _submission?.id == turn.turnId &&
        (_approval != null || _approvalOutcome != null || _permission);
    final defaultOrigin = activityApproval && !activity!.canApprove
        ? OxGuiApprovalOrigin.desktop
        : null;
    final origin =
        activity?.approvalOrigin ??
        (watchApproval ? _watchedApprovalOrigin : null) ??
        defaultOrigin;
    final status = waiting ? null : _historyStatus(turn, activity);
    return Column(
      key: ValueKey(turn.turnId),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (turn.userText.isNotEmpty || turn.attachment != null)
          _message(
            context,
            '你',
            turn.userText,
            attachment: turn.attachment,
            onOpenAttachment:
                share.supportsAttachmentRead &&
                    _shareAvailable &&
                    turn.status == 'completed' &&
                    turn.attachment != null
                ? () => _openHistoryAttachment(share, turn)
                : null,
          ),
        if (waiting && !pendingApproval)
          _approvalDestination(context, turn.turnId, origin),
        if (reply.isNotEmpty)
          _message(
            context,
            '电脑回复',
            reply,
            key: const ValueKey('shared-reply'),
            assistant: true,
            streaming:
                watched && _watchCall != null && !_recovering && !waiting,
          ),
        if (status != null) _status(context, status),
      ],
    );
  }

  Widget _timelineView(
    OxGuiShare share,
    double padding,
    List<Widget> children,
    int target,
  ) {
    if (target < 0) {
      return ListView(
        primary: false,
        key: ValueKey(share.id),
        controller: _timeline,
        padding: EdgeInsets.symmetric(vertical: padding),
        children: children,
      );
    }
    return CustomScrollView(
      primary: false,
      key: ValueKey((share.id, _focusTurnId)),
      controller: _timeline,
      center: _focusAnchor,
      slivers: [
        if (target > 0)
          SliverPadding(
            padding: EdgeInsets.only(top: padding),
            sliver: SliverList.list(
              children: children.take(target).toList().reversed.toList(),
            ),
          ),
        SliverPadding(
          key: _focusAnchor,
          padding: EdgeInsets.symmetric(vertical: padding),
          sliver: SliverList.list(children: children.skip(target).toList()),
        ),
      ],
    );
  }

  Widget _chat(BuildContext context, OxGuiShare share) {
    final t = OxThemeScope.of(context);
    final submission = _submission;
    final pendingTurn = submission == null
        ? null
        : _turns.where((turn) => turn.turnId == submission.id).firstOrNull;
    final reply = _reply.toString();
    final watchedReply = _watchedReply.toString();
    final thinking = _thinking.toString();
    final transfer = _attachmentProgress;
    final hasProgress =
        thinking.trim().isNotEmpty ||
        _tools.isNotEmpty ||
        (_permission && !_recovering) ||
        _approval != null ||
        _approvalOutcome != null;
    _scheduleFollow();
    final activities = {
      if (_activity?.state == OxGuiActivitySourceState.live)
        for (final turn in _activity!.turns) turn.turnId: turn,
    };
    final focusIndex = _turns.indexWhere((turn) => turn.turnId == _focusTurnId);
    final history = [
      for (final turn in _turns)
        _historyTurn(
          context,
          share,
          turn,
          activities[turn.turnId],
          watchedReply,
        ),
      if (submission != null)
        Column(
          key: ValueKey('pending:${submission.id}'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (pendingTurn == null) _message(context, '你', submission.text),
            if (hasProgress) _progress(context, submission.id, thinking),
            if (reply.isNotEmpty)
              _message(
                context,
                '电脑回复',
                reply,
                key: const ValueKey('shared-reply'),
                assistant: true,
                streaming:
                    _busy && !_recovering && !_permission && _approval == null,
              )
            else if (transfer != null && !hasProgress)
              OxChatTurnStatus.harness(transfer)
            else if (!hasProgress &&
                _busy &&
                !_recovering &&
                pendingTurn == null &&
                !_quietRequest &&
                !_sent &&
                !_attachmentUnavailable)
              _status(context, switch (_turnStatus) {
                'thinking' => '正在思考…',
                'working' => '正在处理…',
                _ => '等待回复…',
              }),
          ],
        ),
      if (_turns.isEmpty && submission == null && _sendAfter != null)
        _status(context, '本次分享还没有接续记录。'),
    ];
    final canShowOnToday = _hasPairedConnection;
    final showingOnToday = _activity != null;
    final followAction = canShowOnToday && (_shareAvailable || showingOnToday)
        ? Align(
            alignment: AlignmentDirectional.centerStart,
            child: OxButton(
              label: showingOnToday ? '停止显示' : '在今天显示',
              tone: OxButtonTone.ghost,
              size: OxButtonSize.compact,
              onPressed: _followingChange == null
                  ? () => _toggleToday(share)
                  : null,
            ),
          )
        : null;
    final owner = canShowOnToday
        ? widget.providers.activeAgentById(_agentId ?? '')
        : null;
    final titleRow = Row(
      children: [
        OxIconButton(
          icon: Icons.arrow_back_rounded,
          semanticLabel: '更换聊天',
          tooltip: '返回共享聊天列表',
          onPressed: _showShareList,
        ),
        SizedBox(width: t.spacing.xs),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                share.title.isEmpty ? '电脑聊天' : share.title,
                style: t.typography.label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              if (owner != null)
                Text(
                  owner.name,
                  style: t.typography.bodyMuted,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
        ),
        OxIconButton(
          icon: Icons.refresh_rounded,
          semanticLabel: '刷新历史',
          tooltip: '刷新历史',
          onPressed: _busy || !_shareAvailable ? null : _refreshHistory,
        ),
        if (_hasPairedConnection) _backupAction(enabled: _shareAvailable),
      ],
    );
    final attachment = share.supportsAttachment ? _attachment : null;
    final attachmentUnsupported = _attachment != null && attachment == null;
    final canSubmit =
        _shareAvailable &&
        !_busy &&
        !_recovering &&
        _picker == null &&
        !attachmentUnsupported;
    final canSend =
        canSubmit && _sendAfter != null && _input.text.trim().isNotEmpty;
    final composer = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (submission == null && transfer != null)
          OxChatTurnStatus.harness(transfer)
        else if (_busy &&
            !_recovering &&
            !_quietRequest &&
            (submission == null || _sent))
          _status(
            context,
            attachment != null && _sendAfter != null ? '正在准备发送…' : '正在读取历史…',
          ),
        if (_notice case final notice?) _status(context, notice),
        if (_busy && transfer != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OxButton(
              label: '停止等待',
              tone: OxButtonTone.ghost,
              size: OxButtonSize.compact,
              onPressed: _stopWaitingForAttachment,
            ),
          ),
        if (_attachmentUnavailable && _notice == null)
          _status(context, _busy ? '正在核对电脑是否收到这条消息…' : '本机附件已不可用。'),
        if (attachmentUnsupported) _status(context, '电脑端当前不支持附件，草稿已保留。'),
        if (attachment != null && pendingTurn?.attachment == null)
          _attachmentChip(
            context,
            name: attachment.name,
            bytes: attachment.bytes,
            isImage: attachment.isImage,
            action: submission != null
                ? null
                : OxIconButton(
                    icon: Icons.close_rounded,
                    semanticLabel: '移除附件 ${attachment.name}',
                    tooltip: '移除附件',
                    onPressed: _canEditAttachment ? _removeAttachment : null,
                  ),
          ),
        if (submission == null)
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (share.supportsAttachment) ...[
                OxIconButton(
                  icon: Icons.attach_file_rounded,
                  semanticLabel: attachment == null ? '添加附件' : '更换附件',
                  tooltip: attachment == null ? '添加附件' : '更换附件',
                  onPressed: _canEditAttachment ? _pickAttachment : null,
                ),
                SizedBox(width: t.spacing.xs),
              ],
              Expanded(
                child: OxTextField(
                  semanticLabel: '下一条消息',
                  hint: '发给电脑',
                  controller: _input,
                  enabled: !_busy && _shareAvailable,
                  maxLines: 3,
                  minLines: 1,
                  onChanged: (_) => _editDraft(),
                ),
              ),
              SizedBox(width: t.spacing.sm),
              OxIconButton(
                icon: Icons.arrow_upward_rounded,
                semanticLabel: '发送',
                tooltip: '发送到电脑',
                tone: OxIconButtonTone.tinted,
                selected: canSend,
                circular: true,
                visualSize: 42,
                onPressed: canSend ? _send : null,
              ),
            ],
          )
        else if (_retry &&
            canSubmit &&
            !(share.supportsTurnReplay && pendingTurn?.status == 'running'))
          Align(
            alignment: Alignment.centerRight,
            child: OxButton(label: '重试发送', onPressed: _send),
          ),
      ],
    );
    return LayoutBuilder(
      builder: (context, bounds) {
        final compact =
            bounds.maxHeight < 340 ||
            MediaQuery.textScalerOf(context).scale(16) > 22;
        final pinTitle =
            !compact || (canShowOnToday && bounds.maxHeight >= 340);
        final backupNotice = _backupNoticeTimer == null
            ? null
            : _status(context, '已切换到备用连接');
        final heading = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!pinTitle) titleRow,
            if (!pinTitle && backupNotice != null) backupNotice,
            if (!pinTitle && followAction != null) followAction,
            if (_recentMessages.isNotEmpty)
              _recentHistory(context, bounds.maxHeight),
          ],
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (pinTitle) titleRow,
            if (pinTitle && backupNotice != null) backupNotice,
            if (pinTitle && followAction != null) followAction,
            if (!compact) heading,
            Expanded(
              key: const ValueKey('handoff-timeline'),
              child: NotificationListener<ScrollMetricsNotification>(
                onNotification: (notification) {
                  if (notification.depth == 0) _scheduleFollow();
                  return false;
                },
                child: _timelineView(share, t.spacing.xs, [
                  if (compact) heading,
                  ...history,
                  if (compact) composer,
                ], focusIndex < 0 ? -1 : focusIndex + (compact ? 1 : 0)),
              ),
            ),
            if (_canReturnToLatest)
              Align(
                alignment: Alignment.centerRight,
                child: OxButton(
                  label: _approval == null ? '回到最新' : '查看待审批',
                  size: OxButtonSize.compact,
                  tone: OxButtonTone.ghost,
                  onPressed: _returnToLatest,
                ),
              ),
            if (_recovering) _status(context, '正在重新连接电脑…'),
            if (!compact) composer,
          ],
        );
      },
    );
  }

  Widget _attachmentChip(
    BuildContext context, {
    required String name,
    required int bytes,
    required bool isImage,
    Widget? action,
    VoidCallback? onOpen,
  }) {
    final t = OxThemeScope.of(context);
    final radius = t.radius.controlBorderRadius;
    final chip = Material(
      color: t.colors.surfaceElevated,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(
          color: t.colors.borderDefault,
          width: t.components.borderThin,
        ),
      ),
      child: InkWell(
        borderRadius: radius,
        onTap: onOpen,
        excludeFromSemantics: true,
        child: Padding(
          padding: EdgeInsetsDirectional.only(
            start: t.spacing.sm,
            end: t.spacing.xs,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isImage ? Icons.image_outlined : Icons.description_outlined,
                size: 18,
                color: t.colors.contentSecondary,
                semanticLabel: isImage ? '图片附件' : '文件附件',
              ),
              SizedBox(width: t.spacing.sm),
              Flexible(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: t.spacing.xs),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: action == null ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.typography.label,
                      ),
                      Text(
                        formatBytes(bytes),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.typography.mono.copyWith(
                          color: t.colors.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              ?action,
              if (onOpen != null) ...[
                SizedBox(width: t.spacing.xs),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: t.colors.contentSecondary,
                ),
              ],
            ],
          ),
        ),
      ),
    );
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 244),
        margin: EdgeInsets.only(bottom: t.spacing.xs),
        child: onOpen == null
            ? chip
            : Semantics(
                container: true,
                button: true,
                label: '预览附件 $name',
                hint: formatBytes(bytes),
                onTap: onOpen,
                excludeSemantics: true,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: chip,
                ),
              ),
      ),
    );
  }

  Widget _recentHistory(BuildContext context, double height) {
    final t = OxThemeScope.of(context);
    return OxElasticAccordion(
      title: '电脑最近消息 · ${_recentMessages.length} 条',
      expanded: _recentOpen,
      onToggle: () => setState(() => _recentOpen = !_recentOpen),
      titleStyle: t.typography.label,
      chevronColor: t.colors.contentSecondary,
      headerPadding: EdgeInsets.symmetric(vertical: t.spacing.sm),
      bodyPadding: EdgeInsets.only(bottom: t.spacing.sm),
      body: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: min(180.0, height * 0.35)),
        child: ListView(
          primary: false,
          shrinkWrap: true,
          children: [
            for (final row in _recentMessages)
              _message(
                context,
                row.role == 'user' ? '桌面提问' : '桌面回复',
                row.text,
                assistant: row.role == 'assistant',
              ),
          ],
        ),
      ),
    );
  }

  Widget _progress(BuildContext context, String turnId, String thinking) {
    final t = OxThemeScope.of(context);
    Widget disclosure(
      _Disclosure kind,
      String title,
      Widget body, {
      String? subtitle,
    }) {
      final open = _disclosure == kind;
      return OxElasticAccordion(
        title: title,
        subtitle: open ? null : subtitle,
        expanded: open,
        onToggle: () => setState(() {
          _following = false;
          _disclosure = open ? null : kind;
        }),
        titleStyle: t.typography.label,
        subtitleStyle: t.typography.bodyMuted,
        chevronColor: t.colors.contentSecondary,
        bodyPadding: EdgeInsets.only(bottom: t.spacing.sm),
        headerPadding: EdgeInsets.symmetric(vertical: t.spacing.md),
        body: body,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (thinking.trim().isNotEmpty)
          disclosure(
            _Disclosure.thinking,
            '公开思考',
            _LiveText(
              text: thinking,
              style: t.typography.bodyMuted,
              onSelect: () => _following = false,
            ),
          ),
        if (_tools.isNotEmpty)
          disclosure(
            _Disclosure.tools,
            '工具动态 · ${_tools.length}',
            subtitle: '${_toolName(_tools.last)} · ${_toolState(_tools.last)}',
            Column(
              children: [
                for (final tool in _tools)
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: t.spacing.xs),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _toolName(tool),
                            style: t.typography.body,
                          ),
                        ),
                        SizedBox(width: t.spacing.sm),
                        Text(_toolState(tool), style: t.typography.bodyMuted),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        if (_approval case final approval?)
          _approvalCard(context, approval)
        else if (_approvalOutcome case final outcome?)
          OxApprovalPanel(
            key: ValueKey(outcome.id),
            state: outcome.state,
            statusMessage: outcome.message,
          )
        else if (_permission && !_recovering)
          _approvalDestination(
            context,
            turnId,
            _permissionOrigin ?? OxGuiApprovalOrigin.desktop,
          ),
      ],
    );
  }

  Widget _approvalCard(BuildContext context, _GuiApproval approval) {
    final canDecide = _canDecideApproval(approval);
    final state = _recovering
        ? OxApprovalPanelState.unavailable
        : _approvalCall != null
        ? OxApprovalPanelState.submitting
        : approval.submitted
        ? OxApprovalPanelState.awaitingConfirmation
        : !_current(approval.stream)
        ? OxApprovalPanelState.unavailable
        : approval.error != null
        ? OxApprovalPanelState.retry
        : OxApprovalPanelState.waiting;
    return OxApprovalPanel(
      key: ValueKey(approval.id),
      title: approval.title,
      detail: approval.detail,
      state: state,
      statusMessage: switch (state) {
        OxApprovalPanelState.awaitingConfirmation => '已提交，等待电脑确认。',
        OxApprovalPanelState.unavailable =>
          _recovering ? '正在核对审批状态。' : approval.error ?? '请刷新历史以继续审批。',
        OxApprovalPanelState.retry => approval.error,
        _ => null,
      },
      onApprove: canDecide ? () => _decideApproval(approval, true) : null,
      onReject: canDecide ? () => _decideApproval(approval, false) : null,
    );
  }

  String _toolName(_ToolActivity tool) =>
      tool.name.isEmpty ? '工具调用' : tool.name;

  String _toolState(_ToolActivity tool) => switch (tool.failed) {
    true => '失败',
    false => '已完成',
    null => '运行中',
  };

  Widget _approvalDestination(
    BuildContext context,
    String turnId,
    OxGuiApprovalOrigin? origin,
  ) {
    final t = OxThemeScope.of(context);
    final label = origin == OxGuiApprovalOrigin.desktop
        ? '请在电脑处理审批。'
        : '请在发起设备处理审批。';
    return Padding(
      padding: EdgeInsets.symmetric(vertical: t.spacing.xs),
      child: Semantics(
        key: ValueKey(('approval-destination', turnId)),
        container: true,
        liveRegion: true,
        label: label,
        excludeSemantics: true,
        child: Row(
          children: [
            Icon(
              Icons.shield_outlined,
              size: t.components.iconSm,
              color: t.colors.statusWarning,
            ),
            SizedBox(width: t.spacing.xs),
            Flexible(child: Text(label, style: t.typography.label)),
          ],
        ),
      ),
    );
  }

  Widget _status(BuildContext context, String text) {
    final t = OxThemeScope.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: t.spacing.xs),
      child: Semantics(
        liveRegion: true,
        child: Text(text, style: t.typography.bodyMuted),
      ),
    );
  }

  Widget _message(
    BuildContext context,
    String label,
    String text, {
    Key? key,
    bool assistant = false,
    bool streaming = false,
    OxHarnessContinuationAttachment? attachment,
    VoidCallback? onOpenAttachment,
  }) {
    final t = OxThemeScope.of(context);
    return Semantics(
      key: key,
      container: true,
      explicitChildNodes: true,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: t.spacing.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: t.typography.label),
            if (text.isNotEmpty && assistant)
              SelectionArea(
                onSelectionChanged: (content) {
                  if (content?.plainText.isNotEmpty == true) _following = false;
                },
                contextMenuBuilder: (_, region) =>
                    AdaptiveTextSelectionToolbar.buttonItems(
                      anchors: region.contextMenuAnchors,
                      buttonItems: region.contextMenuButtonItems.where((item) {
                        return item.kind == ContextMenuButtonKind.copy ||
                            item.kind == ContextMenuButtonKind.selectAll;
                      }).toList(),
                    ),
                child: OxEditorialMarkdown(
                  text: text,
                  theme: buildOxReplyMarkdownTheme(t),
                  streaming: streaming,
                  canOpenLink: (_) => false,
                ),
              )
            else if (text.isNotEmpty)
              SelectableText(
                text,
                style: t.typography.resolvedBodyReading,
                onSelectionChanged: (selection, _) {
                  if (selection.isValid && !selection.isCollapsed) {
                    _following = false;
                  }
                },
              ),
            if (attachment != null) ...[
              SizedBox(height: t.spacing.xs),
              _attachmentChip(
                context,
                name: attachment.name,
                bytes: attachment.bytes,
                isImage: attachment.kind == 'image',
                onOpen: onOpenAttachment,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 流式增量追加时保留用户正在阅读或复制的选区。
class _LiveText extends StatefulWidget {
  const _LiveText({
    required this.text,
    required this.style,
    required this.onSelect,
  });

  final String text;
  final TextStyle style;
  final VoidCallback onSelect;

  @override
  State<_LiveText> createState() => _LiveTextState();
}

class _LiveTextState extends State<_LiveText> {
  late final _controller = TextEditingController(text: widget.text);
  TextSelection? _lastSelection;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_selectionChanged);
  }

  void _selectionChanged() {
    final selection = _controller.selection;
    if (_lastSelection != selection &&
        selection.isValid &&
        !selection.isCollapsed) {
      widget.onSelect();
    }
    _lastSelection = selection;
  }

  @override
  void didUpdateWidget(_LiveText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.text == oldWidget.text) return;
    final selection = _controller.selection;
    final keepSelection =
        selection.isValid &&
        selection.end <= oldWidget.text.length &&
        selection.end <= widget.text.length &&
        widget.text.startsWith(
          oldWidget.text.substring(selection.start, selection.end),
          selection.start,
        );
    _controller.value = TextEditingValue(
      text: widget.text,
      selection: keepSelection
          ? selection
          : const TextSelection.collapsed(offset: -1),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _controller,
    readOnly: true,
    showCursor: false,
    keyboardType: TextInputType.none,
    decoration: null,
    maxLines: null,
    scrollPadding: EdgeInsets.zero,
    style: widget.style,
  );
}
