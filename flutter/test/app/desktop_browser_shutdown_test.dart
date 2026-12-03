import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride, TargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/desktop/ox_chromium_session.dart';
import 'package:orionekox/core/services/desktop/ox_desktop_browser.dart';
import 'package:orionekox/core/services/harness/harness_digest.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/main.dart';

import '../data_migration/synthetic_keyed_vault.dart';

class _LoopbackBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

class _StartingChromium extends Fake implements OxChromiumSession {
  final startedClosing = Completer<void>();
  final finishClosing = Completer<void>();

  @override
  Future<void> close() {
    startedClosing.complete();
    return finishClosing.future;
  }
}

Future<Map<int, String>> _readProcesses(int port, String socketPath) async {
  final address = Uri(
    scheme: 'ws',
    host: '127.0.0.1',
    port: port,
    path: socketPath,
  );
  final socket = await WebSocket.connect(address.toString());
  try {
    socket.add(jsonEncode({'id': 1, 'method': 'SystemInfo.getProcessInfo'}));
    final responses = socket
        .where((event) => event is String)
        .map((event) => jsonDecode(event as String))
        .where((message) => message is Map && message['id'] == 1);
    final response =
        await responses.first.timeout(const Duration(seconds: 3)) as Map;
    final processes = response['result']['processInfo'] as List;
    return {
      for (final process in processes.whereType<Map>())
        if (process['id'] is int &&
            process['type'] is String &&
            process['id'] > 0)
          process['id'] as int: process['type'] as String,
    };
  } finally {
    await socket.close();
  }
}

bool _processExists(int pid) {
  try {
    return Link('/proc/$pid/exe').targetSync().isNotEmpty;
  } on FileSystemException {
    return false;
  }
}

Future<bool> _portOpen(int port) async {
  try {
    final socket = await Socket.connect(
      InternetAddress.loopbackIPv4,
      port,
      timeout: const Duration(milliseconds: 250),
    );
    socket.destroy();
    return true;
  } on SocketException {
    return false;
  }
}

Future<void> _waitFor(FutureOr<bool> Function() ready, String reason) async {
  final clock = Stopwatch()..start();
  do {
    if (await ready()) return;
    await Future<void>.delayed(const Duration(milliseconds: 20));
  } while (clock.elapsed < const Duration(seconds: 6));
  fail(reason);
}

