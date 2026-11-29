import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_schedule_reminder_tool.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/services/workflows/ox_workflow_store.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/integrations/workflow_runtime.dart';

const _tool = OxScheduleReminderTool.name;
const _task = 'Pass the reading-room catalogue to the next shift.';
const _response = 'The reading-room catalogue is ready to hand over.';
const _agent = 'reader';
const _acknowledgement = 'Request processed.';

Future<void> _until(bool Function() check) async {
  final timeout = Stopwatch()..start();
  while (!check()) {
    if (timeout.elapsed > const Duration(seconds: 9)) {
      fail('未收到预期的会话或提醒回执');
    }
    await Future<void>.delayed(const Duration(milliseconds: 15));
  }
}

void main() {
  for (final decision in ['confirm', 'reject', 'revoke']) {
    test('聊天提醒保存前核对确认和会话归属（$decision）', () async {
      final directory = await Directory.systemTemp.createTemp('ox_reminder_');
      addTearDown(() => directory.delete(recursive: true));
      final api = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => api.close(force: true));
      final requests = <Map<String, dynamic>>[];
      final proposal = <String, Object>{
        'title': 'Reading room handover',
        'reminder': _task,
      };
      api.listen((request) async {
        final body = jsonDecode(
          await utf8.decoder.bind(request).join(),
        ) as Map<String, dynamic>;
        requests.add(body);
        final Map<String, Object> delta;
        if (requests.length == 1) {
          delta = {
            'tool_calls': [
              {
                'index': 0,
                'id': 'notify-shift',
                'type': 'function',
                'function': {'name': _tool, 'arguments': jsonEncode(proposal)},
              },
            ],
          };
        } else {
          delta = {
            'content': requests.length == 2 ? _acknowledgement : _response,
          };
        }
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        request.response.write(
          'data: ${jsonEncode({
            'choices': [
              {'delta': delta, 'finish_reason': requests.length == 1 ? 'tool_calls' : 'stop'},
            ],
          })}\n\ndata: [DONE]\n\n',
        );
        await request.response.close();
      });
      final path = '${directory.path}/state.json';
      final disk = OxPersistenceService(filePath: path);
      final app = OxAppProviders(persistence: disk)..ensureBuiltinTools();
      addTearDown(app.dispose);
      app.upsertProvider(
        OxProviderConfig(
          id: 'fixture',
          name: 'Reading room',
          models: const ['research'],
          selectedModel: 'research',
          endpoint: 'http://127.0.0.1:${api.port}/v1',
        ),
      );
      app.upsertAgent(
        const OxAgentSummary(
          id: _agent,
          name: 'Catalog reader',
          providerId: 'fixture',
          model: 'research',
        ),
      );
      final chat = OxChatRuntimeController(
        appProviders: app,
        seedInitialDemo: false,
      )..createSession('Handover', agentId: _agent);
      addTearDown(chat.dispose);
      final origin = chat.activeSessionId;
      final store = OxWorkflowStore.open(path);
      store.savePolicy(
        const OxWorkflowPolicy(
          enabled: true,
          quietStart: 0,
          quietEnd: 0,
          intervalHours: 0,
        ),
      );
      final runtime = OxWorkflowRuntime(store, chat);
      addTearDown(runtime.dispose);
      await runtime.initialize(readLegacy: () async => null);
      await runtime.automation.attach(foreground: true);
      app.toolRegistry.setPolicy(_tool, OxToolPolicy.auto);

      final at = DateTime.now().toUtc().add(const Duration(seconds: 4));
      proposal['at'] = at.toIso8601String();
      expect(
        await chat.sendMessageWithActiveConfig('Set the handover reminder.'),
        isTrue,
      );
      final reply = chat.messages.last;
      expect(reply.approvalStatus, OxApprovalStatus.pending);
      final trace = reply.toolChain.single;
      expect(trace.argsSummary, isEmpty);
      expect(trace.reminderApprovalArguments, contains(_task));
      expect(store.rules(), isEmpty);
      expect(requests, hasLength(1));
      expect(File(path).readAsStringSync(), isNot(contains(_task)));
      if (decision == 'revoke') {
        await runtime.automation.updatePolicy(const OxWorkflowPolicy());
      }
      chat.resolveApproval(
        reply.id,
        decision == 'reject'
            ? OxApprovalStatus.rejected
            : OxApprovalStatus.approved,
      );
      await _until(
        () =>
            reply.text.contains(_acknowledgement) &&
            reply.deliveryState == 'sent',
      );
      expect(reply.toolChain.single.reminderApprovalArguments, isEmpty);
      expect(File(path).readAsStringSync(), isNot(contains(_task)));
      expect(requests, hasLength(2));
      if (decision != 'confirm') {
        expect(store.rules(), isEmpty);
        expect(store.history(null), isEmpty);
        return;
      }

      final rule = store.rules().single;
      expect(rule.trigger, OxWorkflowTrigger.once);
      expect(rule.onceAtMs, at.millisecondsSinceEpoch);
      expect(rule.session, origin);
      expect(rule.prompt, _task);
      expect(rule.agent, _agent);
      chat.createSession('Separate desk', agentId: _agent);
      final second = chat.activeSessionId;
      expect(second, isNot(origin));
      await _until(
        () => store.history(rule.id).any((run) => !run.status.active),
      );
      final run = store.history(rule.id).single;
      expect(run.status, OxWorkflowStatus.succeeded);
      expect(run.session, origin);
      expect(run.result, _response);
      expect(runtime.chatTarget(run)?.session, origin);
      expect(chat.activeSessionId, second);
      expect(
        chat.messagesOf(origin).where((message) => message.text == _response),
        hasLength(1),
      );
      expect(
        chat.messagesOf(second).where((message) => message.text == _response),
        isEmpty,
      );
      expect(requests, hasLength(3));
      final tools = (requests.last['tools'] as List?) ?? const [];
      expect(tools.any((tool) => tool['function']['name'] == _tool), isFalse);
      expect(store.rule(rule.id)?.enabled, isFalse);
      expect(
        store.collectDue(at.toLocal().add(const Duration(minutes: 1))),
        isEmpty,
      );
    });
  }
}
