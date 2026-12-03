import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';

class _LoopbackBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

const _agent = 'stock-agent';
const _name = '库房检查助手';
const _first = '第一段核对完毕。';
const _tail = '第二段也已完成。';
const _newAnswer = '另一个会话的完整回执。';

String _frame(String text, {bool done = false}) =>
    'data: ${jsonEncode({
      'choices': [
        {
          'index': 0,
          'delta': {'content': text},
          if (done) 'finish_reason': 'stop',
        },
      ],
    })}\n\n';

Future<void> _until(WidgetTester tester, bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 6));
  while (!condition() && DateTime.now().isBefore(deadline)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 12)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(condition(), isTrue);
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  expect(target, findsOneWidget);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  _LoopbackBinding();
  for (final path in ['单条删除', '多选删除', '取消删除']) {
    testWidgets('流式首段后$path，下一会话仍能发出原草稿', (tester) async {
      final temp = Directory.systemTemp.createTempSync('chat-stream-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final statePath = '${temp.path}/state.json';
      final disk = OxPersistenceService(filePath: statePath);
      final outgoing = <String>[];
      final normallyClosed = <String>[];
      late Completer<void> tailGate;
      late Completer<void> nextGate;
      final server = (await tester.runAsync(() async {
        tailGate = Completer<void>();
        nextGate = Completer<void>();
        final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        http.listen((request) async {
          expect(request.method, 'POST');
          expect(request.uri.path, '/v1/chat/completions');
          final data = jsonDecode(
            await utf8.decoder.bind(request).join(),
          ) as Map<String, dynamic>;
          final rows = (data['messages'] as List).cast<Map<String, dynamic>>();
          final prompt =
              rows.lastWhere((row) => row['role'] == 'user')['content']
                  as String;
          outgoing.add(prompt);
          final response = request.response;
          response.bufferOutput = false;
          response.headers.contentType = ContentType(
            'text',
            'event-stream',
            charset: 'utf-8',
          );
          if (outgoing.length == 1) {
            response.write(_frame(_first));
            await response.flush();
            await tailGate.future.timeout(const Duration(seconds: 12));
            response.write('${_frame(_tail, done: true)}data: [DONE]\n\n');
          } else {
            await nextGate.future.timeout(const Duration(seconds: 12));
            response.write('${_frame(_newAnswer, done: true)}data: [DONE]\n\n');
          }
          await response.close();
          normallyClosed.add(prompt);
        });
        return http;
      }))!;
      addTearDown(() async {
        if (!nextGate.isCompleted) nextGate.complete();
        if (!tailGate.isCompleted) tailGate.complete();
        await server.close(force: true);
      });
      final providers = OxAppProviders()
        ..upsertProvider(
          OxProviderConfig(
            id: 'stream-delete-provider',
            name: '库存',
            endpoint: 'http://127.0.0.1:${server.port}/v1',
            models: const ['stream-delete-model'],
            selectedModel: 'stream-delete-model',
            authType: 'none',
            supportsTools: false,
            isCustom: true,
          ),
        )
        ..upsertAgent(
          const OxAgentSummary(
            id: _agent,
            name: _name,
            providerId: 'stream-delete-provider',
            model: 'stream-delete-model',
          ),
        );
      addTearDown(providers.dispose);
      final chat = OxChatRuntimeController(
        persistence: disk,
        appProviders: providers,
        seedInitialDemo: false,
        seedCardGreeting: false,
        resumeHarness: false,
      );
      addTearDown(chat.dispose);
      final source = chat.createSession('原会话', agentId: _agent);
      final next = chat.createSession('对照会话', agentId: _agent, select: false);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(425, 930);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: OxMotionScope(
            config: const OxMotionConfig(reduceMotion: true),
            child: OxThemeHost(
              controller: providers.themeController,
              child: Scaffold(
                body: ChatWorkbenchPage(
                  providers: providers,
                  runtime: chat,
                  showTopBar: false,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      const prompt = '先核对第一份记录';
      const nextPrompt = '请核对下一份记录';
      chat.switchSession(next.id);
      chat.saveDraft(nextPrompt);
      chat.switchSession(source.id);
      await tester.pumpAndSettle();
      late Future<bool> requestComplete;
      var returned = false;
      await tester.runAsync(() async {
        requestComplete = chat
            .sendMessageWithActiveConfig(prompt)
            .whenComplete(() => returned = true);
      });
      await _until(tester, () => chat.messages.lastOrNull?.text == _first);
      final reply = chat.messages.last.id;
      final stop = find.bySemanticsLabel('停止生成').hitTestable();
      expect(stop, findsOneWidget);

      final batch = path == '多选删除';
      final cancel = path == '取消删除';
      Future<void> openDelete() async {
        await tester.longPress(find.text(_name).hitTestable());
        await tester.pumpAndSettle();
        if (batch) {
          await _tap(tester, find.text('进入多选模式'));
          await _tap(tester, find.text('全选'));
          await _tap(tester, find.text('删除'));
        } else {
          await _tap(tester, find.text('删除消息'));
        }
      }

      final warning = find.textContaining('结束本轮生成');
      Future<void> confirm() => _tap(tester, find.text('确认删除'));

      await openDelete();
      expect(warning, findsOneWidget);
      if (batch) {
        final user = chat.messages.first;
        chat.messages[0] = OxChatMessage.fromJson(user.toJson());
        await confirm();
        expect(chat.messages, hasLength(2));
        expect(chat.phase, OxStreamPhase.streaming);
        chat.messages[0] = user;
        await tester.pump(const Duration(seconds: 4));
        await _tap(tester, find.text('删除'));
        chat.toggleSelect(user.id);
        await confirm();
        expect(chat.messages, hasLength(2));
        expect(chat.phase, OxStreamPhase.streaming);
        await tester.pump(const Duration(seconds: 4));
        await _tap(tester, find.text('全选'));
        await _tap(tester, find.text('删除'));
      } else if (cancel) {
        chat.switchSession(next.id);
        await confirm();
        expect(chat.messagesOf(source.id), hasLength(2));
        expect(chat.currentDraft, nextPrompt);
        chat.switchSession(source.id);
        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();
        await openDelete();
        await _tap(tester, find.text('取消'));
        expect(stop, findsOneWidget);
        await tester.runAsync(() async => tailGate.complete());
        await _until(tester, () => returned && normallyClosed.length == 1);
        expect(chat.messages.last.text, '$_first$_tail');
        await openDelete();
        expect(warning, findsNothing);
      }
      await confirm();
      expect(chat.messages.any((m) => m.id == reply), isFalse);
      expect(chat.streamingSessionId, isNull);
      expect(stop, findsNothing);
      expect(chat.multiSelect, isFalse);
      await tester.pump(const Duration(seconds: 4));

      chat.switchSession(next.id);
      await tester.pumpAndSettle();
      final input = find.byType(EditableText).hitTestable();
      expect(tester.widget<EditableText>(input).controller.text, nextPrompt);
      final send = find.bySemanticsLabel('发送').hitTestable();
      await tester.runAsync(() => tester.tap(send));
      await _until(tester, () => outgoing.length == 2);
      if (!cancel) {
        await tester.runAsync(() async => tailGate.complete());
        await _until(tester, () => returned && normallyClosed.length == 1);
      }
      await tester.runAsync(() async => await requestComplete);
      expect(chat.streamingSessionId, next.id);
      expect(chat.messagesOf(source.id).any((m) => m.id == reply), isFalse);
      await tester.runAsync(() async => nextGate.complete());
      await _until(
        tester,
        () => normallyClosed.length == 2 && chat.streamingSessionId == null,
      );
      expect(outgoing, [prompt, nextPrompt]);
      await tester.runAsync(() => disk.flush(throwOnError: true));
      final resumed = OxChatRuntimeController(
        persistence: OxPersistenceService(filePath: statePath),
        seedInitialDemo: false,
        resumeHarness: false,
      );
      addTearDown(resumed.dispose);
      expect(
        resumed.messagesOf(source.id).map((m) => m.text),
        batch ? [] : [prompt],
      );
      expect(resumed.messagesOf(next.id).map((m) => m.text), [
        nextPrompt,
        _newAnswer,
      ]);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }
}
