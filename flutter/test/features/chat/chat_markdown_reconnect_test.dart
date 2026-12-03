import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';

const _bridge = 'oxs_0000000000000036';
const _remoteTurn = '0123456789abcdef0123456789abcdef';
const _turnPath = '/v1/sessions/$_bridge/turns';
const _start = '步道路况记录';
const _tail = '\n\n补记：木栈道已开放。';
const _reconnecting = '正在重连远端…';
final _head = [
  '# $_start',
  for (var i = 1; i <= 28; i++) '第 $i 段：沿河步道可通行，沿途有指路标记。',
].join('\n\n');
final _previewActions = find.byTooltip('查看 Markdown 原文');
final _sheet = find
    .ancestor(of: _previewActions, matching: find.byType(Column))
    .first;

Finder _previewText(String text) =>
    find.descendant(of: _sheet, matching: find.text(text, findRichText: true));

class _Host {
  _Host(this.server, {required this.disconnect}) {
    server.listen(_handle);
  }

  final HttpServer server;
  final bool disconnect;
  final afterInitial = Completer<void>();
  final showTail = Completer<void>();
  final finish = Completer<void>();
  final partialEventSent = Completer<void>();
  final cursors = <String?>[];
  int submissions = 0;
  int unavailable = 0;

  String _event(int sequence, String type, [String? text]) => jsonEncode({
    'session_id': _bridge,
    'event_seq': sequence,
    'type': type,
    if (text != null) 'text': text,
    if (type == 'done') 'native_session': 'walking-notes',
  });

  void _startStream(HttpResponse out) {
    out.bufferOutput = false;
    out.headers.contentType = ContentType(
      'application',
      'x-ndjson',
      charset: 'utf-8',
    );
    out.headers.set('x-ox-turn-id', _remoteTurn);
  }

  Future<void> _endStream(HttpResponse out) async {
    await finish.future;
    out.writeln(_event(3, 'done'));
  }

  Future<void> _handle(HttpRequest request) async {
    await request.drain<void>();
    final out = request.response;
    final path = request.uri.path;
    if (request.method == 'POST' && path == '/v1/sessions') {
      out.statusCode = HttpStatus.created;
      out.headers.contentType = ContentType.json;
      out.write(
        jsonEncode({
          'ok': true,
          'session': {'session_id': _bridge, 'native_session': ''},
        }),
      );
    } else if (request.method == 'POST' && path == _turnPath) {
      submissions++;
      _startStream(out);
      out.writeln(_event(1, 'text', _head));
      await out.flush();
      await afterInitial.future;
      if (!disconnect) {
        out.writeln(_event(2, 'text', _tail));
        await out.flush();
        await _endStream(out);
      }
    } else if (request.method == 'GET' && path == '$_turnPath/$_remoteTurn') {
      cursors.add(request.uri.queryParameters['after']);
      if (cursors.length == 1) {
        unavailable++;
        out.statusCode = HttpStatus.serviceUnavailable;
      } else {
        _startStream(out);
        out.write(_event(2, 'text', _tail));
        await out.flush();
        partialEventSent.complete();
        await showTail.future;
        out.writeln();
        await out.flush();
        await _endStream(out);
      }
    } else {
      out.statusCode = HttpStatus.notFound;
    }
    await out.close();
  }

  Future<void> close() async {
    for (final gate in [afterInitial, showTail, finish]) {
      if (!gate.isCompleted) gate.complete();
    }
    await server.close(force: true);
  }
}

Future<void> _until(WidgetTester tester, bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!condition() && DateTime.now().isBefore(deadline)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 16)),
    );
    await tester.pump(const Duration(milliseconds: 30));
  }
  expect(condition(), isTrue);
  await tester.pump(const Duration(milliseconds: 180));
}

