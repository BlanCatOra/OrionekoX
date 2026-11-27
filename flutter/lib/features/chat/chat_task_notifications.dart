import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_notification_sync_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

typedef _Notice = ({OxChatTaskRef task, String status, bool system});

class OxChatTaskNotifications with WidgetsBindingObserver {
  OxChatTaskNotifications(this.runtime, this.providers, this.open);

  final OxChatRuntimeController runtime;
  final OxAppProviders providers;
  final void Function(OxChatTaskRef) open;
  static const channel = MethodChannel('orionekox/chat_notifications');
  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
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

  OxChatTaskRef? _tracked;
  _Notice? _desired;
  bool _background = false;
  bool _dirty = false;
  bool _reported = false;
  bool _sawEndInForeground = false;
  bool _updating = false;
  bool _handlingAction = false;
  bool _checkAgain = false;
  bool _disposed = false;

  void attach() {
    if (!supported) return;
    WidgetsBinding.instance.addObserver(this);
    runtime.addListener(_refresh);
    providers.addListener(_refresh);
    channel.setMethodCallHandler((call) async {
      if (call.method == 'actionAvailable') await _consumeAction();
    });
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _background =
        lifecycle == AppLifecycleState.hidden ||
        lifecycle == AppLifecycleState.paused;
    unawaited(_consumeAction());
    _refresh(force: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _background = false;
      unawaited(_consumeAction());
    } else if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _background = true;
    } else {
      return;
    }
    _refresh();
  }

  void _refresh({bool force = false}) {
    final active = runtime.runningNotificationTask;
    if (active != null && active != _tracked) {
      _tracked = active;
      _reported = false;
      _sawEndInForeground = false;
    }
    final task = _tracked;
    _Notice? next;
    if (task != null && _reported && !providers.notificationsEnabled) {
      providers.notificationSync.forgetChatTask(task);
      _reported = false;
    }
    if (task != null &&
        providers.notificationsEnabled &&
        (_background || _reported)) {
      final message = runtime.notificationMessage(task);
      final status = active == task
          ? 'running'
          : message?.providerEndLabel != null
          ? 'failed'
          : message?.deliveryState;
      if (status == null && _reported) {
        providers.notificationSync.forgetChatTask(task);
        _tracked = null;
        _reported = false;
      }
      if (status == 'running' ||
          const {'sent', 'failed', 'interrupted'}.contains(status)) {
        if (active == null && !_background) _sawEndInForeground = true;
        _reported = true;
        final hour = DateTime.now().hour;
        final quiet = providers.notifyQuietHours && (hour >= 23 || hour < 7);
        next = (
          task: task,
          status: status!,
          system:
              _background &&
              !quiet &&
              (active == task ||
                  (providers.notifyTaskComplete && !_sawEndInForeground)),
        );
      }
    }
    if (!force && _desired == next) return;
    _desired = next;
    _dirty = true;
    if (!_updating) unawaited(_sync());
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
              }) ??
              false;
        }
      } on PlatformException {
        // 系统未授权或不可用时保留应用内任务状态。
      } on MissingPluginException {
        // 无 Android 通道的嵌入环境同样保留应用内状态。
      }
      if (notice != null && !_disposed && _desired == notice) {
        final label = switch (notice.status) {
          'running' => '正在生成回复',
          'sent' => '回复已完成',
          'interrupted' => '回复已停止',
          _ => '回复未完成',
        };
        providers.notificationSync.buildAndDispatch(
          taskId: notice.task.taskId,
          chatTask: notice.task,
          sessionId: notice.task.session,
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
        if (task != null && runtime.notificationMessage(task) != null) {
          if (event['action'] == 'open' ||
              (event['action'] == 'stop' &&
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
    if (!supported) return;
    WidgetsBinding.instance.removeObserver(this);
    runtime.removeListener(_refresh);
    providers.removeListener(_refresh);
    channel.setMethodCallHandler(null);
  }
}
