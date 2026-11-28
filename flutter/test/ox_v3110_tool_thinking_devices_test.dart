import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/widgets/ox_thinking_card.dart';
import 'package:orionekox/features/chat/widgets/ox_tool_call_card.dart';
import 'package:orionekox/features/cross_platform/ox_v4_devices_page.dart';

void main() {
  group('v3.11.0 多步工具时间轴与展开、长思考全屏阅读及设备页大字零溢出回归', () {
    testWidgets('窄屏大字下确认操作与当前工具参数留在同一张卡', (tester) async {
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const previous = OxToolCallTrace(id: 'done', toolName: 'read_file', argsSummary: '',
        outputSummary: '已读取', durationMs: 12, success: true);
      const pending = OxToolCallTrace(id: 'active', toolName: 'mcp_weekday_123456789012345678901234',
        mcpLabel: '公历 · weekday', argsSummary: '{"day":"2024-02-29"}',
        outputSummary: '', durationMs: 0, success: false);
      final choices = <OxApprovalStatus>[];
      final message = OxChatMessage(id: 'm', isUser: false, text: '',
        toolChain: [previous, pending], approvalStatus: OxApprovalStatus.pending);
      late StateSetter update;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              textScaler: TextScaler.linear(1.65),
              highContrast: true,
            ),
            child: Scaffold(
              body: OxThemeScope(
                tokens: OxThemes.paperInk,
                child: StatefulBuilder(
                  builder: (context, setState) {
                    update = setState;
                    return OxToolCallCard(
                      message: message,
                      expanded: false,
                      highlighted: false,
                      onToggle: () {},
                      approval: (tool: pending, decide: choices.add),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text(pending.mcpLabel), findsOneWidget);
      expect(find.text(pending.argsSummary), findsOneWidget);
      expect(find.text(previous.toolName), findsNothing);
      final status = find.byType(OxStatusMorph);
      expect(
        tester.widget<OxStatusMorph>(status).phase,
        OxStatusPhase.waitingApproval,
      );
      expect(
        tester.widget<OxStatusMorph>(status).color,
        OxThemes.paperInk.colors.contentPrimary,
      );
      await tester.tap(find.text('批准执行'));
      await tester.tap(find.text('拒绝'));
      expect(choices, [OxApprovalStatus.approved, OxApprovalStatus.rejected]);
      update(() {
        message.approvalStatus = OxApprovalStatus.approved;
        message.deliveryState = 'streaming';
      });
      await tester.pumpAndSettle();
      expect(find.text('批准执行'), findsNothing);
      expect(find.text('拒绝'), findsNothing);
      expect(find.text('已完成'), findsNothing);
      expect(tester.widget<OxStatusMorph>(status).phase, OxStatusPhase.running);

      update(() {
        message.toolChain[1] = pending.copyWith(
          outcome: OxToolCallOutcome.failed,
        );
      });
      await tester.pumpAndSettle();
      expect(tester.widget<OxStatusMorph>(status).phase, OxStatusPhase.failure);
      expect(find.text('失败'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('断流后的工具卡显示未收到结果', (tester) async {
      final message = OxChatMessage(
        id: 'incomplete-tool',
        isUser: false,
        text: '已收到的正文',
        deliveryState: 'interrupted',
        toolChain: const [
          OxToolCallTrace(
            id: 'call1',
            toolName: 'shell_exec',
            argsSummary: '{}',
            outputSummary: '',
            durationMs: 0,
            success: false,
            outcome: OxToolCallOutcome.unconfirmed,
          ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OxToolCallCard(
              message: message,
              expanded: false,
              highlighted: false,
              onToggle: () {},
            ),
          ),
        ),
      );

      expect(find.text('未收到结果'), findsOneWidget);
      expect(find.text('执行中'), findsNothing);
      expect(find.text('已完成'), findsNothing);
      expect(
        tester.widget<OxStatusMorph>(find.byType(OxStatusMorph)).phase,
        OxStatusPhase.unconfirmed,
      );
    });

    testWidgets('流式追加工具步骤时保留当前展开的结果', (tester) async {
      final output = List.generate(10, (index) => '输出 ${index + 1}').join('\n');
      final message = OxChatMessage(
        id: 'streaming-tools',
        isUser: false,
        text: '',
        toolChain: [
          OxToolCallTrace(
            id: 'first',
            toolName: 'memory_search',
            argsSummary: '查询',
            outputSummary: output,
            durationMs: 18,
            success: true,
          ),
        ],
      );
      var reduced = false;
      late StateSetter update;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            return OxMotionScope(
              config: OxMotionConfig(reduceMotion: reduced),
              child: MaterialApp(
                home: Scaffold(
                  body: SingleChildScrollView(
                    child: OxToolCallCard(
                      message: message,
                      expanded: true,
                      highlighted: false,
                      onToggle: () {},
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('展开全部（共 10 行）'));
      await tester.pumpAndSettle();
      expect(find.text('收起内容'), findsOneWidget);

      update(() {
        message.toolChain.add(const OxToolCallTrace(
          id: 'second',
          toolName: 'shell_exec',
          argsSummary: '',
          outputSummary: '',
          durationMs: 0,
          success: false,
        ));
      });
      await tester.pump();
      expect(find.text('收起内容'), findsOneWidget);
      expect(find.text('2. 执行终端命令'), findsOneWidget);
      await tester.pumpAndSettle();

      final card = find.byType(OxToolCallCard);
      final before = tester.getSize(card).height;
      update(() {
        message.toolChain[1] = message.toolChain[1].copyWith(
          outputSummary: '编译完成。\n已写入执行结果。\n可继续操作。',
          success: true,
        );
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      final intermediate = tester.getSize(card).height;
      expect(intermediate, greaterThan(before));

      update(() => reduced = true);
      await tester.pump();
      final completed = tester.getSize(card).height;
      expect(completed, greaterThan(intermediate));
      await tester.pump(const Duration(milliseconds: 120));
      expect(tester.getSize(card).height, completed);
      expect(find.text('收起内容'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('同名工具调用保留各自回执，执行中的批次继续显示进度', (tester) async {
      const first = OxToolCallTrace(
        id: 'first',
        callId: 'lookup-first',
        toolName: 'file_read',
        argsSummary: '第一份文件',
        outputSummary: '文件不存在',
        durationMs: 12,
        success: false,
        outcome: OxToolCallOutcome.failed,
      );
      const second = OxToolCallTrace(
        id: 'second',
        callId: 'lookup-second',
        toolName: 'file_read',
        argsSummary: '第二份文件',
        outputSummary: '',
        durationMs: 0,
        success: false,
      );
      final message = OxChatMessage(
        id: 'file-check',
        isUser: false,
        text: '',
        toolChain: [first, second],
      );
      var expanded = false;
      late StateSetter update;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: StatefulBuilder(
                builder: (context, setState) {
                  update = setState;
                  return OxToolCallCard(
                    message: message,
                    expanded: expanded,
                    highlighted: false,
                    onToggle: () => update(() => expanded = !expanded),
                  );
                },
              ),
            ),
          ),
        ),
      );

      final heading = find.text('读取文件 等 2 步');
      expect(find.text('等待结果'), findsOneWidget);
      expect(find.text('1/2 步已结束'), findsOneWidget);
      update(() => message.deliveryState = 'streaming');
      await tester.pumpAndSettle();
      expect(find.text('执行中'), findsOneWidget);

      final card = find.byType(OxToolCallCard);
      final collapsedHeight = tester.getSize(card).height;
      await tester.tap(heading);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      expect(tester.getSize(card).height, greaterThan(collapsedHeight));
      await tester.tap(heading);
      await tester.pumpAndSettle();
      expect(tester.getSize(card).height, collapsedHeight);

      await tester.tap(heading);
      await tester.pumpAndSettle();
      final firstStep = find.byKey(const ValueKey(('first', 0)));
      final secondStep = find.byKey(const ValueKey(('second', 1)));
      Finder inStep(Finder step, String text) =>
          find.descendant(of: step, matching: find.text(text));
      expect(inStep(firstStep, '第一份文件'), findsOneWidget);
      expect(inStep(firstStep, '文件不存在'), findsOneWidget);
      expect(inStep(secondStep, '第二份文件'), findsOneWidget);
      expect(inStep(secondStep, '文件不存在'), findsNothing);

      update(() {
        message.toolChain[1] = second.copyWith(
          outcome: OxToolCallOutcome.success,
          outputSummary: '读取完成',
        );
      });
      await tester.pumpAndSettle();
      expect(find.text('2/2 步已结束'), findsOneWidget);
      expect(find.text('执行中'), findsNothing);
      expect(inStep(firstStep, '文件不存在'), findsOneWidget);
      expect(inStep(firstStep, '读取完成'), findsNothing);
      expect(inStep(secondStep, '读取完成'), findsOneWidget);
    });

    testWidgets('窄屏大字下被折行裁掉的结果可以阅读完整内容', (tester) async {
      tester.view.physicalSize = const Size(340, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final payload = List.filled(42, '记录 ').join().trim();
      final message = OxChatMessage(
        id: 'wide-payload',
        isUser: false,
        text: '',
        toolChain: [
          OxToolCallTrace(
            id: 'long-line',
            toolName: 'file_read',
            argsSummary: '',
            outputSummary: payload,
            durationMs: 4,
            success: true,
          ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              textScaler: TextScaler.linear(2),
              disableAnimations: true,
              highContrast: true,
            ),
            child: Scaffold(
              body: SingleChildScrollView(
                child: OxToolCallCard(
                  message: message,
                  expanded: true,
                  highlighted: false,
                  onToggle: () {},
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('展开全部'));
      await tester.pump();
      expect(find.text('收起内容'), findsOneWidget);
      expect(find.byType(SelectableText), findsOneWidget);
      expect(
        tester.widget<SelectableText>(find.byType(SelectableText)).data,
        payload,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('OxToolCallCard 多步调用展示垂直时间轴并支持超长载荷展开/收起', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final longOutput = List<String>.generate(
        10,
        (i) => 'line_${i + 1}: 校验渲染耗时 ${(i + 1) * 3}ms',
      ).join('\n');

      final msg = OxChatMessage(
        id: 'm_multi_tool',
        isUser: false,
        text: '多步执行完成',
        toolChain: <OxToolCallTrace>[
          const OxToolCallTrace(
            id: 't1',
            toolName: 'memory_search',
            argsSummary: '{"query":"layout"}',
            outputSummary: '命中 2 条记忆',
            durationMs: 18,
            success: true,
            callId: 'c1',
          ),
          OxToolCallTrace(
            id: 't2',
            toolName: 'shell_exec',
            argsSummary: '{"cmd":"flutter test"}',
            outputSummary: longOutput,
            durationMs: 420,
            success: true,
            callId: 'c2',
          ),
        ],
      );

      await tester.pumpWidget(
        OxMotionScope(
          config: const OxMotionConfig(reduceMotion: true),
          child: OxThemeScope(
            tokens: OxThemes.obsidianGlass,
            child: MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(14),
                  child: OxToolCallCard(
                    message: msg,
                    expanded: true,
                    highlighted: false,
                    onToggle: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('1. 检索记忆'), findsOneWidget);
      expect(find.text('2. 执行终端命令'), findsOneWidget);
      expect(find.text('展开全部（共 10 行）'), findsOneWidget);

      await tester.tap(find.text('展开全部（共 10 行）'));
      await tester.pumpAndSettle();
      expect(find.text('收起内容'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('OxThinkingCard 长思考展开支持「全屏阅读」弹窗', (tester) async {
      final longThinking = '逐步排查每个子页面的字号、边距、热区与动效阻尼参数。' * 12;

      await tester.pumpWidget(
        OxMotionScope(
          config: const OxMotionConfig(reduceMotion: true),
          child: OxThemeScope(
            tokens: OxThemes.paperInk,
            child: MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(14),
                  child: OxThinkingCard(
                    thinkingText: longThinking,
                    expanded: true,
                    onToggle: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('全屏阅读'), findsOneWidget);
      await tester.tap(find.text('全屏阅读'));
      await tester.pumpAndSettle();
      expect(find.textContaining('完整思考过程（'), findsOneWidget);
      expect(find.text('复制完整思考过程'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('OxV4DevicesPage 在 360dp × 1.5x 大字号下总览与配对页零溢出', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final providers = OxAppProviders();
      addTearDown(providers.dispose);

      await tester.pumpWidget(
        OxMotionScope(
          config: const OxMotionConfig(reduceMotion: true),
          child: OxThemeScope(
            tokens: OxThemes.obsidianGlass,
            child: MaterialApp(
              home: MediaQuery(
                data: const MediaQueryData(
                  size: Size(360, 780),
                  textScaler: TextScaler.linear(1.5),
                ),
                child: Scaffold(
                  body: OxV4DevicesPage(providers: providers),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('设备'), findsOneWidget);
      expect(find.text('扫描局域网'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('配对设备'));
      await tester.pumpAndSettle();
      expect(find.text('设备配对'), findsOneWidget);
      expect(find.text('验证'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
