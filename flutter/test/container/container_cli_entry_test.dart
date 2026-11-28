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

  testWidgets('Ubuntu 在独立标签安装 Codex，并通过检测打开和登录 CLI', (tester) async {
    const credential = 'fixture-container-token';
    const path = "/root/workspace/Team O'Brien";
    final requests = <(String, String, String?)>[];
    var discovered = <String>[];
    final host = (await tester.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        requests.add((
          request.method,
          request.uri.path,
          request.headers.value(HttpHeaders.authorizationHeader),
        ));
        request.response
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'ok': true, 'backends': discovered}));
        await request.response.close();
      });
      return server;
    }))!;
    addTearDown(() => host.close(force: true));

    var state = 'none';
    var bridgeStarts = 0;
    final terminalCalls = <MethodCall>[];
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
        ],
        'createSession' => {
          'sessionId': (call.arguments as Map)['sessionId'],
          'pid': 502,
          'shell': 'Ubuntu',
          'cwd': '/root',
        },
        'writeText' || 'updateSession' || 'resize' => true,
        'getFrame' => null,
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
    expect(find.text('安装 Codex 与 Python 3'), findsNothing);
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

    Future<void> back() async {
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
    }

    Iterable<MethodCall> calls(String method) =>
        terminalCalls.where((call) => call.method == method);

    await openTerminal('安装 Codex 与 Python 3');
    expect(requests, isEmpty);
    final install = calls('createSession').single.arguments as Map;
    expect(install, containsPair('owner', 'ubuntu'));
    expect(install, containsPair('shell', 'ox-container-install-codex'));
    expect(install['sessionId'], isNot('pty_ubuntu_existing'));
    expect(calls('writeText'), isEmpty);
    await back();
    expect(calls('closeSession'), isEmpty);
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

    await openTerminal('打开 Ubuntu 终端');
    expect(calls('createSession'), isEmpty);
    expect(calls('writeText'), isEmpty);
    await back();
    await openTerminal('打开 CLI');
    await back();
    await openTerminal('登录');

    final opened = calls('createSession')
        .map((call) => call.arguments as Map)
        .toList();
    final sent = calls('writeText')
        .map((call) => call.arguments as Map)
        .toList();
    expect(opened, hasLength(2));
    expect(sent, hasLength(2));
    expect(opened[0]['sessionId'], isNot(opened[1]['sessionId']));
    for (var i = 0; i < opened.length; i++) {
      expect(opened[i], containsPair('shell', 'ox-container'));
      expect(opened[i], isNot(contains('cwd')));
      expect(sent[i], containsPair('owner', 'ubuntu'));
      expect(sent[i], containsPair('sessionId', opened[i]['sessionId']));
      expect(sent[i]['sessionId'], isNot('pty_ubuntu_existing'));
    }
    const prefix =
        "cd -- '/root/workspace/Team O'\"'\"'Brien' && command codex";
    expect(sent[0]['text'], '$prefix\r');
    expect(sent[1]['text'], '$prefix login --device-auth\r');
    await back();
    expect(calls('closeSession'), isEmpty);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
