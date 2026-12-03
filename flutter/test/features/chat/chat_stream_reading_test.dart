import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:ox_chat/ox_chat.dart' show OxQuoteBanner;

class _HttpBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

final _latest = find
    .byKey(const ValueKey('chat_scroll_to_latest_fab'))
    .hitTestable();
final _messageList = find.byWidgetPredicate(
  (widget) => widget is ListView || widget is CustomScrollView,
);
final _replySlot = find.byKey(const ValueKey('reply-slot'));

ScrollPosition _listPosition(WidgetTester tester) => tester
    .state<ScrollableState>(
      find
          .descendant(of: _messageList, matching: find.byType(Scrollable))
          .first,
    )
    .position;

Future<void> _wheel(WidgetTester tester, double delta) =>
    tester.sendEventToBinding(
      PointerScrollEvent(
        kind: PointerDeviceKind.mouse,
        position: tester.getCenter(_messageList),
        scrollDelta: Offset(0, delta),
      ),
    );

Future<void> _mountChat(
  WidgetTester tester,
  OxAppProviders providers,
  OxChatRuntimeController runtime, {
  bool reduceMotion = false,
}) => tester.pumpWidget(
  MaterialApp(
    home: OxMotionScope(
      config: OxMotionConfig(reduceMotion: reduceMotion),
      child: OxThemeHost(
        controller: providers.themeController,
        child: ChatWorkbenchPage(providers: providers, runtime: runtime),
      ),
    ),
  ),
);

OxChatMessage _streamReply(OxChatRuntimeController runtime) {
  runtime.messages.addAll([
    for (var i = 0; i < 24; i++)
      OxChatMessage(id: 'history-$i', isUser: true, text: '记录 $i'),
  ]);
  final reply = OxChatMessage(
    id: 'reply',
    isUser: false,
    text: '开头',
    turnId: 'history-23',
    deliveryState: 'streaming',
  );
  runtime.messages.add(reply);
  runtime.phase = OxStreamPhase.streaming;
  runtime.streamingSessionId = runtime.activeSessionId;
  return reply;
}

void _appendReply(
  OxChatRuntimeController runtime,
  OxChatMessage reply,
  int lines,
) {
  reply.text += List.generate(lines, (index) => '\n\n回复段落 $index').join();
  runtime.notifyListeners();
}

