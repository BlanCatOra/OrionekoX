import 'dart:async';
import 'dart:math' show Random;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_notification_sync_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

part 'chat_approval_notifications.dart';

typedef _Notice = ({
  OxChatTaskRef task, String status, String? stage, bool system, bool promote,
});

class OxChatTaskNotifications with WidgetsBindingObserver {
  OxChatTaskNotifications(
    this.runtime,
    this.providers,
    this.open, {
    DateTime Function()? now,
    this.hasContactNotice,
  }) : _now = now ?? DateTime.now;

  final OxChatRuntimeController runtime;
  final OxAppProviders providers;
  final void Function(OxChatTaskRef) open;
  final DateTime Function() _now;
  final bool Function(OxChatTaskRef)? hasContactNotice;
  static const channel = MethodChannel('orionekox/chat_notifications');
  static bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static bool get _desktop =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.linux;
  static bool get supported => _android || _desktop;
  static bool _isBackground(AppLifecycleState? state) =>
      state == AppLifecycleState.hidden ||
      state == AppLifecycleState.paused ||
      (_desktop && state == AppLifecycleState.inactive);
  static Future<String> permission({bool request = false}) async {
    if (!supported) return 'unavailable';
    try {
      return await channel.invokeMethod<String>(
            request ? 'requestPermission' : 'permission',
          ) ??
          'unavailable';
    } on PlatformException {
      return 'unavailable';
    } on MissingPluginException {
      return 'unavailable';
    }
  }

