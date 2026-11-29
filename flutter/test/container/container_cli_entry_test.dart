import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/container/ox_platform_container_channel.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/services/ox_terminal_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/terminal/container_manage_page.dart';
import 'package:orionekox/features/terminal/terminal_session_page.dart';

class _HttpBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

void main() {
  final binding = _HttpBinding();
  const container = MethodChannel(OxContainerRuntime.channelName);
  const terminal = MethodChannel('orionekox/terminal');
  const terminalEvents = MethodChannel('orionekox/terminal_events');

  testWidgets('Ubuntu 选择 CLI 安装，接回原安装标签并打开已检测的 CLI', (tester) async {
    const credential = 'fixture-container-token';
    const path = "/root/workspace/Team O'Brien";
    final requests = <(String, String, String?)>[];
    var discovered = <String>[];
    var claudeSdkReady = false;
    final host = (await tester.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        requests.add((
          request.method,
          request.uri.path,
          request.headers.value(HttpHeaders.authorizationHeader),
        ));
        final capabilities = request.uri.path.endsWith('/native-sessions/capabilities');
        request.response
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({
            'ok': true,
            if (capabilities) ...{
              'backend': 'claude',
              'state': claudeSdkReady ? 'available' : 'sdk_required',
              'list': claudeSdkReady,
              'load': claudeSdkReady,
            } else
              'backends': discovered,
          }));
        await request.response.close();
      });
      return server;
    }))!;
    addTearDown(() => host.close(force: true));

    var state = 'none';
    var bridgeStarts = 0;
    var installerRunning = false;
    final terminalCalls = <MethodCall>[];
    final launches = <(String, String)>[];
    Completer<Object?>? pendingFrame;
    String? pendingFrameSession;
    final messenger = binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(container, (call) async {
      switch (call.method) {
        case 'state':
          return state;
        case 'isRunning':
          return false;
        case 'diagnostics':
          return '';
        case 'ensureHarnessBridge':
          bridgeStarts++;
          return {
            'endpoint': 'http://127.0.0.1:${host.port}',
            'token': credential,
          };
        default:
          fail('Unexpected container call: ${call.method}');
      }
    });
    messenger.setMockMethodCallHandler(terminalEvents, (_) async => null);
    messenger.setMockMethodCallHandler(terminal, (call) async {
      terminalCalls.add(call);
      final arguments = call.arguments as Map;
      final id = arguments['sessionId'] as String?;
      if (call.method == 'createSession' && pendingFrame != null) {
        pendingFrameSession = id;
      }
      if (arguments['ubuntuStartupCommand'] case final String command
          when call.method == 'createSession') {
        launches.add((id!, '$command\r'));
      } else if (call.method == 'writeText') {
        launches.add((id!, arguments['text'] as String));
      }
      return switch (call.method) {
        'runningSessions' => [
          {
            'sessionId': 'pty_ubuntu_existing',
            'name': '已开的 shell',
            'selected': true,
            'shell': 'Ubuntu',
            'cwd': '/root',
            'pid': 501,
            'alive': true,
            'agent': null,
          },
          if (installerRunning)
            {
              'sessionId': 'pty_ubuntu_installing',
              'name': '已重命名的安装标签',
              'selected': false,
              'shell': 'ox-container-install-opencode',
              'cwd': '/root',
              'pid': 503,
              'alive': true,
              'agent': null,
            },
        ],
        'createSession' => {
          'sessionId': id,
          'pid': 502,
          'shell': 'Ubuntu',
          'cwd': '/root',
        },
        'writeText' || 'updateSession' || 'resize' => true,
        'getFrame' =>
          id == pendingFrameSession ? await pendingFrame?.future : null,
        _ => fail('Unexpected terminal call: ${call.method}'),
      };
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(container, null);
      messenger.setMockMethodCallHandler(terminal, null);
      messenger.setMockMethodCallHandler(terminalEvents, null);
    });
    final providers = OxAppProviders()
      ..upsertAgent(
        const OxAgentSummary(
          id: 'editor',
          name: '资料整理',
          harness: 'codex',
          harnessEndpoint: oxContainerHarnessEndpoint,
          harnessCwd: path,
        ),
      )
      ..setAgent('editor');
    addTearDown(providers.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: ContainerManagePage(
          providers: providers,
          terminalBridge: MethodChannelOxTerminalBridge(
            owner: 'ubuntu',
            platformSupportedOverride: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('安装容器'), findsOneWidget);
    expect(find.text('已安装 CLI'), findsNothing);
    expect(find.text('安装 CLI'), findsNothing);
    expect(bridgeStarts, 0);

    state = 'ready';
    await tester.tap(find.text('刷新状态'));
    await tester.pumpAndSettle();
    expect(find.text('已安装 CLI'), findsOneWidget);
    expect(find.text('打开 Ubuntu 终端'), findsOneWidget);
    expect(find.text('打开 CLI'), findsNothing);
    expect(requests, isEmpty);
    expect(terminalCalls, isEmpty);

    Future<void> openTerminal(String label) async {
      final button = find.widgetWithText(OxButton, label);
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.byType(TerminalSessionPage), findsOneWidget);
    }

    Future<void> installCli(String label) async {
      final button = find.widgetWithText(OxButton, '安装 CLI');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(OxListTile, label));
      await tester.pumpAndSettle();
      expect(find.byType(TerminalSessionPage), findsOneWidget);
    }

    Future<void> back() async {
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
    }

    Iterable<MethodCall> calls(String method) =>
        terminalCalls.where((call) => call.method == method);

    await installCli('安装 Codex 与 Python 3');
    expect(requests, isEmpty);
    final install = calls('createSession').single.arguments as Map;
    expect(install, containsPair('owner', 'ubuntu'));
    expect(install, containsPair('shell', 'ox-container-install-codex'));
    expect(install['sessionId'], isNot('pty_ubuntu_existing'));
    expect(calls('writeText'), isEmpty);
    await back();
    expect(calls('closeSession'), isEmpty);
    terminalCalls.clear();

    for (final backend in ['opencode', 'claude', 'grok', 'pi', 'agy']) {
      await installCli(OxUbuntuCliLaunch.installLabels[backend]!);
      expect(
        calls('createSession').single.arguments,
        containsPair('shell', 'ox-container-install-$backend'),
      );
      expect(calls('writeText'), isEmpty);
      await back();
      terminalCalls.clear();
    }

    installerRunning = true;
    await installCli('安装 Grok Build');
    expect(calls('createSession'), isEmpty);
    expect(calls('writeText'), isEmpty);
    expect(find.text('已重命名的安装标签'), findsWidgets);
    await back();
    installerRunning = false;
    terminalCalls.clear();

    Future<void> detect() async {
      final button = find.widgetWithText(OxButton, '检测 CLI');
      await tester.ensureVisible(button);
      final action = tester.widget<OxButton>(button).onPressed!;
      await tester.runAsync(action as Future<void> Function());
      await tester.pumpAndSettle();
    }

    await detect();
    expect(find.textContaining('未找到支持的 CLI'), findsOneWidget);
    expect(find.text('打开 CLI'), findsNothing);
    discovered = ['codex', 'fake', 'unknown'];
    await detect();
    expect(find.text('Codex'), findsOneWidget);
    expect(find.text('安装 Codex 与 Python 3'), findsNothing);
    expect(find.text('Fake (tests)'), findsNothing);
    expect(find.text('unknown'), findsNothing);
    expect(find.text('工作目录 $path'), findsOneWidget);
    expect(bridgeStarts, 2);
    expect(
      requests,
      List.filled(2, ('GET', '/v1/backends', 'Bearer $credential')),
    );
    expect(terminalCalls, isEmpty);

    await tester.tap(find.widgetWithText(OxButton, '安装 CLI'));
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(OxListTile, '安装 Codex 与 Python 3'),
      findsNothing,
    );
    expect(find.widgetWithText(OxListTile, '安装 OpenCode'), findsOneWidget);
    await back();

    await openTerminal('打开 Ubuntu 终端');
    expect(calls('createSession'), isEmpty);
    expect(calls('writeText'), isEmpty);
    await back();
    pendingFrame = Completer<Object?>();
    await openTerminal('打开 CLI');
    final firstLaunch = pendingFrameSession!;
    expect(
      calls('getFrame').map((call) => call.arguments),
      contains(containsPair('sessionId', firstLaunch)),
    );
    await tester.tap(find.widgetWithText(OxButton, '已开的 shell'));
    await tester.pumpAndSettle();
    expect(
      calls('updateSession').last.arguments,
      containsPair('sessionId', 'pty_ubuntu_existing'),
    );
    pendingFrame.complete();
    pendingFrame = null;
    await tester.pumpAndSettle();
    await back();

    pendingFrame = Completer<Object?>();
    await openTerminal('登录');
    final loginLaunch = pendingFrameSession!;
    expect(
      calls('getFrame').map((call) => call.arguments),
      contains(containsPair('sessionId', loginLaunch)),
    );
    await back();
    pendingFrame.complete();
    pendingFrame = null;
    await tester.pumpAndSettle();

    final opened = calls('createSession')
        .map((call) => call.arguments as Map)
        .toList();
    expect(opened, hasLength(2));
    expect(opened[0]['sessionId'], isNot(opened[1]['sessionId']));
    for (final arguments in opened) {
      expect(arguments, containsPair('shell', 'ox-container'));
      expect(arguments, containsPair('owner', 'ubuntu'));
      expect(arguments, isNot(contains('cwd')));
      expect(arguments['sessionId'], isNot('pty_ubuntu_existing'));
    }
    const prefix =
        "cd -- '/root/workspace/Team O'\"'\"'Brien' && command codex";
    expect(launches, [
      (firstLaunch, '$prefix\r'),
      (loginLaunch, '$prefix login --device-auth\r'),
    ]);
    expect(calls('writeText'), isEmpty);
    expect(calls('closeSession'), isEmpty);

    terminalCalls.clear();
    discovered = ['claude'];
    await detect();
    expect(
      requests.last,
      ('POST', '/v1/backends/claude/native-sessions/capabilities', 'Bearer $credential'),
    );
    expect(find.text('终端会话组件待安装'), findsOneWidget);
    await installCli('补装 Claude Code 会话组件');
    expect(
      calls('createSession').single.arguments,
      containsPair('shell', 'ox-container-install-claude'),
    );
    await back();
    claudeSdkReady = true;
    await detect();
    expect(find.text('终端会话组件待安装'), findsNothing);
    await tester.tap(find.widgetWithText(OxButton, '安装 CLI'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(OxListTile, '补装 Claude Code 会话组件'), findsNothing);
    await back();
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