void main() {
  for (final disconnect in [true, false]) {
    testWidgets(disconnect ? '整轮预览跟随原回复的断流、续接与完成' : '普通流式预览持续生成到原轮完成', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(440, 900);
      addTearDown(tester.view.reset);
      final directory = Directory.systemTemp.createTempSync(
        'ox-reply-preview-',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final host = (await tester.runAsync(
        () async => _Host(
          await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
          disconnect: disconnect,
        ),
      ))!;
      addTearDown(host.close);
      final disk = OxPersistenceService(
        filePath: '${directory.path}/state.json',
      );
      final providers =
          OxAppProviders(
            persistence: disk,
            harnessService: OxHarnessService.fromStatePath(disk.filePath),
          )..upsertAgent(
            OxAgentSummary(
              id: 'trail-reader',
              name: '步道记录员',
              harness: 'claude',
              harnessEndpoint: 'http://127.0.0.1:${host.server.port}',
              harnessAuthType: 'none',
              harnessCwd: directory.path,
            ),
          );
      addTearDown(providers.dispose);
      final runtime = OxChatRuntimeController(
        appProviders: providers,
        persistence: disk,
        seedInitialDemo: false,
        seedCardGreeting: false,
        resumeHarness: false,
      );
      addTearDown(runtime.dispose);
      final session = runtime.createSession('沿河步道', agentId: 'trail-reader');
      await tester.pumpWidget(
        MaterialApp(
          home: OxMotionScope(
            config: const OxMotionConfig(reduceMotion: true),
            child: OxThemeHost(
              controller: providers.themeController,
              child: Scaffold(
                body: ChatWorkbenchPage(providers: providers, runtime: runtime),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      late Future<bool> submitted;
      await tester.runAsync(() async {
        submitted = HttpOverrides.runWithHttpOverrides(
          () => runtime.sendMessageWithActiveConfig('整理沿河步道记录'),
          _LoopbackHttp(),
        );
      });
      await _until(tester, () => runtime.activeStreamingReply?.text == _head);
      final original = runtime.activeStreamingReply!;
      final replyId = original.id;
      final turnId = original.turnId;
      expect(original.replyRules, isNull);
      final opener = find.widgetWithText(OxButton, 'Markdown 预览');
      await tester.ensureVisible(opener);
      await tester.pump();
      expect(opener.hitTestable(), findsOneWidget);
      await tester.tap(opener);
      await _until(tester, () => _previewActions.evaluate().isNotEmpty);
      expect(_previewText('生成中'), findsOneWidget);
      expect(_previewText(_start), findsOneWidget);
      expect(find.byTooltip('保存为作品'), findsNothing);

      final scroll = find.descendant(
        of: _sheet,
        matching: find.byType(SingleChildScrollView),
      );
      ScrollPosition readingPosition() =>
          tester.widget<SingleChildScrollView>(scroll).controller!.position;
      await tester.timedDrag(
        scroll,
        const Offset(0, -150),
        const Duration(milliseconds: 450),
      );
      await tester.pump(const Duration(milliseconds: 500));
      final readingOffset = readingPosition().pixels;
      expect(readingOffset, greaterThan(0));
      expect(readingPosition().extentAfter, greaterThan(2));

      host.afterInitial.complete();
      if (disconnect) {
        await _until(
          tester,
          () => runtime.isHarnessReconnecting && host.unavailable == 1,
        );
        final inComposer = find.descendant(
          of: find.byType(ChatWorkbenchPage),
          matching: find.text(_reconnecting),
        );
        expect(inComposer, findsOneWidget);
        expect(_previewText(_reconnecting), findsOneWidget);
        expect(_previewText('生成中'), findsNothing);
        expect(runtime.activeStreamingReply, same(original));
        expect(original.text, _head);
        expect(_previewText(_start), findsOneWidget);
        expect(readingPosition().pixels, closeTo(readingOffset, 0.5));

        await _until(tester, () => host.partialEventSent.isCompleted);
        expect(_previewText(_reconnecting), findsOneWidget);
        expect(_previewText('生成完成'), findsNothing);
        expect(original.text, _head);
        expect(find.byTooltip('保存为作品'), findsNothing);
        host.showTail.complete();
      }

      await _until(
        tester,
        () => original.text == _head + _tail && !runtime.isHarnessReconnecting,
      );
      expect(runtime.activeStreamingReply, same(original));
      expect(_previewText(_reconnecting), findsNothing);
      expect(_previewText('生成中'), findsOneWidget);
      expect(
        find.descendant(
          of: _sheet,
          matching: find.textContaining(_tail.trim(), findRichText: true),
        ),
        findsOneWidget,
      );
      expect(_previewText('生成完成'), findsNothing);
      expect(readingPosition().pixels, closeTo(readingOffset, 0.5));
      expect(find.byTooltip('保存为作品'), findsNothing);
      host.finish.complete();
      await _until(tester, () => original.deliveryState == 'sent');
      await tester.runAsync(() async {
        expect(await submitted.timeout(const Duration(seconds: 4)), isTrue);
      });
      expect(_previewText('生成完成'), findsOneWidget);
      expect(find.byTooltip('保存为作品'), findsOneWidget);
      expect(readingPosition().pixels, closeTo(readingOffset, 0.5));
      expect(host.submissions, 1);
      expect(host.cursors, disconnect ? ['1', '1'] : <String>[]);
      expect(runtime.messages.where((message) => !message.isUser), [original]);
      final saved = OxPersistenceService(filePath: disk.filePath).loadSync();
      final persisted = (saved['chatMessages'][session.id] as List).last;
      expect(
        (
          persisted['id'],
          persisted['turnId'],
          persisted['text'],
          persisted['deliveryState'],
        ),
        (replyId, turnId, _head + _tail, 'sent'),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    }, variant: const TargetPlatformVariant({TargetPlatform.android}));
  }
}

class _LoopbackHttp extends HttpOverrides {}
