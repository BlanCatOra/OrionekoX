import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/features/cross_platform/remote_conversations.dart';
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
  const bridge = 'oxs_0000000000000032',
      native = 'native-notebook',
      cwd = '/notebook';
  final stamp = 'a' * 64, handle = 'b' * 32;
  late Directory dir;
  late HttpServer host;
  late OxAppProviders providers;
  late OxChatRuntimeController chat;
  late Map<String, dynamic> session;
  late List<Map> turns;
  late List<String> paths;
  var previewChanged = false;

  Future<void> open() async {
    providers = OxAppProviders(
      harnessService: OxHarnessService.withRoot(dir),
      persistence: OxPersistenceService(
        filePath: '${dir.path}/state.json',
        vaultClient: SyntheticKeyedVault(),
      ),
    );
    await providers.restoreFromDiskAsync();
    chat = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ox-cli-library-');
    host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    paths = [];
    turns = [];
    previewChanged = false;
    session = {
      'session_id': bridge,
      'native_session': native,
      'harness': 'agy',
      'cwd': cwd,
      'model': 'cli-native-model',
      'agent': '',
      'terminal_sync': false,
      'native_adopted': true,
    };
    host.listen((req) async {
      final path = req.uri.path;
      paths.add(path);
      final res = req.response;
      if (req.headers.value(HttpHeaders.authorizationHeader) !=
          'Bearer local-fixture') {
        res.statusCode = 401;
        await res.close();
        return;
      }
      final prefix = '/v1/backends/${session['harness']}/native-sessions/';
      final raw = await utf8.decoder.bind(req).join();
      final body = raw.isEmpty ? {} : jsonDecode(raw) as Map;
      var reply = <String, dynamic>{
        'ok': true,
        'backend': session['harness'],
        'cwd': cwd,
      };
      if (path.startsWith(prefix) && body['cwd'] != cwd) {
        res.statusCode = 403;
      } else if (path == '${prefix}capabilities') {
        reply.addAll({'state': 'available', 'load': true, 'list': true});
      } else if (path == '${prefix}list') {
        reply.addAll({
          'sessions': [
            {
              'native_session': native,
              'title': '夜间书目',
              'selection': handle,
              'updated_at': '',
            },
          ],
          'next_cursor': '',
        });
      } else if (path == '${prefix}preview' && body['selection'] == handle) {
        reply.addAll({
          'native_session': native,
          'title': '夜间书目',
          'model': 'cli-native-model',
          'receipt': stamp,
          'messages': [
            {'role': 'assistant', 'text': '开场文字'},
            {'role': 'user', 'text': '原生问题'},
            {'role': 'user', 'text': '另一条用户消息'},
            {'role': 'assistant', 'text': '原生答复'},
          ],
        });
      } else if (path == '${prefix}adopt' &&
          body['selection'] == handle &&
          body['receipt'] == stamp) {
        if (previewChanged) {
          res.statusCode = 409;
          reply = {'ok': false, 'code': 'native_preview_changed'};
        } else {
          reply['session'] = session;
        }
      } else if (path == '/v1/sessions/$bridge') {
        reply = {'ok': true, 'session': session};
      } else if (path == '/v1/sessions/$bridge/turns') {
        turns.add(body);
        res.writeln(
          jsonEncode({
            'type': 'done',
            'session_id': bridge,
            'native_session': native,
            'text': '电脑继续回复',
          }),
        );
        await res.close();
        return;
      } else {
        res.statusCode = 404;
      }
      res.write(jsonEncode(reply));
      await res.close();
    });
    await open();
    providers.upsertAgent(
      OxAgentSummary(
        id: 'desk',
        name: '远端 AGY',
        harness: 'agy',
        harnessEndpoint: 'http://127.0.0.1:${host.port}',
        harnessCwd: cwd,
        harnessModel: 'phone-profile-model',
        harnessToken: 'local-fixture',
      ),
    );
    chat.saveDraft('留在原对话里的草稿');
    chat.flushDraftNow();
  });
  tearDown(() async {
    chat.dispose();
    providers.dispose();
    await host.close(force: true);
    await dir.delete(recursive: true);
  });
  Future<OxNativeSessionPreview> browse() async {
    final page = await chat.listNativeConversations(
      'desk',
      call: OxHarnessCall(),
    );
    expect(page.nextCursor, isEmpty);
    return chat.previewNativeConversation(
      'desk',
      page.entries.single,
      cwd: page.cwd,
      call: OxHarnessCall(),
    );
  }

  Future<void> waitForTurn(String owner) async {
    final finished = Completer<void>();
    void observe() {
      if (chat.messagesOf(owner).last.deliveryState != 'streaming' &&
          !finished.isCompleted)
        finished.complete();
    }

    chat.addListener(observe);
    try {
      observe();
      await finished.future.timeout(const Duration(seconds: 8));
    } finally {
      chat.removeListener(observe);
    }
  }

  testWidgets('已接入的 CLI 会话可直接从设备打开，续聊后保留唯一入口', (tester) async {
    final owner = await tester.runAsync(
      () async => chat.acceptNativeConversation(
        'desk',
        await browse(),
        call: OxHarnessCall(),
      ),
    );
    expect(owner, isNotNull);
    await tester.pumpWidget(
      OxThemeScope(
        tokens: OxThemes.paperInk,
        child: MaterialApp(
          home: Scaffold(
            body: OxRemoteConversations(
              runtime: chat,
              providers: providers,
              onOpen: (_) {},
              onOpenSession: chat.switchSession,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('已接入'), findsOneWidget);
    expect(find.text('暂无远程会话'), findsNothing);
    await tester.tap(find.text('夜间书目'));
    expect(chat.activeSessionId, owner);
    await tester.runAsync(() async {
      await chat.sendMessageWithActiveConfig('手机新问题');
      await waitForTurn(owner!);
    });
    await tester.pumpAndSettle();
    expect(find.text('夜间书目'), findsOneWidget);
    expect(find.text('已完成'), findsOneWidget);
  });

  test('从原 CLI 历史接入、冷启和续聊，保留顺序并只发新输入', () async {
    final original = chat.activeSessionId;
    final preview = await browse();
    expect(chat.sessions, hasLength(1));
    final owner = await chat.acceptNativeConversation(
      'desk',
      preview,
      call: OxHarnessCall(),
    );
    expect(chat.currentDraft, '留在原对话里的草稿');
    expect(chat.activeSessionId, original);
    final imported = chat.messagesOf(owner);
    expect(imported.map((m) => m.isUser), [false, true, true, false]);
    expect(imported.map((m) => m.createdAtMs), everyElement(0));
    expect(imported.map((m) => m.text), ['开场文字', '原生问题', '另一条用户消息', '原生答复']);
    expect(turns, isEmpty);
    chat.switchSession(owner);
    await providers.persistence!.flush(throwOnError: true);
    chat.dispose();
    providers.dispose();
    await open();
    expect(chat.activeEffectiveModel, 'cli-native-model');
    expect(await chat.sendMessageWithActiveConfig('手机上新的提问'), isTrue);
    await waitForTurn(owner);
    expect(
      chat.messagesOf(owner).last.text,
      '电脑继续回复',
      reason: chat.messagesOf(owner).last.deliveryState,
    );
    expect(turns.single['text'], '手机上新的提问');
    expect(
      turns.single.keys.toSet().intersection({
        'system',
        'history',
        'memory_context',
        'terminal_receipt',
        'model',
      }),
      isEmpty,
    );
    expect(
      await chat.acceptNativeConversation(
        'desk',
        await browse(),
        call: OxHarnessCall(),
      ),
      owner,
    );
    expect(chat.messagesOf(owner), hasLength(6));
    expect(chat.sessions, hasLength(2));
    expect(
      paths.where((p) => p == '/v1/sessions' || p.endsWith('/continuations')),
      isEmpty,
    );
  });
  test('Codex 从所选工作目录接入原 thread 并沿用 CLI 模型', () async {
    session['harness'] = 'codex';
    providers.upsertAgent(
      providers.activeAgentById('desk')!.copyWith(harness: 'codex'),
    );
    final owner = await chat.acceptNativeConversation(
      'desk',
      await browse(),
      call: OxHarnessCall(),
    );
    chat.switchSession(owner);
    expect(chat.activeEffectiveModel, 'cli-native-model');
    await chat.sendMessageWithActiveConfig('续问同一个 thread');
    await waitForTurn(owner);
    expect(turns.single['text'], '续问同一个 thread');
    expect(
      paths
          .where((p) => p.startsWith('/v1/backends/'))
          .every((p) => p.startsWith('/v1/backends/codex/')),
      isTrue,
    );
  });

  test('预览更新和接入后原生 ID 改变，各自保留原对话', () async {
    final preview = await browse();
    previewChanged = true;
    await expectLater(
      chat.acceptNativeConversation('desk', preview, call: OxHarnessCall()),
      throwsA(isA<OxHarnessException>()),
    );
    expect(chat.sessions, hasLength(1));
    previewChanged = false;
    final owner = await chat.acceptNativeConversation(
      'desk',
      await browse(),
      call: OxHarnessCall(),
    );
    chat.switchSession(owner);
    session['native_session'] = 'another-notebook';
    await chat.sendMessageWithActiveConfig('继续原本的笔记');
    await waitForTurn(owner);
    expect(turns, isEmpty);
    expect(chat.messagesOf(owner).last.deliveryState, 'failed');
    expect(paths.where((p) => p == '/v1/sessions'), isEmpty);
  });
}
