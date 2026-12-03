import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_contrast_audit.dart';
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
    (200.0, 1.8, true),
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
      final terminal = find.byTooltip('打开终端');
      final glyph = find.descendant(
        of: terminal,
        matching: find.byIcon(Icons.terminal_outlined),
      );
      expect(glyph.hitTestable(), findsOneWidget);
      expect(find.text('终端 ↗'), findsNothing);
      final status = find.text(OxToolCallOutcome.failed.label);
      for (final finder in [find.text('执行终端命令'), status]) {
        expect(finder.hitTestable(), findsOneWidget);
        expect(
          tester.renderObject<RenderParagraph>(finder).didExceedMaxLines,
          isFalse,
        );
      }
      expect(find.bySemanticsLabel('打开终端'), findsOneWidget);
      expect(find.text('>_').hitTestable(), findsOneWidget);
      final action = tester.getRect(terminal);
      final chevron = find.byIcon(Icons.chevron_right_rounded);
      if (width >= 248) {
        expect(tester.getCenter(chevron).dy, closeTo(action.center.dy, 1));
        expect(tester.getRect(chevron).right, lessThan(action.left));
      } else {
        expect(tester.getRect(chevron).bottom, lessThan(action.top));
      }
      final surface =
          tester
                  .widget<AnimatedContainer>(
                    find
                        .descendant(
                          of: find.byType(OxToolCallCard),
                          matching: find.byType(AnimatedContainer),
                        )
                        .first,
                  )
                  .decoration!
              as BoxDecoration;
      final actualSurface = Color.alphaBlend(
        surface.color!,
        (dark ? OxThemes.paperInkDark : OxThemes.paperInk).colors.canvas,
      );
      expect(
        OxContrastAudit.contrastRatio(
          tester.widget<Icon>(glyph).color!,
          actualSurface,
        ),
        greaterThanOrEqualTo(dark ? 7.0 : 4.5),
      );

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
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(opened, 2);
      await tester.tap(terminal);
      await tester.pumpAndSettle();
      expect(opened, 3);
      await tester.longPress(terminal);
      await tester.pump(const Duration(milliseconds: 180));
      expect(find.text('打开终端', findRichText: true), findsOneWidget);
      expect(opened, 3);
      Tooltip.dismissAllToolTips();
      await tester.pumpAndSettle();
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer();
      await mouse.moveTo(tester.getCenter(terminal));
      await tester.pump(const Duration(milliseconds: 530));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('打开终端', findRichText: true), findsOneWidget);
      await mouse.removePointer();
      expect(opened, 3);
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
    expect(find.byTooltip('打开终端'), findsNothing);
    expect(find.byIcon(Icons.terminal_outlined), findsNothing);
  });
}
