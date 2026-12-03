import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/features/terminal/terminal_background_page.dart';
import 'package:orionekox/features/terminal/terminal_settings_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = TerminalBackgroundPage.channel;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final android = TargetPlatformVariant.only(TargetPlatform.android);

  Future<void> pump(WidgetTester tester, Widget page) async {
    final theme = OxThemeController();
    addTearDown(theme.dispose);
    await tester.pumpWidget(
      OxThemeHost(
        controller: theme,
        child: MaterialApp(home: page),
      ),
    );
    await tester.pumpAndSettle();
  }

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  testWidgets('系统通知拒绝期间仍能从终端设置停止实际会话', (tester) async {
    var count = 2;
    var permission = 'request';
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'status') {
        return {
          'count': count,
          'service': count > 0 ? 'running' : 'idle',
          'permission': permission,
          'revision': 'ab',
        };
      }
      if (call.method == 'permission') permission = 'app';
      if (call.method == 'stop' && call.arguments == 'ab') {
        count = 0;
        return true;
      }
      return null;
    });
    await pump(tester, const TerminalSettingsPage());
    await tester.ensureVisible(find.text('后台运行'));
    await tester.tap(find.text('后台运行'));
    await tester.pumpAndSettle();
    expect(find.text('2 个终端正在运行'), findsOneWidget);
    expect(find.text('Android 前台服务运行中'), findsOneWidget);
    expect(find.text('终端通知未获允许'), findsOneWidget);
    await tester.tap(find.text('允许通知'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('打开系统通知设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('停止全部终端'));
    await tester.pumpAndSettle();
    expect(find.text('没有运行的终端'), findsOneWidget);
    expect(find.text('停止全部终端'), findsNothing);
    expect(calls.where((call) => call.method == 'stop').single.arguments, 'ab');
    expect(calls.where((call) => call.method == 'settings'), hasLength(1));
  }, variant: android);

  testWidgets('后台终端可以单独管理通知，不结束当前任务', (tester) async {
    final actions = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'status') {
        return {'count': 1, 'service': 'running', 'revision': 'one', 'permission': 'allowed'};
      }
      actions.add(call.method);
      return null;
    });
    await pump(tester, const TerminalBackgroundPage());
    await tester.tap(find.text('管理终端通知'));
    await tester.pumpAndSettle();
    expect(actions, ['settings']);
    expect(find.text('停止全部终端'), findsOneWidget);
  }, variant: android);

  testWidgets('过期操作使用显示时的会话集合，失败后重新读取当前会话', (tester) async {
    var ticket = 'old';
    String? stopped;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'stop') {
        stopped = call.arguments as String?;
        return stopped == ticket;
      }
      return {
        'count': ticket == 'old' ? 1 : 2,
        'service': 'running',
        'permission': 'channel',
        'revision': ticket,
      };
    });
    await pump(tester, const TerminalBackgroundPage());
    expect(find.text('终端通知渠道已关闭'), findsOneWidget);
    ticket = 'new';
    await tester.tap(find.text('停止全部终端'));
    await tester.pumpAndSettle();
    expect(stopped, 'old');
    expect(find.text('2 个终端正在运行'), findsOneWidget);
    expect(find.textContaining('请核对当前会话'), findsOneWidget);
  }, variant: android);

  testWidgets('系统状态读取失败可以重试，拒绝把未知显示为空闲', (tester) async {
    var available = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (!available) throw PlatformException(code: 'unavailable');
      return {
        'count': 1,
        'service': 'unavailable',
        'permission': 'allowed',
        'revision': 'one',
      };
    });
    await pump(tester, const TerminalBackgroundPage());
    expect(find.text('无法读取终端状态'), findsOneWidget);
    expect(find.text('没有运行的终端'), findsNothing);
    available = true;
    await tester.tap(find.text('重新读取'));
    await tester.pumpAndSettle();
    expect(find.text('无法读取终端状态'), findsNothing);
    expect(find.text('1 个终端正在运行'), findsOneWidget);
    expect(find.text('Android 前台服务未启动'), findsOneWidget);
  }, variant: android);

  testWidgets('从设置或重复通知打开同一页，返回保留原编辑内容', (tester) async {
    bool pending = false;
    late BuildContext home;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'takeOpen') {
        final open = pending;
        pending = false;
        return open;
      }
      return {
        'count': 1,
        'service': 'running',
        'permission': 'allowed',
        'revision': 'one',
      };
    });
    Future<void> notify() => messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(const MethodCall('open')),
      (_) {},
    );
    TerminalBackgroundPage.attach(
      () => unawaited(TerminalBackgroundPage.show(home)),
    );
    addTearDown(TerminalBackgroundPage.detach);
    await pump(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) {
            home = context;
            return const TextField();
          },
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), '保留草稿');
    pending = true;
    await notify();
    await tester.pumpAndSettle();
    expect(find.text('终端后台运行'), findsOneWidget);
    pending = true;
    await notify();
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('返回'));
    await tester.pumpAndSettle();
    expect(find.text('保留草稿'), findsOneWidget);
    expect(find.text('终端后台运行'), findsNothing);
  }, variant: android);
}
