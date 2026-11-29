import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_shell.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';

class _LoopbackBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

void main() {
  _LoopbackBinding();

  testWidgets('从聊天完成的调用记录复制跨页原文', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 780);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    const tool = 'catalog_read';
    const callId = 'catalog-read-1';
    const tail = '末条回执 🧾';
    const replyText = '资料已核对。';
    final log = List.generate(220, (i) => '第 ${i + 1} 条资料已核对。').join('\n');
    final output = '  $log\n$tail\n  ';
    final requests = <Map<String, dynamic>>[];
    final server = (await tester.runAsync(() async {
      final host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      host.listen((request) async {
        requests.add(
          jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>,
        );
        final callsTool = requests.length == 1;
        final delta = callsTool
            ? {
                'tool_calls': [
                  {
                    'index': 0,
                    'id': callId,
                    'type': 'function',
                    'function': {'name': tool, 'arguments': '{}'},
                  },
                ],
              }
            : {'content': replyText};
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        final chunk = {
          'choices': [
            {
              'delta': delta,
              'finish_reason': callsTool ? 'tool_calls' : 'stop',
            },
          ],
        };
        request.response.write(
          'data: ${jsonEncode(chunk)}\n\ndata: [DONE]\n\n',
        );
        await request.response.close();
      });
      return host;
    }))!;
    addTearDown(() => server.close(force: true));

    final clipboard = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    final router = OxRouter();
    final providers = OxAppProviders()
      ..updateMotion(const OxMotionConfig(reduceMotion: true))
      ..upsertProvider(
        OxProviderConfig(
          id: 'catalog-provider',
          name: '资料服务',
          endpoint: 'http://127.0.0.1:${server.port}/v1',
          models: const ['catalog-model'],
          selectedModel: 'catalog-model',
        ),
      )
      ..upsertAgent(
        const OxAgentSummary(
          id: 'catalog-agent',
          name: '资料助手',
          providerId: 'catalog-provider',
        ),
      );
    addTearDown(router.dispose);
    addTearDown(providers.dispose);
    providers.toolRegistry.upsert(
      const OxToolSpec(
        name: tool,
        description: '读取资料清单',
        source: OxToolSource.builtin,
        policy: OxToolPolicy.auto,
      ),
    );
    providers.toolExecutor.registerHandler(tool, (_) async => output);

    await tester.pumpWidget(
      MaterialApp(
        home: OxShell(router: router, providers: providers),
      ),
    );
    await tester.pumpAndSettle();
    final runtime = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    runtime.createSession('资料清单', agentId: 'catalog-agent');
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '核对资料清单');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('send')));

    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (runtime.messages.lastOrNull?.deliveryState != 'sent' &&
        DateTime.now().isBefore(deadline)) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();
    final reply = runtime.messages.last;
    expect(reply.text, replyText);
    expect(reply.deliveryState, 'sent');
    final trace = reply.toolChain.single;
    expect(trace.resolvedOutcome, OxToolCallOutcome.success);
    expect(trace.outputSummary, output);
    expect(requests, hasLength(2));
    final continued = (requests.last['messages'] as List).cast<Map>();
    final result = continued.singleWhere((row) => row['role'] == 'tool');
    expect((result['tool_call_id'], result['content']), (callId, output));

    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.text(tool));
    await tap(find.text('查看执行链详情 ›'));
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.chatToolLogs);
    await tap(find.text('查看完整结果'));
    final reader = find.byType(OxExcerptReader);
    final tailText = find.descendant(
      of: find.byType(SelectionArea),
      matching: find.textContaining(tail, findRichText: true),
    );
    expect(tailText, findsNothing);
    tester.view.viewInsets = const FakeViewPadding(bottom: 285);
    await tester.enterText(
      find.descendant(of: reader, matching: find.byType(TextField)),
      tail,
    );
    await tester.pumpAndSettle();
    expect(tailText, findsOneWidget);

    final copy = find.bySemanticsLabel('复制原文');
    expect(copy.hitTestable(), findsOneWidget);
    await tester.tap(copy);
    await tester.pump();
    expect(clipboard, [output]);
    expect(find.text('已复制'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
