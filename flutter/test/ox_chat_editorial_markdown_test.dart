import 'dart:async';

import 'package:flutter/services.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_chat_stream_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/widgets/ox_plan_block.dart';
import 'package:orionekox/features/chat/widgets/ox_thinking_card.dart';
import 'package:orionekox/features/terminal/terminal_session_page.dart';
import 'package:ox_chat/ox_chat.dart';

class _ControlledChatStream extends OxChatStreamService {
  late void Function(String) emitText;
  late void Function(String) emitThinking;
  late void Function(OxStreamToolCallDelta) emitTool;
  late Future<void> Function() finish;
  final _stopped = Completer<void>();

  @override
  Future<void> streamCompletion({
    required Uri endpoint,
    required Map<String, String> headers,
    required Map<String, dynamic> body,
    required String sessionId,
    required void Function(String, String) onDelta,
    required FutureOr<void> Function(String) onDone,
    required void Function(String, String) onError,
    void Function(String, String)? onThinking,
    void Function(String, OxStreamToolCallDelta)? onToolCall,
  }) {
    emitText = (text) => onDelta(sessionId, text);
    emitThinking = (text) => onThinking?.call(sessionId, text);
    emitTool = (delta) => onToolCall?.call(sessionId, delta);
    finish = () async {
      await onDone(sessionId);
      stop();
      await _stopped.future;
    };
    return _stopped.future;
  }

  @override
  void stop() {
    if (!_stopped.isCompleted) _stopped.complete();
  }
}

