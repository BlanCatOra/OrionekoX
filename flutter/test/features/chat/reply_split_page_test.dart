import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/chat_features/ox_reply_split.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/agent/agent_workspace_page.dart';
import 'package:orionekox/features/agent/waifu_rules_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/widgets/ox_scheduled_reply.dart';
import 'package:ox_chat/ox_chat.dart';

Widget wrap(Widget page) => OxMotionScope(
  config: const OxMotionConfig(reduceMotion: true),
  child: OxThemeScope(
    tokens: OxThemes.paperInk,
    child: MaterialApp(home: Scaffold(body: page)),
  ),
);

void main() {
  testWidgets('复制分句回答时读取当下可见的原文，普通模式直接流式显示', (tester) async {
    final pv = OxAppProviders();
    final chat = OxChatRuntimeController(
      appProviders: pv,
      seedInitialDemo: false,
    );
    addTearDown(pv.dispose);
    addTearDown(chat.dispose);
    final now = DateTime.now().millisecondsSinceEpoch;
    const original = '第一句。第二句。';
    final split = OxChatMessage(
      id: 'reply',
      isUser: false,
      text: original,
      replySegments: [
        OxReplySegment('第一句。', now - 10),
        OxReplySegment('第二句。', now + 30000),
      ],
    );
    chat.messages.add(split);
    String? copied;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final page = wrap(
      ChatWorkbenchPage(providers: pv, runtime: chat, showTopBar: false),
    );
    await tester.pumpWidget(page);
    await tester.pump();
    Iterable<String> visible() => tester
        .widgetList<OxEditorialMarkdown>(find.byType(OxEditorialMarkdown))
        .map((w) => w.text);
    expect(visible(), ['第一句。']);
    await tester.tap(find.bySemanticsLabel('选择文本').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('复制全文'));
    await tester.pumpAndSettle();
    expect(copied, '第一句。');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    split.replySegments = [
      OxReplySegment('第一句。', now - 10),
      OxReplySegment('第二句。', now - 1),
    ];
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('选择文本').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('复制全文'));
    await tester.pumpAndSettle();
    expect(copied, original);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    chat.deleteMessage('reply');
    final pending = OxChatMessage(
      id: 'pending',
      isUser: false,
      text: '半句',
      deliveryState: 'streaming',
      replyRules: OxReplyRules.parse(OxReplyRules.template)
          .resolve(OxReplyMode.longform),
    );
    chat.messages.add(pending);
    await tester.pumpWidget(
      wrap(
        ChatWorkbenchPage(
          key: const ValueKey('again'),
          providers: pv,
          runtime: chat,
          showTopBar: false,
        ),
      ),
    );
    await tester.pump();
    expect(visible(), isEmpty);
    pending.replyRules = null;
    await tester.pumpWidget(
      wrap(
        ChatWorkbenchPage(
          key: const ValueKey('ordinary'),
          providers: pv,
          runtime: chat,
          showTopBar: false,
        ),
      ),
    );
    await tester.pump();
    expect(visible(), ['半句']);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('旧存档分开的强调按原到期时间展示，复制与落盘段保持原文', (tester) async {
    final later = DateTime.now()
        .add(const Duration(days: 1))
        .millisecondsSinceEpoch;
    final rows = [
      const OxReplySegment('**雨停。', 0),
      const OxReplySegment('灯亮。', 0),
      const OxReplySegment('**晴。*风小。', 0),
      const OxReplySegment('云散。', 0),
      const OxReplySegment('* ~~旧票。', 0),
      const OxReplySegment('换票。', 0),
      const OxReplySegment('~~\n', 0),
      OxReplySegment('后话。', later),
    ];
    final original = rows.map((r) => r.toJson()).toList();
    await tester.pumpWidget(
      wrap(
        OxScheduledReply(
          segments: rows,
          onReveal: () {},
          buildSegment: (text, _) => Text(text),
        ),
      ),
    );
    final visible = tester
        .widgetList<Text>(find.byType(Text))
        .map((w) => w.data);
    expect(visible, [
      '**雨停。**',
      '**灯亮。**',
      '晴。*风小。*',
      '*云散。*',
      ' ~~旧票。~~',
      '~~换票。~~',
    ]);
    expect(rows.map((r) => r.toJson()), original);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Agent 列表打开对应规则，验证失败保留草稿，放弃后仍继承', (tester) async {
    final pv = OxAppProviders();
    addTearDown(pv.dispose);
    await tester.pumpWidget(wrap(AgentWorkspacePage(providers: pv)));
    final trigger = find.text('切句规则').first;
    await tester.ensureVisible(trigger);
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    expect(find.byType(WaifuRulesPage), findsOneWidget);
    expect(find.textContaining('当前沿用全局设置'), findsOneWidget);
    await tester.tap(find.text('编辑 waifu.md'));
    await tester.pumpAndSettle();
    const draft = '手写说明，没有规则围栏。';
    await tester.enterText(find.byType(EditableText), draft);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.textContaining('需要一个 ox-waifu'), findsOneWidget);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      draft,
    );
    expect(pv.waifuStore.read('ox'), isNull);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('放弃修改？'), findsOneWidget);
    await tester.tap(find.text('放弃'));
    await tester.pumpAndSettle();
    expect(find.byType(WaifuRulesPage), findsNothing);
  });
}
