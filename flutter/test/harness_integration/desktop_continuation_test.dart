import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/cross_platform/desktop_continuation_sheet.dart';

import '../data_migration/synthetic_keyed_vault.dart';

class _Binding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

void main() {
  _Binding();
  const bridge = 'oxs_0000000000000017';
  const otherBridge = 'oxs_0000000000000018';
  const native = 'session-terminal';
  const otherNative = 'another-session-terminal';
  const terminalTurn = 'bbe42ce5900a42edbba2b616ee550001';
  const otherTurn = 'bbe42ce5900a42edbba2b616ee550002';
  late Directory dir;
  late HttpServer host;
  late OxAppProviders providers;
  late OxChatRuntimeController chat;
  late List<String> prompts;
  late String endpoint;
  late int floor;
  late bool available;
  late bool separateSessions;
  late int createdSessions;
  late Set<String> liveReplies;
  late bool archivedFailure;
  late List<int> continuationCursors;
  Completer<void>? pauseRead;
  Completer<void>? reached;

  Future<void> openApp() async {
    providers = OxAppProviders(
      persistence: OxPersistenceService(
        filePath: '${dir.path}/settings.json',
        vaultClient: SyntheticKeyedVault(),
      ),
      harnessService: OxHarnessService.withRoot(dir),
    )..ensureBuiltinTools();
    await providers.restoreFromDiskAsync();
    chat = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
  }

  Future<void> send(String prompt) async {
    final done = Completer<void>();
    final before = chat.messages.lastOrNull;
    void changed() {
      final last = chat.messages.lastOrNull;
      if (last != null &&
          !identical(last, before) &&
          !last.isUser &&
          last.deliveryState == 'sent' &&
          chat.activeOperationToken == null &&
          !done.isCompleted) {
        done.complete();
      }
    }

    chat.addListener(changed);
    try {
      expect(await chat.sendMessageWithActiveConfig(prompt), isTrue);
      await done.future.timeout(const Duration(seconds: 5));
    } finally {
      chat.removeListener(changed);
    }
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ox_terminal_');
    host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    endpoint = 'http://127.0.0.1:${host.port}/gateway';
    floor = 0;
    available = true;
    separateSessions = false;
    createdSessions = 0;
    liveReplies = {};
    archivedFailure = false;
    continuationCursors = [];
    prompts = [];
    pauseRead = null;
    reached = null;
    await openApp();
    providers.upsertAgent(
      OxAgentSummary(
        id: 'reader',
        name: 'Reader',
        harness: 'pi',
        harnessEndpoint: endpoint,
        harnessToken: 'test-host-access',
      ),
    );
    chat.createSession('Notes', agentId: 'reader');
    host.listen((request) async {
      final res = request.response;
      final path = request.uri.path;
      final body = await utf8.decoder.bind(request).join();
      const collection = '/gateway/v1/sessions';
      final other = path == collection
          ? separateSessions && createdSessions++ > 0
          : path.startsWith('$collection/$otherBridge');
      final sessionId = other ? otherBridge : bridge;
      final nativeId = other ? otherNative : native;
      final turnId = other ? otherTurn : terminalTurn;
      final session = {
        'session_id': sessionId,
        'native_session': nativeId,
        'harness': 'pi',
        'cwd': '.',
        'model': '',
        'agent': '',
        'turn_count': prompts.length,
      };
      res.headers.contentType = ContentType.json;
      if (path == collection) {
        res.statusCode = 201;
        res.write(jsonEncode({'ok': true, 'session': session}));
      } else if (path == '$collection/$sessionId') {
        res.write(jsonEncode({'ok': true, 'session': session}));
      } else if (path.endsWith('/turns') && request.method == 'POST') {
        prompts.add(jsonDecode(body)['text'] as String);
        res.headers.contentType = ContentType(
          'application',
          'x-ndjson',
          charset: 'utf-8',
        );
        res.writeln(
          jsonEncode({
            'type': 'done',
            'session_id': sessionId,
            'native_session': nativeId,
            'text': 'Phone reply',
          }),
        );
      } else if (path.endsWith('/continuations') && available) {
        reached?.complete();
        await pauseRead?.future;
        final seq = floor + 1;
        final after = int.parse(request.uri.queryParameters['after']!);
        continuationCursors.add(after);
        final at = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        final running = liveReplies.contains(sessionId);
        final answer = other ? 'Another desktop answer' : 'Desktop answer';
        res.write(
          jsonEncode({
            'ok': true,
            'session_id': sessionId,
            'harness': 'pi',
            'retained_after': floor,
            'next_after': running ? after : seq,
            'has_more': false,
            'supports_live_view': true,
            'continuations': [
              if (after < seq)
                {
                  'seq': seq,
                  'turn_id': turnId,
                  'status': running ? 'running' : archivedFailure ? 'failed' : 'completed',
                  'created_at': at,
                  'finished_at': running ? null : at,
                  'user_text': 'Desktop question',
                  'assistant_text': running || archivedFailure ? '' : answer,
                  if (running) 'live_view': other ? 'HGFEDCBA5432' : 'ABCDEFGH2345',
                  if (archivedFailure)
                    'activity': [
                      {'kind': 'tool', 'name': 'FixtureRead', 'status': 'completed'},
                      {'kind': 'tool', 'name': 'FixtureCheck', 'status': 'failed'},
                    ],
                },
            ],
          }),
        );
      } else {
        res.statusCode = 404;
      }
      await res.close();
    });
  });

  tearDown(() async {
    if (pauseRead != null && !pauseRead!.isCompleted) pauseRead!.complete();
    chat.dispose();
    providers.dispose();
    await host.close(force: true);
    await dir.delete(recursive: true);
  });

  test('终端续聊沿用原会话，电脑回合冷启保留，手机续写只发新增正文', () async {
    expect(chat.desktopTarget, isNull);
    await send('Phone question');
    final target = chat.desktopTarget!;
    final handoff = await chat.readDesktopContinuation(target);
    expect(
      handoff.command,
      "python3 tools/ox-harness-bridge.py --chat '$endpoint' --resume $bridge --sync",
    );
    chat.saveDraft('Unsent note');
    chat.setDesktopSync(target, enable: handoff);
    expect(await chat.importDesktopContinuation(handoff), 1);
    expect(
      chat.messages.map((m) => m.text),
      containsAllInOrder(['Phone reply', 'Desktop question', 'Desktop answer']),
    );
    expect(chat.currentDraft, 'Unsent note');
    await providers.persistence!.flush(throwOnError: true);
    chat.dispose();
    providers.dispose();
    await openApp();
    expect(chat.desktopTarget, target);
    expect(chat.desktopSyncEnabled(target), isTrue);
    expect(chat.currentDraft, 'Unsent note');
    final next = await chat.readDesktopContinuation(target);
    expect(next.page.after, 1);
    expect(await chat.importDesktopContinuation(next), 0);
    expect(
      chat.messages.where((m) => m.text == 'Desktop answer'),
      hasLength(1),
    );
    await send('Back on phone');
    expect(prompts.last, 'Back on phone');
  });

  test('主机已清理前段时停下自动接收，手动确认后接收剩余轮次', () async {
    await send('Source');
    floor = 3;
    final target = chat.desktopTarget!;
    final page = await chat.readDesktopContinuation(target);
    chat.setDesktopSync(target, enable: page);
    await expectLater(
      chat.importDesktopContinuation(page, automatic: true),
      throwsA(isA<OxHarnessException>()),
    );
    expect(chat.messages.where((m) => m.text == 'Desktop answer'), isEmpty);
    expect(await chat.importDesktopContinuation(page, acceptGap: true), 1);
  });

  test('慢请求返回前切换对话，晚回内容留在原主机', () async {
    await send('First');
    final target = chat.desktopTarget!;
    reached = Completer<void>();
    pauseRead = Completer<void>();
    final pending = chat.readDesktopContinuation(target);
    await reached!.future;
    chat.createSession('Second', agentId: 'reader');
    pauseRead!.complete();
    await expectLater(pending, throwsA(isA<OxHarnessException>()));
    expect(chat.desktopTarget, isNull);
    expect(chat.messages.where((m) => m.text == 'Desktop answer'), isEmpty);
  });

  test('旧主机提供原有终端命令，自动同步保持关闭', () async {
    available = false;
    await send('First');
    final target = chat.desktopTarget!;
    final handoff = await chat.readDesktopContinuation(target);
    expect(handoff.command, endsWith('--resume $bridge'));
    expect(
      () => chat.setDesktopSync(target, enable: handoff),
      throwsA(isA<OxHarnessException>()),
    );
  });

  test('已配对观看轮次按原会话和轮次核对，晚回时保持已切换的对话', () async {
    separateSessions = true;
    liveReplies.addAll([bridge, otherBridge]);
    providers.upsertAgent(OxAgentSummary(
      id: 'reader',
      name: 'Reader',
      harness: 'pi',
      harnessEndpoint: endpoint,
      harnessToken: 'oxdt_${''.padRight(43, 'A')}',
    ));
    await send('Original conversation');
    final targetA = chat.desktopTarget!;
    final watchA = (await chat.readDesktopContinuation(targetA)).liveWatch!;
    chat.createSession('Another conversation', agentId: 'reader');
    await send('Another conversation');
    final targetB = chat.desktopTarget!;
    final watchB = (await chat.readDesktopContinuation(targetB)).liveWatch!;
    expect(
      (watchA.bridge, watchA.turnId, watchA.seq, watchA.paired),
      (bridge, terminalTurn, 1, true),
    );
    expect(
      (watchB.bridge, watchB.turnId, watchB.seq, watchB.paired),
      (otherBridge, otherTurn, 1, true),
    );

    liveReplies.clear();
    expect(await chat.confirmWatchedDesktopTurn(watchB, call: OxHarnessCall()), isNull);
    expect(chat.highlightedMessageId, isNull);
    expect(chat.messages.where((row) => row.text == 'Another desktop answer'), isEmpty);
    final completedB = await chat.readDesktopContinuation(targetB);
    expect(await chat.importDesktopContinuation(completedB), 1);
    final replyB = chat.messages.singleWhere((row) => row.text == 'Another desktop answer');
    expect(await chat.confirmWatchedDesktopTurn(watchB, call: OxHarnessCall()), replyB.id);
    await expectLater(
      chat.confirmWatchedDesktopTurn(watchA, call: OxHarnessCall()),
      throwsA(isA<OxHarnessException>()),
    );

    chat.switchSession(targetA.owner);
    final mismatchedTurn = (
      target: targetA,
      bridge: bridge,
      turnId: watchB.turnId,
      seq: watchA.seq,
      code: watchA.code,
      paired: watchA.paired,
    );
    await expectLater(
      chat.confirmWatchedDesktopTurn(mismatchedTurn, call: OxHarnessCall()),
      throwsA(isA<OxHarnessException>()),
    );
    expect(await chat.confirmWatchedDesktopTurn(watchA, call: OxHarnessCall()), isNull);
    reached = Completer<void>();
    pauseRead = Completer<void>();
    final pending = expectLater(
      chat.confirmWatchedDesktopTurn(watchA, call: OxHarnessCall()),
      throwsA(isA<OxHarnessException>()),
    );
    await reached!.future;
    chat.switchSession(targetB.owner);
    pauseRead!.complete();
    await pending;
    expect(chat.desktopTarget, targetB);
    expect(chat.highlightedMessageId, isNull);
    expect(chat.messages.where((row) => row.text == 'Desktop answer'), isEmpty);
  });

  testWidgets('已接续的失败回执可从原对话重新读取，接续游标保持原值', (tester) async {
    archivedFailure = true;
    providers.upsertAgent(OxAgentSummary(
      id: 'reader',
      name: 'Reader',
      harness: 'pi',
      harnessEndpoint: endpoint,
      harnessToken: 'oxdt_${''.padRight(43, 'A')}',
    ));
    await tester.runAsync(() async {
      await send('Phone question');
      final target = chat.desktopTarget!;
      final first = await chat.readDesktopContinuation(target);
      expect(first.page.turns.single.status, 'failed');
      expect(await chat.importDesktopContinuation(first), 0);
      expect((await chat.readDesktopContinuation(target)).page.after, 1);
    });
    final origin = chat.desktopTarget!;
    await tester.pumpWidget(OxThemeScope(
      tokens: OxThemes.paperInk,
      child: MaterialApp(home: Scaffold(body: Builder(
        builder: (context) => OxButton(
          label: '打开接续',
          onPressed: () => showDesktopContinuation(context, chat, origin),
        ),
      ))),
    ));

    Future<void> tapAndWait(String button, String visible) async {
      final item = find.widgetWithText(OxButton, button);
      await tester.ensureVisible(item);
      await tester.runAsync(() => tester.tap(item));
      final label = find.text(visible);
      for (var i = 0; i < 50 && label.evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(label, findsOneWidget);
      await tester.pumpAndSettle();
    }

    await tapAndWait('打开接续', '查看保留的失败轮次');
    expect(continuationCursors.last, 1);
    await tapAndWait('查看保留的失败轮次', '第 1 轮失败');
    expect(find.text('FixtureRead · 已完成'), findsOneWidget);
    expect(find.text('FixtureCheck · 失败'), findsOneWidget);
    expect(continuationCursors.last, 0);
    expect(find.text('确认已结束的轮次'), findsNothing);
    await tapAndWait('返回接续', '已同步至最新');
    expect(continuationCursors.last, 1);
    expect(chat.messages.map((row) => row.text), ['Phone question', 'Phone reply']);
  });
}
