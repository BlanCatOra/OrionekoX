import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/widgets/ox_approval_panel.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/widgets/ox_tool_call_card.dart';

class _LoopbackBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

Map<String, dynamic> _call(String tool, int index, String args) => {
  'index': index,
  'id': '$tool-$index',
  'type': 'function',
  'function': {'name': tool, 'arguments': args},
};

Future<void> _pumpUntil(WidgetTester tester, bool Function() ready) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!ready() && DateTime.now().isBefore(deadline)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
  expect(ready(), isTrue);
  await tester.pumpAndSettle();
}

void main() {
  _LoopbackBinding();

  for (final reduced in [false, true]) {
    testWidgets('展开多步调用后审批随最新位置可见，减弱动效=$reduced', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 700);
      tester.platformDispatcher.textScaleFactorTestValue = 1.8;
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(disableAnimations: reduced);
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );

      const readCount = 6;
      const writeArgs = '{"name":"资料清单"}';
      const finalText = '资料清单已保存。';
      final allowNextResponse = Completer<void>();
      final writes = <Map<String, dynamic>>[];
      final requests = <List<Map<String, dynamic>>>[];
      final server = (await tester.runAsync(() async {
        final host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        host.listen((request) async {
          final body =
              jsonDecode(await utf8.decoder.bind(request).join()) as Map;
          requests.add(
            List<Map<String, dynamic>>.from(body['messages'] as List),
          );
          if (requests.length == 2) {
            await allowNextResponse.future;
          }
          final delta = switch (requests.length) {
            1 => {
              'tool_calls': [
                for (var i = 0; i < readCount; i++)
                  _call('file_read', i, '{"index":$i}'),
              ],
            },
            2 => {
              'tool_calls': [_call('file_write', 0, writeArgs)],
            },
            _ => {'content': finalText},
          };
          request.response.headers.contentType = ContentType(
            'text',
            'event-stream',
            charset: 'utf-8',
          );
          request.response.write(
            'data: ${jsonEncode({
              'choices': [
                {'delta': delta},
              ],
            })}\n\ndata: [DONE]\n\n',
          );
          await request.response.close();
        });
        return host;
      }))!;
      addTearDown(() async {
        if (!allowNextResponse.isCompleted) allowNextResponse.complete();
        await server.close(force: true);
      });

      final providers = OxAppProviders()
        ..upsertProvider(
          OxProviderConfig(
            id: 'sample-models',
            name: '资料服务',
            endpoint: 'http://127.0.0.1:${server.port}/v1',
            models: const ['sample-model'],
            selectedModel: 'sample-model',
          ),
        )
        ..upsertAgent(
          const OxAgentSummary(
            id: 'catalog-agent',
            name: '资料助手',
            providerId: 'sample-models',
          ),
        );
      final runtime = OxChatRuntimeController(
        appProviders: providers,
        seedInitialDemo: false,
        seedCardGreeting: false,
      )..updateActiveSessionBinding(agentId: 'catalog-agent');
      addTearDown(() {
        runtime.dispose();
        providers.dispose();
      });

      providers.toolRegistry
        ..upsert(
          const OxToolSpec(
            name: 'file_read',
            description: '读取资料',
            source: OxToolSource.builtin,
            policy: OxToolPolicy.auto,
          ),
        )
        ..upsert(
          const OxToolSpec(
            name: 'file_write',
            description: '保存清单',
            source: OxToolSource.builtin,
            policy: OxToolPolicy.ask,
          ),
        );
      providers.toolExecutor.registerHandler('file_read', (args) async {
        return '第 ${args['index']} 条资料\n作者与日期\n内容摘要';
      });
      providers.toolExecutor.registerHandler('file_write', (args) async {
        writes.add(args);
        return '已保存 ${args['name']}';
      });

      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: providers.themeController,
            child: ChatWorkbenchPage(
              providers: providers,
              runtime: runtime,
              onOpenToolChain: (_, _) {},
            ),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), '核对资料并保存清单');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('send')));
      await _pumpUntil(tester, () => requests.length == 2);

      final reply = runtime.messages.last;
      expect(
        reply.toolChain.map((step) => step.resolvedOutcome),
        List.filled(readCount, OxToolCallOutcome.success),
      );
      final summary = find.text('读取文件 等 $readCount 步');
      final card = find.byType(OxToolCallCard);
      final collapsedHeight = tester.getSize(card).height;
      await tester.tap(summary);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      final intermediateHeight = tester.getSize(card).height;
      await tester.pumpAndSettle();
      final expandedHeight = tester.getSize(card).height;
      expect(intermediateHeight, greaterThan(collapsedHeight));
      expect(
        intermediateHeight,
        reduced ? expandedHeight : lessThan(expandedHeight),
      );

      allowNextResponse.complete();
      await _pumpUntil(
        tester,
        () => runtime.approvalFor(reply.id)?.tool?.toolName == 'file_write',
      );

      final list = find.ancestor(of: card, matching: find.byType(ListView));
      final position = Scrollable.of(tester.element(card)).position;
      expect(position.extentAfter, closeTo(0, 0.5));
      expect(writes, isEmpty);
      expect(find.byType(OxApprovalPanel), findsOneWidget);
      final allow = find.widgetWithText(OxButton, '批准执行');
      final reject = find.widgetWithText(OxButton, '拒绝');
      expect(
        allow.hitTestable(),
        findsOneWidget,
        reason: '审批位置 ${tester.getRect(allow)}，消息视口 ${tester.getRect(list)}',
      );
      expect(reject.hitTestable(), findsOneWidget);
      expect(find.text('第 7 步等待审批 · 写入文件').hitTestable(), findsOneWidget);
      final args = find.text(writeArgs);
      expect(args.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);

      FocusNode focusOf(Finder finder) => Focus.of(tester.element(finder));
      final details = find.text('查看执行链详情 ›');
      expect(details.hitTestable(), findsOneWidget);
      focusOf(details).requestFocus();
      await tester.pump();
      for (final target in [args, find.text('批准执行'), find.text('拒绝')]) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(FocusManager.instance.primaryFocus, same(focusOf(target)));
      }
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(
        FocusManager.instance.primaryFocus,
        same(focusOf(find.text('批准执行'))),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await _pumpUntil(
        tester,
        () => reply.deliveryState == 'sent' && reply.text == finalText,
      );
      expect(writes, [jsonDecode(writeArgs)]);
      expect(
        requests.last.where((m) => m['role'] == 'tool').last['content'],
        '已保存 资料清单',
      );
      expect(reply.toolChain.last.resolvedOutcome, OxToolCallOutcome.success);
      expect(find.byType(OxApprovalPanel), findsNothing);
      expect(find.text(finalText).hitTestable(), findsOneWidget);
      expect(position.extentAfter, closeTo(0, 0.5));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
