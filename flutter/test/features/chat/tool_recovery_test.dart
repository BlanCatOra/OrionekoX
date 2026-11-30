import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_shell.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/variants/paper_ink/chat_page.dart';
import 'package:orionekox/features/chat/variants/paper_ink/runtime_projection.dart';
import 'package:orionekox/features/chat/widgets/ox_tool_call_card.dart';
import 'package:orionekox/features/cross_platform/ox_v4_devices_page.dart';
import 'package:orionekox/features/data_security/wireless_pairing_guide.dart';
import 'package:orionekox/features/tools/tool_execution_chain_page.dart';

OxToolCallTrace call(
  String name,
  OxToolCallOutcome outcome, {
  String command = 'adb pair 192.0.2.20:37000',
  String diagnostic = 'Failed to authenticate to 192.0.2.20',
  String label = '',
}) => OxToolCallTrace(
  id: 'trace',
  toolName: name,
  mcpLabel: label,
  callId: 'request',
  argsSummary: jsonEncode({'command': command}),
  outputSummary: jsonEncode({'exitCode': 1, 'stderr': diagnostic}),
  durationMs: 0,
  success: false,
  isError: true,
  outcome: outcome,
);

void main() {
  test('人工拒绝、旧策略拦截和真实工具失败分别往返原状态', () {
    const name = 'mcp_weekday_aaaaaaaaaaaaaaaaaaaaaaaa';
    OxChatMessage read(String reason, String outcome) =>
        OxChatMessage.fromJson({
          'id': 'reply',
          'isUser': false,
          'text': '日历',
          'approvalStatus': 'approved',
          'toolChain': [
            {
              'id': 't1',
              'toolName': name,
              'success': false,
              'isError': true,
              'outcome': outcome,
              'outputSummary': reason,
            },
          ],
        });
    for (final (reason, key, expected) in [
      ('此 Agent 没有可用的 MCP 连接', 'rejected', OxToolCallOutcome.denied),
      ('工具已停用：$name', 'rejected', OxToolCallOutcome.denied),
      ('此工具不在工作流允许使用的本地工具范围内。', 'rejected', OxToolCallOutcome.denied),
      ('用户拒绝执行：$name', 'rejected', OxToolCallOutcome.rejected),
      ('其他原因', 'rejected', OxToolCallOutcome.rejected),
      ('远端错误', 'failed', OxToolCallOutcome.failed),
      ('本轮请求中的工具已移除', 'denied', OxToolCallOutcome.denied),
    ]) {
      final m = read(reason, key);
      expect(m.toolChain.single.resolvedOutcome, expected);
      expect(
        OxChatMessage.fromJson(m.toJson()).toolChain.single.resolvedOutcome,
        expected,
      );
      expect(m.approvalStatus, OxApprovalStatus.approved);
      if (expected == OxToolCallOutcome.denied) {
        expect(
          projectRuntimeMessages([m])
              .where((row) => row.toolStatus != null)
              .single
              .toolStatus,
          PaperToolStatus.denied,
        );
      }
    }
  });

  test('同名的 Codex 原生命令和第三方 MCP 具有不同检查入口', () {
    final trace = call('terminal', OxToolCallOutcome.failed);
    OxChatMessage message(String? kind) => OxChatMessage(
      id: 'r',
      isUser: false,
      text: '',
      backend: 'codex',
      harnessEvents: [
        {'type': 'tool_call', 'id': trace.callId, 'item_type': ?kind},
      ],
    );
    expect(
      OxToolPresentation.canInspectTerminal(message('mcpToolCall'), trace),
      isFalse,
    );
    expect(
      OxToolPresentation.canInspectTerminal(message('commandExecution'), trace),
      isTrue,
    );
    expect(
      OxToolPresentation.canInspectTerminal(message(null), trace),
      isFalse,
    );
    final oldCommand = OxToolCallTrace.fromJson({
      ...trace.toJson(),
      'argsSummary': 'pwd',
    });
    expect(
      OxToolPresentation.canInspectTerminal(message(null), oldCommand),
      isTrue,
    );
  });

  test('实际本机命令退出失败保留结构化退出码', () async {
    final app = OxAppProviders()..ensureBuiltinTools();
    addTearDown(app.dispose);
    final result = await app.toolExecutor.execute(
      callId: 'exit',
      toolName: 'shell_exec',
      arguments: {'command': 'exit 7'},
      confirmed: true,
      context: (agentId: app.currentAgentId, sessionId: 'commands'),
    );
    expect(result.ok, isFalse);
    expect(result.denied, isFalse);
    expect(jsonDecode(result.error)['exitCode'], 7);
  });

  test('无线配对只从明确的本机 adb 认证结果取目标', () {
    OxToolCallTrace command(String cmd, String why) => call(
      'shell_exec',
      OxToolCallOutcome.failed,
      command: cmd,
      diagnostic: why,
    );
    const refused = 'Failed to authenticate to device';
    for (final trace in [
      command('adb devices', refused),
      command('adb pair 192.0.2.20:37000 && echo two', refused),
      command('adb pair 192.0.2.20:37000', 'Connection refused'),
      command('ssh 192.0.2.20', refused),
    ]) {
      expect(OxToolPresentation.wirelessPairingTarget(trace), isNull);
    }
    final withCode = command('adb pair 192.0.2.20:37000 123456', refused);
    expect(
      OxToolPresentation.wirelessPairingTarget(withCode),
      '192.0.2.20:37000',
    );
  });

  testWidgets('同一条历史回复按步骤显示失权、人工拒绝和运行失败', (tester) async {
    tester.view.physicalSize = const Size(800, 1150);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final providers = OxAppProviders();
    final runtime = OxChatRuntimeController(appProviders: providers);
    addTearDown(providers.dispose);
    addTearDown(runtime.dispose);
    runtime.createSession('日历', agentId: 'ox');
    const name = 'mcp_weekday_aaaaaaaaaaaaaaaaaaaaaaaa';
    final reply = OxChatMessage.fromJson({
      'id': 'reply',
      'isUser': false,
      'text': '本轮日历',
      'approvalStatus': 'approved',
      'toolChain': [
        for (final (id, outcome, reason) in [
          ('first', 'rejected', '此 Agent 没有可用的 MCP 连接'),
          ('second', 'rejected', '用户拒绝执行：$name'),
          ('third', 'failed', '日历服务返回错误'),
        ])
          {
            'id': id,
            'toolName': name,
            'mcpLabel': '日历 · weekday',
            'outcome': outcome,
            'outputSummary': reason,
            'success': false,
            'isError': true,
            'durationMs': id == 'second' ? 0 : 18,
          },
      ],
    });
    runtime.messages.add(OxChatMessage.fromJson(reply.toJson()));
    await tester.pumpWidget(
      MaterialApp(
        home: MessageToolLogsPage(
          providers: providers,
          runtime: runtime,
          agentId: 'ox',
          sessionId: runtime.activeSessionId,
          messageId: reply.id,
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final label in ['未获授权', '已拒绝', '失败', '用户拒绝执行', '日历服务返回错误', '18ms']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.textContaining('mcp_weekday_'), findsNothing);
    expect(find.text('0ms'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('快捷操作只跟随当前回复内实际失败的终端工具，配对回到对应地址', (tester) async {
    tester.view.physicalSize = const Size(390, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = OxRouter();
    final providers = OxAppProviders()
      ..updateMotion(const OxMotionConfig(reduceMotion: true))
      ..markWirelessPaired('192.0.2.99', 37221);
    addTearDown(router.dispose);
    addTearDown(providers.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: OxShell(router: router, providers: providers),
      ),
    );
    await tester.pumpAndSettle();
    final runtime = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    runtime.createSession('工具记录', agentId: 'ox');
    final session = runtime.activeSessionId;
    Future<void> show(OxToolCallTrace t, {String backend = ''}) async {
      runtime.messages.clear();
      runtime.messages.add(
        OxChatMessage(
          id: 'reply',
          isUser: false,
          text: '检查 NAS SSH 令牌与配对信息。',
          toolChain: [t],
          backend: backend,
        ),
      );
      runtime.notifyListeners();
      await tester.pumpAndSettle();
    }

    for (final t in [
      call(
        'mcp_weekday_aaaaaaaaaaaaaaaaaaaaaaaa',
        OxToolCallOutcome.failed,
        label: '日历 · weekday',
      ),
      call('memory_search', OxToolCallOutcome.failed),
      call('operit_exec_aabbccddeeff1122', OxToolCallOutcome.failed),
      call('shell_exec', OxToolCallOutcome.rejected),
      call('shell_exec', OxToolCallOutcome.cancelled),
      call('shell_exec', OxToolCallOutcome.timeout),
      call('shell_exec', OxToolCallOutcome.denied),
    ]) {
      await show(t);
      expect(find.text('重新配对设备'), findsNothing);
      expect(find.text('重新配对 NAS'), findsNothing);
      expect(find.text('在终端排查'), findsNothing);
      expect(find.byTooltip('打开终端'), findsNothing);
    }
    await show(
      call(
        'shell_exec',
        OxToolCallOutcome.failed,
        command: 'ssh host',
        diagnostic: 'Permission denied (publickey)',
      ),
    );
    expect(find.text('重新配对设备'), findsNothing);
    await tester.tap(find.text('在终端排查'));
    await tester.pumpAndSettle();
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.terminal);
    expect(router.activeSubEntry?.params['sessionId'], session);
    expect(router.activeSubEntry?.params['messageId'], 'reply');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    runtime.messages.add(OxChatMessage(id: 'next', isUser: true, text: '新问题'));
    runtime.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('在终端排查'), findsNothing);

    for (final (verb, sourcePort, expected) in [
      ('pair', 37000, '192.0.2.20:37000'),
      ('connect', 41000, ''),
    ]) {
      await show(
        call(
          'shell_exec',
          OxToolCallOutcome.failed,
          command: 'adb $verb 192.0.2.20:$sourcePort',
        ),
      );
      await tester.tap(find.text('重新配对设备'));
      await tester.pumpAndSettle();
      expect(router.activeSubEntry?.tab, OxMainTab.chat);
      expect(router.activeSubEntry?.params['mode'], 'pair');
      expect(
        find.descendant(
          of: find.byType(OxV4DevicesPage),
          matching: find.byType(OxWirelessPairingPanel),
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widget<OxV4DevicesPage>(find.byType(OxV4DevicesPage))
            .initialPairEndpoint,
        expected,
      );
      if (verb == 'pair') {
        await tester.tap(find.text('‹ 对话'));
      } else {
        await tester.binding.handlePopRoute();
      }
      await tester.pumpAndSettle();
      expect(router.activeSubEntry, isNull);
      expect(runtime.activeSessionId, session);
      expect(runtime.messages.single.id, 'reply');
    }
    await tester.tap(find.text('重新配对设备'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(router.activeSubEntry, isNull);
    await show(call('Bash', OxToolCallOutcome.failed), backend: 'claude');
    expect(find.text('重新配对设备'), findsNothing);
    expect(find.text('在终端排查'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });
}
