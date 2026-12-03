import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/attachments/ox_music_invitation.dart';
import 'package:orionekox/core/services/harness/harness.dart'
    show oxContainerHarnessEndpoint;
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/providers/ox_provider_model_info.dart';
import 'package:orionekox/core/services/terminal_features/ox_terminal_history_store.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/incoming_share_sheet.dart';
import 'package:orionekox/features/terminal/terminal_history_page.dart';
import 'package:orionekox/main.dart';

const _screenApi = OxProviderConfig(
  id: 'screen-api',
  name: '图片能力夹具',
  endpoint: 'http://127.0.0.1:9/v1',
  models: ['plain-alias', 'gpt-6-text-route', 'unconfirmed', 'catalog-alias'],
  selectedModel: 'plain-alias',
  modelCapabilities: {
    'plain-alias': OxModelCapabilities(supportsVision: true),
    'gpt-6-text-route': OxModelCapabilities(supportsVision: false),
  },
  modelCatalog: {
    'catalog-alias': OxProviderModelInfo(vision: true),
    'gpt-6-text-route': OxProviderModelInfo(vision: true),
  },
);

const _roomLink =
    'https://st.music.163.com/listen-together/share/index.html?'
    'roomId=sample_room-1&inviterId=42&songId=12';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late OxPersistenceService storage;
  late OxAppProviders providers;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('ox-shared-draft-');
    storage = OxPersistenceService(filePath: '${directory.path}/state.json');
    storage.saveSync({
      'onboardingCompleted': true,
      'activeChatSessionId': 'field',
      'agentId': 'map',
      'agents': [
        for (final id in ['map', 'notebook'])
          OxAgentSummary(id: id, name: id).toJson(),
      ],
      'chatSessions': [
        for (final (id, title, agent) in [
          ('field', '山野笔记', 'map'),
          ('desk', '书桌笔记', 'notebook'),
        ])
          OxChatSessionMeta(
            id: id,
            title: title,
            agentId: agent,
            updatedAt: '',
          ).toJson(),
      ],
      'chatMessages': {
        'field': [
          OxChatMessage(id: 'old', isUser: true, text: '已保存的山野笔记').toJson(),
        ],
        'desk': [],
      },
      'chatDrafts': {'field': '山野旧稿', 'desk': '书桌旧稿'},
    });
    providers = OxAppProviders(persistence: storage)..restoreFromDisk();
  });
  tearDown(() {
    providers.dispose();
    directory.deleteSync(recursive: true);
  });

  testWidgets('分享选择器可按名称或 Agent 查找，清除和重开后保留列表位置', (tester) async {
    final runtime = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
    addTearDown(runtime.dispose);
    for (var i = 0; i < 48; i++) {
      runtime.createSession('旅行笔记 $i', agentId: 'map', select: false);
    }
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 740);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: OxIncomingShareSheet(
              share: OxIncomingShare({'id': 'harbor-note', 'text': '码头见'}),
              runtime: runtime,
              editorDraft: runtime.savedDraftOf,
            ),
          ),
        ),
      ),
    );
    Finder row(String name) => find.byWidgetPredicate(
      (widget) => widget is OxListTile && widget.title == name,
    );
    Future<void> open(String current) async {
      await tester.tap(row(current).last);
      await tester.pumpAndSettle();
      expect(find.text('选择目标会话'), findsOneWidget);
    }

    final input = find.descendant(
      of: find.byType(OxTextField),
      matching: find.byType(EditableText),
    );
    ScrollPosition list() => tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(ListView).last,
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;
    await open('山野笔记');
    expect(input, findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.drag(find.byType(ListView).last, const Offset(0, -380));
    await tester.pumpAndSettle();
    final offset = list().pixels;
    expect(offset, greaterThan(250));
    await tester.enterText(input, '旅行笔记 42');
    await tester.pumpAndSettle();
    expect(row('旅行笔记 42'), findsOneWidget);
    await tester.enterText(input, '没有的行程');
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的会话'), findsOneWidget);
    await tester.enterText(input, '');
    await tester.pumpAndSettle();
    expect(list().pixels, closeTo(offset, 1));
    await tester.enterText(input, 'NOTEBOOK');
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();
    final result = row('书桌笔记');
    expect(result, findsOneWidget);
    await tester.ensureVisible(result);
    await tester.tap(result);
    tester.view.viewInsets = const FakeViewPadding();
    await tester.pumpAndSettle();
    expect(row('书桌笔记'), findsOneWidget);
    await open('书桌笔记');
    expect(list().pixels, closeTo(offset, 1));
    await tester.enterText(input, '山野');
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(row('书桌笔记'), findsOneWidget);
    expect(runtime.savedDraftOf('desk'), '书桌旧稿');
    expect(runtime.hasAcceptedShare('harbor-note'), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('横屏大字与键盘同屏时可点到筛选后的分享目标', (tester) async {
    final runtime = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
    addTearDown(runtime.dispose);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(700, 360);
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: OxIncomingShareSheet(
              share: OxIncomingShare({'id': 'harbor-entry', 'text': '到港'}),
              runtime: runtime,
              editorDraft: runtime.savedDraftOf,
            ),
          ),
        ),
      ),
    );
    Finder row(String title) => find.byWidgetPredicate(
      (widget) => widget is OxListTile && widget.title == title,
    );
    await tester.ensureVisible(row('山野笔记'));
    await tester.tap(row('山野笔记'));
    await tester.pumpAndSettle();
    final edit = find.descendant(
      of: find.byType(OxTextField),
      matching: find.byType(EditableText),
    );
    await tester.enterText(edit, '书桌');
    tester.view.viewInsets = const FakeViewPadding(bottom: 188);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.widget<EditableText>(edit).focusNode.hasFocus, isTrue);
    final desk = row('书桌笔记');
    await tester.ensureVisible(desk);
    await tester.pumpAndSettle();
    expect(desk.hitTestable(), findsOneWidget);
    await tester.tap(desk.hitTestable());
    tester.view.viewInsets = const FakeViewPadding();
    await tester.pumpAndSettle();
    expect(find.text('选择目标会话'), findsNothing);
    expect(row('书桌笔记'), findsOneWidget);
    expect(runtime.savedDraftOf('desk'), '书桌旧稿');
  });

  test('旧会话归属、超长草稿及重复交付保护', () {
    var runtime = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
    final desk = runtime.sessions.last;
    String? append(String id, String agent, String text) => runtime
        .appendSystemShare(id: id, session: desk, agent: agent, text: text);
    expect(append('delivery', 'map', '链接'), isNotNull);
    expect(
      append(
        'delivery',
        'notebook',
        '文' * OxChatRuntimeController.maxDraftChars,
      ),
      isNotNull,
    );
    expect(runtime.savedDraftOf('desk'), '书桌旧稿');
    expect(runtime.hasAcceptedShare('delivery'), isFalse);
    expect(append('delivery', 'notebook', '链接'), isNull);
    expect(runtime.activeSessionId, 'field');
    expect(runtime.currentDraft, '山野旧稿');
    expect(runtime.messagesOf('desk'), isEmpty);
    runtime.dispose();
    runtime = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
    expect(runtime.hasAcceptedShare('delivery'), isTrue);
    expect(
      runtime.appendSystemShare(
        id: 'delivery',
        session: runtime.sessions.last,
        agent: 'notebook',
        text: '链接',
      ),
      isNull,
    );
    expect(runtime.savedDraftOf('desk'), '书桌旧稿\n\n链接');
    runtime.dispose();
  });

  test('图片分享目标沿用发送的 API 服务商、模型配置、目录、推断与旧开关', () {
    final runtime = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
    addTearDown(runtime.dispose);
    providers.upsertProvider(_screenApi);
    const legacy = OxProviderConfig(
      id: 'legacy',
      name: '旧版配置',
      endpoint: 'http://127.0.0.1:9/v1',
      models: ['gpt-6-legacy'],
      selectedModel: 'gpt-6-legacy',
      supportsVision: false,
    );
    providers.upsertProvider(legacy);
    final desk = runtime.sessions.singleWhere((session) => session.id == 'desk');
    const api = OxAgentSummary(
      id: 'notebook',
      name: '笔记 Agent',
      providerId: 'screen-api',
      model: 'plain-alias',
    );
    providers.upsertAgent(api);
    bool? support() => runtime.configuredShareImageSupport(desk);

    expect(providers.activeProvider?.id, 'legacy');
    expect(support(), isTrue);
    desk.modelOverride = ' gpt-6-text-route ';
    expect(support(), isFalse);
    desk.modelOverride = 'catalog-alias';
    expect(support(), isTrue);
    desk.modelOverride = 'unconfirmed';
    expect(support(), isFalse);
    desk.modelOverride = 'suggestive-vision-vl';
    expect(support(), isTrue);
    desk.modelOverride = '';
    providers.upsertAgent(api.copyWith(providerId: 'legacy', model: ''));
    expect(support(), isFalse);
    desk.modelOverride = 'another-gpt-6-model';
    expect(support(), isTrue);
    desk.modelOverride = 'gpt-6-text-route';
    for (final endpoint in [
      oxContainerHarnessEndpoint,
      'https://bridge.example.test',
    ]) {
      providers.upsertAgent(
        api.copyWith(harness: 'claude', harnessEndpoint: endpoint),
      );
      expect(support(), isNull);
    }
    providers.upsertAgent(api);
    runtime.deleteSession(desk.id);
    expect(support(), isNull);
  });

  test('桌面批量打开同名文件只按路径合并，原草稿、文件和重复交付保持一致', () async {
    final west = Directory('${directory.path}/西')..createSync();
    final east = Directory('${directory.path}/东')..createSync();
    final first = File('${west.path}/编目 A.md')..writeAsStringSync('甲' * 30000);
    final second = File('${east.path}/编目 A.md')..writeAsStringSync('乙');
    final alias = Link('${west.path}/alias.md')..createSync(first.path);
    final share = await OxIncomingShare.load({
      'id': 'selection', 'paths': [first.path, alias.path, second.path, first.path],
    });
    expect(share.error, isNull);
    expect(share.hasReadableFiles, isTrue);
    expect(share.attachments.map((a) => a.path), [first.path, second.path]);
    expect(share.attachments.map((a) => a.name), ['编目 A.md', '编目 A.md']);
    expect(share.attachments.first.sha256, hasLength(64));
    final runtime = OxChatRuntimeController(appProviders: providers, seedInitialDemo: false);
    addTearDown(runtime.dispose);
    final desk = runtime.sessions.last;
    String? accept(String id, String owner) => runtime.appendSystemShare(
      id: id, session: desk, agent: owner, text: '', attachments: share.attachments,
    );
    expect(accept('selection', 'map'), isNotNull);
    expect(runtime.draftAttachmentCount(desk.id), 0);
    expect(accept('selection', 'notebook'), isNull);
    expect(accept('selection', 'notebook'), isNull);
    expect(accept('selected-again', 'notebook'), isNull);
    expect(runtime.draftAttachmentCount(desk.id), 2);
    expect(runtime.currentDraft, '山野旧稿');
    expect(runtime.savedDraftOf(desk.id), '书桌旧稿');
    expect(runtime.messagesOf(desk.id), isEmpty);
    second.writeAsStringSync('丙');
    expect(share.hasReadableFiles, isFalse);
    expect(first.lengthSync(), 90000);
  });

  test('缺失、二进制、目录和过大的文件在确认前显示错误，整批保留原件', () async {
    final good = File('${directory.path}/plain')..writeAsStringSync('随笔');
    final binary = File('${directory.path}/image.bin')..writeAsBytesSync([0xff, 0, 2]);
    final huge = File('${directory.path}/big.txt');
    final handle = huge.openSync(mode: FileMode.write);
    handle.truncateSync(16 * 1024 * 1024 + 1);
    handle.closeSync();
    for (final path in ['${directory.path}/gone', binary.path, directory.path, huge.path]) {
      final share = await OxIncomingShare.load({'id': 'invalid', 'paths': [good.path, path]});
      expect(share.error, isNotEmpty);
      expect(share.attachments, isEmpty);
      expect(good.readAsStringSync(), '随笔');
    }
  });

  test('终端画面加入目标草稿后保留系统分享回执', () {
    final runtime = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
    addTearDown(runtime.dispose);
    final field = runtime.sessions.firstWhere((s) => s.id == 'field');
    final desk = runtime.sessions.firstWhere((s) => s.id == 'desk');
    String? deliver(String text) => runtime.appendSystemShare(
      id: 'incoming-note',
      session: field,
      agent: 'map',
      text: text,
    );
    expect(deliver('山径'), isNull);
    const screen = '  终端笔记\n    保留缩进';
    expect(
      runtime.appendLocalText(session: desk, agent: 'map', text: screen),
      isNotNull,
    );
    expect(
      runtime.appendLocalText(session: desk, agent: 'notebook', text: screen),
      isNull,
    );
    expect(deliver('重复交付'), isNull);
    expect(storage.loadSync()['chatAcceptedShare'], 'incoming-note');
    expect(runtime.savedDraftOf('field'), '山野旧稿\n\n山径');
    expect(runtime.savedDraftOf('desk'), '书桌旧稿\n\n$screen');
    expect(runtime.messagesOf('desk'), isEmpty);
  });

  testWidgets('从终端设置打开历史，选择会话后在输入框继续编辑', (tester) async {
    const screen = '  青岚目录\n    notes.txt';
    await providers.saveTerminalScreen(
      sessionId: 'west',
      title: '西廊终端',
      text: screen,
    );
    final router = OxRouter();
    await tester.pumpWidget(
      OxApp(persistence: storage, providers: providers, router: router),
    );
    await tester.pumpAndSettle();
    router.pushSubRoute(OxSubRouteId.terminalSettings);
    await tester.pumpAndSettle();
    final history = find.text('终端历史').last;
    await tester.ensureVisible(history);
    await tester.tap(history);
    await tester.pumpAndSettle();
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.terminalHistory);
    Future<void> pickScreen() async {
      await tester.tap(find.text('西廊终端').last);
      await tester.pumpAndSettle();
      final share = find.text('加入聊天草稿');
      await tester.ensureVisible(share);
      await tester.tap(share);
      await tester.pumpAndSettle();
      expect(find.text('选择目标会话'), findsOneWidget);
    }

    await pickScreen();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(storage.loadSync()['chatDrafts']['desk'], '书桌旧稿');
    await pickScreen();
    await tester.tap(find.text('书桌笔记').last);
    await tester.pumpAndSettle();
    expect(find.text('书桌旧稿\n\n$screen'), findsOneWidget);
    expect(providers.currentAgentId, 'notebook');
    final runtime = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    expect(runtime.activeSessionId, 'desk');
    expect(runtime.savedDraftOf('field'), '山野旧稿');
    expect(storage.loadSync()['chatMessages']['desk'], isEmpty);
    router.pushSubRoute(OxSubRouteId.terminalHistory);
    await tester.pumpAndSettle();
    await tester.tap(find.text('西廊终端').last);
    await tester.pumpAndSettle();
    tester
        .widget<SelectableText>(
          find.byWidgetPredicate(
            (w) => w is SelectableText && w.data == screen,
          ),
        )
        .onSelectionChanged!(
      TextSelection(
        baseOffset: screen.indexOf('notes'),
        extentOffset: screen.length,
      ),
      SelectionChangedCause.longPress,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('将选区加入草稿'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('山野笔记').last);
    await tester.pumpAndSettle();
    expect(find.text('山野旧稿\n\nnotes.txt'), findsOneWidget);
    expect(runtime.savedDraftOf('desk'), '书桌旧稿\n\n$screen');
    await tester.pumpWidget(const SizedBox());
    router.dispose();
  });

  testWidgets('终端设置的历史搜索保留列表位置，可在原文逐处定位和选择输出加入草稿', (tester) async {
    final output = '${'日志行\n' * 530}交付信号 first\n${'后续行\n' * 450}交付信号 witness';
    providers.terminalHistory.add(
      OxTerminalHistoryEntry(
        id: 'archive',
        command: 'task report',
        output: output,
        exitCode: -1,
        at: '周四',
      ),
    );
    for (var i = 0; i < 17; i++) {
      providers.terminalHistory.add(
        OxTerminalHistoryEntry(
          id: 's$i',
          screenTitle: '交付信号 $i',
          command: '',
          output: '其他画面 $i',
          exitCode: -1,
          at: '周五',
        ),
      );
    }
    final router = OxRouter();
    addTearDown(router.dispose);
    await tester.pumpWidget(
      OxApp(persistence: storage, providers: providers, router: router),
    );
    await tester.pumpAndSettle();
    router.pushSubRoute(OxSubRouteId.terminalSettings);
    await tester.pumpAndSettle();
    Future<void> tap(Finder item) async {
      await tester.ensureVisible(item);
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    await tap(find.text('终端历史').last);
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.terminalHistory);
    await tester.enterText(find.byType(EditableText).last, '交付信号');
    await tester.pumpAndSettle();
    expect(find.text('task report'), findsNothing);
    await tester.dragUntilVisible(
      find.text('显示更多'),
      find.descendant(
        of: find.byType(TerminalHistoryPage),
        matching: find.byWidgetPredicate(
          (widget) => widget is Scrollable && widget.axisDirection == AxisDirection.down,
        ),
      ),
      const Offset(0, -360),
    );
    await tap(find.text('显示更多'));
    final row = find.text('task report', findRichText: true);
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    final scroll = Scrollable.of(tester.element(row));
    final offset = scroll.position.pixels;
    expect(offset, greaterThan(0));
    expect(find.textContaining('交付信号 first', findRichText: true), findsWidgets);
    await tap(row);
    expect(find.text('1 / 2'), findsOneWidget);
    Finder body() => find
        .descendant(
          of: find.byType(SelectionArea).last,
          matching: find.byType(RichText),
        )
        .first;
    String shown() => tester.widget<RichText>(body()).text.toPlainText();
    expect(shown(), startsWith('交付信号 first'));
    await tap(find.byTooltip('下一处匹配'));
    expect(shown(), startsWith('交付信号 witness'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(scroll.position.pixels, closeTo(offset, 1));
    expect(find.text('交付信号 0', findRichText: true), findsOneWidget);
    await tap(row);
    await tap(find.byTooltip('下一处匹配'));
    Future<void> selectWord() async {
      final paragraph = tester.renderObject<RenderParagraph>(body());
      final index = shown().indexOf('witness');
      final box = paragraph
          .getBoxesForSelection(
            TextSelection(baseOffset: index, extentOffset: index + 1),
          )
          .first;
      await tester.longPressAt(paragraph.localToGlobal(box.toRect().center));
      await tester.pumpAndSettle();
      expect(find.text('复制选区'), findsOneWidget);
    }

    final clipboard = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard.add(call.arguments['text'] as String);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await selectWord();
    await tap(find.text('复制选区'));
    expect(clipboard, ['witness']);
    await tap(row);
    await tap(find.byTooltip('下一处匹配'));
    await selectWord();
    await tap(find.text('将选区加入草稿'));
    await tap(find.text('书桌笔记').last);
    expect(find.text('书桌旧稿\n\nwitness'), findsOneWidget);
    expect(storage.loadSync()['chatMessages']['desk'], isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('旧终端文件传输入口打开终端设置', (tester) async {
    final router = OxRouter();
    addTearDown(router.dispose);
    await tester.pumpWidget(
      OxApp(persistence: storage, providers: providers, router: router),
    );
    await tester.pumpAndSettle();
    router.openDeepLink('ox://settings/file_transfer');
    await tester.pumpAndSettle();
    expect(find.text('终端设置'), findsOneWidget);
    expect(find.text('加入聊天附件'), findsNothing);
    expect(storage.loadSync()['chatDrafts']['desk'], '书桌旧稿');
    await tester.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  test('暂缓落盘时保留原草稿、附件和可重试的交付', () {
    final deferred = _DeferredPersistence(storage.filePath);
    final runtime = OxChatRuntimeController(
      appProviders: providers,
      persistence: deferred,
      seedInitialDemo: false,
    );
    final file = OxChatAttachment.local(
      id: 'local-file',
      name: 'note.txt',
      path: '/sample/note.txt',
      bytes: 3,
    );
    String? append() => runtime.appendSystemShare(
      id: 'note-delivery',
      session: runtime.activeSession,
      agent: runtime.activeSession.agentId,
      text: '附注',
      attachment: file,
    );
    deferred.delayNext = true;
    expect(append(), contains('草稿未保存'));
    expect(runtime.currentDraft, '山野旧稿');
    expect(runtime.pendingAttachments, isEmpty);
    expect(runtime.hasAcceptedShare('note-delivery'), isFalse);
    expect(deferred.loadSync()['chatDrafts']['field'], '山野旧稿');
    expect(append(), isNull);
    expect(runtime.pendingAttachments.single.id, file.id);
    expect(deferred.loadSync()['chatDrafts']['field'], '山野旧稿\n\n附注');
    runtime.dispose();
  });

  testWidgets('来源文件失效后明确选择文字，取消、编辑和目标各自保留', (tester) async {
    const channel = MethodChannel('orionekox/incoming_share');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final file = File('${directory.path}/note.txt')..writeAsStringSync('notes');
    final queue = <Map<String, Object?>>[];
    final outcomes = <Object?>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'next') return queue.firstOrNull;
      if (call.method == 'finish') {
        expect((call.arguments as Map)['id'], queue.removeAt(0)['id']);
        outcomes.add(call.arguments['keepFile']);
        return true;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    Future<void> share(Map<String, Object?> item) async {
      queue.add(item);
      await messenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('available'),
        ),
        (_) {},
      );
      await tester.pumpAndSettle();
    }

    final router = OxRouter();
    await tester.pumpWidget(
      OxApp(persistence: storage, providers: providers, router: router),
    );
    await tester.pumpAndSettle();
    final runtime = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    await tester.enterText(find.byType(EditableText).last, '现场未发草稿');
    await tester.tap(find.bySemanticsLabel(RegExp('会话标题：山野笔记')));
    await tester.pumpAndSettle();
    expect(find.text('重命名对话'), findsOneWidget);
    await share({'id': 'cancel', 'text': '撤销这段文字'});
    expect(find.text('接收系统分享'), findsNothing);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('接收系统分享'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(runtime.currentDraft, '现场未发草稿');
    expect(outcomes, [false]);

    await share({
      'id': 'document',
      'text': '来源段落',
      'name': 'note.txt',
      'path': file.path,
      'bytes': file.lengthSync(),
    });
    expect(find.text('note.txt'), findsOneWidget);
    await tester.tap(find.text('山野笔记').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('书桌笔记').last);
    await tester.pumpAndSettle();
    expect(find.text('书桌旧稿'), findsOneWidget);
    file.deleteSync();
    await tester.tap(find.text('追加到草稿'));
    await tester.pumpAndSettle();
    expect(find.text('仅加入文字'), findsOneWidget);
    expect(runtime.activeSessionId, 'field');
    await tester.tap(find.text('仅加入文字'));
    await tester.pumpAndSettle();
    expect(find.text('书桌旧稿\n\n来源段落'), findsOneWidget);
    expect(providers.currentAgentId, 'notebook');
    expect(runtime.savedDraftOf('field'), '现场未发草稿');
    expect(runtime.pendingAttachments, isEmpty);
    expect(runtime.messagesOf('desk'), isEmpty);
    expect(outcomes, [false, false]);
    await tester.pumpWidget(const SizedBox());
    router.dispose();
  });

  testWidgets('两次相同系统分享分别选择会话并冷读，同一交付重放只确认一次', (tester) async {
    final inbox = _ScreenshotInbox()..attach();
    const body = '同样的分享文字';
    final source = File('${directory.path}/材料.txt')..writeAsStringSync('附件正文');
    File copyFor(String id) {
      final destination = Directory('${directory.path}/$id')..createSync();
      return source.copySync('${destination.path}/材料.txt');
    }

    final first = copyFor('first'), second = copyFor('second');
    Map<String, Object?> share(String id, File file) => {
      'id': id,
      'text': body,
      'name': file.uri.pathSegments.last,
      'path': file.path,
      'mime': 'text/plain',
      'bytes': file.lengthSync(),
      'sha256': sha256.convert(file.readAsBytesSync()).toString(),
    };

    final runtime = await _launchShareApp(tester, storage, providers);
    await tester.enterText(find.byType(EditableText).last, '山野当前未发草稿');
    await inbox.enqueue(tester, share('delivery-first', first));
    expect(_shareControl(body), findsOneWidget);
    expect(_shareControl('山野笔记'), findsOneWidget);
    await inbox.enqueue(tester, share('delivery-second', second));
    expect(find.byType(OxIncomingShareSheet), findsOneWidget);
    expect(inbox.finished, isEmpty);
    await _tapShareControl(tester, '追加到草稿');
    expect(runtime.currentDraft, '山野当前未发草稿\n\n$body');
    expect(runtime.pendingAttachments.single.path, first.path);
    expect(_shareControl(body), findsOneWidget);
    await _tapShareControl(tester, '山野笔记');
    await tester.tap(find.widgetWithText(OxListTile, '书桌笔记').last);
    await tester.pumpAndSettle();
    expect(_shareControl('书桌旧稿'), findsOneWidget);
    await _tapShareControl(tester, '追加到草稿');
    expect(runtime.activeSessionId, 'desk');
    expect(runtime.currentDraft, '书桌旧稿\n\n$body');
    expect(runtime.pendingAttachments.single.path, second.path);
    expect(inbox.finished, [
      ('delivery-first', true),
      ('delivery-second', true),
    ]);

    await inbox.enqueue(tester, share('delivery-second', second));
    expect(find.byType(OxIncomingShareSheet), findsNothing);
    expect(inbox.finished.last, ('delivery-second', true));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    final restoredProviders = OxAppProviders(persistence: storage)
      ..restoreFromDisk();
    final restored = OxChatRuntimeController(
      appProviders: restoredProviders,
      seedInitialDemo: false,
    );
    addTearDown(() {
      restored.dispose();
      restoredProviders.dispose();
    });
    for (final (id, draft, attachment) in [
      ('field', '山野当前未发草稿', first),
      ('desk', '书桌旧稿', second),
    ]) {
      restored.switchSession(id);
      expect(restored.currentDraft, '$draft\n\n$body');
      expect(restored.pendingAttachments.single.path, attachment.path);
      expect(attachment.readAsStringSync(), '附件正文');
    }
    expect(source.readAsStringSync(), '附件正文');
    expect(restored.messagesOf('field').single.id, 'old');
    expect(restored.messagesOf('desk'), isEmpty);
  });

  testWidgets('系统批量图片和文档按顺序加入指定会话，整批确认和失效处理保留草稿', (tester) async {
    const channel = MethodChannel('orionekox/incoming_share');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final queue = <Map<String, Object?>>[];
    final results = <(String, bool)>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'next':
          return queue.firstOrNull;
        case 'finish':
          final args = call.arguments as Map;
          expect(args['id'], queue.removeAt(0)['id']);
          results.add((args['id'] as String, args['keepFile'] as bool));
          return true;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==',
    );
    final first = File('${directory.path}/截图一.png')..writeAsBytesSync(png);
    final second = File('${directory.path}/截图二.png')..writeAsBytesSync(png);
    final document = File('${directory.path}/说明.pdf')
      ..writeAsStringSync('%PDF-1.7 sample');
    final expiring = File('${directory.path}/临时.pdf')
      ..writeAsStringSync('temporary copy');
    Map<String, Object?> batch(String id, List<File> files) => {
      'id': id,
      'batch': true,
      'text': '截图与说明',
      'files': [
        for (final file in files)
          {
            'path': file.path,
            'name': file.uri.pathSegments.last,
            'bytes': file.lengthSync(),
            'mime': file.path.endsWith('.png') ? 'image/png' : 'application/pdf',
          },
      ],
    };
    Future<void> deliver(List<Map<String, Object?>> shares) async {
      queue.addAll(shares);
      await messenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('available'),
        ),
        (_) {},
      );
      await tester.pumpAndSettle();
    }

    final router = OxRouter();
    addTearDown(router.dispose);
    await tester.pumpWidget(
      OxApp(persistence: storage, providers: providers, router: router),
    );
    await tester.pumpAndSettle();
    final runtime = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    final files = [first, second, document];
    await deliver([
      {'id': 'old', 'text': '旧版队首'},
      batch('incoming-batch', files),
    ]);
    expect(find.text('旧版队首'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    final names = files.map((file) => file.uri.pathSegments.last).toList();
    final rows = names.map((name) => tester.getTopLeft(find.text(name)).dy);
    expect(rows.toList(), rows.toList()..sort());
    expect(runtime.savedDraftOf('desk'), '书桌旧稿');
    await tester.tap(find.text('山野笔记').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('书桌笔记').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('追加到草稿'));
    await tester.tap(find.text('追加到草稿'));
    await tester.pumpAndSettle();
    expect(runtime.activeSessionId, 'desk');
    expect(runtime.savedDraftOf('desk'), '书桌旧稿\n\n截图与说明');
    expect(runtime.savedDraftOf('field'), '山野旧稿');
    expect(runtime.pendingAttachments.map((file) => file.name), names);
    expect(runtime.messagesOf('desk'), isEmpty);
    expect(results, [('old', false), ('incoming-batch', true)]);

    await deliver([batch('expiring-batch', [first, expiring])]);
    expiring.deleteSync();
    await tester.ensureVisible(find.text('追加到草稿'));
    await tester.tap(find.text('追加到草稿'));
    await tester.pumpAndSettle();
    expect(find.text('文件已更改或无法读取，请重新分享。'), findsOneWidget);
    expect(find.text('仅加入文字'), findsNothing);
    expect(runtime.savedDraftOf('desk'), '书桌旧稿\n\n截图与说明');
    expect(runtime.pendingAttachments.map((file) => file.name), names);
    await tester.ensureVisible(find.text('取消'));
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(results.last, ('expiring-batch', false));
    expect(files.every((file) => file.existsSync()), isTrue);

    final recovered = File('${directory.path}/提纲.pdf')..writeAsStringSync('%PDF-1.7');
    final selection = {
      ...batch('picked-before-restart', [recovered]),
      'source': 'recoveredAttachment',
      'text': '',
    };
    await deliver([selection]);
    expect(find.text('确认所选附件'), findsOneWidget);
    expect(runtime.pendingAttachments, hasLength(3));
    await tester.ensureVisible(find.text('追加到草稿'));
    await tester.tap(find.text('追加到草稿'));
    await tester.pumpAndSettle();
    await deliver([selection]);
    expect(find.text('确认所选附件'), findsNothing);
    expect(runtime.pendingAttachments.map((file) => file.name), [...names, '提纲.pdf']);
    expect(runtime.savedDraftOf('desk'), '书桌旧稿\n\n截图与说明');
    expect(runtime.messagesOf('desk'), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  test('识别网易云房间邀请并保留已经保存的旧卡片', () {
    final invite = OxMusicInvitation.fromShare('一起听这个歌单。\n$_roomLink');
    expect(invite?.room, (id: 'sample_room-1', inviter: '42'));
    final draft = OxMusicInvitation.encodeShare('先听这首。\n$_roomLink (@网易云音乐)')!;
    final saved = OxMusicInvitation.splitMessage(draft);
    expect(saved.text, '先听这首。');
    expect(saved.invitations.single.uri.toString(), _roomLink);
    for (final invalid in [
      'https://music.163.com/song?id=12',
      '$_roomLink&roomId=different',
      _roomLink.replaceFirst('st.music.163.com', 'st.music.163.com.example'),
      _roomLink.replaceFirst('inviterId=42', 'inviterId=0'),
      _roomLink.replaceFirst('st.music.163.com', 'someone@st.music.163.com'),
    ]) {
      expect(OxMusicInvitation.fromShare(invalid), isNull, reason: invalid);
    }
    final legacy = OxMusicInvitation.splitMessage(
      '网易云一起听\r\nhttps://y.music.163.com/m/s/example',
    );
    expect(legacy.invitations.single.room, isNull);
  });

  testWidgets('系统分享的一起听卡片可和草稿一起编辑、保存与移除', (tester) async {
    const channel = MethodChannel('orionekox/incoming_share');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    Map<String, Object?>? pending = {'id': 'music-share', 'text': _roomLink};
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'next') return pending;
      if (call.method == 'finish') {
        pending = null;
        return true;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final router = OxRouter();
    await tester.pumpWidget(
      OxApp(persistence: storage, providers: providers, router: router),
    );
    await tester.pumpAndSettle();
    expect(find.text('一起听歌'), findsOneWidget);
    expect(find.text(_roomLink), findsNothing);
    await tester.tap(find.text('追加到草稿'));
    await tester.pumpAndSettle();
    final runtime = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    expect(runtime.savedDraftOf('field'), contains(_roomLink));
    final input = find.byType(EditableText).last;
    expect(tester.widget<EditableText>(input).controller.text, '山野旧稿');
    expect(find.bySemanticsLabel('移除附件 一起听歌'), findsOneWidget);

    await tester.enterText(input, '和我听这首');
    await tester.pumpAndSettle();
    expect(runtime.currentDraft, startsWith('和我听这首\n\n'));
    expect(runtime.currentDraft, contains(_roomLink));
    await tester.tap(find.bySemanticsLabel('移除附件 一起听歌'));
    await tester.pumpAndSettle();
    expect(runtime.currentDraft, '和我听这首');
    expect(runtime.messages.where((message) => message.text.contains(_roomLink)), isEmpty);
    await tester.pumpWidget(const SizedBox());
    router.dispose();
  });

  testWidgets('问屏原位放大并回到已选会话，取消释放副本，确认仅加入草稿', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    providers.setSystemAssistantBinding((agent: 'notebook', session: 'desk'));
    final incoming = _ScreenshotInbox()..attach();
    final png = await _screenshotPng(tester);
    final runtime = await _launchShareApp(tester, storage, providers);
    final canceled = File('${directory.path}/cancel.png')
      ..writeAsBytesSync(png);
    final accepted = File('${directory.path}/accept.png')
      ..writeAsBytesSync(png);

    await incoming.deliver(tester, canceled, 'screen-cancel');
    final preview = await _waitForScreenshot(tester);
    expect(preview.height, 1024);
    expect(preview.width / preview.height, closeTo(1080 / 2400, 0.001));
    expect(tester.getSize(_screenshotPreview).height, lessThan(256));
    expect(find.text('问屏'), findsOneWidget);
    expect(_shareControl('书桌笔记'), findsOneWidget);
    expect(runtime.activeSessionId, 'field');
    expect(runtime.draftAttachmentCount('desk'), 0);
    await _tapShareControl(tester, '书桌笔记');
    await tester.tap(find.text('山野笔记').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(_screenshotPreview);
    final sourceRect = tester.getRect(_screenshotPreview);
    await tester.tap(_screenshotPreview);
    await tester.pump();
    final viewer = find.byType(InteractiveViewer);
    expect(tester.getRect(viewer), sourceRect);
    await tester.pumpAndSettle();
    final detail = find.descendant(of: viewer, matching: find.byType(RawImage));
    await _pumpUntil(
      tester,
      () => tester.widget<RawImage>(detail).image?.height == 1920,
    );
    final detailPixels = tester.widget<RawImage>(detail).image!;
    expect(detailPixels.height, 1920);
    expect(
      detailPixels.width / detailPixels.height,
      closeTo(1080 / 2400, 0.001),
    );
    final sizeBeforeZoom = tester.getRect(detail).size;
    final center = tester.getCenter(viewer);
    final left = await tester.startGesture(center - const Offset(32, 0));
    final right = await tester.startGesture(center + const Offset(32, 0));
    await left.moveBy(const Offset(-70, 0));
    await right.moveBy(const Offset(70, 0));
    await tester.pump();
    expect(
      tester.getRect(detail).height,
      greaterThan(sizeBeforeZoom.height * 1.2),
    );
    await left.up();
    await right.up();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(viewer, findsNothing);
    expect(tester.getRect(_screenshotPreview), sourceRect);
    expect(_shareControl('山野笔记'), findsOneWidget);
    expect(runtime.currentDraft, '山野旧稿');
    expect(runtime.draftAttachmentCount('field'), 0);
    expect(incoming.finished, isEmpty);
    expect(canceled.existsSync(), isTrue);
    await tester.tap(_screenshotPreview);
    await tester.pumpAndSettle();
    expect(viewer, findsOneWidget);
    final close = find.byWidgetPredicate(
      (widget) =>
          widget is Semantics &&
          widget.properties.button == true &&
          widget.properties.label == '关闭全屏预览',
    );
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(viewer, findsNothing);
    expect(_shareControl('山野笔记'), findsOneWidget);
    expect(incoming.finished, isEmpty);
    await _tapShareControl(tester, '取消');
    expect(canceled.existsSync(), isFalse);
    expect(runtime.savedDraftOf('desk'), '书桌旧稿');

    await incoming.deliver(tester, accepted, 'screen-accept');
    await _waitForScreenshot(tester);
    await _tapShareControl(tester, '追加到草稿');
    expect(runtime.activeSessionId, 'desk');
    expect(runtime.currentDraft, '书桌旧稿');
    expect(runtime.savedDraftOf('field'), '山野旧稿');
    expect(runtime.pendingAttachments.single.path, accepted.path);
    expect(
      runtime.pendingAttachments.single.sha256,
      sha256.convert(png).toString(),
    );
    expect(runtime.messagesOf('desk'), isEmpty);
    expect(storage.loadSync()['chatPendingAttachments']['desk'], hasLength(1));
    expect(incoming.finished, [
      ('screen-cancel', false),
      ('screen-accept', true),
    ]);
    expect(accepted.existsSync(), isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('无效的助手绑定和已删除的目标需要显式选择会话，损坏截图无法加入', (tester) async {
    providers.setSystemAssistantBinding((agent: 'map', session: 'desk'));
    final incoming = _ScreenshotInbox()..attach();
    final png = await _screenshotPng(tester);
    final runtime = await _launchShareApp(tester, storage, providers);
    final file = File('${directory.path}/screen.png')..writeAsBytesSync(png);
    await incoming.deliver(tester, file, 'screen-choose');
    await _waitForScreenshot(tester);

    Finder confirm() => find.widgetWithText(OxButton, '加入草稿');
    expect(tester.widget<OxButton>(confirm()).onPressed, isNull);
    expect(_shareControl('选择会话'), findsOneWidget);
    await _tapShareControl(tester, '选择会话');
    await tester.tap(find.text('书桌笔记').last);
    await tester.pumpAndSettle();
    expect(_shareControl('书桌笔记'), findsOneWidget);
    runtime.deleteSession('desk');
    await tester.pumpAndSettle();
    expect(_shareControl('选择会话'), findsOneWidget);
    expect(tester.widget<OxButton>(confirm()).onPressed, isNull);
    await _tapShareControl(tester, '选择会话');
    await tester.tap(find.text('山野笔记').last);
    await tester.pumpAndSettle();
    await _tapShareControl(tester, '追加到草稿');
    expect(runtime.draftAttachmentCount('field'), 1);
    expect(runtime.messagesOf('field').map((message) => message.id), ['old']);
    expect(incoming.finished, [('screen-choose', true)]);

    final corrupt = File('${directory.path}/bad.png')
      ..writeAsStringSync('corrupt');
    await incoming.deliver(tester, corrupt, 'screen-corrupt');
    final error = find.text('截图不可用，请重新问屏。');
    await _pumpUntil(tester, () => error.evaluate().isNotEmpty);
    expect(error, findsOneWidget);
    expect(confirm(), findsNothing);
    await _tapShareControl(tester, '取消');
    expect(corrupt.existsSync(), isFalse);
    expect(runtime.draftAttachmentCount('field'), 1);
    expect(incoming.finished.last, ('screen-corrupt', false));
    await tester.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('问屏在原会话选择层提示图片能力，换目标或继续留草稿均可', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    providers.upsertProvider(_screenApi);
    for (final (id, name) in [('map', '山野笔记'), ('notebook', '笔记 Agent')]) {
      providers.upsertAgent(
        OxAgentSummary(
          id: id,
          name: name,
          providerId: _screenApi.id,
          model: 'plain-alias',
        ),
      );
    }
    providers.setSystemAssistantBinding((agent: 'notebook', session: 'desk'));
    final saved = storage.loadSync();
    final sessions = saved['chatSessions'] as List;
    final desk = sessions.singleWhere((row) => row['id'] == 'desk') as Map;
    desk['modelOverride'] = 'gpt-6-text-route';
    storage.saveSync(saved);
    final incoming = _ScreenshotInbox()..attach();
    final png = await _screenshotPng(tester);
    final first = File('${directory.path}/reroute.png')..writeAsBytesSync(png);
    final second = File('${directory.path}/keep.png')..writeAsBytesSync(png);
    final runtime = await _launchShareApp(tester, storage, providers);

    OxListTile row(String name) =>
        tester.widget<OxListTile>(find.widgetWithText(OxListTile, name).last);
    await incoming.deliver(tester, first, 'screen-reroute');
    await _waitForScreenshot(tester);
    expect(row('书桌笔记').subtitle, '笔记 Agent · 当前模型不支持图片');
    expect(runtime.draftAttachmentCount('desk'), 0);
    await _tapShareControl(tester, '书桌笔记');
    expect(find.text('选择目标会话'), findsOneWidget);
    expect(row('书桌笔记').subtitle, '笔记 Agent · 不支持图片');
    expect(row('山野笔记').subtitle, '支持图片');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(row('书桌笔记').subtitle, '笔记 Agent · 当前模型不支持图片');
    await _tapShareControl(tester, '书桌笔记');
    await tester.tap(find.widgetWithText(OxListTile, '山野笔记').last);
    await tester.pumpAndSettle();
    expect(row('山野笔记').subtitle, '当前模型支持图片');
    await _tapShareControl(tester, '追加到草稿');
    expect(runtime.activeSessionId, 'field');
    expect(runtime.draftAttachmentCount('desk'), 0);
    expect(runtime.pendingAttachments.single.path, first.path);
    expect(runtime.messagesOf('field').single.id, 'old');

    await incoming.deliver(tester, second, 'screen-keep');
    await _waitForScreenshot(tester);
    expect(row('书桌笔记').subtitle, '笔记 Agent · 当前模型不支持图片');
    await _tapShareControl(tester, '追加到草稿');
    expect(runtime.activeSessionId, 'desk');
    expect(runtime.currentDraft, '书桌旧稿');
    expect(runtime.pendingAttachments.single.path, second.path);
    expect(runtime.messagesOf('desk'), isEmpty);
    expect(incoming.finished, [
      ('screen-reroute', true),
      ('screen-keep', true),
    ]);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('系统分享图片和问屏显示同一目标能力，按选择分别加入草稿', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(424, 850);
    addTearDown(tester.view.reset);
    providers.upsertProvider(_screenApi);
    for (final (id, name, model) in [
      ('map', '地图 Agent', 'gpt-6-text-route'),
      ('notebook', '笔记 Agent', 'catalog-alias'),
    ]) {
      providers.upsertAgent(
        OxAgentSummary(
          id: id,
          name: name,
          providerId: _screenApi.id,
          model: model,
        ),
      );
    }
    providers.setSystemAssistantBinding((agent: 'map', session: 'field'));
    final inbox = _ScreenshotInbox()..attach();
    final png = await _screenshotPng(tester, width: 80, height: 120);
    final source = File('${directory.path}/分享.png')..writeAsBytesSync(png);
    final screenshot = File('${directory.path}/问屏.png')..writeAsBytesSync(png);
    final runtime = await _launchShareApp(tester, storage, providers);

    OxListTile row(String title) =>
        tester.widget<OxListTile>(find.widgetWithText(OxListTile, title).last);
    void checkList() {
      expect(row('山野笔记').subtitle, '地图 Agent · 不支持图片');
      expect(row('书桌笔记').subtitle, '笔记 Agent · 支持图片');
    }

    await inbox.deliver(tester, source, 'ordinary-image', screen: false);
    expect(row('山野笔记').subtitle, '地图 Agent · 当前模型不支持图片');
    await _tapShareControl(tester, '山野笔记');
    checkList();
    await tester.tap(find.widgetWithText(OxListTile, '书桌笔记').last);
    await tester.pumpAndSettle();
    expect(row('书桌笔记').subtitle, '笔记 Agent · 当前模型支持图片');
    await _tapShareControl(tester, '书桌笔记');
    await tester.tap(find.widgetWithText(OxListTile, '山野笔记').last);
    await tester.pumpAndSettle();
    await _tapShareControl(tester, '追加到草稿');
    expect(runtime.currentDraft, '山野旧稿');
    expect(runtime.pendingAttachments.single.path, source.path);
    expect(
      runtime.pendingApiAttachmentIssues.single.kind,
      OxChatAttachmentIssueKind.vision,
    );

    await inbox.deliver(tester, screenshot, 'assistant-image');
    await _waitForScreenshot(tester);
    expect(row('山野笔记').subtitle, '地图 Agent · 当前模型不支持图片');
    await _tapShareControl(tester, '山野笔记');
    checkList();
    await tester.tap(find.widgetWithText(OxListTile, '书桌笔记').last);
    await tester.pumpAndSettle();
    expect(row('书桌笔记').subtitle, '笔记 Agent · 当前模型支持图片');
    await _tapShareControl(tester, '追加到草稿');
    expect(runtime.activeSessionId, 'desk');
    expect(runtime.currentDraft, '书桌旧稿');
    expect(runtime.pendingAttachments.single.path, screenshot.path);
    expect(runtime.pendingApiAttachmentIssues, isEmpty);
    expect(runtime.draftAttachmentCount('field'), 1);
    expect(runtime.messagesOf('field').single.id, 'old');
    expect(runtime.messagesOf('desk'), isEmpty);
    expect(source.readAsBytesSync(), screenshot.readAsBytesSync());
    expect(inbox.finished, [
      ('ordinary-image', true),
      ('assistant-image', true),
    ]);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}

Future<OxChatRuntimeController> _launchShareApp(
  WidgetTester tester,
  OxPersistenceService storage,
  OxAppProviders providers,
) async {
  final router = OxRouter();
  addTearDown(router.dispose);
  await tester.pumpWidget(
    OxApp(persistence: storage, providers: providers, router: router),
  );
  await tester.pumpAndSettle();
  return tester
      .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
      .runtime!;
}

Future<Uint8List> _screenshotPng(
  WidgetTester tester, {
  int width = 1080,
  int height = 2400,
}) async =>
    (await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawColor(const Color(0xff3c7593), ui.BlendMode.src);
      final picture = recorder.endRecording();
      final image = picture.toImageSync(width, height);
      try {
        return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer
            .asUint8List();
      } finally {
        image.dispose();
        picture.dispose();
      }
    }))!;

final _screenshotPreview = find.byWidgetPredicate(
  (widget) => widget is Image && widget.semanticLabel == '屏幕截图',
);

Future<void> _pumpUntil(WidgetTester tester, bool Function() ready) async {
  for (var i = 0; i < 100 && !ready(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
}

Future<ui.Image> _waitForScreenshot(WidgetTester tester) async {
  final raw = find.descendant(
    of: _screenshotPreview,
    matching: find.byType(RawImage),
  );
  ui.Image? pixels() => tester.widget<RawImage>(raw).image;
  await _pumpUntil(tester, () => raw.evaluate().isNotEmpty && pixels() != null);
  expect(pixels(), isNotNull);
  await tester.pumpAndSettle();
  return pixels()!;
}

Finder _shareControl(String text) => find.descendant(
  of: find.byType(OxIncomingShareSheet),
  matching: find.text(text),
);

Future<void> _tapShareControl(WidgetTester tester, String text) async {
  final control = _shareControl(text);
  await tester.ensureVisible(control);
  await tester.tap(control);
  await tester.pumpAndSettle();
}

class _ScreenshotInbox {
  static const _channel = MethodChannel('orionekox/incoming_share');
  final _messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final _queue = <Map<String, Object?>>[];
  final finished = <(String, bool)>[];

  void attach() {
    _messenger.setMockMethodCallHandler(_channel, (call) async {
      if (call.method == 'next') return _queue.firstOrNull;
      if (call.method == 'finish') {
        final args = call.arguments as Map;
        final share = _queue.removeAt(0);
        expect(args['id'], share['id']);
        final keep = args['keepFile'] as bool;
        final path = share['path'];
        if (!keep && path is String) File(path).deleteSync();
        finished.add((share['id'] as String, keep));
        return true;
      }
      return null;
    });
    addTearDown(() => _messenger.setMockMethodCallHandler(_channel, null));
  }

  Future<void> deliver(
    WidgetTester tester,
    File file,
    String id, {
    bool screen = true,
  }) => enqueue(tester, {
    'id': id,
    if (screen) 'source': 'assistantScreen',
    'name': file.uri.pathSegments.last,
    'path': file.path,
    'mime': 'image/png',
    'bytes': file.lengthSync(),
    'sha256': sha256.convert(file.readAsBytesSync()).toString(),
  });

  Future<void> enqueue(WidgetTester tester, Map<String, Object?> share) async {
    _queue.add(share);
    await _messenger.handlePlatformMessage(
      _channel.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('available'),
      ),
      (_) {},
    );
    await tester.pumpAndSettle();
  }
}

class _DeferredPersistence extends OxPersistenceService {
  _DeferredPersistence(String path) : super(filePath: path);
  bool delayNext = false;

  @override
  void saveSync(Map<String, dynamic> state) {
    if (delayNext) {
      delayNext = false;
      return;
    }
    super.saveSync(state);
  }
}