void main() {
  group('ox_chat 集成与终端 v4 空态回归', () {
    testWidgets('Harness 以当前模型作会话标识，消息各自保留原模型或后端', (tester) async {
      const agent = OxAgentSummary(
        id: 'bridge-agent',
        name: '会话助手',
        harness: 'agy',
        harnessEndpoint: 'https://bridge.example.test',
        harnessModel: 'current-bridge-model',
        model: 'api-fallback-model',
      );
      final providers = OxAppProviders()..upsertAgent(agent);
      final runtime = OxChatRuntimeController(
        appProviders: providers,
        seedInitialDemo: false,
      )..createSession('历史会话', agentId: agent.id);
      runtime.messages.addAll([
        OxChatMessage(
          id: 'first',
          isUser: false,
          text: '上一轮正文',
          model: 'previous-bridge-model',
          backend: 'agy',
        ),
        OxChatMessage(
          id: 'second',
          isUser: false,
          text: '旧消息正文',
          backend: 'opencode',
        ),
      ]);
      addTearDown(providers.dispose);
      addTearDown(runtime.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChatWorkbenchPage(
              providers: providers,
              runtime: runtime,
              showTopBar: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('current-bridge-model'), findsOneWidget);
      expect(find.text('previous-bridge-model'), findsOneWidget);
      expect(find.text('OpenCode'), findsOneWidget);
      expect(find.text('api-fallback-model'), findsNothing);

      providers.upsertAgent(agent.copyWith(harnessModel: ''));
      await tester.pumpAndSettle();
      expect(find.text('Antigravity'), findsOneWidget);
      expect(find.text('previous-bridge-model'), findsOneWidget);
      expect(find.text('OpenCode'), findsOneWidget);
      expect(find.text('api-fallback-model'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    for (final reduceMotion in [false, true]) {
      testWidgets('发送、思考、工具调用、正文和停止在同一回复中衔接（减弱动态 $reduceMotion）', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(360, 840);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final providers = OxAppProviders()
          ..upsertProvider(
            const OxProviderConfig(
              id: 'visual-flow',
              name: '对话测试',
              endpoint: 'https://provider.example.test/v1',
              models: ['example'],
              selectedModel: 'example',
              apiKey: 'test-key',
            ),
          );
        final stream = _ControlledChatStream();
        final runtime = OxChatRuntimeController(
          appProviders: providers,
          streamService: stream,
          seedInitialDemo: false,
        );
        runtime.messages.add(
          OxChatMessage(id: 'history', isUser: false, text: '上次的回复'),
        );
        addTearDown(providers.dispose);
        addTearDown(runtime.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: OxThemeScope(
              tokens: reduceMotion ? OxThemes.obsidianGlass : OxThemes.paperInk,
              child: OxMotionScope(
                config: OxMotionConfig(reduceMotion: reduceMotion),
                child: ChatWorkbenchPage(
                  providers: providers,
                  runtime: runtime,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(OxMessageActionBar), findsOneWidget);

        await tester.enterText(find.byType(TextField), '检查项目记录');
        await tester.pump();
        final composer = find.byKey(const ValueKey('chat_composer'));
        final sendBaseline = tester.getRect(composer).bottom;
        await tester.tap(find.bySemanticsLabel('发送'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('等待回复'), findsOneWidget);
        expect(
          tester.getRect(find.text('等待回复')).bottom,
          lessThan(tester.getRect(composer).top),
        );
        expect(tester.getRect(composer).bottom, closeTo(sendBaseline, 0.5));
        expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
            isEmpty);
        expect(find.bySemanticsLabel('停止生成'), findsOneWidget);
        expect(find.byType(OxMessageActionBar), findsOneWidget);

        stream.emitThinking('先检查记录，再整理发现。');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 170));
        expect(find.text('等待回复'), findsNothing);
        final thinking = find.text('深度思考中');
        expect(thinking, findsOneWidget);
        await tester.tap(thinking);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 320));
        expect(
          tester.widget<OxThinkingCard>(find.byType(OxThinkingCard)).expanded,
          isTrue,
        );

        stream.emitTool(
          const OxStreamToolCallDelta(index: 0, id: 'read', name: 'file_read'),
        );
        stream.emitTool(
          const OxStreamToolCallDelta(index: 1, id: 'list', name: 'list_files'),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 320));
        expect(find.text('深度思考中'), findsNothing);
        expect(find.text('执行中'), findsOneWidget);
        expect(find.text('0/2 步已结束'), findsOneWidget);
        expect(find.text('思考过程 · 收起'), findsOneWidget);

        stream.emitThinking('读完工具结果，核对最后一项。');
        await tester.pump();
        expect(find.text('深度思考中'), findsOneWidget);

        stream.emitText('已读取');
        await tester.pump();
        final reply = find.byWidgetPredicate(
          (widget) => widget is OxEditorialMarkdown && widget.streaming,
        );
        expect(reply, findsOneWidget);
        final replyElement = tester.element(reply);
        stream.emitText('记录。');
        await tester.pump(const Duration(milliseconds: 160));
        expect(tester.element(reply), same(replyElement));
        expect(tester.widget<OxEditorialMarkdown>(reply).text, '已读取记录。');
        expect(find.byType(OxStreamingCaret), findsOneWidget);
        expect(find.bySemanticsLabel('停止生成'), findsOneWidget);
        expect(find.byType(OxStreamingStatusPill), findsNothing);

        await tester.tap(find.bySemanticsLabel('停止生成'));
        await tester.pumpAndSettle();
        expect(reply, findsNothing);
        expect(find.byType(OxStreamingCaret), findsNothing);
        expect(find.text('2/2 步已结束'), findsNothing);
        expect(find.text('已取消'), findsOneWidget);
        expect(find.text('已停止生成'), findsOneWidget);
        expect(runtime.messages.last.text, '已读取记录。');
        expect(runtime.messages.last.modelLabel, 'example');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    testWidgets('聊天正文随流闭合计划并保留完成回复原文', (tester) async {
      final providers = OxAppProviders()
        ..upsertProvider(
          const OxProviderConfig(
            id: 'plan-reply',
            name: '对话测试',
            endpoint: 'https://provider.example.test/v1',
            models: ['example'],
            selectedModel: 'example',
            apiKey: 'test-key',
          ),
        );
      final stream = _ControlledChatStream();
      final runtime = OxChatRuntimeController(
        appProviders: providers,
        streamService: stream,
        seedInitialDemo: false,
      );
      addTearDown(providers.dispose);
      addTearDown(runtime.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: OxMotionScope(
            config: const OxMotionConfig(reduceMotion: true),
            child: ChatWorkbenchPage(providers: providers, runtime: runtime),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '制定整理记录的计划');
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('发送'));

      const first = '已核对资料。\n<plantodo>\n1. 整理数据\n   - 记录条目数量\n</plan';
      const second = 'todo>';
      const last = '\n请确认步骤。';
      final card = find.byType(OxPlanBlock);
      final selectionArea = find.ancestor(
        of: card,
        matching: find.byType(SelectionArea),
      );
      stream.emitText(first);
      await tester.pumpAndSettle();
      expect(card, findsNothing);
      stream.emitText(second);
      await tester.pumpAndSettle();
      expect(card, findsOneWidget);
      expect(selectionArea, findsNothing);
      expect(find.text('实施计划'), findsOneWidget);
      final element = tester.element(card);

      stream.emitText(last);
      await stream.finish();
      await tester.pumpAndSettle();
      expect(tester.element(card), same(element));
      expect(selectionArea, findsNothing);
      expect(find.bySemanticsLabel('选择文本'), findsOneWidget);
      expect(find.text('请确认步骤。', findRichText: true), findsOneWidget);
      expect(find.byType(OxStreamingCaret), findsNothing);
      expect(runtime.messages.last.text, first + second + last);
      expect(runtime.messages.last.toolChain, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('正文与结束在同一帧到达时，键盘上方仍跟到最新回复', (tester) async {
      tester.view.physicalSize = const Size(360, 720);
      tester.view.devicePixelRatio = 1;
      tester.view.viewInsets = const FakeViewPadding(bottom: 245);
      addTearDown(tester.view.reset);
      final providers = OxAppProviders()
        ..upsertProvider(
          const OxProviderConfig(
            id: 'short-reply',
            name: '对话测试',
            endpoint: 'https://provider.example.test/v1',
            models: ['example'],
            selectedModel: 'example',
            apiKey: 'test-key',
          ),
        );
      final stream = _ControlledChatStream();
      final runtime = OxChatRuntimeController(
        appProviders: providers,
        streamService: stream,
        seedInitialDemo: false,
      );
      for (var i = 1; i < 9; i++) {
        runtime.messages.add(
          OxChatMessage(id: 'history-$i', isUser: i.isOdd, text: '记录 $i'),
        );
      }
      addTearDown(providers.dispose);
      addTearDown(runtime.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: ChatWorkbenchPage(providers: providers, runtime: runtime),
        ),
      );
      await tester.pumpAndSettle();
      final scroll = tester.widget<ListView>(find.byType(ListView)).controller!;
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), '查询剩余记录');
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('发送'));
      final replyText = List.generate(10, (i) => '回复的第 ${i + 1} 项内容').join('\n\n');
      stream.emitText(replyText);
      await stream.finish();
      await tester.pumpAndSettle();

      final reply = find.byWidgetPredicate(
        (widget) => widget is OxEditorialMarkdown && widget.text == replyText,
      );
      expect(reply, findsOneWidget);
      expect(scroll.position.extentAfter, lessThanOrEqualTo(2.0));
      expect(
        tester.getRect(reply).bottom,
        lessThan(tester.getRect(find.byType(TextField)).top),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('点回复中的网页链接交给系统打开，失败时可复制地址', (tester) async {
      final providers = OxAppProviders();
      final chat = OxChatRuntimeController(appProviders: providers, seedInitialDemo: false);
      addTearDown(providers.dispose);
      addTearDown(chat.dispose);
      const address = 'https://example.org/guide?item=2#dates';
      const bare = 'https://example.org/brief_(draft)?item=3';
      const sample = 'https://example.org/demonstration';
      chat.messages.add(
        OxChatMessage(id: 'answer', isUser: false, text:
            '参见 [索引手册]($address)，另一处 ($bare)。\n'
            '示例命令 `$sample`，附 [本地文件](file:///sample.txt)。'),
      );
      const launcher = MethodChannel('plugins.flutter.io/url_launcher');
      final messenger = tester.binding.defaultBinaryMessenger;
      final opened = <String>[];
      var available = true;
      String? copied;
      messenger.setMockMethodCallHandler(launcher, (call) async {
        expect(call.method, 'launch');
        expect(call.arguments['useWebView'], isFalse);
        opened.add(call.arguments['url'] as String);
        return available;
      });
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(launcher, null);
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });
      await tester.pumpWidget(MaterialApp(home: Scaffold(
        body: ChatWorkbenchPage(providers: providers, runtime: chat, showTopBar: false),
      )));
      await tester.pumpAndSettle();
      final link = find.text('索引手册');
      expect(opened, isEmpty);
      await tester.ensureVisible(link);
      await tester.tap(link);
      await tester.pumpAndSettle();
      expect(opened, [address]);
      final plain = find.text(bare);
      await tester.ensureVisible(plain);
      await tester.tap(plain);
      await tester.tap(find.text(sample));
      await tester.pumpAndSettle();
      expect(opened, [address, bare]);
      available = false;
      await tester.tap(link);
      await tester.pumpAndSettle();
      expect(find.text('无法打开网页'), findsOneWidget);
      await tester.tap(find.text('复制网址'));
      await tester.pumpAndSettle();
      expect(copied, address);
      chat.enterMultiSelect('answer');
      await tester.pumpAndSettle();
      final markdown = tester.widget<OxEditorialMarkdown>(find.byType(OxEditorialMarkdown));
      expect(markdown.onTapLink, isNull);
      expect(markdown.canOpenLink!('file:///sample.txt'), isFalse);
      expect(markdown.canOpenLink!('relative/path'), isFalse);
      expect(opened, [address, bare, address]);
    });

    testWidgets('ChatWorkbenchPage 使用 OxEditorialMarkdown 渲染代码高亮、表格与流式光标', (
      tester,
    ) async {
      final providers = OxAppProviders();
      final runtime = OxChatRuntimeController(seedInitialDemo: false);
      addTearDown(runtime.dispose);

      runtime.messages.addAll(<OxChatMessage>[
        OxChatMessage(
          id: 'u1',
          isUser: true,
          text: '请检查本地 SQLite 索引与 Dart 高亮渲染。',
          timestampLabel: '05:20',
        ),
        OxChatMessage(
          id: 'a1',
          isUser: false,
          deliveryState: 'streaming',
          timestampLabel: '05:20',
          text: '''
## 检视结果

> 本地 Markdown 与 SQLite FTS5 索引状态健康。

- [x] 已接入 `ox_chat` 语法高亮组件
- [ ] 待验证 4 套内置主题对比度

```dart
final palette = OxSyntaxPalette.paperInk;
final tokens = OxSyntaxHighlighter.tokenize('final x = 1;', language: 'dart');
print(tokens.length);
```

| 主题 | 对比度 | 状态 |
| --- | --- | --- |
| 浅色纸墨 | AAA 14.2:1 | 通过 |
| 深色玻璃 | AAA 16.4:1 | 通过 |
''',
        ),
      ]);

      for (final variant in OxThemeVariant.values) {
        final tokens = OxThemes.of(variant);
        await tester.pumpWidget(
          MaterialApp(
            home: OxThemeScope(
              tokens: tokens,
              child: OxMotionScope(
                config: const OxMotionConfig(reduceMotion: true),
                child: ChatWorkbenchPage(
                  providers: providers,
                  runtime: runtime,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.byType(OxEditorialMarkdown), findsOneWidget);
        expect(find.byType(OxStreamingCaret), findsOneWidget);
        expect(find.text('Dart'), findsOneWidget);
        expect(find.text('3 行'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('TerminalSessionPage v4 模式支持空态仪器卡片与一键展开扩展快捷键栏', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeScope(
            tokens: OxThemes.obsidianGlass,
            child: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: const Scaffold(
                body: TerminalSessionPage(v4ShellMode: true),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.textContaining('LOCAL PTY'), findsOneWidget);
      final expand = find.bySemanticsLabel('展开扩展快捷键');
      expect(expand.hitTestable(), findsOneWidget);
      expect(find.text('Ctrl+C'), findsNothing);

      await tester.tap(expand);
      await tester.pumpAndSettle();

      expect(find.text('Ctrl+C'), findsOneWidget);
      expect(find.bySemanticsLabel('收起扩展快捷键'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
