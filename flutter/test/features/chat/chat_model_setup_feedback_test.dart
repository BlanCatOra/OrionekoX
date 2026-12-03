import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/providers/providers_page.dart';

const _agent = 'field-agent';
const _archive = 'field-history';
const _empty = 'field-empty';
const _historyTitle = '观测历史';
const _draft = '留在原会话的观测草稿。';
const _sourceText = '用于核对的本地资料。';
const _reply = '已收到观测资料。';
final _send = find.bySemanticsLabel('发送');
final _modelError = find.textContaining('尚未配置可用的服务商或模型');
final _setup = find.text('配置模型');
final _input = find.byType(EditableText);

class _LoopbackHttp extends HttpOverrides {}

class _Room {
  _Room() {
    final directory = Directory.systemTemp.createTempSync('ox-model-feedback-');
    storage = OxPersistenceService(filePath: '${directory.path}/state.json');
    file = File('${directory.path}/source.txt')..writeAsStringSync(_sourceText);
    storage.saveSync({
      'onboardingCompleted': true,
      'activeChatSessionId': _archive,
      'agentId': _agent,
      'agents': [const OxAgentSummary(id: _agent, name: '观测 Agent').toJson()],
      'chatSessions': [
        for (final (id, title) in [(_archive, _historyTitle), (_empty, '空会话')])
          OxChatSessionMeta(
            id: id,
            title: title,
            agentId: _agent,
            updatedAt: '',
          ).toJson(),
      ],
      'chatMessages': {
        _archive: [
          for (var i = 1; i <= 28; i++)
            OxChatMessage(
              id: 'record-$i',
              isUser: i.isOdd,
              text: '第 $i 条观测记录\n河道水位保持稳定。',
            ).toJson(),
        ],
        _empty: [],
      },
    });
    providers = OxAppProviders(persistence: storage)..restoreFromDisk();
    chat = OxChatRuntimeController(
      appProviders: providers,
      persistence: storage,
      seedInitialDemo: false,
      seedCardGreeting: false,
      resumeHarness: false,
    );
    addTearDown(() {
      chat.dispose();
      providers.dispose();
      directory.deleteSync(recursive: true);
    });
  }

  late final OxPersistenceService storage;
  late final OxAppProviders providers;
  late final OxChatRuntimeController chat;
  late final File file;
  final navigator = GlobalKey<NavigatorState>();