  static Future<String?> liveUpdateStatus() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    try {
      final status = await channel.invokeMethod<String>('liveUpdateStatus');
      return status == 'unavailable' ? null : status;
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  static Future<bool> approvalChannel({bool settings = false}) async {
    if (!_android) return false;
    try {
      return await channel.invokeMethod<bool>(
        settings ? 'approvalSettings' : 'approvalBlocked',
      ) == true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<bool> taskChannelBlocked() async {
    if (!_android) return false;
    try {
      return await channel.invokeMethod<bool>('taskChannelBlocked') == true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<bool> openLiveUpdateSettings() async {
    try {
      return await channel.invokeMethod<bool>('liveUpdateSettings') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  late final _approvals = _ApprovalNotices(this);
  OxChatTaskRef? _tracked;
  bool _trackedPromotable = false;
  bool _contactNotice = false;
  _Notice? _desired;
  bool _background = false;
  final _nativeFocus = ValueNotifier<bool?>(null);
  ValueListenable<bool?> get desktopFocus => _nativeFocus;
  bool? get _desktopWindowActive => _nativeFocus.value;
  bool _dirty = false;
  bool _reported = false;
  bool _sawEndInForeground = false;
  bool _desktopCompletionSuppressed = false;
  bool _updating = false;
  bool _handlingAction = false;
  bool _checkAgain = false;
  bool _disposed = false;
  Timer? _quietBoundaryTimer;
  DateTime? _quietBoundary;

  void attach() {
    if (!supported) return;
    WidgetsBinding.instance.addObserver(this);
    runtime.addListener(_refresh);
    providers.addListener(_refresh);
    channel.setMethodCallHandler((call) async {
      if (_android && call.method == 'approvalAction') {
        return _approvals.process(call.arguments);
      }
      if (call.method == 'windowActivityChanged' &&
          _desktop &&
          call.arguments is bool) {
        _setDesktopFocus(call.arguments as bool);
      } else if (call.method == 'actionAvailable') {
        await _consumeAction();
      }
    });
    _background = _isBackground(WidgetsBinding.instance.lifecycleState);
    if (_desktop) unawaited(_readDesktopFocus());
    unawaited(_consumeAction());
    _refresh(force: true);
  }

  Future<void> _readDesktopFocus() async {
    try {
      final active = await channel.invokeMethod<bool>('windowActive');
      if (!_disposed && _desktopWindowActive == null && active != null) {
        _setDesktopFocus(active);
      }
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  void _setDesktopFocus(bool active) {
    _nativeFocus.value = active;
    _background = !active;
    if (active) unawaited(_consumeAction());
    _refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_desktop && _desktopWindowActive != null) {
      if (state == AppLifecycleState.hidden ||
          state == AppLifecycleState.paused) {
        _background = true;
        _refresh();
      } else if (state == AppLifecycleState.resumed) {
        _setDesktopFocus(_desktopWindowActive!);
      }
      return;
    }
    if (state == AppLifecycleState.resumed) {
      _background = false;
      unawaited(_consumeAction());
    } else if (_isBackground(state)) {
      _background = true;
    } else {
      return;
    }
    _refresh();
  }

  void _refresh({bool force = false}) {
    final active = runtime.runningNotificationTask;
    final now = _now();
    _scheduleQuietBoundary(now, hasActiveTask: active != null ||
        (_android && runtime.pendingNotices.isNotEmpty));
    if (active != null && active != _tracked) {
      _tracked = active;
      _trackedPromotable = runtime.canPromoteNotificationTask(active);
      _contactNotice = _android && hasContactNotice?.call(active) == true;
      _reported = false;
      _sawEndInForeground = false;
      _desktopCompletionSuppressed = false;
    }
    final task = _tracked;
    _Notice? next;
    if (task != null && _reported && !providers.notificationsEnabled) {
      providers.notificationSync.forgetChatTask(task);
      _reported = false;
    }
    final message = task == null ? null : runtime.notificationMessage(task);
    final status = active != null && active == task
        ? 'running'
        : message?.awaitingSegmentCommit == true
        ? 'save_pending'
        : message?.providerEndLabel != null
        ? 'failed'
        : message?.deliveryState;
    final desktopStatus = status == 'sent' || status == 'save_pending';
    final hour = now.hour;
    final quiet = providers.notifyQuietHours && (hour >= 23 || hour < 7);
    final waiting = _android && _approvals.sync(quiet, task);
    if (waiting && task != null && _reported) {
      providers.notificationSync.forgetChatTask(task);
      _reported = false;
    }
    if (_desktop &&
        desktopStatus &&
        (!_background ||
            !providers.notificationsEnabled ||
            !providers.notifyTaskComplete ||
            quiet)) {
      _desktopCompletionSuppressed = true;
    }
    if (!waiting && task != null &&
        providers.notificationsEnabled &&
        (_background || _reported)) {
      if (status == null && _reported) {
        providers.notificationSync.forgetChatTask(task);
        _tracked = null;
        _reported = false;
      }
      if (status == 'running' ||
          const {'sent', 'save_pending', 'failed', 'interrupted'}.contains(status)) {
        if (active == null && !_background) _sawEndInForeground = true;
        _reported = true;
        next = (
          task: task,
          status: status!,
          stage: status == 'running' ? message?.agentTaskStage?.name : null,
          promote: status == 'running' && _trackedPromotable,
          system:
              !_contactNotice &&
              _background &&
              !quiet &&
              (_desktop
                  ? desktopStatus && !_desktopCompletionSuppressed
                  : active == task ||
                        (providers.notifyTaskComplete && !_sawEndInForeground)),
        );
      }
    }
    if (!force && _desired == next) return;
    if (_desktop && _updating && _desired?.system == true) {
      // 在桌面服务应答前已切回前台或关闭提醒，撤回这次异步发布。
      unawaited(_clearDesktop());
    }
    _desired = next;
    _dirty = true;
    if (!_updating) unawaited(_sync());
  }

  void _scheduleQuietBoundary(DateTime now, {required bool hasActiveTask}) {
    if (!_android || !_background || !hasActiveTask ||
        !providers.notificationsEnabled || !providers.notifyQuietHours) {
      _cancelQuietBoundary();
      return;
    }
    final localDateTime = now.isUtc ? DateTime.utc : DateTime.new;
    final day = now.hour >= 23 ? now.day + 1 : now.day;
    final hour = now.hour >= 7 && now.hour < 23 ? 23 : 7;
    final boundary = localDateTime(now.year, now.month, day, hour);
    if (_quietBoundary == boundary) return;
    _cancelQuietBoundary();
    _quietBoundary = boundary;
    _quietBoundaryTimer = Timer(boundary.difference(now), () {
      _quietBoundary = null;
      _quietBoundaryTimer = null;
      if (!_disposed) _refresh();
    });
  }

  void _cancelQuietBoundary() {
    _quietBoundaryTimer?.cancel();
    _quietBoundaryTimer = null;
    _quietBoundary = null;
  }

  Future<void> _clearDesktop() async {
    try {
      await channel.invokeMethod<void>('clear');
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }

  Future<void> _sync() async {
    _updating = true;
    while (_dirty && !_disposed) {
      _dirty = false;
      final notice = _desired;
      var posted = false;
      try {
        if (notice == null || !notice.system) {
          await channel.invokeMethod<void>('clear');
        } else {
          posted =
              await channel.invokeMethod<bool>('show', {
                ...notice.task.toFields(),
                'status': notice.status,
                'stage': ?notice.stage,
                if (notice.promote) 'promote': true,
              }) ??
              false;
        }
      } on PlatformException {
        // 系统未授权或不可用时保留应用内任务状态。
      } on MissingPluginException {
        // 未安装系统通道的嵌入环境仍保留应用内状态。
      }
      if (notice != null && !_disposed && _desired == notice) {
        final label = switch (notice.status) {
          'running' => '正在生成回复',
          'save_pending' => '回复待保存',
          'sent' => '回复已完成',
          'interrupted' => '回复已停止',
          _ => '回复未完成',
        };
        final sessionTitle = runtime.sessions
                .where((s) => s.id == notice.task.session)
                .firstOrNull
                ?.title ??
            '';
        providers.notificationSync.buildAndDispatch(
          taskId: notice.task.taskId,
          chatTask: notice.task,
          sessionId: notice.task.session,
          sessionTitle: sessionTitle,
          messageId: notice.task.message,
          deviceId: 'local',
          fullText: label,
          connectionState: OxTaskConnectionState.connected,
          lastKnownStatus: label,
          permissionGranted: posted,
        );
      }
    }
    _updating = false;
  }

  Future<void> _consumeAction() async {
    if (_disposed) return;
    if (_handlingAction) {
      _checkAgain = true;
      return;
    }
    _handlingAction = true;
    try {
      while (!_disposed) {
        _checkAgain = false;
        final event = await channel.invokeMapMethod<dynamic, dynamic>(
          'pending',
        );
        if (_disposed) break;
        if (event == null) {
          if (_checkAgain) continue;
          break;
        }
        final task = oxChatTaskRefFrom(event);
        if (task != null &&
            runtime.notificationMessage(task) != null &&
            (!_desktop ||
                (providers.notificationsEnabled &&
                    providers.notifyTaskComplete))) {
          if (event['action'] == 'open' ||
              (!_desktop &&
                  event['action'] == 'stop' &&
                  runtime.stopNotificationTask(task))) {
            open(task);
          }
        }
        await channel.invokeMethod<void>('acknowledge', {'id': event['id']});
      }
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    } finally {
      _handlingAction = false;
    }
  }

  void dispose() {
    _disposed = true;
    if (_android) _approvals.sync(true, null);
    _cancelQuietBoundary();
    _nativeFocus.dispose();
    if (!supported) return;
    WidgetsBinding.instance.removeObserver(this);
    runtime.removeListener(_refresh);
    providers.removeListener(_refresh);
    channel.setMethodCallHandler(null);
    if (_desktop) unawaited(_clearDesktop());
  }
}
