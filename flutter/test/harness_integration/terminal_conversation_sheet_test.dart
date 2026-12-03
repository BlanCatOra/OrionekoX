import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/widgets/ox_tool_call_card.dart';
import 'package:orionekox/features/cross_platform/remote_conversations.dart';

import '../data_migration/synthetic_keyed_vault.dart';

class _Binding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

void main() {
  _Binding();
  const bridge = 'oxs_073d000000000021';
  const native = 'library-terminal';
  late HttpServer host;
  late Directory dir;
  late OxAppProviders providers;
  late OxChatRuntimeController chat;
  late OxAgentSummary reader;
  late List<String> requests, opened;
  Completer<void>? waitForPage, pageReached;
  bool available = true;
  bool includeActivity = false;
  bool failedTurn = false;
  bool includeFailedActivity = false;
  int completeTurns = 3;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ox-terminal-picker-');
    host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    requests = [];
    opened = [];
    available = true;
    includeActivity = false;
    failedTurn = false;
    includeFailedActivity = false;
    completeTurns = 3;
    waitForPage = null;
    pageReached = null;
    final endpoint = 'http://127.0.0.1:${host.port}/library';
    providers = OxAppProviders(
      persistence: OxPersistenceService(
        filePath: '${dir.path}/settings.json',
        vaultClient: SyntheticKeyedVault(),
      ),
      harnessService: OxHarnessService.withRoot(dir),
    );
    await providers.restoreFromDiskAsync();
    chat = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
    chat.saveDraft('本机未发送的书目。');
    chat.flushDraftNow();
    reader = OxAgentSummary(
      id: 'reader',
      name: '书目校对',
      harness: 'pi',
      harnessEndpoint: endpoint,
      harnessToken: 'local-bridge-fixture',
      harnessCwd: '/catalog',
      harnessModel: 'local-library',
    );
    host.listen((request) async {
      requests.add('${request.method} ${request.uri}');
      final res = request.response..headers.contentType = ContentType.json;
      final path = request.uri.path;
      if (available &&
          request.method == 'GET' &&
          path == '/library/v1/sessions/$bridge') {
        res.write(
          jsonEncode({
            'ok': true,
            'session': {
              'session_id': bridge,
              'native_session': native,
              'harness': 'pi',
              'cwd': '/catalog',
              'model': 'local-library',
              'agent': '',
              'turn_count': 4,
              'terminal_sync': true,
              'terminal_settings': {
                'ready': true,
                'system_empty': true,
                'default_cwd': true,
                'transport': 'pi-json',
                'interactive_permissions': false,
                'busy': false,
                'receipt': 'b' * 64,
              },
            },
          }),
        );
      } else if (available &&
          request.method == 'GET' &&
          path == '/library/v1/sessions/$bridge/continuations') {
        final reached = pageReached;
        if (reached != null && !reached.isCompleted) reached.complete();
        await waitForPage?.future;
        final after = int.parse(request.uri.queryParameters['after']!);
        final exchanges = [
          ('查看附录的书名。', '书名是《城市地图》。'),
          ('中间轮问题', '中间轮回答'),
          ('核对 [书名](https://example.test/books)。', '书' * 100),
          ('已停止的问题', ''),
        ];
        res.write(
          jsonEncode({
            'ok': true,
            'session_id': bridge,
            'harness': 'pi',
            'retained_after': 0,
            'next_after': 4,
            'has_more': false,
            'continuations': [
              for (var index = after; index < exchanges.length; index++)
                {
                  'seq': index + 1,
                  'turn_id': '${index + 1}' * 32,
                  'status': index < completeTurns
                      ? 'completed'
                      : failedTurn && index == 3 ? 'failed' : 'stopped',
                  'created_at': 1700000000 + 2 * index,
                  'finished_at': 1700000001 + 2 * index,
                  'user_text': failedTurn && index == 3 ? '失败轮问题' : exchanges[index].$1,
                  'assistant_text': index < completeTurns
                      ? (includeActivity && index == 1
                            ? ''
                            : exchanges[index].$2)
                      : '',
                  if (includeActivity && index == 0)
                    'activity': [
                      {
                        'kind': 'tool',
                        'name': 'terminal',
                        'status': 'completed',
                      },
                      {'kind': 'approval', 'status': 'approved'},
                      {'kind': 'approval', 'status': 'denied'},
                    ],
                  if (includeActivity && index == 1)
                    'activity': [
                      {'kind': 'tool', 'name': 'read', 'status': 'unconfirmed'},
                    ],
                  if (includeFailedActivity && index == 3)
                    'activity': [
                      {'kind': 'tool', 'name': 'FixtureRead', 'status': 'completed', 'result': '私有工具内容'},
                      {'kind': 'tool', 'name': 'FixtureCheck', 'status': 'failed'},
                      {'kind': 'tool', 'name': 'PendingStep', 'status': 'unconfirmed'},
                    ],
                },
            ],
          }),
        );
      } else {
        res.statusCode = HttpStatus.notFound;
        res.write('{"ok":false}');
      }
      try {
        await res.close();
      } on IOException {
        // 撤回预览时客户端会关闭读取连接。
      }
    });
  });

  tearDown(() async {
    final gate = waitForPage;
    if (gate != null && !gate.isCompleted) gate.complete();
    chat.dispose();
    providers.dispose();
    await host.close(force: true);
    await dir.delete(recursive: true);
  });

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.pump();
    final text = find.text(label).last;
    await tester.ensureVisible(text);
    await tester.tap(text);
    await tester.pumpAndSettle();
  }

  Future<void> show(WidgetTester tester, {double textScale = 1.3}) async {
    await tester.pumpWidget(
      OxThemeScope(
        tokens: OxThemes.paperInk,
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(
            body: SingleChildScrollView(
              child: OxRemoteConversations(
                runtime: chat,
                providers: providers,
                onOpen: null,
                onOpenSession: (id) {
                  opened.add(id);
                  chat.switchSession(id);
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, '从电脑终端接入');
  }

  Future<void> input(WidgetTester tester) async {
    await tester.enterText(find.byType(EditableText), bridge);
    await tester.pump();
  }

  Future<void> networkAction(WidgetTester tester, String label) async {
    final target = find.widgetWithText(OxButton, label);
    await tester.ensureVisible(target);
    final action =
        tester.widget<OxButton>(target).onPressed! as Future<void> Function();
    await tester.runAsync(action);
    await tester.pumpAndSettle();
  }

  testWidgets('接入前可区分同名 Agent 的项目和模型', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 720);
    addTearDown(tester.view.reset);
    final first = reader.copyWith(
      harnessCwd: '/work/client-a/team/app',
      harnessEndpoint:
          '${reader.harnessEndpoint}/team/library/alpha/shared-public-entry',
    );
    final second = OxAgentSummary.fromJson({
      ...first.toJson(),
      'id': 'reader-other-project',
      'harnessCwd': '/work/client-b/team/app',
      'harnessModel': 'library-review',
      'harnessEndpoint': first.harnessEndpoint.replaceFirst(
        '/alpha/',
        '/beta/',
      ),
    });
    providers.upsertAgent(first);
    providers.upsertAgent(second);
    await show(tester);

    Finder project(String label) => find.byWidgetPredicate(
      (widget) =>
          widget is OxListTile &&
          widget.title == reader.name &&
          (widget.subtitle?.contains(label) ?? false),
    );
    final firstRow = project('…/client-a/team/app');
    final secondRow = project('…/client-b/team/app');
    expect(
      tester.widget<OxListTile>(firstRow).subtitle,
      contains('Pi · local-library'),
    );
    expect(
      tester.widget<OxListTile>(secondRow).subtitle,
      contains('Pi · library-review'),
    );
    await tester.ensureVisible(secondRow);
    await tester.tap(secondRow);
    await tester.pumpAndSettle();
    expect(tester.widget<OxListTile>(secondRow).selected, isTrue);
    expect(tester.widget<OxListTile>(firstRow).selected, isFalse);
    expect(tester.widget<OxListTile>(firstRow).subtitle, contains('/alpha/'));
    expect(tester.widget<OxListTile>(secondRow).subtitle, contains('/beta/'));
    expect(requests, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('接入后在工具卡查看电脑的历史工具和审批结果', (tester) async {
    includeActivity = true;
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    providers.upsertAgent(reader);
    await show(tester, textScale: 2);
    await input(tester);
    await networkAction(tester, '预览会话');
    await networkAction(tester, '接入并打开');

    final replies = chat.messages.where(
      (message) => message.terminalActivity.isNotEmpty,
    );
    expect(replies, hasLength(2));
    final original = replies.first;
    expect(original.text, '书名是《城市地图》。');
    expect(original.toolChain, isEmpty);
    expect(original.approvalStatus, isNull);
    final toolsOnly = replies.last;
    expect(toolsOnly.text, isEmpty);
    expect(toolsOnly.isModelHistory, isFalse);
    final restored = OxChatMessage.fromJson(original.toJson());
    expect(restored.terminalActivity.map((entry) => entry.status.name), [
      'completed',
      'approved',
      'denied',
    ]);

    await tester.pumpWidget(
      OxThemeScope(
        tokens: OxThemes.paperInk,
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            body: ChatWorkbenchPage(
              providers: providers,
              runtime: chat,
              onOpenTerminalFromToolCard: (_, _) => fail('历史摘要不能进入实时终端'),
              onOpenToolChain: (_, _) => fail('历史摘要没有原始执行链'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final card = find.byWidgetPredicate(
      (widget) => widget is OxToolCallCard && widget.message.id == original.id,
    );
    if (card.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        card,
        -160,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
    }
    final header = find.descendant(
      of: card,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.label == 'terminal，已完成，2 条审批',
      ),
    );
    expect(
      header,
      findsOneWidget,
      reason: tester
          .widgetList<Semantics>(
            find.descendant(of: card, matching: find.byType(Semantics)),
          )
          .map((widget) => widget.properties.label)
          .join(' / '),
    );
    await Scrollable.ensureVisible(tester.element(header), alignment: 0.35);
    await tester.pumpAndSettle();
    final control = find.descendant(of: header, matching: find.byType(InkWell));
    expect(control.hitTestable(), findsOneWidget);
    expect(tester.widget<OxToolCallCard>(card).expanded, isFalse);
    await tester.tap(control.hitTestable());
    await tester.pumpAndSettle();
    expect(tester.widget<OxToolCallCard>(card).expanded, isTrue);
    expect(find.text('2. 工具审批'), findsOneWidget);
    expect(find.text('3. 工具审批'), findsOneWidget);
    expect(find.text('已批准'), findsOneWidget);
    expect(find.text('已拒绝'), findsOneWidget);
    expect(find.byTooltip('打开终端'), findsNothing);
    expect(find.textContaining('查看执行链详情'), findsNothing);
    final toolsOnlyCard = find.byWidgetPredicate(
      (widget) => widget is OxToolCallCard && widget.message.id == toolsOnly.id,
    );
    if (toolsOnlyCard.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        toolsOnlyCard,
        160,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
    }
    await Scrollable.ensureVisible(
      tester.element(toolsOnlyCard),
      alignment: 0.35,
    );
    await tester.pumpAndSettle();
    expect(toolsOnlyCard, findsOneWidget);
    expect(find.text('未收到正文'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏大字号下可直接预览和接入，返回保留会话 ID', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.reset);
    providers.upsertAgent(reader);
    await show(tester, textScale: 2);

    final field = find.byType(EditableText);
    await tester.tap(field);
    tester.view.viewInsets = const FakeViewPadding(bottom: 440);
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(field).focusNode.hasFocus, isTrue);
    await input(tester);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();

    Future<void> clickAndWait(String label, bool Function() complete) async {
      final action = find.widgetWithText(OxButton, label).hitTestable();
      expect(action, findsOneWidget);
      await tester.runAsync(() => tester.tap(action));
      for (var i = 0; i < 50 && !complete(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(complete(), isTrue, reason: label);
      await tester.pumpAndSettle();
    }

    bool reviewed() => find.text('可接收 3 轮').hitTestable().evaluate().isNotEmpty;
    await clickAndWait('预览会话', reviewed);
    final accept = find.widgetWithText(OxButton, '接入并打开').hitTestable();
    expect(accept, findsOneWidget);
    final footerTop = tester.getTopLeft(accept).dy;
    await tap(tester, '连接详情');
    expect(find.textContaining(bridge), findsOneWidget);
    expect(accept, findsOneWidget);
    expect(tester.getTopLeft(accept).dy, moreOrLessEquals(footerTop));

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(field).controller.text, bridge);
    expect(opened, isEmpty);
    await clickAndWait('预览会话', reviewed);
    await clickAndWait('接入并打开', () => opened.isNotEmpty);
    expect(opened, [chat.activeSessionId]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('预览保留现有草稿，接入后打开对应对话，再次接入可打开原对话', (tester) async {
    tester.view.physicalSize = const Size(360, 650);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    providers.upsertAgent(reader);
    final local = chat.activeSessionId;
    final before = chat.sessions.length;
    await show(tester);
    await input(tester);
    expect(requests, isEmpty);
    await networkAction(tester, '预览会话');
    expect(find.text('沿用电脑会话设置'), findsOneWidget);
    expect(find.textContaining('local-library'), findsOneWidget);
    expect(find.textContaining('/catalog'), findsOneWidget);
    expect(find.textContaining('电脑 CLI 的权限设置'), findsOneWidget);
    expect(find.text('可接收 3 轮'), findsOneWidget);
    expect(find.text('提问　查看附录的书名。'), findsOneWidget);
    expect(find.text('回复　书名是《城市地图》。'), findsOneWidget);
    expect(find.textContaining('中间轮'), findsNothing);
    expect(
      find.textContaining('[书名](https://example.test/books)'),
      findsOneWidget,
    );
    expect(find.text('回复　${'书' * 80}…'), findsOneWidget);
    expect(find.textContaining('另有 1 轮'), findsOneWidget);
    expect(find.textContaining('自动接收后续记录'), findsOneWidget);
    expect(chat.sessions.length, before);
    expect(chat.activeSessionId, local);
    expect(chat.currentDraft, '本机未发送的书目。');
    expect(opened, isEmpty);

    await networkAction(tester, '接入并打开');
    expect(opened, hasLength(1));
    final received = opened.single;
    expect(chat.activeSessionId, received);
    expect(chat.activeSession.agentId, reader.id);
    expect(
      chat.messagesOf(received).map((m) => m.text),
      contains('书名是《城市地图》。'),
    );
    expect(
      chat.messagesOf(received).map((m) => m.text),
      isNot(contains('已停止的问题')),
    );
    chat.switchSession(local);
    expect(chat.currentDraft, '本机未发送的书目。');
    await tap(tester, '从电脑终端接入');
    await input(tester);
    await networkAction(tester, '预览会话');
    expect(find.text('打开原对话'), findsOneWidget);
    expect(chat.activeSessionId, local);
    await tap(tester, '打开原对话');
    expect(opened, [received, received]);
    expect(chat.sessions.length, before + 1);
    expect(requests, isNotEmpty);
    expect(
      requests.every((r) => r.startsWith('GET /library/v1/sessions/$bridge')),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('排除本机容器，输入无效和主机会话不可用时留在原会话', (tester) async {
    providers.upsertAgent(
      const OxAgentSummary(
        id: 'device',
        name: '手机容器',
        harness: 'pi',
        harnessEndpoint: oxContainerHarnessEndpoint,
      ),
    );
    final local = chat.activeSessionId;
    await show(tester);
    expect(find.textContaining('先在 Agent'), findsOneWidget);
    expect(find.text('手机容器'), findsNothing);
    providers.upsertAgent(reader);
    await tester.pumpAndSettle();
    await tap(tester, reader.name);
    await tester.enterText(find.byType(EditableText), 'invalid');
    await tap(tester, '预览会话');
    expect(find.textContaining('16 位小写'), findsOneWidget);
    expect(requests, isEmpty);
    available = false;
    await tester.enterText(find.byType(EditableText), bridge);
    await tester.pump();
    await networkAction(tester, '预览会话');
    expect(find.text('接入并打开'), findsNothing);
    expect(requests, hasLength(1));
    expect(chat.activeSessionId, local);
    expect(opened, isEmpty);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(chat.currentDraft, '本机未发送的书目。');
  });

  testWidgets('没有可接收正文时可刷新，只有一轮时只预览一次', (tester) async {
    providers.upsertAgent(reader);
    completeTurns = 0;
    await show(tester);
    await input(tester);
    await networkAction(tester, '预览会话');
    expect(find.text('可接收 0 轮'), findsOneWidget);
    expect(find.text('接入并打开'), findsNothing);
    completeTurns = 1;
    await networkAction(tester, '刷新预览');
    expect(find.text('可接收 1 轮'), findsOneWidget);
    expect(find.text('提问　查看附录的书名。'), findsOneWidget);
    expect(find.text('回复　书名是《城市地图》。'), findsOneWidget);
    expect(opened, isEmpty);
    expect(chat.currentDraft, '本机未发送的书目。');
  });

  testWidgets('配对预览失败回执可核对工具结果，接入后只保留完整问答', (tester) async {
    failedTurn = true;
    final device = reader.copyWith(harnessToken: 'oxdt_${''.padRight(43, 'A')}');
    providers.upsertAgent(device);
    expect(providers.resolveHarnessConfig(device).pairedDeviceToken, isNotNull);
    await show(tester);
    await input(tester);
    await networkAction(tester, '预览会话');
    expect(find.textContaining('未取得完整回复'), findsOneWidget);
    expect(find.text('第 4 轮失败'), findsNothing);

    includeFailedActivity = true;
    await tap(tester, '修改输入');
    await networkAction(tester, '预览会话');
    expect(find.text('可接收 3 轮'), findsOneWidget);
    expect(find.text('第 4 轮失败'), findsOneWidget);
    expect(find.text('FixtureRead · 已完成'), findsOneWidget);
    expect(find.text('FixtureCheck · 失败'), findsOneWidget);
    expect(find.textContaining('PendingStep'), findsNothing);
    expect(find.textContaining('私有工具内容'), findsNothing);

    await networkAction(tester, '接入并打开');
    final messages = chat.messagesOf(opened.single);
    expect(messages, hasLength(6));
    expect(messages.map((message) => message.text), isNot(contains('失败轮问题')));
    expect(messages.expand((message) => message.terminalActivity), isEmpty);
  });

  testWidgets('连接变更取消在途预览，迟到的旧结果不会给另一连接提供接入', (tester) async {
    providers.upsertAgent(reader);
    await show(tester);
    await input(tester);
    final button = tester.widget<OxButton>(
      find.widgetWithText(OxButton, '预览会话'),
    );
    final action = button.onPressed! as Future<void> Function();
    await tester.runAsync(() async {
      waitForPage = Completer<void>();
      pageReached = Completer<void>();
      final pending = action();
      await pageReached!.future.timeout(const Duration(seconds: 3));
      providers.upsertAgent(
        reader.copyWith(harnessEndpoint: '${reader.harnessEndpoint}/other'),
      );
      waitForPage!.complete();
      await pending;
    });
    await tester.pumpAndSettle();
    expect(find.textContaining('请重新选择远端 Agent'), findsOneWidget);
    expect(find.text('接入并打开'), findsNothing);
    expect(opened, isEmpty);
    expect(chat.currentDraft, '本机未发送的书目。');
  });
}