  Future<void> mount(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 790);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      OxMotionScope(
        config: const OxMotionConfig(reduceMotion: true),
        child: OxThemeScope(
          tokens: OxThemes.paperInk,
          child: MaterialApp(
            navigatorKey: navigator,
            home: Scaffold(
              resizeToAvoidBottomInset: false,
              body: ChatWorkbenchPage(
                providers: providers,
                runtime: chat,
                showTopBar: false,
                onOpenProviders: () => navigator.currentState!.push<void>(
                  MaterialPageRoute(
                    builder: (_) => ProvidersPage(providersState: providers),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  void configure(String endpoint) {
    providers
      ..upsertProvider(
        OxProviderConfig(
          id: 'loopback',
          name: '回环模型服务',
          endpoint: endpoint,
          protocol: 'openai',
          authType: 'none',
          models: const ['test-model'],
          selectedModel: 'test-model',
        ),
      )
      ..upsertAgent(
        const OxAgentSummary(
          id: _agent,
          name: '观测 Agent',
          providerId: 'loopback',
          model: 'test-model',
        ),
      );
  }
}

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);

  testWidgets('长会话在键盘打开时就地提示缺少模型配置，恢复配置后发送原草稿', (tester) async {
    final room = _Room();
    expect(room.providers.hasConfiguredProvider, isFalse);
    final requests = <({String path, Map<String, dynamic> body})>[];
    final server = (await tester.runAsync(() async {
      final peer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      peer.listen((request) async {
        requests.add((
          path: request.uri.path,
          body: jsonDecode(
            await utf8.decoder.bind(request).join(),
          ) as Map<String, dynamic>,
        ));
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        request.response.write(
          'data: {"choices":[{"delta":{"content":"$_reply"}}]}\n\ndata: [DONE]\n\n',
        );
        await request.response.close();
      });
      return peer;
    }))!;
    addTearDown(() => server.close(force: true));

    final attachment = OxChatAttachment.local(
      id: 'source',
      name: 'source.txt',
      path: room.file.path,
      bytes: room.file.lengthSync(),
      mime: 'text/plain',
    );
    room.chat.addPendingAttachment(attachment);
    await room.mount(tester);
    await tester.enterText(_input, _draft);
    tester.view.viewInsets = const FakeViewPadding(bottom: 282);
    await tester.pumpAndSettle();
    room.chat.flushDraftNow();
    final history = find.byType(ListView).first;
    final scroll = tester
        .state<ScrollableState>(
          find.descendant(of: history, matching: find.byType(Scrollable)).first,
        )
        .position;
    expect(scroll.extentAfter, lessThan(3));
    expect(find.text(_historyTitle).hitTestable(), findsNothing);
    expect(tester.testTextInput.isVisible, isTrue);

    await tester.tap(_send);
    await tester.pumpAndSettle();
    expect(_modelError, findsOneWidget);
    expect(_modelError.hitTestable(), findsOneWidget);
    expect(_setup.hitTestable(), findsOneWidget);
    expect(tester.getRect(_setup).bottom, lessThan(790 - 282));
    expect(
      find.ancestor(
        of: _modelError,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Semantics && widget.properties.liveRegion == true,
        ),
      ),
      findsWidgets,
    );
    expect(find.text(_historyTitle).hitTestable(), findsNothing);
    expect(scroll.extentAfter, lessThan(3));
    expect(tester.widget<EditableText>(_input).focusNode.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
    expect(tester.widget<EditableText>(_input).controller.text, _draft);
    expect(room.chat.pendingAttachments.single.path, room.file.path);
    expect(room.chat.messagesOf(_archive), hasLength(28));
    expect(room.storage.loadSync()['chatDrafts'][_archive], _draft);
    expect(requests, isEmpty);

    await tester.tap(_setup);
    await tester.pumpAndSettle();
    expect(find.byType(ProvidersPage), findsOneWidget);
    room.configure('http://127.0.0.1:${server.port}/v1');
    room.navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(_modelError, findsNothing);
    expect(_setup, findsNothing);
    expect(tester.widget<EditableText>(_input).controller.text, _draft);
    final send = tester
        .widget<Semantics>(
          find.byWidgetPredicate(
            (widget) => widget is Semantics && widget.properties.label == '发送',
          ),
        )
        .properties
        .onTap!;
    await tester.runAsync(
      () => HttpOverrides.runWithHttpOverrides(
        send as Future<void> Function(),
        _LoopbackHttp(),
      ).timeout(const Duration(seconds: 7)),
    );
    await tester.pumpAndSettle();
    expect(requests.single.path, '/v1/chat/completions');
    expect(
      jsonEncode(requests.single.body['messages']),
      allOf(contains(_draft), contains(_sourceText)),
    );
    final sent = room.chat
        .messagesOf(_archive)
        .singleWhere((row) => row.text == _draft);
    expect(sent.attachments.single.path, room.file.path);
    expect(room.chat.messagesOf(_archive).last.text, _reply);
    expect(room.chat.currentDraft, isEmpty);
    expect(room.chat.pendingAttachments, isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: android);

  testWidgets('缺少模型配置的回执只属于发起会话，空会话内也只显示一次', (tester) async {
    final room = _Room();
    await room.mount(tester);
    final history = find.byType(ListView).first;
    final position = tester
        .state<ScrollableState>(
          find.descendant(of: history, matching: find.byType(Scrollable)).first,
        )
        .position;
    await tester.dragFrom(
      tester.getTopLeft(history) + const Offset(140, 130),
      const Offset(0, 228),
    );
    await tester.pumpAndSettle();
    expect(position.extentAfter, greaterThan(100));
    await tester.enterText(_input, _draft);
    await tester.pumpAndSettle();
    final readingOffset = position.pixels;
    await tester.tap(_send);
    await tester.pumpAndSettle();
    expect(_modelError, findsOneWidget);
    expect(position.pixels, closeTo(readingOffset, 2));

    room.chat.switchSession(_empty);
    await tester.pumpAndSettle();
    expect(_modelError, findsNothing);
    expect(_setup, findsOneWidget);
    expect(room.chat.savedDraftOf(_archive), _draft);
    await tester.enterText(_input, '空会话的不同草稿');
    tester.view.viewInsets = const FakeViewPadding(bottom: 282);
    await tester.pumpAndSettle();
    await tester.tap(_send);
    await tester.pumpAndSettle();
    expect(_modelError, findsOneWidget);
    expect(_modelError.hitTestable(), findsOneWidget);
    expect(_setup, findsOneWidget);
    expect(tester.widget<EditableText>(_input).controller.text, '空会话的不同草稿');
    expect(tester.widget<EditableText>(_input).focusNode.hasFocus, isTrue);
    expect(room.chat.messagesOf(_empty), isEmpty);
    expect(room.chat.messagesOf(_archive), hasLength(28));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: android);
}
