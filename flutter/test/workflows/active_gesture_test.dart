import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/chat_features/ox_reply_split.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/workflows/ox_workflow_store.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/integrations/workflow_runtime.dart';

import 'workflow_runtime_test.dart' show response, waitFor;

class _Loopback extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    '主动拍一拍可即时回复且保留约定，清除后的迟到回应不可写入',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final dir = await Directory.systemTemp.createTemp('contact-gesture-');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final blocked = Completer<void>();
      final requests = <Map<String, dynamic>>[];
      server.listen((req) async {
        requests.add(
          jsonDecode(await utf8.decoder.bind(req).join())
              as Map<String, dynamic>,
        );
        final n = requests.length;
        if (n == 3) await blocked.future;
        await response(req, {
          'content': switch (n) {
            1 => '等你看完。',
            2 => '我在。书里的那只猫后来怎么样了？',
            3 => '迟到的回复。',
            5 => '一起读下去。',
            _ => '{"send":true,"feeling":"开心","topic":"故事","message":"那个角色，也有自己的来历吧？"}',
          },
        });
      });
      final persistence = OxPersistenceService(
        filePath: '${dir.path}/state.json',
      );
      final app = OxAppProviders(persistence: persistence)
        ..ensureBuiltinTools();
      app.upsertProvider(
        OxProviderConfig(
          id: 'fixture',
          name: '书目',
          endpoint: 'http://127.0.0.1:${server.port}/v1',
          models: const ['local'],
          selectedModel: 'local',
        ),
      );
      final chat = OxChatRuntimeController(
        appProviders: app,
        seedInitialDemo: false,
        seedCardGreeting: false,
      );
      final store = OxWorkflowStore.open(persistence.filePath);
      final runtime = OxWorkflowRuntime(store, chat);
      addTearDown(() async {
        if (!blocked.isCompleted) blocked.complete();
        runtime.dispose();
        chat.dispose();
        app.dispose();
        await server.close(force: true);
        await dir.delete(recursive: true);
      });
      await runtime.initialize();
      await runtime.automation.attach(foreground: true);
      store.savePolicy(const OxWorkflowPolicy(quietStart: 0, quietEnd: 0));
      final agent = chat.activeSession.agentId;
      final session = chat.activeSessionId;
      final rule = runtime.save(
        name: '主动联系',
        agent: agent,
        session: session,
        prompt: '继续上次的话题。',
        trigger: OxWorkflowTrigger.idle,
        minutes: 720,
        grantContact: true,
        mode: OxContactMode.mood,
      );
      expect(await chat.sendMessageWithActiveConfig('我要读那本书了。'), isTrue);
      app.updateReplyMode(OxReplyMode.auto);
      final target = chat.messages.last;
      store.changeContact(
        agent,
        session,
        store.contactVersion(rule),
        'feel',
        intent: 'later',
        feeling: '期待',
        topic: '故事',
      );
      final next = store.nextDue();
      expect(chat.recordChatPat(target), isNull);
      await waitFor(() => chat.messages.last.text == '我在。书里的那只猫后来怎么样了？');
      expect(chat.messages.last.inputSource, OxChatInputSource.interaction);
      expect(chat.messages.last.replySegments, hasLength(2));
      expect(store.contactCount(rule.id), 0);
      expect(store.nextDue(), next);
      expect(chat.toggleMessageReaction(target, '💡'), isNull);
      await waitFor(() => requests.length == 3);
      runtime.skipContact(rule, store.contactVersion(rule), forget: true);
      blocked.complete();
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(chat.messages.last.text, '我在。书里的那只猫后来怎么样了？');
      expect(store.contactHistory(rule.id), isEmpty);
      expect(store.nextDue(), isNull);
      store.humanTurn(agent);
      expect(chat.recordChatPat(target), isNull);
      await waitFor(
        () => store.history(rule.id).firstOrNull?.status.active == false,
      );
      expect(store.history(rule.id).single.status, OxWorkflowStatus.succeeded);
      expect(chat.messages.last.text, contains('自己的来历'));
      expect(store.contactCount(rule.id), 1);
      expect(requests, hasLength(4));
      expect(jsonEncode(requests.last['messages']), isNot(contains('💡')));
      expect(chat.recordChatPat(chat.messages.last), isNull);
      await waitFor(() => chat.messages.last.text == '一起读下去。');
      expect(chat.messages.last.inputSource, OxChatInputSource.interaction);
      expect(store.contactCount(rule.id), 1);
      expect(store.nextDue(), isNull);
      expect(store.history(rule.id), hasLength(1));
    }, _Loopback()),
  );
}
