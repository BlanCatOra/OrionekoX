import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

import '../data_migration/synthetic_keyed_vault.dart';

class _Binding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

void main() {
  _Binding();
  const bridge = 'oxs_0000000000000017';
  const native = 'session-terminal';
  late Directory dir;
  late HttpServer host;
  late OxAppProviders providers;
  late OxChatRuntimeController chat;
  late List<String> prompts;
  late String endpoint;
  late int floor;
  late bool available;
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
      final session = {
        'session_id': bridge,
        'native_session': native,
        'harness': 'pi',
        'cwd': '.',
        'model': '',
        'agent': '',
        'turn_count': prompts.length,
      };
      res.headers.contentType = ContentType.json;
      if (path == '/gateway/v1/sessions') {
        res.statusCode = 201;
        res.write(jsonEncode({'ok': true, 'session': session}));
      } else if (path == '/gateway/v1/sessions/$bridge') {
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
            'session_id': bridge,
            'native_session': native,
            'text': 'Phone reply',
          }),
        );
      } else if (path.endsWith('/continuations') && available) {
        reached?.complete();
        await pauseRead?.future;
        final seq = floor + 1;
        final after = int.parse(request.uri.queryParameters['after']!);
        final at = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        res.write(
          jsonEncode({
            'ok': true,
            'session_id': bridge,
            'harness': 'pi',
            'retained_after': floor,
            'next_after': seq,
            'has_more': false,
            'continuations': [
              if (after < seq)
                {
                  'seq': seq,
                  'turn_id': 'bbe42ce5900a42edbba2b616ee550001',
                  'status': 'completed',
                  'created_at': at,
                  'finished_at': at,
                  'user_text': 'Desktop question',
                  'assistant_text': 'Desktop answer',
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
}
