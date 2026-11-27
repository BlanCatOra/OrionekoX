import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/terminal_features/ox_terminal_history_store.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/incoming_share_sheet.dart';
import 'package:orionekox/main.dart';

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
      find.byType(ListView).last,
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

  testWidgets('从终端文件传输选择目标，取消、切会话与重名附件分别保留草稿', (tester) async {
    const channel = MethodChannel('orionekox/file_picker');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final router = OxRouter();
    var copies = 0;
    final released = <String>[];
    Completer<void>? hold;
    const name = 'result.txt';
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'listUbuntuExchange':
          return [
            {'name': name, 'bytes': 4, 'revision': 'v1'},
          ];
        case 'stageUbuntuAttachment':
          expect(call.arguments, {'name': name, 'revision': 'v1'});
          final index = ++copies;
          if (hold case final signal?) await signal.future;
          return {
            'name': name,
            'bytes': 4,
            'path': '/cache/$index/$name',
            'id': 'copy_$index',
            'mime': 'text/plain',
            'sha256': 'a' * 64,
          };
        case 'discardUbuntuAttachment':
          released.add(call.arguments['path'] as String);
          return null;
        default:
          throw StateError(call.method);
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      OxApp(persistence: storage, providers: providers, router: router),
    );
    await tester.pumpAndSettle();
    final runtime = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    Future<void> chooseFile() async {
      if (router.activeSubEntry?.subRoute != OxSubRouteId.fileTransfer) {
        router.pushSubRoute(OxSubRouteId.fileTransfer);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('加入聊天附件'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(name).last);
      await tester.pumpAndSettle();
      expect(find.text('选择目标会话'), findsOneWidget);
    }

    await chooseFile();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(copies, 0);
    await chooseFile();
    hold = Completer();
    await tester.tap(find.text('书桌笔记').last);
    await tester.pumpAndSettle();
    runtime.switchSession('desk');
    runtime.switchSession('field');
    hold.complete();
    hold = null;
    await tester.pumpAndSettle();
    expect(released, ['/cache/1/$name']);
    expect(runtime.draftAttachmentCount('desk'), 0);
    for (var i = 0; i < 2; i++) {
      await chooseFile();
      await tester.tap(find.text('书桌笔记').last);
      await tester.pumpAndSettle();
      expect(find.text('书桌旧稿'), findsOneWidget);
      expect(runtime.activeSessionId, 'desk');
      expect(runtime.savedDraftOf('field'), '山野旧稿');
      expect(runtime.messagesOf('desk'), isEmpty);
    }
    final files = storage.loadSync()['chatPendingAttachments']['desk'] as List;
    expect(files.map((e) => e['path']), ['/cache/2/$name', '/cache/3/$name']);
    expect(files.map((e) => e['name']), [name, name]);
    await tester.pumpWidget(const SizedBox());
    router.dispose();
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
    await tester.pumpWidget(const SizedBox());
  });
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
