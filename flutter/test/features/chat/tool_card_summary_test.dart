import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/widgets/ox_tool_call_card.dart';

const _command = OxToolCallTrace(
  id: 'list',
  toolName: 'shell_exec',
  argsSummary: '{"command":"ls"}',
  outputSummary: '目录不可用',
  durationMs: 26,
  success: false,
  outcome: OxToolCallOutcome.failed,
);

void main() {
  for (final (width, scale, dark) in [
    (360.0, 1.0, false),
    (248.0, 1.8, true),
  ]) {
    testWidgets('工具标题、状态与独立终端入口支持键盘操作（宽 $width）', (tester) async {
      final message = OxChatMessage(
        id: 'result',
        isUser: false,
        text: '',
        toolChain: const [_command],
      );
      var expanded = false;
      var opened = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              textScaler: TextScaler.linear(scale),
              highContrast: dark,
            ),
            child: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: width,
                  child: OxThemeScope(
                    tokens: dark ? OxThemes.paperInkDark : OxThemes.paperInk,
                    child: StatefulBuilder(
                      builder: (context, setState) => OxToolCallCard(
                        message: message,
                        expanded: expanded,
                        highlighted: false,
                        onToggle: () => setState(() => expanded = !expanded),
                        onOpenTerminal: () => opened++,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final terminal = find.text('终端 ↗');
      final status = find.text(OxToolCallOutcome.failed.label);
      for (final finder in [terminal, find.text('执行终端命令'), status]) {
        expect(finder.hitTestable(), findsOneWidget);
        expect(
          tester.renderObject<RenderParagraph>(finder).didExceedMaxLines,
          isFalse,
        );
      }
      expect(find.bySemanticsLabel('打开终端'), findsOneWidget);
      expect(find.text('>_').hitTestable(), findsOneWidget);
      final action = tester.getRect(find.byTooltip('打开终端'));
      expect(action.width, greaterThanOrEqualTo(44));
      expect(action.height, greaterThanOrEqualTo(44));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(expanded, isTrue);
      expect(opened, 0);
      expect(find.text('目录不可用').hitTestable(), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(opened, 1);
      expect(expanded, isTrue);
      await tester.tap(terminal);
      await tester.pumpAndSettle();
      expect(opened, 2);
      expect(expanded, isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('普通文件工具保留文件图标，不显示终端操作', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OxToolCallCard(
            message: OxChatMessage(
              id: 'read',
              isUser: false,
              text: '',
              toolChain: const [
                OxToolCallTrace(
                  id: 'read-file',
                  toolName: 'file_read',
                  argsSummary: '{}',
                  outputSummary: '已读取',
                  durationMs: 5,
                  success: true,
                ),
              ],
            ),
            expanded: false,
            highlighted: false,
            onToggle: () {},
            onOpenTerminal: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byIcon(Icons.description_outlined).hitTestable(),
      findsOneWidget,
    );
    expect(find.text('读取文件').hitTestable(), findsOneWidget);
    expect(find.text('终端 ↗'), findsNothing);
  });
}
