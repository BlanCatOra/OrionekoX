import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/chat_features/ox_reply_split.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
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

class _LoopbackHttp extends HttpOverrides {}

Future<void> _tapVisible(WidgetTester tester, Finder control) async {
  await tester.ensureVisible(control);
  await tester.tap(control);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('已完成的分句回复原样保存保留分段与冷读正文', (tester) async {
    final folder = Directory.systemTemp.createTempSync('ox-split-edit-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final disk = OxPersistenceService(filePath: '${folder.path}/state.json');
    final pv = OxAppProviders(persistence: disk);
    OxChatRuntimeController load() => OxChatRuntimeController(
      appProviders: pv, seedInitialDemo: false, resumeHarness: false,
    );
    final chat = load();
    addTearDown(pv.dispose);
    addTearDown(chat.dispose);
    const parts = ['第一句。', '第二句。', '第三句。'];
    final original = ' ${parts.join()}  ';
    final reply = OxChatMessage(
      id: 'split-edit', isUser: false, text: original, rawMarkdown: original,
      replySegments: [for (final part in parts) OxReplySegment(part, 0)],
    );
    chat.messages.add(reply);
    chat.saveDraft('结语');
    chat.flushDraftNow();
    final before = File(disk.filePath).readAsBytesSync();
    await tester.pumpWidget(wrap(ChatWorkbenchPage(
      providers: pv, runtime: chat, showTopBar: false,
    )));
    await tester.pumpAndSettle();
    List<String> renderedParts() => tester
        .widgetList<OxEditorialMarkdown>(find.byType(OxEditorialMarkdown))
        .map((widget) => widget.text).toList();
    expect(renderedParts(), parts);
    Future<void> edit() async {
      await _tapVisible(tester, find.bySemanticsLabel('更多').hitTestable());
      await _tapVisible(tester, find.text('编辑内容'));
    }

    await edit();
    await _tapVisible(tester, find.text('保存修改'));
    expect(renderedParts(), parts);
    expect(reply.rawMarkdown, original);
    expect(File(disk.filePath).readAsBytesSync(), before);
    final cold = load();
    addTearDown(cold.dispose);
    expect(cold.messages.single.id, reply.id);
    expect(cold.messages.single.text, original);
    expect(cold.messages.single.replySegments.map((segment) => segment.text), parts);

    await edit();
    await tester.enterText(find.byType(EditableText).last, '校订后留在一条回复内。');
    await _tapVisible(tester, find.text('保存修改'));
    expect(reply.replySegments, isEmpty);
    expect(renderedParts(), ['校订后留在一条回复内。']);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  void checkIncremental(bool paced) => testWidgets('回复生成时保持增量，完成后可从全量正文编辑 · ${paced ? '逐句' : '连续'}', (tester) async {
    final folder = Directory.systemTemp.createTempSync('ox-stream-edit-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final disk = OxPersistenceService(filePath: '${folder.path}/state.json');
    final release = Completer<void>();
    final paths = <String>[];
    String frame(String text) => 'data: ${jsonEncode({
      'choices': [{'delta': {'content': text}}],
    })}\n\n';
    final server = (await tester.runAsync(() async {
      final local = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      local.listen((request) async {
        await request.drain<void>();
        paths.add(request.uri.path);
        final response = request.response
          ..bufferOutput = false;
        response.headers.contentType = ContentType('text', 'event-stream', charset: 'utf-8');
        response.write(frame('画册一。'));
        await response.flush();
        await release.future.timeout(const Duration(seconds: 12), onTimeout: () {});
        response.write('${frame('画册二。')}${frame('画册三。')}data: [DONE]\n\n');
        await response.close();
      });
      return local;
    }))!;
    addTearDown(() async {
      if (!release.isCompleted) release.complete();
      await server.close(force: true);
    });
    final pv = OxAppProviders(persistence: disk)
      ..upsertProvider(OxProviderConfig(
        id: 'catalog-local', name: '图册', protocol: 'openai', authType: 'none',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        models: const ['catalog-model'], selectedModel: 'catalog-model',
      ))
      ..upsertAgent(const OxAgentSummary(
        id: 'catalog', name: '图册助手', providerId: 'catalog-local', model: 'catalog-model',
      ));
    final chat = OxChatRuntimeController(
      appProviders: pv, seedInitialDemo: false, seedCardGreeting: false, resumeHarness: false,
    );
    addTearDown(pv.dispose);
    addTearDown(chat.dispose);
    chat.createSession('收录', agentId: 'catalog');
    if (paced) {
      pv.waifuStore.save(
        'catalog', OxReplyRules.updateDocument(OxReplyRules.template, {
          'mode': 'short', 'min_delay_ms': 30000, 'max_delay_ms': 30000,
        }), previous: pv.waifuStore.read('catalog'),
      );
    }
    await tester.pumpWidget(wrap(ChatWorkbenchPage(
      providers: pv, runtime: chat, showTopBar: false,
    )));
    await tester.pumpAndSettle();

    late Future<bool> operation;
    await tester.runAsync(() async {
      operation = HttpOverrides.runWithHttpOverrides(
        () => chat.sendMessageWithActiveConfig('打开图册'), _LoopbackHttp(),
      );
      final limit = DateTime.now().add(const Duration(seconds: 5));
      while (chat.messages.lastOrNull?.text != '画册一。' && DateTime.now().isBefore(limit)) {
        await Future<void>.delayed(const Duration(milliseconds: 15));
      }
    });
    await tester.pump();
    final reply = chat.messages.last;
    expect(reply.text, '画册一。');
    if (paced) {
      expect(find.text('正在输入…'), findsOneWidget);
      expect(find.text('连续显示'), findsOneWidget);
    }
    await tester.longPress(find.text('图册助手').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('回复操作'), findsOneWidget);
    expect(find.text('编辑内容'), findsNothing);
    chat.editMessage(reply.id, '旧文本');
    expect(reply.text, '画册一。');

    await tester.runAsync(() async {
      release.complete();
      expect(await operation.timeout(const Duration(seconds: 5)), isTrue);
    });
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.bySemanticsLabel('关闭面板'));
    expect(chat.messages.last, same(reply));
    expect(reply.deliveryState, 'sent');
    expect(reply.text, '画册一。画册二。画册三。');
    expect(paths, ['/v1/chat/completions']);
    if (paced) {
      expect(find.text('正在输入…'), findsNothing);
      expect(find.text('还有 2 段已收到'), findsOneWidget);
      await _tapVisible(tester, find.text('立即显示'));
      expect(find.text('立即显示'), findsNothing);
    }
    await tester.longPress(find.text('图册助手').hitTestable());
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.text('编辑内容'));
    final editor = find.byType(EditableText).last;
    expect(tester.widget<EditableText>(editor).controller.text, reply.text);
    await tester.enterText(editor, '画册目录。');
    await _tapVisible(tester, find.text('保存修改'));
    expect(reply.text, '画册目录。');
    final saved = (disk.loadSync()['chatMessages'] as Map)[chat.activeSessionId] as List;
    expect(saved.last['id'], reply.id);
    expect(saved.last['text'], '画册目录。');
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  checkIncremental(false);
  checkIncremental(true);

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
    expect(find.text('还有 1 段已收到'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('选择文本').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('复制原文'));
    await tester.pumpAndSettle();
    expect(copied, '第一句。');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.text('立即显示'));
    expect(find.text('还有 1 段已收到'), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('选择文本').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('复制原文'));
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
    expect(find.text('正在输入…'), findsOneWidget);
    await _tapVisible(tester, find.text('连续显示'));
    expect(pending.replyRules, isNull);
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
    await tester.tap(find.text('编辑规则'));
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
