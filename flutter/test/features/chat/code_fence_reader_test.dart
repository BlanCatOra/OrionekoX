import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:ox_chat/ox_chat.dart';

import 'reply_split_page_test.dart' show wrap;

const fence = '~~~~';

Future<void> _open(WidgetTester tester) async {
  final button = find.text('查看完整代码');
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

OxChatRuntimeController _runtime(OxAppProviders app, OxChatMessage message) {
  final runtime = OxChatRuntimeController(
    appProviders: app,
    seedInitialDemo: false,
  );
  runtime.messages.add(message);
  runtime.saveDraft('保留这份草稿');
  addTearDown(runtime.dispose);
  return runtime;
}

TextSpan _preview(WidgetTester tester, String prefix) => tester
    .widgetList<Text>(find.byType(Text))
    .map((w) => w.textSpan)
    .whereType<TextSpan>()
    .firstWhere((s) => s.toPlainText().startsWith(prefix));

void main() {
  testWidgets('聊天中千行流式代码只高亮首段，全文可定位、分页、选取，复制保留分隔符', (tester) async {
    tester.view.physicalSize = const Size(440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final app = OxAppProviders();
    addTearDown(app.dispose);
    final lines = List.generate(1200, (i) => 'int row$i = $i;');
    final body = lines.join('\r\n');
    final msg = OxChatMessage(
      id: 'code-msg',
      isUser: false,
      text:
          '$fence'
          'dart\r\n$body',
      deliveryState: 'streaming',
    );
    final chat = _runtime(app, msg);
    final session = chat.activeSessionId;
    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = call.arguments['text'] as String;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.pumpWidget(
      wrap(ChatWorkbenchPage(providers: app, runtime: chat, showTopBar: false)),
    );
    await tester.pumpAndSettle();
    chat.revealMessage(msg.id);
    await tester.pumpAndSettle();
    expect(find.text('1200 行'), findsOneWidget);
    final visible = _preview(tester, 'int row0');
    expect(visible.toPlainText(), contains('int row11'));
    expect(visible.toPlainText(), isNot(contains('int row12')));
    expect(find.byType(OxStreamingCaret), findsWidgets);
    final token = visible.children!.first;
    msg.text += '\nint tail = 42;';
    chat.highlightMessage(msg.id);
    await tester.pumpAndSettle();
    expect(find.text('1201 行'), findsOneWidget);
    expect(
      identical(_preview(tester, 'int row0').children!.first, token),
      isTrue,
    );

    Future<void> copy() async {
      final button = find.descendant(
        of: find.byType(OxEditorialMarkdown),
        matching: find.text('复制'),
      );
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
    }

    final partial = '$body\nint tail = 42;';
    await copy();
    expect(copied, partial);
    final action = find.text('查看完整代码');
    await tester.ensureVisible(action);
    await tester.pumpAndSettle();
    final anchorY = tester.getTopLeft(action).dy;
    await _open(tester);
    expect(
      tester.widget<OxExcerptReader>(find.byType(OxExcerptReader)).text,
      partial,
    );
    final search = find.descendant(
      of: find.byType(OxExcerptReader),
      matching: find.byType(EditableText),
    );
    await tester.enterText(search, 'row1199');
    await tester.pumpAndSettle();
    expect(find.text('1 / 1'), findsOneWidget);
    expect(
      find.textContaining('int row1199', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(OxTextPassage),
        matching: find.byType(SelectionArea),
      ),
      findsOneWidget,
    );
    final selection = tester.state<SelectableRegionState>(
      find.descendant(
        of: find.byType(OxTextPassage),
        matching: find.byType(SelectableRegion),
      ),
    );
    selection.selectAll(SelectionChangedCause.keyboard);
    selection.contextMenuButtonItems
        .firstWhere((item) => item.type == ContextMenuButtonType.copy)
        .onPressed!();
    await tester.pump();
    expect(copied, contains('int row1199'));
    expect(copied!.length, lessThan(partial.length));
    await tester.tap(find.byTooltip('上一段原文'));
    await tester.pumpAndSettle();
    expect(find.text('定位匹配处'), findsOneWidget);
    await tester.tap(find.text('定位匹配处'));
    await tester.pumpAndSettle();

    msg.text += '\r\n// final 🪴\r\n\r\n$fence\r\n代码之后的正文';
    msg.deliveryState = 'sent';
    chat.highlightMessage(msg.id);
    await tester.pumpAndSettle();
    expect(
      tester.widget<OxExcerptReader>(find.byType(OxExcerptReader)).text,
      partial,
    );
    await _back(tester);
    expect(find.text('查看完整代码'), findsOneWidget);
    expect(find.text('代码之后的正文', findRichText: true), findsOneWidget);
    expect(chat.activeSessionId, session);
    expect(chat.highlightedMessageId, msg.id);
    expect(tester.getTopLeft(action).dy, closeTo(anchorY, 1));
    expect(chat.currentDraft, '保留这份草稿');
    await copy();
    expect(copied, '$partial\r\n// final 🪴\r\n');
    await _open(tester);
    expect(
      tester.widget<OxExcerptReader>(find.byType(OxExcerptReader)).text,
      copied,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('长单行 JSON 在完整字素边界截取，短块与 diff 保留现有视图', (tester) async {
    final app = OxAppProviders();
    addTearDown(app.dispose);
    final prefix = '{"v":"${'x' * 1592}';
    final body = '$prefix👩🏽‍💻${'z' * 4000}末尾"}';
    final msg = OxChatMessage(
      id: 'json-msg',
      isUser: false,
      text: '${fence}json\n$body\n$fence',
    );
    final chat = _runtime(app, msg);
    await tester.pumpWidget(
      wrap(ChatWorkbenchPage(providers: app, runtime: chat, showTopBar: false)),
    );
    await tester.pumpAndSettle();
    final visible = _preview(tester, '{"v":').toPlainText();
    expect(visible, prefix);
    await _open(tester);
    expect(
      tester.widget<OxExcerptReader>(find.byType(OxExcerptReader)).text,
      body,
    );
    await _back(tester);
    msg.text =
        '${fence}dart\nfinal x = 3;\n$fence\n${fence}diff\n@@ -1 +1 @@\n-old\n+new\n$fence';
    chat.highlightMessage(msg.id);
    await tester.pumpAndSettle();
    expect(_preview(tester, 'final x = 3;').children!.length, greaterThan(1));
    expect(find.byType(OxCodeDiffView), findsOneWidget);
    expect(find.text('查看完整代码'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
