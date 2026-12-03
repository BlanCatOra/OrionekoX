import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/backup/ox_backup_workspace.dart';
import 'package:orionekox/core/services/chat_features/ox_reply_split.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/widgets/ox_thinking_card.dart';
import 'package:orionekox/features/chat/widgets/ox_tool_call_card.dart';
import 'package:orionekox/features/workspace/workspace_page.dart';
import 'package:ox_chat/ox_chat.dart';

const _pane = ValueKey('chat-pane');
const _notice = ValueKey('desktop-notice');
final _composer = find.byKey(const ValueKey('chat_composer'));

Finder _reply(String prefix) => find.byWidgetPredicate(
  (widget) => widget is OxEditorialMarkdown && widget.text.startsWith(prefix),
);

Future<void> _openChat(
  WidgetTester tester,
  OxChatRuntimeController chat,
  OxAppProviders providers, {
  required Size size,
  double rail = 0,
  double scale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: OxMotionScope(
        config: const OxMotionConfig(reduceMotion: true),
        child: OxThemeScope(
          tokens: OxThemes.paperInk,
          child: Scaffold(
            body: Row(
              children: [
                SizedBox(width: rail),
                Expanded(
                  child: SizedBox.expand(
                    key: _pane,
                    child: ChatWorkbenchPage(
                      providers: providers,
                      runtime: chat,
                      showTopBar: false,
                      desktopContinuation: const SizedBox(key: _notice),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

OxChatRuntimeController _session(OxAppProviders providers) {
  final chat = OxChatRuntimeController(
    appProviders: providers,
    seedInitialDemo: false,
  );
  addTearDown(chat.dispose);
  chat.renameActiveSession('阅读样本');
  return chat;
}

OxChatMessage _assistant(String id, String text, {bool live = false}) =>
    OxChatMessage(
      id: id,
      isUser: false,
      text: text,
      deliveryState: live ? 'streaming' : 'sent',
    );

void _expectAxis(WidgetTester tester, {required double width}) {
  final composer = tester.getRect(_composer);
  final pane = tester.getRect(find.byKey(_pane));
  expect(composer.width, closeTo(width, 0.1));
  expect(composer.center.dx, closeTo(pane.center.dx, 0.1));
}

void main() {
  testWidgets('宽窗正文、流式和展开的工具区共用输入框阅读轴，代码表格可横滚', (tester) async {
    final providers = OxAppProviders();
    addTearDown(providers.dispose);
    final chat = _session(providers);
    final code = 'sample_value_' * 24;
    final headings = List.filled(
      5,
      'Observation from the river station',
    ).join(' | ');
    final row = List.filled(
      5,
      'Water temperature was recorded at dawn',
    ).join(' | ');
    final text =
        '已完成正文。'
        '${'这里是河岸两处观测点的对照记录。' * 8}'
        '\n\n```text\n$code\n```'
        '\n\n| $headings |\n| --- | --- | --- | --- | --- |\n| $row |';
    final done = _assistant('done', text)
      ..thinkingText = '先将上游与下游的样本按采样时间对齐。'
      ..toolChain.add(
        const OxToolCallTrace(
          id: 'catalog',
          toolName: 'memory_search',
          argsSummary: '样本编号',
          outputSummary: '找到两份记录',
          durationMs: 18,
          success: true,
        ),
      );
    final live = _assistant(
      'live',
      '流式正文。${'我将继续核对采样条件并整理剩余记录。' * 6}',
      live: true,
    );
    chat.messages.addAll([done, live]);
    await _openChat(
      tester,
      chat,
      providers,
      size: const Size(1280, 980),
      rail: 72,
    );

    _expectAxis(tester, width: 736);
    final composer = tester.getRect(_composer);
    final pane = tester.getRect(find.byKey(_pane));
    final pageInset = OxThemes.paperInk.spacing.pageHorizontal;
    expect(tester.getTopLeft(find.text('阅读样本')).dx, composer.left);
    expect(tester.getSize(find.byKey(_notice)).width, pane.width - 2 * pageInset);
    final completed = _reply('已完成正文');
    final streaming = _reply('流式正文');
    for (final target in [completed, streaming]) {
      final rect = tester.getRect(target);
      expect(rect.left, closeTo(composer.left + OxThemes.paperInk.spacing.md, 0.1));
      expect(rect.right, lessThanOrEqualTo(composer.right));
    }
    final thinking = find.byType(OxThinkingCard);
    final tools = find.byType(OxToolCallCard);
    await tester.ensureVisible(thinking);
    await tester.tap(find.text('思考过程 · 展开'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(tools);
    await tester.tap(find.text('检索记忆'));
    await tester.pumpAndSettle();
    for (final target in [thinking, tools]) {
      final rect = tester.getRect(target);
      expect(rect.left, composer.left);
      expect(rect.right, composer.right);
    }

    final horizontal = find.descendant(
      of: completed,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable &&
            axisDirectionToAxis(widget.axisDirection) == Axis.horizontal,
      ),
    );
    expect(horizontal, findsNWidgets(2));
    for (var i = 0; i < 2; i++) {
      final scrollable = horizontal.at(i);
      await tester.ensureVisible(scrollable);
      await tester.pumpAndSettle();
      final position = tester.state<ScrollableState>(scrollable).position;
      expect(position.maxScrollExtent, greaterThan(0));
      await tester.drag(scrollable, const Offset(-240, 0));
      await tester.pumpAndSettle();
      expect(position.pixels, greaterThan(0));
    }
    await tester.ensureVisible(streaming);
    await tester.pumpAndSettle();
    expect(find.byType(OxStreamingCaret), findsOneWidget);
    live.text += '后续分片已显示。';
    chat.highlightMessage(null);
    await tester.pumpAndSettle();
    expect(
      tester.widget<OxEditorialMarkdown>(streaming).text,
      endsWith('后续分片已显示。'),
    );
    live.deliveryState = 'sent';
    chat.highlightMessage(null);
    await tester.pumpAndSettle();
    expect(find.byType(OxStreamingCaret), findsNothing);
    expect(tester.getTopLeft(streaming).dx,
        closeTo(composer.left + OxThemes.paperInk.spacing.md, 0.1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('390 dp 手机保留原页边距，消息长按仍可打开操作', (tester) async {
    final providers = OxAppProviders();
    addTearDown(providers.dispose);
    final chat = _session(providers);
    chat.messages.addAll([
      OxChatMessage(id: 'user', text: '查看岸边样本', isUser: true),
      _assistant('short', '原来的短回复。'),
    ]);
    await _openChat(tester, chat, providers, size: const Size(390, 844));

    final inset = OxThemes.paperInk.spacing.pageHorizontal;
    _expectAxis(tester, width: 390 - 2 * inset);
    expect(tester.getTopLeft(_reply('原来的短回复')).dx,
        closeTo(inset + OxThemes.paperInk.spacing.md, 0.1));
    await tester.longPress(find.text('查看岸边样本'));
    await tester.pumpAndSettle();
    expect(find.text('消息操作'), findsOneWidget);
    expect(find.text('引用回复'), findsOneWidget);
  });

  testWidgets('主动联系直接展示角色消息，其他工作流保留任务入口', (tester) async {
    final providers = OxAppProviders();
    addTearDown(providers.dispose);
    final chat = _session(providers);
    for (final name in ['routine', 'contact']) {
      chat.messages.add(OxChatMessage(
        id: name, text: '执行计划', isUser: true, inputSource: OxChatInputSource.workflow,
      ));
      final reply = OxChatMessage.fromJson({
        ..._assistant('reply_$name', 'Hello $name').toJson(),
        'turnId': name,
        'contactReply': name == 'contact',
      });
      chat.messages.add(OxChatMessage.fromJson(reply.toJson()));
    }
    await _openChat(tester, chat, providers, size: const Size(390, 844));
    expect(_reply('Hello contact'), findsOneWidget);
    expect(find.text('工作流任务'), findsOneWidget);
  });

  testWidgets('切句表情跟随长按的那一句，可分别恢复和撤回', (tester) async {
    final providers = OxAppProviders();
    addTearDown(providers.dispose);
    final chat = _session(providers);
    final reply = _assistant('split', 'First. Second.')
      ..replySegments = const [OxReplySegment('First.', 0), OxReplySegment('Second.', 0)];
    chat.messages.add(reply);
    await _openChat(tester, chat, providers, size: const Size(390, 844));
    await tester.longPress(_reply('First.'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('❤️'));
    await tester.pumpAndSettle();
    expect(tester.getBottomRight(find.text('❤️')).dy,
        lessThan(tester.getTopLeft(_reply('Second.')).dy));
    expect(chat.toggleMessageReaction(reply, '👍', segment: 1), isNull);
    final saved = OxChatMessage.fromJson(reply.toJson());
    expect(saved.reactionAt(0), '❤️');
    expect(saved.reactionAt(1), '👍');
    expect(chat.toggleMessageReaction(reply, '❤️', segment: 0), isNull);
    expect(reply.reactionAt(0), isNull);
    expect(reply.reactionAt(1), '👍');
    saved.text = 'Edited';
    expect(saved.reactionAt(0), isNull);
    expect(saved.reactionAt(1), isNull);
  });

  testWidgets('选择文本引用选区，长按把表情贴到原回复', (tester) async {
    final providers = OxAppProviders();
    addTearDown(providers.dispose);
    final chat = _session(providers);
    final reply = _assistant('source', 'Alpha **Bravo** Charlie');
    chat.messages.add(reply);
    await _openChat(tester, chat, providers, size: const Size(390, 844));

    await tester.tap(find.bySemanticsLabel('选择文本'));
    await tester.pumpAndSettle();
    final selection = find.byType(SelectionArea);
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: selection,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is RichText &&
              widget.text.toPlainText() == 'Alpha Bravo Charlie',
        ),
      ),
    );
    final word = paragraph
        .getBoxesForSelection(
          const TextSelection(baseOffset: 6, extentOffset: 11),
        )
        .first
        .toRect()
        .center;
    await tester.longPressAt(paragraph.localToGlobal(word));
    await tester.pumpAndSettle();
    expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
    await tester.tap(find.text('引用选区'));
    await tester.pumpAndSettle();
    expect(chat.currentQuote?.excerpt, 'Bravo');

    final body = _reply('Alpha');
    await tester.ensureVisible(body);
    await tester.longPress(body);
    await tester.pumpAndSettle();
    await tester.tap(find.text('❤️'));
    await tester.pumpAndSettle();
    expect(reply.reaction, '❤️');
    expect(find.text('❤️'), findsOneWidget);
    expect(tester.getTopLeft(find.text('❤️')).dy, greaterThan(tester.getBottomLeft(body).dy));
    final badge = tester.getRect(find.text('❤️'));
    final stack = tester.getRect(find.ancestor(
      of: find.text('❤️'), matching: find.byType(Stack),
    ).first);
    expect(badge.center.dy, closeTo(stack.bottom - 24, 1));
    expect(badge.center.dx, closeTo(stack.right - 28, 1));
    await tester.tap(find.text('❤️'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('撤回'));
    await tester.pumpAndSettle();
    expect(reply.reaction, isNull);
    expect(chat.currentQuote?.excerpt, 'Bravo');
    expect(chat.toggleMessageReaction(reply, '🧑🏽‍💻'), isNull);
    expect(OxChatMessage.fromJson(reply.toJson()).reaction, '🧑🏽‍💻');
  });

  testWidgets('回复预览可保存为独立作品并从工作区重开', (tester) async {
    final providers = OxAppProviders();
    addTearDown(providers.dispose);
    providers.workspaceStore.upsert(
      const OxWorkspaceFile(path: '阅读样本.md', content: '已有正文'),
    );
    final chat = _session(providers);
    const markdown = '# 观察简报\n\n这里是存档正文。';
    final reply = _assistant('report', markdown);
    chat.messages.add(reply);
    await _openChat(tester, chat, providers, size: const Size(390, 844));

    Future<void> openPreview() async {
      await tester.tap(find.bySemanticsLabel('更多'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Markdown 预览'));
      await tester.pumpAndSettle();
    }
    final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
    final viewSaved = find.byTooltip('查看已保存作品');
    await openPreview();
    await tester.tap(find.byTooltip('保存为作品'));
    await tester.pumpAndSettle();
    expect(find.text('作品已保存'), findsOneWidget);
    expect(viewSaved.hitTestable(), findsOneWidget);
    navigator.pop();
    await tester.pumpAndSettle();
    await openPreview();
    expect(find.byTooltip('保存为作品'), findsNothing);
    await tester.tap(viewSaved);
    await tester.pumpAndSettle();
    expect(find.text('阅读样本 (2).md'), findsOneWidget);
    navigator.pop();
    await tester.pumpAndSettle();
    navigator.pop();
    await tester.pumpAndSettle();

    final local = providers.workspaceStore.toJson();
    final artifacts = providers.workspaceStore.files.where((f) => f.isArtifact);
    final saved = artifacts.single;
    expect(saved.path, '阅读样本 (2).md');
    expect(saved.artifactSource?.sessionId, chat.activeSessionId);
    expect(saved.artifactSource?.messageId, reply.id);
    expect(saved.content, markdown);
    expect(providers.workspaceStore.byPath('阅读样本.md')?.content, '已有正文');
    final reloaded = OxWorkspaceStore()..restore(local);
    addTearDown(reloaded.dispose);
    expect(reloaded.byPath(saved.path)?.artifactSource, saved.artifactSource);

    final backup = OxBackupWorkspace.exportSelected(local, [saved]);
    final restored = OxBackupWorkspace.inspect(
      {'scope': 'all'},
      {OxBackupWorkspace.key: backup},
    )!.files.single;
    expect(restored.isArtifact, isTrue);
    expect(restored.content, markdown);
    expect(restored.artifactSource, isNull);

    reply.text = '这条消息后来被修订。';
    await tester.pumpWidget(
      MaterialApp(home: WorkspacePage(providers: providers)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('作品'));
    await tester.pumpAndSettle();
    expect(find.text('阅读样本.md'), findsNothing);
    final read = find.text('阅读作品');
    await tester.ensureVisible(read);
    await tester.tap(read);
    await tester.pumpAndSettle();
    expect(_reply('# 观察简报'), findsOneWidget);
  });

  testWidgets('工作流指令保留来源入口，点击查看原文', (tester) async {
    final providers = OxAppProviders();
    addTearDown(providers.dispose);
    final chat = _session(providers);
    const prompt = '检查新发布的观察记录。';
    chat.messages
      ..add(OxChatMessage(
        id: 'workflow',
        isUser: true,
        text: prompt,
        inputSource: OxChatInputSource.workflow,
      ))
      ..add(_assistant('notification', '阅读记录已保存。'));
    await _openChat(tester, chat, providers, size: const Size(390, 844));
    expect(find.text(prompt), findsNothing);
    expect(_reply('阅读记录已保存。'), findsOneWidget);
    await tester.tap(find.text('工作流任务'));
    await tester.pumpAndSettle();
    expect(tester.widget<OxExcerptReader>(find.byType(OxExcerptReader)).text, prompt);
  });

  testWidgets('宽窗大字号下短回复和短草稿保持居中输入轴', (tester) async {
    final providers = OxAppProviders();
    addTearDown(providers.dispose);
    final chat = _session(providers);
    await _openChat(
      tester,
      chat,
      providers,
      size: const Size(1440, 900),
      rail: 72,
      scale: 1.65,
    );

    final field = find.byType(EditableText);
    final initial = tester.getRect(_composer);
    _expectAxis(tester, width: 920);
    await tester.enterText(field, '保留短草稿');
    await tester.pumpAndSettle();
    expect(chat.currentDraft, '保留短草稿');
    _expectAxis(tester, width: 920);

    chat.messages.add(_assistant('short', '这是短回复。'));
    chat.highlightMessage(null);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(_reply('这是短回复')).dx,
        closeTo(initial.left + OxThemes.paperInk.spacing.md, 0.1));
    _expectAxis(tester, width: 920);
    expect(tester.widget<EditableText>(field).controller.text, '保留短草稿');
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(milliseconds: 300));
  });
}
