import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_chat_stream_service.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_task_notifications.dart';

class _Tools extends OxChatStreamService {
  var turns = 0;

  @override
  Future<void> streamCompletion({
    required Uri endpoint,
    required Map<String, String> headers,
    required Map<String, dynamic> body,
    required String sessionId,
    required void Function(String, String) onDelta,
    required FutureOr<void> Function(String) onDone,
    required void Function(String, String) onError,
    void Function(String, String)? onThinking,
    void Function(String, OxStreamToolCallDelta)? onToolCall,
  }) async {
    if (turns++ == 0) {
      for (var i = 0; i < 2; ++i) {
        onToolCall!(
          sessionId,
          OxStreamToolCallDelta(
            index: i,
            id: 'call-$i',
            name: 'update_agent_identity',
            arguments: jsonEncode({
              'name': '晴$i',
            }),
          ),
        );
      }
    } else {
      onDelta(sessionId, '完成');
    }
    await onDone(sessionId);
  }
}

void main() {
  test('审批摘要保留操作对象，长路径和私密内容只在会话中查看', () {
    expect(
      approvalNoticeSummary(
        'phone_system',
        '{"action":"set_brightness","value":36}',
      ),
      '屏幕亮度调至 36%',
    );
    expect(
      approvalNoticeSummary(
        'phone_system',
        '{"action":"set_flashlight","enabled":false}',
      ),
      '关闭手电筒',
    );
    expect(
      approvalNoticeSummary('phone_files', '{"action":"read","path":"a\\nb"}'),
      isNull,
    );
    expect(
      approvalNoticeSummary(
        'phone_files',
        jsonEncode({'action': 'read', 'path': 'b' * 65}),
      ),
      isNull,
    );
    expect(approvalNoticeSummary('agent_diary', '{"text":"日记"}'), isNull);
    expect(
      approvalNoticeSummary('phone_system', '{"action":"new_method"}'),
      isNull,
    );
  });

  testWidgets('通知只批准当前展示的一次调用，第二项可以独立拒绝', (tester) async {
    final p = OxAppProviders()
      ..upsertAgent(const OxAgentSummary(id: 'a', name: '晴'));
    p.toolRegistry.upsert(
      const OxToolSpec(
        name: 'update_agent_identity',
        description: '修改自己的资料',
        source: OxToolSource.builtin,
        policy: OxToolPolicy.ask,
      ),
    );
    final executed = <String>[];
    p.toolExecutor.registerContextHandler('update_agent_identity', (args, _) async {
      executed.add(args['name'] as String);
      return 'ok';
    });
    final r = OxChatRuntimeController(
      appProviders: p,
      streamService: _Tools(),
      seedInitialDemo: false,
    )..createSession('检查', agentId: 'a');
    const ch = OxChatTaskNotifications.channel;
    final messenger = tester.binding.defaultBinaryMessenger;
    var offers = <Map>[];
    var opens = 0;
    messenger.setMockMethodCallHandler(ch, (call) async {
      if (call.method == 'approvals')
        offers = (call.arguments as List).cast<Map>();
      return null;
    });
    final notices = OxChatTaskNotifications(r, p, (_) => opens++)..attach();
    addTearDown(() {
      notices.dispose();
      r.dispose();
      p.dispose();
      messenger.setMockMethodCallHandler(ch, null);
    });
    Future<bool> action(String id, String value) async {
      var accepted = false;
      await messenger.handlePlatformMessage(
        ch.name,
        ch.codec.encodeMethodCall(
          MethodCall('approvalAction', {'token': id, 'action': value}),
        ),
        (data) => accepted = ch.codec.decodeEnvelope(data!) == true,
      );
      await tester.pump();
      return accepted;
    }

    await r.sendLiveSse(
      endpoint: Uri.parse('http://localhost/chat'),
      headers: {},
      prompt: '调整名字',
    );
    notices.didChangeAppLifecycleState(AppLifecycleState.paused);
    await tester.pump();
    expect(offers.single['summary'], '更新资料 · 名称改为「晴0」');
    final first = offers.single['token'] as String;
    p.updateNotificationPrefs(toolApproval: false);
    await tester.pump();
    expect(offers, isEmpty);
    expect(await action(first, 'approve'), isFalse);
    p.updateNotificationPrefs(toolApproval: true);
    await tester.pump();
    final renewed = offers.single['token'] as String;
    expect(renewed, isNot(first));
    expect(await action(first, 'approve'), isFalse);
    expect(await action(renewed, 'approve'), isTrue);
    expect(executed, ['晴0']);
    expect(offers.single['summary'], '更新资料 · 名称改为「晴1」');
    expect(await action(renewed, 'approve'), isFalse);
    expect(await action(first, 'approve'), isFalse);
    expect(await action(offers.single['token'] as String, 'reject'), isTrue);
    expect(offers, isEmpty);
    expect(opens, 0);
    expect(executed, ['晴0']);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