void main() {
  _LoopbackBinding();

  test('退出等待正在启动的引擎回收，并拒绝新的浏览器请求', () async {
    final entering = Completer<void>();
    final launch = Completer<OxChromiumSession>();
    final engine = _StartingChromium();
    final browser = OxDesktopBrowser(
      Directory.systemTemp,
      startSession: (_) {
        entering.complete();
        return launch.future;
      },
    );
    addTearDown(browser.dispose);

    final opening = browser.open((agentId: 'test', sessionId: 'a'));
    await entering.future;
    final closing = browser.shutdown();
    expect(browser.shutdown(), same(closing));
    var ended = false;
    unawaited(closing.then((_) => ended = true));
    final attempts = expectLater(
      browser.open((agentId: 'test', sessionId: 'b')),
      throwsA(isA<OxBrowserException>()),
    );
    launch.complete(engine);
    await engine.startedClosing.future;
    expect(ended, isFalse);
    expect(browser.scope, isNull);
    engine.finishClosing.complete();
    await opening;
    await closing;
    await attempts;
    expect(ended, isTrue);
    expect(browser.agentControls, isFalse);
  });

  testWidgets(
    'Chromium 同会话重开复用引擎，切换与系统退出释放引擎和端口',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final messenger = tester.binding.defaultBinaryMessenger;
      const events = MethodChannel('orionekox/terminal_events');
      messenger.setMockMethodCallHandler(events, (_) async => null);
      addTearDown(() => messenger.setMockMethodCallHandler(events, null));
      final root = Directory.systemTemp.createTempSync('ox-exit-');
      const agent = 'browser-exit-fixture';
      final (disk, providers, browser) = (await tester.runAsync(() async {
        final disk = OxPersistenceService(
          filePath: '${root.path}/state.json',
          vaultClient: SyntheticKeyedVault(),
        );
        disk.saveSync({'onboardingCompleted': true});
        final providers = OxAppProviders(persistence: disk);
        providers.upsertAgent(const OxAgentSummary(id: agent, name: '资料助手'));
        return (disk, providers, providers.desktopBrowser!);
      }))!;
      addTearDown(() async {
        await providers.shutdownDesktopBrowser();
        providers.dispose();
        root.deleteSync(recursive: true);
      });

      await tester.pumpWidget(OxApp(persistence: disk, providers: providers));
      await tester.pumpAndSettle();
      final runtime = tester
          .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
          .runtime!;
      runtime.createSession('会话 B', agentId: agent);
      final b = (agentId: agent, sessionId: runtime.activeSessionId);
      runtime.createSession('会话 A', agentId: agent);
      final a = (agentId: agent, sessionId: runtime.activeSessionId);
      await tester.pumpAndSettle();
      final profile = Directory(
        '${root.path}/browser-profiles/${OxHarnessDigest.sha256Hex(agent)}',
      );

      await tester.runAsync(() async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) async {
          final page = request.uri.path == '/a' ? 'Alpha' : 'Beta';
          request.response.headers.contentType = ContentType.html;
          request.response.write(
            '<!doctype html><title>$page</title><h1>$page</h1>',
          );
          await request.response.close();
        });
        Future<({int port, Map<int, String> processes})> engine() async {
          final endpoint = await File('${profile.path}/DevToolsActivePort')
              .readAsLines();
          final port = int.parse(endpoint.first);
          final processes = await _readProcesses(port, endpoint[1]);
          expect(processes.values, contains('browser'));
          expect(processes.keys.any(_processExists), isTrue);
          return (port: port, processes: processes);
        }

        try {
          await browser.open(a).timeout(const Duration(seconds: 12));
          await browser.resize(const Size(700, 420));
          await browser.setVisible(true);
          await browser.openUrl('http://127.0.0.1:${server.port}/a');
          await _waitFor(
            () =>
                browser.inputFrameReady && browser.activeTab?.title == 'Alpha',
            'Alpha 页面就绪',
          );
          final first = await engine();
          final alpha = browser.activeTab!.id;
          browser.setAgentControl(true);
          expect(browser.agentControls, isTrue);
          await browser.setVisible(false);
          expect(browser.agentControls, isFalse);
          expect(await _portOpen(first.port), isTrue);
          await browser.open(a);
          await browser.setVisible(true);
          expect(browser.activeTab?.id, alpha);
          final reopened = await engine();
          expect(reopened.port, first.port);
          expect(
            reopened.processes.entries
                .singleWhere((entry) => entry.value == 'browser')
                .key,
            first.processes.entries
                .singleWhere((entry) => entry.value == 'browser')
                .key,
          );
          stdout.writeln('同会话复用原 Chromium 主进程、端口和标签');

          runtime.switchSession(b.sessionId);
          expect(runtime.activeSessionId, b.sessionId);
          await _waitFor(
            () async =>
                !await _portOpen(first.port) &&
                !first.processes.keys.any(_processExists),
            '切换会话后旧引擎进程和调试端口退出',
          );
          stdout.writeln('切换会话后旧端口已关闭，已跟踪的 ${first.processes.length} 个进程均已退出');
          await browser.open(b).timeout(const Duration(seconds: 12));
          await browser.setVisible(true);
          await browser.openUrl('http://127.0.0.1:${server.port}/b');
          await _waitFor(
            () => browser.inputFrameReady && browser.activeTab?.title == 'Beta',
            'Beta 页面就绪',
          );
          final second = await engine();
          browser.setAgentControl(true);
          expect(browser.availableTo(agent, b.sessionId), isTrue);

          final codec = SystemChannels.platform.codec;
          final exiting = Stopwatch()..start();
          final reply = await messenger
              .handlePlatformMessage(
                SystemChannels.platform.name,
                codec.encodeMethodCall(
                  const MethodCall('System.requestAppExit'),
                ),
                null,
              )
              .timeout(const Duration(seconds: 12));
          exiting.stop();
          expect(codec.decodeEnvelope(reply!), {'response': 'exit'});
          expect(browser.agentControls, isFalse);
          expect(browser.ready, isFalse);
          expect(providers.desktopBrowser, isNull);
          expect(await _portOpen(second.port), isFalse);
          expect(second.processes.keys.where(_processExists), isEmpty);
          expect(profile.existsSync(), isTrue);
          stdout.writeln(
            '退出回执 ${exiting.elapsedMilliseconds} ms，端口已关闭，已跟踪的 ${second.processes.length} 个进程均已退出',
          );
        } finally {
          await browser.shutdown();
          await server.close(force: true);
        }
      });
      await tester.pumpWidget(const SizedBox.shrink());
    },
    skip:
        !Platform.isLinux ||
        Platform.environment['OX_TEST_DESKTOP_BROWSER'] != '1',
  );
}
