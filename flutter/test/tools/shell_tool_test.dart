import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/providers/ox_web_settings.dart';
import 'package:orionekox/core/services/tools/ox_shell_tool.dart';
import 'package:orionekox/core/services/tools/ox_tool_executor.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/widgets/ox_tool_call_card.dart';

Future<int> childPid(File file) async {
  for (var i = 0; i < 150; i++) {
    if (file.existsSync() && file.lengthSync() > 0) {
      return int.parse(file.readAsStringSync().trim());
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  throw StateError('Child did not start');
}

Future<void> expectStopped(int pid) async {
  final stat = File('/proc/$pid/stat');
  for (var i = 0; i < 70; i++) {
    try {
      if (stat.readAsStringSync().contains(') Z ')) return;
    } on FileSystemException {
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('Child is still running');
}

String probe(File pid) {
  final path = pid.path.replaceAll("'", "'\\''");
  return "sleep 8 & echo \$! > '$path'; wait; printf late";
}

void main() {
  final network = HttpOverrides.current;
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = network;

  test('单条命令按平台使用本机语法，仍然默认询问', () async {
    final p = OxAppProviders()..ensureBuiltinTools();
    addTearDown(p.dispose);
    final spec = p.toolRegistry.byName(OxShellTool.name)!;
    expect(spec.description, OxShellTool.description(Platform.operatingSystem));
    expect(OxShellTool.description('windows'), contains('PowerShell 7'));
    expect(OxShellTool.description('android'), contains('/system/bin/sh'));
    final result = await p.toolExecutor.execute(
      callId: 'ask',
      toolName: spec.name,
      arguments: {'command': 'echo ok'},
      context: (agentId: p.currentAgentId, sessionId: 'test'),
    );
    expect(result.needsConfirmation, isTrue);
  });

  testWidgets('缺少 PowerShell 时提供微软安装入口', (tester) async {
    const channel = MethodChannel('orionekox/terminal');
    final binary = tester.binding.defaultBinaryMessenger;
    binary.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'resolvePowerShell');
      return '';
    });
    addTearDown(() => binary.setMockMethodCallHandler(channel, null));
    await expectLater(
      OxShellTool.powerShellPath(),
      throwsA(
        isA<OxToolExecutionError>().having(
          (e) => e.message,
          'message',
          OxShellTool.missingPowerShell,
        ),
      ),
    );
    String? opened;
    final message = OxChatMessage(
      id: 'test',
      isUser: false,
      text: '',
      toolChain: const [
        OxToolCallTrace(
          id: 'missing',
          toolName: OxShellTool.name,
          argsSummary: '',
          durationMs: 1,
          success: false,
          isError: true,
          outputSummary: OxShellTool.missingPowerShell,
          outcome: OxToolCallOutcome.failed,
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OxThemeScope(
            tokens: OxThemes.paperInk,
            child: SingleChildScrollView(
              child: OxToolCallCard(
                message: message,
                expanded: true,
                highlighted: false,
                onToggle: () {},
                onWebLink: (url) => opened = url,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('安装 PowerShell 7'));
    await tester.tap(find.text('安装 PowerShell 7'));
    expect(opened, OxShellTool.installUrl);
  });

  test('输出保持有界，并保留中文、错误和退出码', () async {
    Future<String> run(String command) => OxShellTool.run(command, null, () {});
    expect(jsonDecode(await run("printf 甲; printf 乙 >&2")), {
      'exitCode': 0,
      'stdout': '甲',
      'stderr': '乙',
    });
    final long = jsonDecode(
      await run("printf '%050000d' 1; printf '%050000d' 2 >&2"),
    );
    expect(long['truncated'], true);
    expect(long['stdout'], hasLength(OxShellTool.outputLimit));
    expect(long['stderr'], hasLength(OxShellTool.outputLimit));
    await expectLater(
      run('printf 错误 >&2;exit 21'),
      throwsA(
        isA<OxToolExecutionError>().having(
          (e) => jsonDecode(e.message),
          'result',
          {'exitCode': 21, 'stderr': '错误'},
        ),
      ),
    );
  }, skip: !Platform.isLinux);

  test('超时和取消都停止本次启动的子进程', () async {
    final dir = Directory.systemTemp.createTempSync('shell-test-');
    addTearDown(() => dir.deleteSync(recursive: true));
    for (final cancel in [true, false]) {
      final file = File('${dir.path}/$cancel');
      final handle = OxToolCancellation();
      final task = OxShellTool.run(
        probe(file),
        handle,
        () {},
        limit: const Duration(seconds: 1),
      );
      final failed = expectLater(
        task,
        throwsA(
          isA<OxToolExecutionError>().having(
            (e) => e.message,
            'reason',
            contains(cancel ? '取消' : '超时'),
          ),
        ),
      );
      final pid = await childPid(file);
      if (cancel) handle.cancel();
      await failed;
      await expectStopped(pid);
    }
  }, skip: !Platform.isLinux);
  final installed =
      '${Platform.environment['ProgramFiles']}\\PowerShell\\7\\pwsh.exe';
  test('PowerShell 7 的中文输出与退出码', () async {
    const channel = MethodChannel('orionekox/terminal');
    final binary =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    binary.setMockMethodCallHandler(channel, (_) async => installed);
    addTearDown(() => binary.setMockMethodCallHandler(channel, null));
    final result = jsonDecode(
      await OxShellTool.run("Write-Output '花期'", null, () {}),
    );
    expect(result, {'exitCode': 0, 'stdout': '花期'});
    await expectLater(
      OxShellTool.run('exit 23', null, () {}),
      throwsA(
        isA<OxToolExecutionError>().having(
          (e) => jsonDecode(e.message)['exitCode'],
          'exit code',
          23,
        ),
      ),
    );
  }, skip: !Platform.isWindows || !File(installed).existsSync());

  for (final name in ['shell_exec', 'web_search']) {
    test('$name 停止后旧结果不回填，立即重发成功', () async {
      final dir = Directory.systemTemp.createTempSync('cancel-test-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final child = File('${dir.path}/pid');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final endpoint = 'http://${server.address.address}:${server.port}';
      final searchStarted = Completer<void>();
      final completeSearch = Completer<void>();
      addTearDown(() {
        if (!completeSearch.isCompleted) completeSearch.complete();
      });
      var rounds = 0;
      server.listen((request) async {
        await request.drain<void>();
        final response = request.response;
        if (request.uri.path == '/search') {
          searchStarted.complete();
          await completeSearch.future;
          try {
            response.write(
              '{"results":[{"title":"late","url":"https://example.com"}]}',
            );
            await response.close();
          } on IOException {
            // 请求方已经关闭连接。
          }
          return;
        }
        final initial = ++rounds == 1;
        final args = name == 'shell_exec'
            ? {'command': probe(child)}
            : {'query': '今日花期'};
        final delta = initial
            ? {
                'tool_calls': [
                  {
                    'index': 0,
                    'type': 'function',
                    'id': 'work',
                    'function': {'name': name, 'arguments': jsonEncode(args)},
                  },
                ],
              }
            : {'content': '本轮已完成'};
        response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        final body = jsonEncode({
          'choices': [
            {
              'index': 0,
              'delta': delta,
              'finish_reason': initial ? 'tool_calls' : 'stop',
            },
          ],
        });
        response.write('data: $body\n\ndata: [DONE]\n\n');
        await response.close();
      });
      final app = OxAppProviders()..ensureBuiltinTools();
      addTearDown(app.dispose);
      app.upsertProvider(
        OxProviderConfig(
          id: 'local',
          name: '本地',
          endpoint: '$endpoint/v1',
          protocol: 'openai',
          apiKey: 'test',
          models: const ['model'],
          selectedModel: 'model',
          webSettings: (
            search: OxWebEngine.searxng,
            fetch: OxWebEngine.direct,
            instance: endpoint,
          ),
        ),
      );
      const agent = OxAgentSummary(
        id: 'observer',
        name: '观察员',
        providerId: 'local',
        model: 'model',
      );
      app.upsertAgent(agent);
      final rt = OxChatRuntimeController(
        appProviders: app,
        seedInitialDemo: false,
      )..updateActiveSessionBinding(agentId: agent.id);
      addTearDown(rt.dispose);
      app.setSessionToolMode(
        rt.activeSessionId,
        agent.id,
        OxToolPermissionMode.full,
      );
      final previous = rt.sendMessageWithActiveConfig('查询花期');
      int? pid;
      if (name == 'shell_exec') {
        pid = await childPid(child);
      } else {
        await searchStarted.future.timeout(const Duration(seconds: 3));
      }
      final old = rt.messages.last;
      rt.stopStream();
      final saved = old.toolChain.single.toJson();
      final next = rt.sendMessageWithActiveConfig('再来一次');
      await previous.timeout(const Duration(seconds: 2));
      if (pid != null) await expectStopped(pid);
      completeSearch.complete();
      expect(await next, isTrue);
      expect(rounds, 2);
      expect(rt.messages.last.text, '本轮已完成');
      expect(old.toolChain.single.toJson(), saved);
      expect(old.toolChain.single.success, isFalse);
    }, skip: name == 'shell_exec' && !Platform.isLinux);
  }
}
