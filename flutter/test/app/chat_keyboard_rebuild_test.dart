import 'package:flutter/widgets.dart' show debugOnRebuildDirtyWidget;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/main.dart';

void main() {
  testWidgets('键盘和附件往返不重建聊天页，慢输入法保持输入栏和选区', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 24);
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
    addTearDown(tester.view.reset);
    final app = OxAppProviders();
    final router = OxRouter();
    addTearDown(app.dispose);
    addTearDown(router.dispose);
    await tester.pumpWidget(OxApp(providers: app, router: router));
    await tester.pumpAndSettle();
    final workbench = find.byType(ChatWorkbenchPage);
    final runtime = tester.widget<ChatWorkbenchPage>(workbench).runtime!;
    runtime.messages.addAll([
      for (var i = 0; i < 30; i++)
        OxChatMessage(id: 'turn-$i', isUser: i.isEven, text: '观测 $i'),
    ]);
    runtime.notifyListeners();
    await tester.pumpAndSettle();
    final editor = find.byType(EditableText);
    final original = tester.state<EditableTextState>(editor);
    final page = tester.element(workbench);
    final previous = debugOnRebuildDirtyWidget;
    var rebuilds = 0;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      if (identical(element, page)) rebuilds++;
    };
    Future<void> inset(int height) async {
      tester.view.padding = FakeViewPadding(
        top: 24,
        bottom: height == 0 ? 24 : 0,
      );
      tester.view.viewInsets = FakeViewPadding(bottom: height.toDouble());
      await tester.pump(const Duration(milliseconds: 16));
    }

    Border? outline() {
      final box = tester.widget<AnimatedContainer>(
        find.byKey(const ValueKey('chat_composer')),
      );
      return (box.decoration as BoxDecoration).border as Border?;
    }
    final border = outline();
    double position() => tester.getCenter(editor).dy;
    try {
      await tester.showKeyboard(editor);
      await tester.enterText(editor, '继续记录今天的情况');
      final controller = original.widget.controller;
      controller.selection = const TextSelection.collapsed(offset: 2);
      await tester.pumpAndSettle();
      expect(outline(), border);
      final focusBuilds = rebuilds;
      rebuilds = 0;
      for (var i = 1; i <= 10; i++) {
        await inset(32 * i);
      }
      await tester.pumpAndSettle();
      final showBuilds = rebuilds;
      final keyboardY = position();
      rebuilds = 0;
      await tester.tap(find.bySemanticsLabel('添加附件'));
      await tester.pump();
      for (var i = 9; i >= 0; i--) {
        await inset(32 * i);
        expect(position(), closeTo(keyboardY, 1));
      }
      await tester.pumpAndSettle();
      expect(outline(), border);
      final hideBuilds = rebuilds;
      rebuilds = 0;
      await tester.tap(find.bySemanticsLabel('收起附件面板'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 510));
      await tester.pump(const Duration(milliseconds: 40));
      final delayedY = position();
      for (var i = 1; i <= 10; i++) {
        await inset(32 * i);
      }
      await tester.pumpAndSettle();
      final counts = [focusBuilds, showBuilds, hideBuilds, rebuilds];
      print('聊天页重建 [聚焦, 显示, 切附件, 切回] $counts，延迟返回位置差 ${delayedY - keyboardY}');
      expect(tester.state<EditableTextState>(editor), same(original));
      expect(original.widget.focusNode.hasFocus, isTrue);
      expect(controller.selection, const TextSelection.collapsed(offset: 2));
      expect(controller.text, '继续记录今天的情况');
      expect(runtime.currentDraft, controller.text);
      expect(delayedY, closeTo(keyboardY, 1));
      expect(position(), closeTo(keyboardY, 1));
      expect(counts, everyElement(lessThanOrEqualTo(1)));
      expect(find.text('观测 29', findRichText: true), findsOneWidget);
    } finally {
      debugOnRebuildDirtyWidget = previous;
      await tester.pumpWidget(const SizedBox.shrink());
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