Future<void> _pumpStream(WidgetTester tester) async {
  await tester.pump();
  for (var frame = 0; frame < 4; frame++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  _HttpBinding();
  late OxAppProviders providers;
  late OxChatRuntimeController runtime;

  setUp(() {
    providers = OxAppProviders();
    runtime = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
    addTearDown(runtime.dispose);
    addTearDown(providers.dispose);
  });

  testWidgets('滚轮上移少量后保留阅读位置，滚到末尾后继续跟随', (tester) async {
    final reply = _streamReply(runtime);
    await _mountChat(tester, providers, runtime);
    await _pumpStream(tester);
    final position = _listPosition(tester);
    expect(position.extentAfter, closeTo(0, 0.5));

    await _wheel(tester, -45);
    await _pumpStream(tester);
    final readingOffset = position.pixels;
    expect(position.extentAfter, closeTo(45, 0.5));
    expect(_latest, findsOneWidget);
    _appendReply(runtime, reply, 14);
    await _pumpStream(tester);
    expect(position.pixels, closeTo(readingOffset, 0.5));
    expect(position.extentAfter, greaterThan(140));

    await _wheel(tester, 4000);
    await _pumpStream(tester);
    expect(position.extentAfter, closeTo(0, 0.5));
    expect(_latest, findsNothing);
    _appendReply(runtime, reply, 6);
    await _pumpStream(tester);
    expect(position.extentAfter, closeTo(0, 0.5));
  });

  testWidgets('上移可打断回到底部，主动回到最新时跟上动画中的正文增长', (tester) async {
    final reply = _streamReply(runtime);
    await _mountChat(tester, providers, runtime);
    await _pumpStream(tester);
    final position = _listPosition(tester);

    await tester.timedDrag(
      _messageList,
      const Offset(0, 65),
      const Duration(milliseconds: 500),
    );
    await _pumpStream(tester);
    expect(position.extentAfter, inExclusiveRange(0, 140));
    final readingOffset = position.pixels;
    _appendReply(runtime, reply, 18);
    await _pumpStream(tester);
    expect(position.pixels, closeTo(readingOffset, 0.5));

    await tester.tap(_latest);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 65));
    expect(position.pixels, greaterThan(readingOffset));
    expect(position.extentAfter, greaterThan(0.5));
    await tester.timedDrag(
      _messageList,
      const Offset(0, 55),
      const Duration(milliseconds: 400),
    );
    await _pumpStream(tester);
    expect(_latest, findsOneWidget);
    final interruptedOffset = position.pixels;
    _appendReply(runtime, reply, 9);
    await _pumpStream(tester);
    expect(position.pixels, closeTo(interruptedOffset, 0.5));

    await tester.tap(_latest);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 65));
    final targetBeforeGrowth = position.maxScrollExtent;
    _appendReply(runtime, reply, 28);
    await _pumpStream(tester);
    expect(position.maxScrollExtent, greaterThan(targetBeforeGrowth + 300));
    expect(position.extentAfter, closeTo(0, 0.5));
    expect(_latest, findsNothing);
  });

  testWidgets('回到最新期间收到长分片时平滑接近新的末尾', (tester) async {
    final reply = _streamReply(runtime);
    await _mountChat(tester, providers, runtime);
    await _pumpStream(tester);
    final position = _listPosition(tester);
    await _wheel(tester, -60);
    await _pumpStream(tester);
    _appendReply(runtime, reply, 18);
    await _pumpStream(tester);

    await tester.tap(_latest);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 65));
    final oldEnd = position.maxScrollExtent;
    _appendReply(runtime, reply, 44);
    await tester.pump();

    var previous = position.pixels;
    var largestStep = 0.0;
    for (var frame = 0; frame < 36; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      final step = (position.pixels - previous).abs();
      if (step > largestStep) largestStep = step;
      previous = position.pixels;
    }
    final growth = position.maxScrollExtent - oldEnd;
    expect(growth, greaterThan(400));
    expect(largestStep, lessThan(growth * 0.6));
    expect(position.extentAfter, closeTo(0, 0.5));
    expect(_latest, findsNothing);
  });

  testWidgets('搜索命中末尾短消息后保留位置，减弱动态时立即回到最新', (tester) async {
    final reply = _streamReply(runtime);
    await _mountChat(tester, providers, runtime, reduceMotion: true);
    await tester.pumpAndSettle();
    runtime.revealMessage(reply.id);
    await tester.pumpAndSettle();
    final position = _listPosition(tester);
    expect(position.pixels, closeTo(0, 0.5));
    expect(position.extentAfter, lessThan(140));
    expect(_latest, findsOneWidget);

    _appendReply(runtime, reply, 32);
    await tester.pumpAndSettle();
    expect(position.pixels, closeTo(0, 0.5));
    expect(position.extentAfter, greaterThan(140));
    await tester.tap(_latest);
    expect(position.extentAfter, closeTo(0, 0.5));
    await tester.pumpAndSettle();
    expect(_latest, findsNothing);
  });

  testWidgets('键盘上方的长草稿和引用保留阅读位置，回到最新后末条回复可见', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    _streamReply(runtime);
    await _mountChat(tester, providers, runtime, reduceMotion: true);
    await tester.pumpAndSettle();
    final position = _listPosition(tester);
    await _wheel(tester, -90);
    await tester.pumpAndSettle();
    final reading = position.pixels;
    expect(position.extentAfter, greaterThan(60));

    expect(runtime.selectQuote(runtime.messages.first), isNull);
    await tester.enterText(
      find.byType(TextField),
      List.filled(8, '逐条核对档案室的观测样本和处置记录。').join('\n'),
    );
    tester.view.viewInsets = const FakeViewPadding(bottom: 255);
    await tester.pumpAndSettle();

    expect(position.pixels, closeTo(reading, 0.5));
    final quote = find.byType(OxQuoteBanner);
    expect(
      tester.getRect(_latest).top,
      greaterThan(tester.getRect(quote).bottom),
    );
    final capsule = find.byKey(const ValueKey('chat_composer'));
    expect(
      tester.getRect(_latest).left,
      greaterThan(tester.getRect(capsule).right),
    );
    await tester.tap(_latest);
    await tester.pumpAndSettle();
    expect(position.extentAfter, closeTo(0, 0.5));
    expect(tester.getRect(_replySlot).bottom, lessThan(tester.getRect(quote).top));
    expect(tester.takeException(), isNull);
  });

  testWidgets('键盘打开时，历史消息的引用与回到最新可以分别点按', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.reset);
    runtime.messages.addAll([
      for (var index = 0; index < 10; index++) ...[
        OxChatMessage(id: 'question-$index', isUser: true, text: '档案 $index'),
        OxChatMessage(
          id: 'answer-$index',
          isUser: false,
          text: '已核对档案 $index',
        ),
      ],
    ]);
    await _mountChat(tester, providers, runtime, reduceMotion: true);
    runtime.revealMessage('question-3');
    await tester.pumpAndSettle();
    await tester.showKeyboard(find.byType(TextField));
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();

    final row = find.byWidgetPredicate((widget) {
      final key = widget.key;
      return key is ValueKey<String> && key.value == 'answer-3';
    });
    final quote = find.descendant(
      of: row,
      matching: find.bySemanticsLabel('引用'),
    );
    final composer = find.byKey(const ValueKey('chat_composer'));
    final position = _listPosition(tester);
    final actionY = tester.getRect(composer).top - 49;
    position.jumpTo(position.pixels + tester.getCenter(quote).dy - actionY);
    await tester.pumpAndSettle();
    final reading = position.pixels;

    expect(tester.getRect(_latest).overlaps(tester.getRect(quote)), isFalse);
    await tester.tap(quote);
    await tester.pumpAndSettle();
    expect(runtime.currentQuote?.excerpt, '已核对档案 3');
    expect(position.pixels, closeTo(reading, 0.5));
    expect(
      tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
      isTrue,
    );
    await tester.tap(_latest);
    await tester.pumpAndSettle();
    expect(position.extentAfter, lessThan(0.5));
    expect(runtime.currentQuote?.excerpt, '已核对档案 3');
  });

  for (final (title, disposition, notice) in const [
    ('无正文失败后按原轮次重新发送', 'failed', '服务端已停止回复'),
    ('无正文停止后从原提问重新生成', 'interrupted', '已停止生成'),
    ('只收到思考时保留思考卡并提供重新生成', 'sent', '未收到正文'),
  ]) {
    testWidgets(title, (tester) async {
      const prompt = '列出上午的安排';
      const body = '已列出安排';
      const thought = '准备核对时间顺序。';
      final stopped = disposition == 'interrupted';
      final thinkingOnly = disposition == 'sent';
      final regenerates = disposition != 'failed';
      final prompts = <String>[];
      final server = (await tester.runAsync(() async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) async {
          final payload =
              jsonDecode(await utf8.decoder.bind(request).join()) as Map;
          prompts.add((payload['messages'] as List).last['content'] as String);
          final fail = disposition == 'failed' && prompts.length == 1;
          final includeThinking = thinkingOnly && prompts.length == 1;
          final frame = {
            'choices': [
              {
                'delta': {
                  if (includeThinking) 'reasoning_content': thought,
                  if (!includeThinking && !fail) 'content': body,
                },
                'finish_reason': fail ? 'content_filter' : 'stop',
              },
            ],
          };
          request.response.headers.contentType = ContentType(
            'text',
            'event-stream',
            charset: 'utf-8',
          );
          request.response.write(
            'data: ${jsonEncode(frame)}\n\ndata: [DONE]\n\n',
          );
          await request.response.close();
        });
        return server;
      }))!;
      addTearDown(() => server.close(force: true));
      providers.upsertProvider(
        OxProviderConfig(
          id: 'planner',
          name: '模型服务',
          endpoint: 'http://127.0.0.1:${server.port}/v1',
          models: const ['planner-model'],
          selectedModel: 'planner-model',
        ),
      );
      providers.upsertAgent(
        OxAgentSummary(id: 'planner', name: '计划', providerId: 'planner'),
      );
      runtime.createSession('上午', agentId: 'planner');
      final session = runtime.activeSessionId;
      if (stopped) {
        runtime.messages.addAll([
          OxChatMessage(id: 'question', isUser: true, text: prompt),
          OxChatMessage(
            id: 'reply',
            isUser: false,
            text: '',
            turnId: 'question',
            deliveryState: 'streaming',
          ),
        ]);
        runtime.phase = OxStreamPhase.streaming;
        runtime.streamingSessionId = session;
        await _mountChat(tester, providers, runtime, reduceMotion: true);
        await tester.pump();
        expect(find.text('等待回复'), findsOneWidget);
        await tester.tap(find.bySemanticsLabel('停止生成'));
      } else {
        await tester.runAsync(
          () => runtime.sendMessageWithActiveConfig(prompt),
        );
        await _mountChat(tester, providers, runtime, reduceMotion: true);
      }
      await tester.pumpAndSettle();
      final originalReply = runtime.messages.last;
      expect(originalReply.text, isEmpty);
      if (thinkingOnly) {
        expect(originalReply.thinkingText, thought);
        expect(find.text('思考过程 · 展开'), findsOneWidget);
      }
      expect(
        find.descendant(
          of: _replySlot,
          matching: find.text(notice),
        ),
        findsOneWidget,
      );
      final recovery = find.descendant(
        of: _replySlot,
        matching: find.widgetWithText(OxButton, regenerates ? '重新生成' : '重新发送'),
      );
      expect(recovery.hitTestable(), findsOneWidget);

      await tester.runAsync(() async {
        final done = Completer<void>();
        void check() {
          if (!done.isCompleted &&
              runtime.messages.lastOrNull?.text == body &&
              runtime.messages.last.deliveryState == 'sent') {
            done.complete();
          }
        }

        runtime.addListener(check);
        try {
          await tester.tap(recovery);
          await done.future.timeout(const Duration(seconds: 4));
        } finally {
          runtime.removeListener(check);
        }
      });
      await tester.pumpAndSettle();
      expect(prompts, stopped ? [prompt] : [prompt, prompt]);
      expect(runtime.activeSessionId, regenerates ? isNot(session) : session);
      expect(runtime.messagesOf(session), contains(originalReply));
      expect(originalReply.deliveryState, disposition);
      expect(
        runtime.messages.where((row) => row.isUser).map((row) => row.text),
        [prompt],
      );
    });
  }

  testWidgets('Markdown 预览等待工具确认，作品只保存最终回复', (tester) async {
    final folder = Directory.systemTemp.createTempSync('ox-preview-approval-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final disk = OxPersistenceService(filePath: '${folder.path}/state.json');
    const initial = '# 第一部分\n\n已核对目录。';
    const conclusion = '已形成最后的清单。';
    const tool = 'file_write';
    final requestTool = Completer<void>();
    var requests = 0;
    var toolExecutions = 0;
    final server = (await tester.runAsync(() async {
      final loopback = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      loopback.listen((request) async {
        await request.drain<void>();
        requests++;
        final response = request.response..bufferOutput = false;
        response.headers.contentType = ContentType('text', 'event-stream', charset: 'utf-8');
        void frame(Map<String, Object?> delta, {String? finish}) {
          response.write('data: ${jsonEncode({
            'choices': [
              {'index': 0, 'delta': delta, if (finish != null) 'finish_reason': finish},
            ],
          })}\n\n');
        }

        if (requests == 1) {
          frame({'content': initial});
          await response.flush();
          await requestTool.future;
          frame({
            'tool_calls': [
              {'index': 0, 'id': 'list-update', 'type': 'function',
                'function': {'name': tool, 'arguments': '{"name":"待确认清单"}'}},
            ],
          }, finish: 'tool_calls');
        } else {
          frame({'content': conclusion}, finish: 'stop');
        }
        response.write('data: [DONE]\n\n');
        await response.close();
      });
      return loopback;
    }))!;
    addTearDown(() async {
      if (!requestTool.isCompleted) requestTool.complete();
      await server.close(force: true);
    });
    final app = OxAppProviders(persistence: disk)
      ..upsertProvider(OxProviderConfig(
        id: 'preview-provider', name: '本地事件服务',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        models: const ['preview-model'], selectedModel: 'preview-model',
        authType: 'none',
      ))
      ..upsertAgent(const OxAgentSummary(
        id: 'preview-agent', name: '清单助手', providerId: 'preview-provider',
      ));
    app.toolRegistry.upsert(const OxToolSpec(
      name: tool, description: '写入测试清单', source: OxToolSource.builtin,
      policy: OxToolPolicy.ask,
    ));
    app.toolExecutor.registerHandler(tool, (_) {
      toolExecutions++;
      return Future.value('已写入');
    });
    final chat = OxChatRuntimeController(
      appProviders: app, seedInitialDemo: false, seedCardGreeting: false,
      resumeHarness: false,
    )..createSession('最终清单', agentId: 'preview-agent');
    addTearDown(chat.dispose);
    addTearDown(app.dispose);
    await _mountChat(tester, app, chat, reduceMotion: true);
    await tester.pumpAndSettle();

    Future<void> waitFor(bool Function() observed) async {
      final deadline = DateTime.now().add(const Duration(seconds: 4));
      while (!observed() && DateTime.now().isBefore(deadline)) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(observed(), isTrue, reason: '请求 $requests 次，${chat.lastErrorMessage ?? "无错误回执"}');
    }

    late Future<bool> firstTurn;
    await tester.runAsync(() async {
      firstTurn = chat.sendMessageWithActiveConfig('把目录整理成清单');
    });
    await waitFor(() => chat.messages.lastOrNull?.text == initial);
    final original = chat.messages.last;
    final preview = find.text('Markdown 预览');
    await tester.ensureVisible(preview);
    await tester.tap(preview);
    await tester.pumpAndSettle();
    final save = find.byTooltip('保存为作品');
    expect(find.text('生成中'), findsOneWidget);
    expect(save, findsNothing);
    await tester.runAsync(() async {
      requestTool.complete();
      await firstTurn.timeout(const Duration(seconds: 4));
    });
    await waitFor(() => chat.approvalFor(original.id)?.tool?.toolName == tool);
    await tester.pumpAndSettle();
    expect(find.text('等待工具确认'), findsOneWidget);
    expect(find.text('生成完成'), findsNothing);
    expect(save, findsNothing);
    expect(app.workspaceStore.files, isEmpty);
    expect(toolExecutions, 0);
    expect(requests, 1);

    Navigator.of(tester.element(find.text('等待工具确认'))).pop();
    await tester.pumpAndSettle();
    await tester.runAsync(() => tester.tap(find.text('拒绝').hitTestable()));
    await waitFor(() => original.text.contains(conclusion) && original.deliveryState == 'sent');
    expect(chat.messages.last, same(original));
    await tester.longPress(find.text('清单助手').hitTestable());
    await tester.pumpAndSettle();
    await tester.ensureVisible(preview);
    await tester.tap(preview);
    await tester.pumpAndSettle();
    expect(find.text('生成完成'), findsOneWidget);
    expect(save, findsOneWidget);
    await tester.tap(save);
    await waitFor(() => app.workspaceStore.files.isNotEmpty);
    final saved = app.workspaceStore.files.single;
    expect(saved.content, original.text);
    expect(saved.content, contains(conclusion));
    expect(saved.artifactSource?.messageId, original.id);
    expect(requests, 2);
    expect(toolExecutions, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('跨 Agent 发送占用显示原会话，查看后保留本地草稿', (tester) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final allowEnd = Completer<void>();
    var requests = 0;
    final server = (await tester.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        await request.drain<void>();
        requests++;
        final response = request.response..bufferOutput = false;
        response.headers.contentType = ContentType('text', 'event-stream', charset: 'utf-8');
        response.write('data: ${jsonEncode({
          'choices': [{'delta': {'content': '收到阶段正文'}}],
        })}\n\n');
        await response.flush();
        await allowEnd.future;
        response.write('data: {"choices":[{"delta":{},"finish_reason":"stop"}]}\n\ndata: [DONE]\n\n');
        await response.close();
      });
      return server;
    }))!;
    addTearDown(() async {
      if (!allowEnd.isCompleted) allowEnd.complete();
      await server.close(force: true);
    });
    await tester.runAsync(() async {
      expect(await providers.saveProvider(OxProviderConfig(
        id: 'busy-provider', name: '本地流式服务',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        models: const ['text-model'], selectedModel: 'text-model',
        authType: 'none',
      )), isTrue);
    });
    providers
      ..upsertAgent(const OxAgentSummary(
        id: 'busy-source', name: '巡查助手', providerId: 'busy-provider',
      ))
      ..upsertAgent(const OxAgentSummary(
        id: 'busy-target', name: '记录助手', providerId: 'busy-provider',
      ));
    final source = runtime.createSession('项目巡查', agentId: 'busy-source');
    final target = runtime.createSession('新笔记', agentId: 'busy-target', select: false);
    await _mountChat(tester, providers, runtime, reduceMotion: true);

    late Future<bool> firstTurn;
    await tester.runAsync(() async {
      firstTurn = runtime.sendMessageWithActiveConfig('检查第一批记录');
      final deadline = DateTime.now().add(const Duration(seconds: 4));
      while (runtime.messages.lastOrNull?.text != '收到阶段正文' && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    expect(runtime.messages.last.text, '收到阶段正文');
    runtime.switchSession(target.id);
    await _pumpStream(tester);
    final composer = find.byType(TextField);
    await tester.enterText(composer, '保留我的新笔记');
    await _pumpStream(tester);

    final send = find.byWidgetPredicate((widget) =>
        widget is Semantics && widget.properties.label == '发送');
    expect(tester.widget<Semantics>(send).properties.enabled, isFalse);
    expect(find.text('巡查助手 · 项目巡查'), findsOneWidget);
    expect(find.text('正在生成回复'), findsOneWidget);
    expect(requests, 1);
    await tester.tap(find.text('查看会话'));
    await _pumpStream(tester);
    expect(runtime.activeSessionId, source.id);
    expect(providers.currentAgentId, 'busy-source');
    expect(runtime.messages.last.text, '收到阶段正文');
    expect(find.text('查看会话'), findsNothing);

    runtime.switchSession(target.id);
    await _pumpStream(tester);
    expect(tester.widget<TextField>(composer).controller?.text, '保留我的新笔记');
    await tester.runAsync(() async {
      allowEnd.complete();
      expect(await firstTurn.timeout(const Duration(seconds: 4)), isTrue);
    });
    await _pumpStream(tester);
    expect(find.text('查看会话'), findsNothing);
    expect(tester.widget<Semantics>(send).properties.enabled, isTrue);
    expect(runtime.currentDraft, '保留我的新笔记');
    expect(requests, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('正文已部分收到时保留内容并显示失败状态和操作', (tester) async {
    runtime.messages.addAll([
      OxChatMessage(id: 'question', isUser: true, text: '列出要点'),
      OxChatMessage(
        id: 'reply',
        turnId: 'question',
        isUser: false,
        text: '已收到的段落',
        deliveryState: 'failed',
      ),
    ]);
    await _mountChat(tester, providers, runtime, reduceMotion: true);
    await tester.pumpAndSettle();
    expect(find.text('已收到的段落'), findsOneWidget);
    expect(find.text('回复失败'), findsOneWidget);
    expect(find.bySemanticsLabel('重生成'), findsOneWidget);
    expect(find.bySemanticsLabel('引用'), findsOneWidget);
  });

  testWidgets('读历史时主动发送回到最新，流式追加期间复用输入区', (tester) async {
    final append = Completer<void>();
    final end = Completer<void>();
    final server = (await tester.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        await request.drain<void>();
        final response = request.response..bufferOutput = false;
        response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );

        Future<void> send(String content) async {
          final frame = {
            'choices': [
              {'delta': {'content': content}},
            ],
          };
          response.write('data: ${jsonEncode(frame)}\n\n');
          await response.flush();
        }

        await send('开头段落');
        await append.future;
        await send('\n\n继续补充');
        await end.future;
        response.write('data: [DONE]\n\n');
        await response.close();
      });
      return server;
    }))!;
    addTearDown(() async {
      if (!append.isCompleted) append.complete();
      if (!end.isCompleted) end.complete();
      await server.close(force: true);
    });
    providers.upsertProvider(OxProviderConfig(
      id: 'reading',
      name: '阅读服务',
      endpoint: 'http://127.0.0.1:${server.port}/v1',
      models: const ['reading-model'],
      selectedModel: 'reading-model',
    ));
    providers.upsertAgent(const OxAgentSummary(
      id: 'reader',
      name: '阅读',
      providerId: 'reading',
    ));
    runtime.createSession('阅读', agentId: 'reader');
    runtime.messages.addAll([
      for (var i = 0; i < 24; i++)
        OxChatMessage(id: 'reading-$i', isUser: true, text: '阅读记录 $i'),
    ]);
    await _mountChat(tester, providers, runtime, reduceMotion: true);
    await _pumpStream(tester);
    await _wheel(tester, -600);
    await _pumpStream(tester);
    expect(_latest, findsOneWidget);

    Future<void> waitFor(Finder target) async {
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (target.evaluate().isEmpty && DateTime.now().isBefore(deadline)) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(target, findsOneWidget, reason: runtime.messages.lastOrNull?.text);
    }

    await tester.enterText(find.byType(TextField), '整理段落');
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(find.bySemanticsLabel('发送'));
    });
    await waitFor(find.textContaining('开头段落', findRichText: true));
    await _pumpStream(tester);
    expect(_latest, findsNothing);
    expect(find.text('整理段落').hitTestable(), findsOneWidget);
    final composer = find.byKey(const ValueKey('chat_composer'));
    final widgetBefore = tester.widget(composer);

    append.complete();
    await waitFor(find.textContaining('继续补充', findRichText: true));
    expect(tester.widget(composer), same(widgetBefore));
    expect(_listPosition(tester).extentAfter, closeTo(0, 0.5));

    end.complete();
    await waitFor(find.bySemanticsLabel('发送'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('发送'), findsOneWidget);
    expect(find.text('继续补充', findRichText: true), findsOneWidget);
  });
}
