import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/services/chat_features/ox_reply_split.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/widgets/ox_tool_call_card.dart';

class _LocalStreamBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

void main() {
  _LocalStreamBinding();
  for (final (size, reduced, reading) in const [
    (Size(390, 844), true, true),
    (Size(1024, 768), false, true),
    (Size(390, 844), false, false),
    (Size(1024, 768), true, false),
  ]) {
    testWidgets('流式正文追加、工具参数和待确认卡保持阅读位置（${size.width}，上翻 $reading）', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      final app = OxAppProviders();
      final chat = OxChatRuntimeController(
        appProviders: app,
        seedInitialDemo: false,
        seedCardGreeting: false,
        resumeHarness: false,
      );
      addTearDown(chat.dispose);
      addTearDown(app.dispose);
      final append = Completer<void>();
      final tool = Completer<void>();
      final approve = Completer<void>();
      final next = Completer<void>();
      final finish = Completer<void>();
      final paragraphs = [for (var i = 1; i <= 50; i++) '巡查记录 $i：设备与档案均已核对。'];
      final body = paragraphs.join('\n\n');
      var requests = 0;
      final server = (await tester.runAsync(() async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) async {
          await request.drain<void>();
          final number = ++requests;
          final res = request.response..bufferOutput = false;
          res.headers.contentType = ContentType(
            'text',
            'event-stream',
            charset: 'utf-8',
          );
          Future<void> frame(
            Map<String, Object?> delta, [
            String? reason,
          ]) async {
            res.write(
              'data: ${jsonEncode({
                'choices': [
                  {'delta': delta, if (reason != null) 'finish_reason': reason},
                ],
              })}\n\n',
            );
            await res.flush();
          }

          if (number == 1) {
            await frame({'content': body});
            await append.future;
            await frame({'content': '\n\n随后检查了各楼层的设备编号。'});
            await tool.future;
            await frame({
              'tool_calls': [
                {
                  'index': 0,
                  'id': 'review',
                  'type': 'function',
                  'function': {'name': 'file_write', 'arguments': '{"name":'},
                },
              ],
            });
            await approve.future;
            await frame({
              'tool_calls': [
                {
                  'index': 0,
                  'function': {'arguments': '"巡查记录"}'},
                },
              ],
            }, 'tool_calls');
          } else {
            await next.future;
            await frame({'content': '\n\n补充记录：已检查交班清单。'});
            await finish.future;
            await frame({}, 'stop');
          }
          res.write('data: [DONE]\n\n');
          await res.close();
        });
        return server;
      }))!;
      addTearDown(() async {
        for (final gate in [append, tool, approve, next, finish]) {
          if (!gate.isCompleted) gate.complete();
        }
        await server.close(force: true);
      });
      app.upsertProvider(
        OxProviderConfig(
          id: 'review',
          name: '巡查服务',
          endpoint: 'http://127.0.0.1:${server.port}/v1',
          models: const ['review'],
          selectedModel: 'review',
          authType: 'none',
        ),
      );
      app.upsertAgent(
        const OxAgentSummary(id: 'checker', name: '档案助手', providerId: 'review'),
      );
      app.toolRegistry.upsert(
        const OxToolSpec(
          name: 'file_write',
          description: '写入记录',
          source: OxToolSource.builtin,
          policy: OxToolPolicy.ask,
        ),
      );
      chat.createSession('设备巡查', agentId: 'checker');
      await tester.pumpWidget(
        MaterialApp(
          home: OxMotionScope(
            config: OxMotionConfig(reduceMotion: reduced),
            child: OxThemeHost(
              controller: app.themeController,
              child: ChatWorkbenchPage(providers: app, runtime: chat),
            ),
          ),
        ),
      );
      await tester.runAsync(() async {
        unawaited(chat.sendMessageWithActiveConfig('逐项整理巡查记录。'));
      });
      void Function()? sampleFrame;
      Future<void> paint() async {
        await tester.pump(const Duration(milliseconds: 16));
        sampleFrame?.call();
      }

      Future<void> observe(bool Function() ready) async {
        final deadline = DateTime.now().add(const Duration(seconds: 6));
        while (!ready() && DateTime.now().isBefore(deadline)) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)),
          );
          await paint();
        }
        expect(ready(), isTrue, reason: chat.lastErrorMessage);
        for (var i = 0; i < 22; i++) {
          await paint();
        }
      }

      await observe(() => chat.messages.lastOrNull?.text == body);
      final reply = chat.messages.last;
      final list = find.byType(ListView);
      final latest = find
          .byKey(const ValueKey('chat_scroll_to_latest_fab'))
          .hitTestable();
      final scroll = tester
          .state<ScrollableState>(
            find.descendant(of: list, matching: find.byType(Scrollable)).first,
          )
          .position;
      expect(scroll.extentAfter, closeTo(0, 0.5));
      if (reading) {
        if (size.width < 500) {
          await tester.timedDrag(
            list,
            const Offset(0, 360),
            const Duration(milliseconds: 700),
          );
        } else {
          await tester.sendEventToBinding(
            PointerScrollEvent(
              kind: PointerDeviceKind.mouse,
              position: tester.getCenter(list),
              scrollDelta: const Offset(0, -360),
            ),
          );
        }
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump();
        expect(latest, findsOneWidget);
      }
      Finder paragraph(String text) =>
          find.text(text, findRichText: true).first;
      final line = paragraphs.firstWhere((text) {
        final y = tester.getTopLeft(paragraph(text)).dy;
        return y > size.height * 0.32 && y < size.height * 0.66;
      });
      final firstY = tester.getTopLeft(paragraph(line)).dy;
      final framePositions = <double>[];
      if (reading) {
        sampleFrame = () =>
            framePositions.add(tester.getTopLeft(paragraph(line)).dy);
      }
      append.complete();
      await observe(() => reply.text.contains('楼层'));
      final continuedY = tester.getTopLeft(paragraph(line)).dy;
      if (!reading) expect(scroll.extentAfter, closeTo(0, 0.5));
      tool.complete();
      await observe(() => reply.toolChain.isNotEmpty);
      final toolY = tester.getTopLeft(paragraph(line)).dy;
      expect(find.byType(OxToolCallCard), findsOneWidget);
      if (!reading) expect(scroll.extentAfter, closeTo(0, 0.5));
      approve.complete();
      await observe(() => chat.approvalFor(reply.id)?.tool != null);
      expect(find.byType(OxToolCallCard), findsOneWidget);
      final pendingY = tester.getTopLeft(paragraph(line)).dy;
      sampleFrame = null;
      if (!reading) expect(scroll.extentAfter, closeTo(0, 0.5));
      if (reading) {
        expect(latest, findsOneWidget);
        await tester.tap(latest);
        if (reduced) expect(scroll.extentAfter, closeTo(0, 0.5));
        for (var i = 0; i < 60; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
      }
      await tester.runAsync(() async {
        chat.approvalFor(reply.id)!.decide(OxApprovalStatus.rejected);
      });
      await observe(
        () =>
            requests == 2 &&
            reply.toolChain.last.resolvedOutcome == OxToolCallOutcome.rejected,
      );
      expect(find.byType(OxToolCallCard), findsOneWidget);
      next.complete();
      await observe(() => reply.text.contains('交班清单'));
      expect(find.text(line, findRichText: true), findsNothing);
      finish.complete();
      await observe(() => reply.deliveryState == 'sent');
      expect(scroll.extentAfter, closeTo(0, 0.5));
      expect(latest, findsNothing);
      expect(paragraph('补充记录：已检查交班清单。').hitTestable(), findsOneWidget);
      if (reading) {
        expect(
          [continuedY, toolY, pendingY, ...framePositions],
          everyElement(closeTo(firstY, 1)),
          reason: '同一段正文应留在原阅读行',
        );
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
  for (final reading in [true, false]) {
    testWidgets('下一组切句到时保留上翻或贴底状态（上翻 $reading）', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final app = OxAppProviders();
      final chat = OxChatRuntimeController(
        appProviders: app,
        seedInitialDemo: false,
        seedCardGreeting: false,
        resumeHarness: false,
      );
      addTearDown(chat.dispose);
      addTearDown(app.dispose);
      final parts = [
        for (var index = 1; index <= 45; index++) '编号 $index：已核对。',
      ];
      final due = DateTime.now().add(const Duration(milliseconds: 2000));
      chat.messages.add(
        OxChatMessage(
          id: 'scheduled',
          isUser: false,
          text: parts.join('\n'),
          replySegments: [
            for (var index = 0; index < parts.length; index++)
              OxReplySegment(
                parts[index],
                index < 30 ? 0 : due.millisecondsSinceEpoch,
              ),
          ],
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: OxMotionScope(
            config: const OxMotionConfig(reduceMotion: true),
            child: OxThemeHost(
              controller: app.themeController,
              child: ChatWorkbenchPage(runtime: chat, providers: app),
            ),
          ),
        ),
      );
      await tester.pump();
      final list = find.byType(ListView);
      final latest = find
          .byKey(const ValueKey('chat_scroll_to_latest_fab'))
          .hitTestable();
      final scroll = tester
          .state<ScrollableState>(
            find.descendant(of: list, matching: find.byType(Scrollable)).first,
          )
          .position;
      expect(scroll.extentAfter, closeTo(0, 0.5));
      if (reading) {
        await tester.sendEventToBinding(
          PointerScrollEvent(
            kind: PointerDeviceKind.mouse,
            position: tester.getCenter(list),
            scrollDelta: const Offset(0, -320),
          ),
        );
        await tester.pump();
        expect(latest, findsOneWidget);
      }
      final visible = parts
          .take(30)
          .map((s) => find.text(s, findRichText: true).first)
          .firstWhere((f) => tester.getTopLeft(f).dy > 260);
      final y = tester.getTopLeft(visible).dy;
      expect(find.text(parts.last, findRichText: true), findsNothing);
      final wait = due.difference(DateTime.now());
      if (!wait.isNegative)
        await tester.runAsync(
          () => Future<void>.delayed(wait + const Duration(milliseconds: 20)),
        );
      await tester.pump(const Duration(milliseconds: 2100));
      await tester.pump();
      expect(find.text(parts.last, findRichText: true), findsWidgets);
      if (reading) {
        expect(tester.getTopLeft(visible).dy, closeTo(y, 0.5));
        expect(latest, findsOneWidget);
        await tester.tap(latest);
        await tester.pump();
      }
      expect(scroll.extentAfter, closeTo(0, 0.5));
      expect(latest, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
