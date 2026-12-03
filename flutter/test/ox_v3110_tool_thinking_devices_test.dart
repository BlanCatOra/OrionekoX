import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/widgets/ox_thinking_card.dart';
import 'package:orionekox/features/chat/widgets/ox_tool_call_card.dart';
import 'package:orionekox/features/cross_platform/ox_v4_devices_page.dart';
import 'package:orionekox/features/data_security/wireless_pairing_guide.dart';

void main() {
  group('v3.11.0 多步工具时间轴与展开、长思考全屏阅读及设备页大字零溢出回归', () {
    testWidgets('手动停止在工具卡与结果中使用中性的停止状态', (tester) async {
      final message = OxChatMessage(
        id: 'interrupted-tool',
        isUser: false,
        text: '',
        deliveryState: 'interrupted',
        toolChain: const [
          OxToolCallTrace(
            id: 'stopped-hold',
            toolName: 'phone_display',
            argsSummary: '{"action":"long_press"}',
            outputSummary: '已取消',
            durationMs: 0,
            success: false,
            outcome: OxToolCallOutcome.cancelled,
          ),
        ],
      );
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: OxThemeScope(
            tokens: OxThemes.paperInk,
            child: OxToolCallCard(
              message: message,
              expanded: true,
              highlighted: false,
              onToggle: () {},
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final status = tester.widget<OxStatusMorph>(find.byType(OxStatusMorph));
      expect(status.phase, OxStatusPhase.cancelled);
      expect(status.color, OxThemes.paperInk.colors.contentSecondary);
      expect(find.byIcon(Icons.stop_circle_outlined), findsWidgets);
      expect(find.text('结束状态'), findsOneWidget);
      expect(find.text('错误输出'), findsNothing);
    });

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
      await tester.tap(find.text('输入参数'));
      await tester.pumpAndSettle();
      final parameterTitle = find.text('查看输入参数');
      expect(parameterTitle, findsOneWidget);
      expect(
        tester.widget<SelectableText>(find.byType(SelectableText)).data,
        '{\n  "day": "2024-02-29"\n}',
      );
      expect(choices, isEmpty);
      Navigator.of(tester.element(parameterTitle)).pop();
      await tester.pumpAndSettle();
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
      expect(find.text('1 步未完成'), findsOneWidget);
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

    testWidgets('阅读结果跟随原步骤，并响应减弱动效', (tester) async {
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
      await tester.tap(find.text('执行结果'));
      await tester.pump();
      final sheetTitle = find.text('查看执行结果');
      expect(
        ModalRoute.of(tester.element(sheetTitle))!.animation!.isAnimating,
        isTrue,
      );
      await tester.pumpAndSettle();
      final reader = find.byType(SelectableText);
      expect(tester.widget<SelectableText>(reader).data, output);

      update(() {
        message.toolChain.add(
          const OxToolCallTrace(
            id: 'second',
            toolName: 'memory_search',
            argsSummary: '',
            outputSummary: '',
            durationMs: 0,
            success: false,
          ),
        );
      });
      await tester.pump();
      expect(tester.widget<SelectableText>(reader).data, output);

      final updatedOutput = '$output\n原步骤的后续结果';
      update(() {
        final first = message.toolChain.removeAt(0);
        message.toolChain.add(
          OxToolCallTrace(
            id: first.id,
            callId: 'confirmed-call',
            toolName: first.toolName,
            argsSummary: first.argsSummary,
            outputSummary: updatedOutput,
            durationMs: first.durationMs,
            success: true,
          ),
        );
      });
      await tester.pumpAndSettle();
      expect(tester.widget<SelectableText>(reader).data, updatedOutput);
      Navigator.of(tester.element(sheetTitle)).pop();
      await tester.pumpAndSettle();

      final card = find.byType(OxToolCallCard);
      final before = tester.getSize(card).height;
      update(() {
        message.toolChain[0] = message.toolChain[0].copyWith(
          outputSummary: '另一条调用的结果',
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
      final originalStep = find.byKey(
        const ValueKey(('streaming-tools', ('first', ''), 0)),
      );
      await tester.tap(
        find.descendant(of: originalStep, matching: find.text('执行结果')),
      );
      await tester.pump();
      expect(
        ModalRoute.of(tester.element(sheetTitle))!.animation!.isCompleted,
        isTrue,
      );
      expect(tester.widget<SelectableText>(reader).data, updatedOutput);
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
      final progress = find.byType(OxSpringProgressBar);
      expect(find.text('等待结果'), findsOneWidget);
      expect(find.text('1/2 步已结束'), findsOneWidget);
      expect(tester.widget<OxSpringProgressBar>(progress).value, .5);
      update(() => message.deliveryState = 'streaming');
      await tester.pump();
      expect(find.text('执行中'), findsOneWidget);
      expect(find.text('等待结果'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('等待结果'), findsNothing);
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
      final firstStep = find.byKey(
        const ValueKey(('file-check', ('first', ''), 0)),
      );
      final secondStep = find.byKey(
        const ValueKey(('file-check', ('second', ''), 0)),
      );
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
      expect(find.text('2/2 步已结束'), findsNothing);
      expect(tester.widget<OxSpringProgressBar>(progress).value, 1);
      expect(find.text('1 步未完成'), findsOneWidget);
      expect(find.text('执行中'), findsNothing);
      expect(inStep(firstStep, '文件不存在'), findsOneWidget);
      expect(inStep(firstStep, '读取完成'), findsNothing);
      expect(inStep(secondStep, '读取完成'), findsOneWidget);
    });

    for (final reduced in [false, true]) {
      testWidgets('多步调用完成时正文对齐，减弱动效=$reduced', (tester) async {
        tester.view.physicalSize = const Size(360, 740);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        const completed = OxToolCallTrace(
          id: 'one',
          toolName: 'read_file',
          argsSummary: '',
          outputSummary: '已读取',
          durationMs: 8,
          success: true,
        );
        const pending = OxToolCallTrace(
          id: 'two',
          toolName: 'read_file',
          argsSummary: '',
          outputSummary: '',
          durationMs: 0,
          success: false,
        );
        final message = OxChatMessage(
          id: 'read-two-files',
          isUser: false,
          text: '下面是这次读取的摘要。',
          deliveryState: 'streaming',
          toolChain: [completed, pending],
        );
        late StateSetter update;
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                disableAnimations: reduced,
                textScaler: const TextScaler.linear(1.65),
              ),
              child: child!,
            ),
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  update = setState;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      OxToolCallCard(
                        message: message,
                        expanded: false,
                        highlighted: false,
                        onToggle: () {},
                      ),
                      Text(message.text),
                    ],
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final body = find.text(message.text);
        final anchor = tester.getTopLeft(body);
        final fill = find.descendant(
          of: find.byType(OxSpringProgressBar),
          matching: find.byType(FractionallySizedBox),
        );
        double width() => tester.widget<FractionallySizedBox>(fill).widthFactor!;
        expect(width(), .5);

        update(() {
          message.toolChain[1] = pending.copyWith(
            outcome: OxToolCallOutcome.success,
            outputSummary: '已读取',
          );
          message.deliveryState = 'sent';
        });
        await tester.pump();
        expect(tester.getTopLeft(body), anchor);
        if (reduced) {
          expect(width(), 1);
        } else {
          expect(width(), .5);
          await tester.pump(const Duration(milliseconds: 90));
          expect(width(), inExclusiveRange(.5, 1));
          expect(tester.getTopLeft(body), anchor);
        }
        await tester.pumpAndSettle();
        expect(width(), closeTo(1, .001));
        expect(tester.getTopLeft(body), anchor);
        expect(find.text('已完成'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('多步工具标题跟随待完成操作，耗时保留在各步骤内', (tester) async {
      const read = OxToolCallTrace(
        id: 'read', toolName: 'file_read', argsSummary: '',
        outputSummary: '', durationMs: 0, success: false,
      );
      const search = OxToolCallTrace(
        id: 'search', toolName: 'memory_search', argsSummary: '',
        outputSummary: '', durationMs: 0, success: false,
      );
      final message = OxChatMessage(
        id: 'parallel-tools',
        isUser: false,
        text: '',
        deliveryState: 'streaming',
        toolChain: [read, search],
      );
      late StateSetter update;
      var expanded = false;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: StatefulBuilder(builder: (context, setState) {
              update = setState;
              return OxToolCallCard(
                message: message,
                expanded: expanded,
                highlighted: false,
                onToggle: () => setState(() => expanded = !expanded),
              );
            }),
          ),
        ),
      ));
      final reading = find.text('读取文件 等 2 步');
      final searching = find.text('检索记忆 等 2 步');
      expect(reading, findsOneWidget);

      update(() {
        message.toolChain[0] = read.copyWith(
          durationMs: 45, outcome: OxToolCallOutcome.success,
        );
      });
      await tester.pump();
      expect(reading, findsOneWidget);
      expect(searching, findsOneWidget);
      await tester.pumpAndSettle();
      expect(reading, findsNothing);
      expect(find.text('1/2 步已结束'), findsOneWidget);
      expect(find.text('45ms'), findsNothing);

      await tester.tap(searching);
      await tester.pumpAndSettle();
      update(() {
        message.toolChain[1] = search.copyWith(
          durationMs: 65, outcome: OxToolCallOutcome.success,
        );
      });
      await tester.pumpAndSettle();
      expect(find.text('45ms'), findsOneWidget);
      expect(find.text('65ms'), findsOneWidget);
      expect(find.text('110ms'), findsNothing);
      expect(find.text('2/2 步已结束'), findsNothing);
      expect(find.text('已完成'), findsOneWidget);
    });

    testWidgets('窄屏大字号可以换行阅读 JSON 并复制原文', (tester) async {
      tester.view.physicalSize = const Size(320, 680);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final value = 'abcdefgh' * 64;
      final payload = '  {"token":"$value"}\n';
      final clipboard = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard.add((call.arguments as Map)['text'] as String);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final message = OxChatMessage(
        id: 'wide-payload',
        isUser: false,
        text: '',
        toolChain: [
          OxToolCallTrace(
            id: 'long-line',
            toolName: 'file_read',
            argsSummary: payload,
            outputSummary: '',
            durationMs: 4,
            success: true,
          ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(2),
              disableAnimations: true,
              highContrast: true,
            ),
            child: child!,
          ),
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

      await tester.tap(find.text('输入参数'));
      await tester.pump();
      final title = find.text('查看输入参数');
      expect(
        ModalRoute.of(tester.element(title))!.animation!.isCompleted,
        isTrue,
      );
      expect(find.byType(SelectableText), findsOneWidget);
      expect(
        tester.widget<SelectableText>(find.byType(SelectableText)).data,
        '{\n  "token": "$value"\n}',
      );
      final editor = tester.state<EditableTextState>(find.byType(EditableText));
      final editable = editor.renderEditable;
      final start = editable.getLocalRectForCaret(
        const TextPosition(offset: 14),
      );
      final end = editable.getLocalRectForCaret(
        const TextPosition(offset: 110),
      );
      expect(end.top, greaterThan(start.bottom));
      final key = editable.getLocalRectForCaret(const TextPosition(offset: 7));
      await tester.longPressAt(editable.localToGlobal(key.center));
      await tester.pump();
      expect(editor.textEditingValue.selection.isCollapsed, isFalse);
      await tester.tap(find.byIcon(Icons.content_copy_rounded));
      await tester.pump();
      expect(clipboard, [payload]);
      Navigator.of(tester.element(title)).pop();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('查看工具参数时追加文本保留匹配项和滚动位置', (tester) async {
      tester.view.physicalSize = const Size(440, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const query = '目录标记';
      var payload = '{"text":"$query 壹 ${'清单 ' * 620} $query 贰 ${'记录 ' * 680}';
      late StateSetter update;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: OxMotionScope(
          config: const OxMotionConfig(reduceMotion: true),
          child: OxThemeScope(tokens: OxThemes.paperInk, child: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return OxToolCallCard(
                expanded: true, highlighted: false, onToggle: () {},
                message: OxChatMessage(
                  id: 'catalog-message', isUser: false, text: '', deliveryState: 'streaming',
                  toolChain: [OxToolCallTrace(
                    id: 'catalog-trace', callId: 'catalog-call', toolName: 'workspace_publish',
                    argsSummary: payload, outputSummary: '', durationMs: 0, success: false,
                    outcome: OxToolCallOutcome.pending,
                  )],
                ),
              );
            },
          )),
        )),
      ));
      await tester.tap(find.text('输入参数'));
      await tester.pumpAndSettle();
      expect(find.text('查看输入参数'), findsOneWidget);
      final input = find.byType(EditableText).hitTestable();
      await tester.enterText(input, query);
      await tester.pumpAndSettle();
      expect(find.text('1 / 2'), findsOneWidget);
      await tester.tap(find.byTooltip('下一处匹配'));
      await tester.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);
      final passage = find.byType(OxTextPassage);
      ScrollPosition reading() => tester.state<ScrollableState>(
        find.descendant(of: passage, matching: find.byType(Scrollable)).first,
      ).position;
      final originalScroll = reading();
      final offset = originalScroll.maxScrollExtent / 2;
      expect(offset, greaterThan(10));
      originalScroll.jumpTo(offset);
      await tester.pump();

      update(() => payload += ' 后记');
      await tester.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);
      expect(reading(), same(originalScroll));
      expect(reading().pixels, closeTo(offset, 0.5));
      expect(tester.widget<OxTextPassage>(passage).text, payload);

      update(() => payload += ' ${'长附录 ' * 15000}');
      final deadline = DateTime.now().add(const Duration(seconds: 4));
      do {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
        await tester.pump();
      } while (find.text('2 / 2').evaluate().isEmpty && DateTime.now().isBefore(deadline));
      expect(find.text('2 / 2'), findsOneWidget);
      expect(reading().pixels, closeTo(offset, 0.5));

      await tester.enterText(input, '后记');
      final next = DateTime.now().add(const Duration(seconds: 4));
      do {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
        await tester.pump();
      } while (find.text('1 / 1').evaluate().isEmpty && DateTime.now().isBefore(next));
      expect(find.text('1 / 1'), findsOneWidget);
      expect(reading(), isNot(same(originalScroll)));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('长日志可定位尾部，关闭阅读后保留聊天位置', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final longOutput = List<String>.generate(
        240,
        (i) => '日志 ${i + 1} 处理完成',
      ).join('\n');
      final controller = ScrollController();
      addTearDown(controller.dispose);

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
                  controller: controller,
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    children: [
                      const SizedBox(height: 180),
                      OxToolCallCard(
                        message: msg,
                        expanded: true,
                        highlighted: false,
                        onToggle: () {},
                      ),
                      const SizedBox(height: 780),
                    ],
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
      controller.jumpTo(144);
      await tester.pumpAndSettle();
      final card = find.byType(OxToolCallCard);
      final rect = tester.getRect(card);
      expect(find.textContaining('日志 240 处理完成'), findsNothing);

      await tester.tap(find.text('执行结果').last);
      await tester.pump();
      final title = find.text('查看执行结果');
      expect(find.byType(SelectionArea), findsOneWidget);
      expect(tester.getRect(card), rect);
      expect(controller.offset, 144);
      await tester.enterText(find.byType(EditableText), '日志 240 处理完成');
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(SelectionArea),
          matching: find.textContaining('日志 240 处理完成'),
        ),
        findsOneWidget,
      );
      Navigator.of(tester.element(title)).pop();
      await tester.pumpAndSettle();
      expect(tester.getRect(card), rect);
      expect(controller.offset, 144);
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
      expect(find.byType(OxWirelessPairingPanel), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
