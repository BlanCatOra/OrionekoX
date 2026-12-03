import 'dart:async';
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

const _originDraft = '请核对潮位附表。';
const _targetDraft = '待补充的海图笔记。';
const _editedOriginDraft = '下一轮核对潮汐表。';
const _sourceFile = 'tides.txt';
const _targetFile = 'chart.txt';
const _laterFile = 'table.txt';
const _initialText = '潮位已校对。';
const _finalText = '图例已核对。';
const _timeout = Duration(seconds: 7);
final _android = TargetPlatformVariant.only(TargetPlatform.android);

class _LoopbackHttp extends HttpOverrides {}

class _ConversationFixture {
  _ConversationFixture(
    this.directory,
    this.server,
    this.firstFrame,
    this.finish,
  ) {
    disk = OxPersistenceService(filePath: '${directory.path}/state.json');
    providers = OxAppProviders(persistence: disk)
      ..upsertProvider(
        OxProviderConfig(
          id: 'local',
          name: '本机',
          endpoint: 'http://127.0.0.1:${server.port}/v1',
          models: const ['fixture-model'],
          selectedModel: 'fixture-model',
        ),
      )
      ..upsertAgent(
        const OxAgentSummary(id: 'reader', name: '校对', providerId: 'local'),
      );
    runtime = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
      seedCardGreeting: false,
      resumeHarness: false,
    );
    origin = runtime.createSession('潮位', agentId: 'reader').id;
    target = runtime.createSession('海图', agentId: 'reader').id;
    runtime.saveDraft(_targetDraft);
    _attach(_targetFile);
    runtime.switchSession(origin);
    _attach(_sourceFile);
  }

  static Future<_ConversationFixture> open(WidgetTester tester) async {
    final directory = Directory.systemTemp.createTempSync('ox-composer-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final io = (await tester.runAsync(
      () async => (
        server: await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
        firstFrame: Completer<void>(),
        finish: Completer<bool>(),
      ),
    ))!;
    final fixture = _ConversationFixture(
      directory,
      io.server,
      io.firstFrame,
      io.finish,
    );
    await tester.runAsync(() async {
      io.server.listen(fixture._respond);
    });
    addTearDown(() async {
      if (!fixture.finish.isCompleted) fixture.finish.complete(false);
      await io.server.close(force: true);
      fixture.runtime.dispose();
      fixture.providers.dispose();
    });
    return fixture;
  }

  final Directory directory;
  final HttpServer server;
  final page = GlobalKey<ChatWorkbenchPageState>();
  final requests = <String>[];
  final Completer<void> firstFrame;
  final Completer<bool> finish;
  late final OxPersistenceService disk;
  late final OxAppProviders providers;
  late final OxChatRuntimeController runtime;
  late final String origin;
  late final String target;

  void _attach(String name) {
    final file = File('${directory.path}/$name')
      ..writeAsStringSync('Synthetic attachment contents for $name');
    runtime.addPendingAttachment(
      OxChatAttachment.local(
        id: name,
        name: name,
        path: file.path,
        bytes: file.lengthSync(),
        mime: 'text/plain',
      ),
    );
  }

  void replaceSourceDraft() {
    runtime.saveDraft(_editedOriginDraft);
    _attach(_laterFile);
  }

  static String _event(String content) =>
      'data: ${jsonEncode({
        'choices': [
          {
            'delta': {'content': content},
          },
        ],
      })}\n\n';

  Future<void> _respond(HttpRequest request) async {
    requests.add(await utf8.decoder.bind(request).join());
    final response = request.response;
    response.bufferOutput = false;
    response.headers.contentType = ContentType(
      'text',
      'event-stream',
      charset: 'utf-8',
    );
    response.write(_event(_initialText));
    await response.flush();
    if (!firstFrame.isCompleted) firstFrame.complete();
    if (await finish.future) {
      response.write(_event(_finalText));
      response.write('data: [DONE]\n\n');
    }
    await response.close();
  }

  OxChatMessage get reply => runtime.messagesOf(origin).last;

  Future<void> waitForStream() async {
    await firstFrame.future.timeout(_timeout);
    final deadline = DateTime.now().add(_timeout);
    while (reply.text != _initialText &&
        reply.rawMarkdown != _initialText &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(reply.deliveryState, 'streaming');
    expect([reply.text, reply.rawMarkdown], contains(_initialText));
  }

  Future<void> mount(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 860);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      OxMotionScope(
        config: const OxMotionConfig(reduceMotion: true),
        child: OxThemeScope(
          tokens: OxThemes.paperInk,
          child: MaterialApp(
            home: Scaffold(
              body: ChatWorkbenchPage(
                key: page,
                providers: providers,
                runtime: runtime,
                showTopBar: false,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.enterText(find.byType(EditableText), _originDraft);
    await tester.pump();
  }

  Future<void> Function() sendAction(WidgetTester tester) {
    final send = tester.widget<Semantics>(
      find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.label == '发送' &&
            widget.properties.onTap != null,
      ),
    );
    return send.properties.onTap! as Future<void> Function();
  }

  OxChatRuntimeController reopen() => OxChatRuntimeController(
    persistence: OxPersistenceService(filePath: disk.filePath),
    seedInitialDemo: false,
    seedCardGreeting: false,
    resumeHarness: false,
  );
}

void main() {
  for (final (description, switchToTarget, buildTarget, completeReply) in [
    ('在目标首帧前结束时只消费发起会话', true, false, true),
    ('在目标首帧后结束时只消费发起会话', true, true, true),
    ('切换过程中断流时保留双方草稿', true, false, false),
    ('成功时保留发起会话后来写入的草稿与附件', false, false, true),
  ]) {
    testWidgets('带附件发送$description', (tester) async {
      final fixture = await _ConversationFixture.open(tester);
      final chat = fixture.runtime;
      await fixture.mount(tester);
      expect(chat.currentDraft, _originDraft);

      final submit = fixture.sendAction(tester);
      late Future<void> sending;
      await tester.runAsync(() async {
        sending = HttpOverrides.runWithHttpOverrides(submit, _LoopbackHttp());
        await fixture.waitForStream();
      });
      if (switchToTarget) {
        chat.switchSession(fixture.target);
        expect(chat.currentDraft, _targetDraft);
        if (buildTarget) await tester.pump();
        expect(
          fixture.page.currentState!.visibleDraft(fixture.target),
          buildTarget ? _targetDraft : isNull,
        );
      } else {
        fixture.replaceSourceDraft();
      }
      if (!buildTarget) {
        expect(
          fixture.page.currentState!.visibleDraft(fixture.origin),
          _originDraft,
        );
      }

      await tester.runAsync(() async {
        fixture.finish.complete(completeReply);
        await sending.timeout(_timeout);
      });

      final expectedOrigin = switchToTarget
          ? (completeReply ? '' : _originDraft)
          : _editedOriginDraft;
      final expectedOriginAttachments = switchToTarget && completeReply ? 0 : 1;
      final shown = switchToTarget ? fixture.target : fixture.origin;
      expect(chat.activeSessionId, shown);
      expect(chat.savedDraftOf(fixture.origin), expectedOrigin);
      expect(chat.savedDraftOf(fixture.target), _targetDraft);
      expect(
        chat.draftAttachmentCount(fixture.origin),
        expectedOriginAttachments,
      );
      expect(chat.draftAttachmentCount(fixture.target), 1);
      await tester.pump();
      expect(
        fixture.page.currentState!.visibleDraft(shown),
        switchToTarget ? _targetDraft : _editedOriginDraft,
      );
      if (!switchToTarget) {
        expect(chat.pendingAttachments.single.id, _laterFile);
      }

      final request = fixture.requests.single;
      expect(request, contains(_originDraft));
      expect(
        request,
        contains('Synthetic attachment contents for $_sourceFile'),
      );
      expect(request, isNot(contains(_targetDraft)));
      expect(request, isNot(contains(_targetFile)));
      expect(request, isNot(contains(_laterFile)));
      final stateOnDisk = fixture.reopen();
      addTearDown(stateOnDisk.dispose);
      expect(stateOnDisk.activeSessionId, shown);
      expect(stateOnDisk.savedDraftOf(fixture.origin), expectedOrigin);
      expect(stateOnDisk.savedDraftOf(fixture.target), _targetDraft);
      expect(
        stateOnDisk.draftAttachmentCount(fixture.origin),
        expectedOriginAttachments,
      );
      expect(stateOnDisk.draftAttachmentCount(fixture.target), 1);
      expect(stateOnDisk.messagesOf(fixture.target), isEmpty);
      final rows = stateOnDisk.messagesOf(fixture.origin);
      expect(rows, hasLength(2));
      expect(rows.first.text, _originDraft);
      expect(rows.first.attachments.single.id, _sourceFile);
      expect(rows.last.turnId, rows.first.id);
      expect(rows.last.deliveryState, completeReply ? 'sent' : 'interrupted');
      expect(
        rows.last.text,
        completeReply ? '$_initialText$_finalText' : _initialText,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
    }, variant: _android);
  }

  testWidgets('目标会话尚未绘制时，旧发送按钮不能把正文发到目标会话', (tester) async {
    final fixture = await _ConversationFixture.open(tester);
    final chat = fixture.runtime;
    await fixture.mount(tester);
    final sendFromOrigin = fixture.sendAction(tester);
    chat.switchSession(fixture.target);
    expect(
      fixture.page.currentState!.visibleDraft(fixture.origin),
      _originDraft,
    );
    expect(fixture.page.currentState!.visibleDraft(fixture.target), isNull);
    fixture.finish.complete(true);
    await tester.runAsync(
      () => HttpOverrides.runWithHttpOverrides(
        sendFromOrigin,
        _LoopbackHttp(),
      ).timeout(_timeout),
    );

    expect(fixture.requests, isEmpty);
    expect(chat.messagesOf(fixture.origin), isEmpty);
    expect(chat.messagesOf(fixture.target), isEmpty);
    expect(chat.savedDraftOf(fixture.origin), _originDraft);
    expect(chat.savedDraftOf(fixture.target), _targetDraft);
    expect(chat.draftAttachmentCount(fixture.origin), 1);
    expect(chat.draftAttachmentCount(fixture.target), 1);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  }, variant: _android);
}
