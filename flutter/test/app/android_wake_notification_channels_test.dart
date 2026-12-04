import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/settings/ox_system_assistant.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/chat/chat_task_notifications.dart';
import 'package:orionekox/features/notifications/notifications_page.dart';
import 'package:orionekox/features/settings/assistant_wake_controls.dart';

final _android = TargetPlatformVariant.only(TargetPlatform.android);

class _AndroidNotifications {
  _AndroidNotifications({
    this.app = true,
    this.listening = true,
    this.detected = true,
    this.task = true,
  }) {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(OxSystemAssistant.channel, _wake);
    messenger.setMockMethodCallHandler(OxChatTaskNotifications.channel, _chat);
    addTearDown(() {
      messenger.setMockMethodCallHandler(OxSystemAssistant.channel, null);
      messenger.setMockMethodCallHandler(OxChatTaskNotifications.channel, null);
    });
  }

  bool app;
  bool listening;
  bool detected;
  bool task;
  bool available = true;
  String state = 'stopped';
  String? reason;
  final wakeSettings = <String>[];
  final taskSettings = <String>[];
  int wakeStarts = 0;

  Future<Object?> _wake(MethodCall call) async {
    switch (call.method) {
      case 'getWakeStatus':
        return {
          'available': available,
          'state': state,
          'wakePhrase': '合成称呼',
          'reason': reason,
          'appNotificationsAllowed': app,
          'listeningNotificationsAllowed': listening,
          'detectionNotificationsAllowed': detected,
        };
      case 'openWakeNotificationSettings':
        wakeSettings.add(call.arguments as String);
        return true;
      case 'startWakeListening':
        if (!app || !listening || !detected) {
          reason = !app
              ? 'notificationsDenied'
              : !listening
              ? 'listeningNotificationDenied'
              : 'detectionNotificationDenied';
          return false;
        }
        wakeStarts++;
        reason = null;
        state = 'listening';
        return true;
    }
    throw StateError('Unexpected wake call ${call.method}');
  }

  Future<Object?> _chat(MethodCall call) async {
    switch (call.method) {
      case 'permission':
        return app && task ? 'allowed' : 'settings';
      case 'taskChannelBlocked':
        return app && !task;
      case 'requestPermission':
        taskSettings.add(app ? 'ox_chat_replies' : 'app');
        return 'settings';
      case 'liveUpdateStatus':
        return 'unavailable';
    }
    throw StateError('Unexpected chat notification call ${call.method}');
  }
}

Future<void> _mount(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(
    OxMotionScope(
      config: const OxMotionConfig(reduceMotion: true),
      child: OxThemeScope(
        tokens: OxThemes.paperInk,
        child: MaterialApp(home: Scaffold(body: child)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String label) async {
  final control = find.text(label);
  await tester.ensureVisible(control);
  await tester.tap(control);
  await tester.pumpAndSettle();
}

Future<void> _resume(WidgetTester tester) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pumpAndSettle();
}

void main() {
  for (final (listen, hit, description, label, target) in [
    (true, false, '「检测到唤醒词」通知已关闭。', '打开检测结果通知设置', 'detected'),
    (false, true, '「正在监听唤醒词」通知已关闭。', '打开监听通知设置', 'listening'),
  ]) {
    testWidgets('$label 指向关闭的呼名渠道，返回后重新读取', (tester) async {
      final native = _AndroidNotifications(listening: listen, detected: hit);
      await _mount(tester, const OxAssistantWakeControls());
      expect(find.text(description), findsOneWidget);
      expect(find.text('打开应用通知设置'), findsNothing);
      await _tap(tester, '开启监听');
      expect(native.wakeStarts, 0);
      expect(find.text(description), findsOneWidget);
      await _tap(tester, label);
      expect(native.wakeSettings, [target]);
      expect(native.taskSettings, isEmpty);

      native.listening = true;
      native.detected = true;
      await _resume(tester);
      expect(find.text(description), findsNothing);
      await _tap(tester, '开启监听');
      expect(native.wakeStarts, 1);
      expect(find.textContaining('正在等待唤醒'), findsOneWidget);
    }, variant: _android);
  }

  testWidgets('应用总权限与对话任务渠道显示各自的系统入口', (tester) async {
    final native = _AndroidNotifications(app: false, task: false);
    await _mount(tester, const OxAssistantWakeControls());
    expect(find.text('应用通知已关闭。'), findsOneWidget);
    expect(find.text('打开检测结果通知设置'), findsNothing);
    expect(find.text('打开监听通知设置'), findsNothing);
    await _tap(tester, '打开应用通知设置');
    expect(native.wakeSettings, ['app']);

    await _mount(tester, const NotificationsPage());
    expect(find.text('系统通知权限'), findsOneWidget);
    await _tap(tester, '打开系统设置');
    expect(native.taskSettings, ['app']);
    native.app = true;
    await _resume(tester);
    expect(find.text('系统通知权限'), findsNothing);
    expect(find.text('对话任务通知'), findsOneWidget);
    await _tap(tester, '打开系统设置');
    expect(native.taskSettings, ['app', 'ox_chat_replies']);

    await _mount(tester, const OxAssistantWakeControls());
    expect(find.text('打开应用通知设置'), findsNothing);
    await _tap(tester, '开启监听');
    expect(native.wakeStarts, 1);
  }, variant: _android);

  testWidgets('Android 缺少本机唤醒组件时展示可用状态与实验组件要求', (tester) async {
    final native = _AndroidNotifications()..available = false;
    expect(native.available, isFalse);
    await _mount(tester, const OxAssistantWakeControls());
    expect(find.text('呼名唤醒'), findsOneWidget);
    expect(find.text('当前不可用'), findsOneWidget);
    expect(
      find.text('当前构建未包含本机唤醒实验组件，需安装包含唤醒模型与原生引擎的构建。'),
      findsOneWidget,
    );
  }, variant: _android);
}
