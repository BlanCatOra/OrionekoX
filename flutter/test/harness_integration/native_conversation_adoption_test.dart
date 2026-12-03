import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart' show OxListTile, OxSheet, OxTextField;
import 'package:orionekox/features/cross_platform/remote_conversations.dart';
import 'package:orionekox/features/cross_platform/native_conversation_reader.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/main.dart';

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
  late List<String> nativeDirectories;
  var previewChanged = false;
  var browseOnly = false;
  var previewTitle = '夜间书目';
  var previewRevision = stamp;
  late List<Map<String, String>> nativeRows;
  var secondPage = false;
  FutureOr<Map<String, dynamic>> Function(HttpResponse, Map)? catalog;
  var hostDefaultCwd = cwd;
  late Set<String> catalogRoots;
  Completer<void>? previewEntered, releasePreview;

  Future<void> open() async {
    providers = OxAppProviders(
      harnessService: OxHarnessService.withRoot(
        dir,
        transport: OxHarnessTransport(
          resolveDesktop: (directory) async {
            expect(directory, cwd);
            return (endpoint: 'http://127.0.0.1:${host.port}', token: 'local-fixture');
          },
          resolveContainer: () async => (
            endpoint: 'http://127.0.0.1:${host.port}', token: 'local-fixture',
          ),
        ),
      ),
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
    nativeDirectories = [];
    turns = [];
    previewChanged = false;
    browseOnly = false;
    previewTitle = '夜间书目';
    previewRevision = stamp;
    secondPage = false;
    catalog = null;
    hostDefaultCwd = cwd;
    catalogRoots = {cwd};
    previewEntered = releasePreview = null;
    nativeRows = [
      {'role': 'assistant', 'text': '开场文字'},
      {'role': 'user', 'text': '原生问题'},
      {'role': 'user', 'text': '另一条用户消息'},
      {'role': 'assistant', 'text': '原生答复'},
    ];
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
      if (path.startsWith(prefix)) nativeDirectories.add(body['cwd'] as String);
      var reply = <String, dynamic>{
        'ok': true,
        'backend': session['harness'],
        'cwd': cwd,
      };
      final requestedCwd = body['cwd'] == '' ? hostDefaultCwd : body['cwd'];
      if (path.startsWith(prefix) && !catalogRoots.contains(requestedCwd)) {
        res.statusCode = 403;
      } else if (path == '${prefix}capabilities') {
        reply.addAll({'state': 'available', 'load': true, 'list': true});
      } else if (path == '${prefix}list' && catalog != null) {
        reply.addAll(await catalog!(res, body));
      } else if (path == '${prefix}list') {
        final more = secondPage && body['cursor'] == null;
        reply.addAll({
          'sessions': [
            {
              'native_session': more ? 'another-notebook' : native,
              'title': '夜间书目',
              'selection': secondPage ? (more ? 'c' : 'd') * 32 : handle,
              'updated_at': '',
            },
          ],
          'next_cursor': more ? 'e' * 32 : '',
        });
      } else if (path == '${prefix}preview' &&
          body['selection'] == (secondPage ? 'd' * 32 : handle)) {
        previewEntered?.complete();
        await releasePreview?.future;
        reply.addAll({
          'native_session': native,
          'title': previewTitle,
          'model': 'cli-native-model',
          if (browseOnly) ...{'browse_only': true, 'adopt': false}
          else 'receipt': previewRevision,
          'messages': nativeRows,
          if (session['harness'] == 'claude' &&
              session['transport'] == 'print-session')
            'adopt': true,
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
        final multipart = body['text'] == '核对目录';
        final parts = multipart ? ['我先核对目录。', '目录已经核对。'] : ['电脑继续回复'];
        nativeRows.addAll([
          {'role': 'user', 'text': body['text']},
          for (final part in parts) {'role': 'assistant', 'text': part},
        ]);
        if (body['text'] == '查阅书目' || multipart) {
          res.writeln(
            jsonEncode({
              'type': 'tool_call',
              'id': 'read',
              'name': 'Read',
              'arguments': '{}',
            }),
          );
          res.writeln(
            jsonEncode({
              'type': 'tool_result',
              'id': 'read',
              'output': 'one entry',
            }),
          );
        }
        res.writeln(
          jsonEncode({
            'type': 'done',
            'session_id': bridge,
            if (session['harness'] != 'opencode') 'native_session': native,
            'text': parts.join(
              {'codex', 'claude'}.contains(session['harness']) ? '\n\n' : '',
            ),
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
          !finished.isCompleted) {
        finished.complete();
      }
    }

    chat.addListener(observe);
    try {
      observe();
      await finished.future.timeout(const Duration(seconds: 8));
    } finally {
      chat.removeListener(observe);
    }
  }

  testWidgets('接入前从工作目录预览中查找中间消息，按匹配位置阅读原文', (tester) async {
    final paragraph = '${'山野笔记' * 800} 🧭𠮷桥 第一处\n${'溪边路径' * 700} 🧭𠮷桥 第二处';
    nativeRows.insert(2, {'role': 'assistant', 'text': paragraph});
    final preview = (await tester.runAsync(browse))!;
    final readPaths = List.of(paths);
    await tester.pumpWidget(
      OxThemeScope(
        tokens: OxThemes.paperInk,
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: OxNativeConversationReader(
                messages: preview.messages,
                cliName: 'AGY',
                onBack: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), '🧭𠮷桥');
    await tester.pumpAndSettle();
    expect(find.text('用户 · 2'), findsNothing);
    await tester.tap(find.text('AGY · 3'));
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    await tester.tap(find.byTooltip('下一处匹配'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    final back = find.text('返回消息列表');
    await tester.ensureVisible(back);
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      '🧭𠮷桥',
    );
    expect(paths, readPaths);
    expect(chat.sessions.length, 1);
    expect(chat.currentDraft, '留在原对话里的草稿');
  });

  testWidgets('原文末条返回只挂载一页消息，分页和键盘返回保留视口锚点', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(700, 760);
    addTearDown(tester.view.reset);
    final messages = List<OxNativeMessage>.generate(
      512,
      (index) => (
        isUser: index.isEven,
        text: index == 511
            ? '港湾末条锚点'
            : '第 ${index + 1} 条 ${'潮汐路径和岸边观察' * (index.isEven ? 9 : 4)}',
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              void openReader(int? index) {
                unawaited(
                  OxSheet.show<void>(
                    context,
                    title: '会话预览',
                    child: OxNativeConversationReader(
                      messages: messages,
                      cliName: 'Codex',
                      initialMessage: index,
                      onBack: () => Navigator.of(context).pop(),
                    ),
                  ),
                );
              }

              return Column(
                children: [
                  TextButton(
                    onPressed: () => openReader(messages.length - 1),
                    child: const Text('打开末条正文'),
                  ),
                  TextButton(
                    onPressed: () => openReader(null),
                    child: const Text('打开完整列表'),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> press(Finder control) async {
      await tester.ensureVisible(control);
      await tester.pumpAndSettle();
      await tester.tap(control);
      await tester.pumpAndSettle();
    }

    double viewportInset(Finder row) {
      final viewport = Scrollable.of(tester.element(row)).context;
      final origin = (viewport.findRenderObject()! as RenderBox).localToGlobal(
        Offset.zero,
      );
      return tester.getTopLeft(row).dy - origin.dy;
    }

    final rows = find.byType(OxListTile);
    final reader = find.byType(OxNativeConversationReader);
    final previous = find.text('上一页消息');
    final next = find.text('下一页消息');
    final query = find.descendant(
      of: reader,
      matching: find.byType(EditableText),
    );
    await press(find.text('打开末条正文'));
    expect(find.text('Codex · 512 / 512'), findsOneWidget);
    expect(rows, findsNothing);
    await press(find.text('返回消息列表'));
    expect(rows, findsNWidgets(12));
    expect(find.text('501–512 / 512 条消息'), findsOneWidget);
    expect(find.text('用户 · 1'), findsNothing);
    expect(find.text('Codex · 512').hitTestable(), findsOneWidget);
    expect(next, findsNothing);
    await press(previous);
    expect(rows, findsNWidgets(12));
    expect(find.text('493–504 / 512 条消息'), findsOneWidget);
    expect(find.text('Codex · 512'), findsNothing);

    final selected = find.text('用户 · 499');
    final selectedContext = tester.element(selected);
    await Scrollable.ensureVisible(selectedContext, alignment: 0.35);
    await tester.pumpAndSettle();
    final previousInset = viewportInset(selected);
    final previousOffset = Scrollable.of(selectedContext).position.pixels;
    await tester.tap(selected);
    await tester.pumpAndSettle();
    expect(find.text('用户 · 499 / 512'), findsOneWidget);
    tester.view.physicalSize = const Size(400, 760);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(rows, findsNWidgets(12));
    expect(viewportInset(selected), closeTo(previousInset, 1));
    final restoredOffset = Scrollable.of(tester.element(selected))
        .position
        .pixels;
    expect((restoredOffset - previousOffset).abs(), greaterThan(1));
    expect(selected.hitTestable(), findsOneWidget);

    await tester.ensureVisible(query);
    await tester.enterText(query, '港湾末条锚点');
    await tester.pumpAndSettle();
    expect(rows, findsOneWidget);
    await press(find.text('Codex · 512'));
    expect(find.text('Codex · 512 / 512'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(query).controller.text, '港湾末条锚点');
    expect(rows, findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(reader, findsNothing);

    await press(find.text('打开完整列表'));
    expect(rows, findsNWidgets(12));
    expect(find.text('1–12 / 512 条消息'), findsOneWidget);
    await press(next);
    expect(rows, findsNWidgets(12));
    expect(find.text('13–24 / 512 条消息'), findsOneWidget);
    await press(previous);
    expect(find.text('1–12 / 512 条消息'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  Future<void> tap(WidgetTester tester, String label) async {
    final item = find.text(label).last;
    await tester.ensureVisible(item);
    await tester.tap(item);
    await tester.pump();
  }

  Future<void> awaitLabel(WidgetTester tester, String label) async {
    for (var i = 0; i < 60 && find.text(label).evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(find.text(label), findsWidgets);
  }

  Future<void> mountReadOnly(WidgetTester tester, [String backend = 'pi']) async {
    session['harness'] = backend;
    final agent = providers.activeAgentById('desk')!;
    providers.upsertAgent(agent.copyWith(harness: backend));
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
  }

  Future<void> openCatalog(WidgetTester tester) async {
    await mountReadOnly(tester);
    await tap(tester, '从电脑终端接入');
    await tester.pumpAndSettle();
    await tap(tester, providers.activeAgentById('desk')!.name);
    await tap(tester, '浏览 Pi 会话');
  }

  Map<String, String> row(String id, String title) => {
    'native_session': id, 'title': title, 'selection': handle, 'updated_at': '',
  };

  testWidgets('从设备按标题或 ID 查找后续页，在结果中阅读后恢复列表位置', (tester) async {
    final cursors = <String>[];
    final a = '1' * 32, b = '2' * 32, c = '3' * 32;
    catalog = (_, body) {
      final cursor = body['cursor'] as String? ?? '';
      cursors.add(cursor);
      if (cursor.isNotEmpty) expect(body['cwd'], cwd);
      if (cursor == '') {
        return {
          'sessions': [for (var i = 0; i < 20; i++) row('book-$i', '目录·记录 $i')],
          'next_cursor': a,
        };
      }
      if (cursor == a) return {'sessions': [row('book-19', '重复项')], 'next_cursor': b};
      if (cursor == b) return {'sessions': [row(native, '目录·夜间书目')], 'next_cursor': c};
      return {'sessions': [], 'next_cursor': ''};
    };
    await openCatalog(tester);
    await awaitLabel(tester, '目录·记录 0');
    final input = find.descendant(of: find.byType(TextField), matching: find.byType(EditableText));
    await tester.enterText(input, 'NATIVE-');
    await tester.pump();
    expect(find.text('已载入的会话中没有匹配项。'), findsOneWidget);
    expect(cursors, ['']);
    await tap(tester, '继续查找后续页面');
    await awaitLabel(tester, '目录·夜间书目');
    expect(find.text(native), findsOneWidget);
    expect(cursors, ['', a, b]);
    await tester.enterText(input, '目录·');
    await tester.pumpAndSettle();
    final target = find.text('目录·夜间书目');
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    final y = tester.getTopLeft(target).dy;
    await tester.tap(target);
    await awaitLabel(tester, '浏览完整对话');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(input).controller.text, '目录·');
    expect(tester.getTopLeft(target).dy, closeTo(y, 1));
    expect(cursors, ['', a, b]);
    await tester.enterText(input, '没有这个标题');
    await tester.pump();
    await tap(tester, '继续查找后续页面');
    await awaitLabel(tester, '这个工作目录中没有匹配的会话。');
    expect(cursors, ['', a, b, c]);
    expect(find.text('继续查找后续页面'), findsNothing);
  });

  testWidgets('会话目录可停止查找、重试原页并在重复游标处结束', (tester) async {
    final a = '1' * 32, b = '2' * 32;
    final cursors = <String>[];
    final delayed = Completer<void>(), entered = Completer<void>();
    catalog = (res, body) async {
      final cursor = body['cursor'] as String? ?? '';
      cursors.add(cursor);
      if (cursor.isEmpty) return {'sessions': [row('seed', '目录首页')], 'next_cursor': a};
      final attempts = cursors.where((c) => c == a).length;
      if (cursor == a && attempts == 1) {
        entered.complete();
        await delayed.future;
        return {'sessions': [row('abandoned', '迟到的结果')], 'next_cursor': ''};
      }
      if (cursor == a && attempts == 2) {
        res.statusCode = 503;
        return {'ok': false, 'code': 'native_busy'};
      }
      return {'sessions': [], 'next_cursor': b};
    };
    await openCatalog(tester);
    await awaitLabel(tester, '目录首页');
    final input = find.descendant(of: find.byType(TextField), matching: find.byType(EditableText));
    await tester.enterText(input, '旧关键词');
    await tester.pump();
    await tap(tester, '继续查找后续页面');
    for (var i = 0; i < 80 && !entered.isCompleted; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(entered.isCompleted, isTrue);
    await tap(tester, '停止查找');
    await tester.enterText(input, '新关键词');
    await tester.pump();
    delayed.complete();
    await tap(tester, '继续查找后续页面');
    await awaitLabel(tester, '电脑正在处理会话，请稍后重试。');
    expect(cursors, ['', a, a]);
    await tap(tester, '继续查找后续页面');
    await awaitLabel(tester, '主机的会话列表已变更，请刷新。');
    expect(cursors, ['', a, a, a, b]);
    expect(find.text('继续查找后续页面'), findsNothing);
    expect(find.text('这个工作目录中没有匹配的会话。'), findsNothing);
    await tester.enterText(input, '');
    await tester.pumpAndSettle();
    expect(find.text('目录首页'), findsOneWidget);
    expect(find.text('迟到的结果'), findsNothing);
    expect(find.text('显示更多'), findsNothing);
    await tester.tap(find.byTooltip('刷新会话'));
    await awaitLabel(tester, '显示更多');
    expect(cursors.last, '');
  });

  testWidgets('改关键词或切换工作目录、Agent 时丢弃尚在读取的会话页', (tester) async {
    catalogRoots.add('/canopy');
    final gates = [Completer<void>(), Completer<void>()];
    var pending = 0;
    final pages = <String>[];
    catalog = (_, body) async {
      final directory = body['cwd'] as String;
      pages.add(directory);
      if (directory == '/canopy') {
        return {'cwd': directory, 'sessions': [row('canopy', '新目录的会话')], 'next_cursor': ''};
      }
      if (body['cursor'] == null) {
        return {'sessions': [row('book', '树下手记')], 'next_cursor': '1' * 32};
      }
      final slot = pending++;
      await gates[slot].future;
      return {'sessions': [row('old-$slot', '旧目录的迟到结果')], 'next_cursor': ''};
    };
    Future<void> waitEntered(int count) async {
      for (var i = 0; i < 80 && pending < count; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(pending, count);
    }
    await openCatalog(tester);
    await awaitLabel(tester, '树下手记');
    final field = find.byType(TextField);
    await tester.enterText(field, '雪');
    await tester.pump();
    await tap(tester, '继续查找后续页面');
    await waitEntered(1);
    await tester.enterText(field, '山');
    await tester.pump();
    expect(find.text('停止查找'), findsNothing);
    await tap(tester, '继续查找后续页面');
    await waitEntered(2);
    gates.first.complete();
    final old = providers.activeAgentById('desk')!;
    providers.upsertAgent(old.copyWith(harnessCwd: '/canopy'));
    providers.upsertAgent(OxAgentSummary(
      id: 'canopy', name: '山房', harness: 'pi', harnessCwd: '/canopy',
      harnessEndpoint: old.harnessEndpoint, harnessToken: old.harnessToken,
    ));
    await tester.pumpAndSettle();
    await tap(tester, '山房');
    await tap(tester, '浏览 Pi 会话');
    await awaitLabel(tester, '新目录的会话');
    gates.last.complete();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 35)));
    await tester.pumpAndSettle();
    expect(find.text('旧目录的迟到结果'), findsNothing);
    expect(find.text('树下手记'), findsNothing);
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    expect(pages, [cwd, cwd, cwd, '/canopy']);
  });

  Future<void> showReadOnlyPreview(WidgetTester tester) async {
    final agent = providers.activeAgentById('desk')!;
    await tap(tester, '从电脑终端接入');
    await tester.pumpAndSettle();
    await tap(tester, agent.name);
    await tap(tester, '浏览 ${oxBrowsableNativeClis[agent.harness]} 会话');
    await awaitLabel(tester, '夜间书目');
    await tap(tester, '夜间书目');
    await awaitLabel(tester, '浏览完整对话');
  }

  for (final width in [360.0, 1160.0]) {
    testWidgets('长历史可翻到末页、选读和检索，保留原草稿 · $width', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final owner = chat.activeSessionId;
      browseOnly = true;
      nativeRows = List.generate(513, (i) => {
        'role': i.isEven ? 'user' : 'assistant',
        'text': '原文 ${i + 1}',
      });
      await mountReadOnly(tester);
      await showReadOnlyPreview(tester);
      expect(find.textContaining('513 条消息'), findsOneWidget);
      expect(find.textContaining('仅供阅读'), findsOneWidget);
      expect(find.text('接入并打开'), findsNothing);
      expect(find.text('导入聊天副本'), findsNothing);
      await tap(tester, '浏览完整对话');
      await tester.pumpAndSettle();
      expect(find.text('1–12 / 513 条消息'), findsOneWidget);
      await tap(tester, '下一页消息');
      await tester.pumpAndSettle();
      expect(find.text('13–24 / 513 条消息'), findsOneWidget);
      final last = find.byTooltip('最后一页消息');
      await tester.ensureVisible(last);
      await tester.tap(last);
      await tester.pumpAndSettle();
      expect(find.text('502–513 / 513 条消息'), findsOneWidget);
      await tap(tester, '用户 · 513');
      expect(find.textContaining('原文 513', findRichText: true), findsWidgets);
      await tap(tester, '返回消息列表');
      final search = find.byType(TextField).last;
      await tester.ensureVisible(search);
      await tester.enterText(search, '原文 275');
      await tester.pumpAndSettle();
      expect(find.text('用户 · 275'), findsOneWidget);
      await tap(tester, '返回会话预览');
      await tap(tester, '返回会话列表');
      expect(chat.activeSessionId, owner);
      expect(chat.currentDraft, '留在原对话里的草稿');
      expect(chat.sessions, hasLength(1));
      expect(paths.where((p) => p.endsWith('/adopt')), isEmpty);
      expect(turns, isEmpty);
    }, variant: TargetPlatformVariant.only(
      width < 600 ? TargetPlatform.android : TargetPlatform.linux,
    ));
  }

  testWidgets('从设备浏览 Pi 的已保存分支，读取原文后返回原草稿', (tester) async {
    final owner = chat.activeSessionId;
    await mountReadOnly(tester);
    await showReadOnlyPreview(tester);
    expect(find.text('接入并打开'), findsNothing);
    await tap(tester, '浏览完整对话');
    await tap(tester, '用户 · 3');
    expect(find.textContaining('另一条用户消息', findRichText: true), findsWidgets);
    await tap(tester, '返回消息列表');
    await tap(tester, '返回会话预览');
    await tap(tester, '返回会话列表');
    expect(find.text('夜间书目'), findsOneWidget);
    expect(paths.where((p) => p.endsWith('/adopt')), isEmpty);
    expect(chat.activeSessionId, owner);
    expect(chat.currentDraft, '留在原对话里的草稿');
    expect(chat.sessions, hasLength(1));
  });

  for (final backend in ['pi', 'claude', 'grok']) {
    testWidgets('从设备导入 $backend 的独立副本，取消、重复打开和冷启动保持原文及归属', (tester) async {
      final owner = chat.activeSessionId;
      providers.upsertAgent(const OxAgentSummary(id: 'shelf', name: '保管员'));
      await mountReadOnly(tester, backend);
      await showReadOnlyPreview(tester);
      await tap(tester, '导入聊天副本');
      await awaitLabel(tester, '导入独立聊天副本');
      await tester.pumpAndSettle();
      await tap(tester, '取消');
      await tester.pumpAndSettle();
      expect(chat.sessions, hasLength(1));
      await tap(tester, '导入聊天副本');
      await tester.pumpAndSettle();
      await tap(
        tester,
        '归属 Agent · ${chat.agentLabelOf(chat.activeSession.agentId)}',
      );
      await tester.pumpAndSettle();
      await tap(tester, '保管员');
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '水印目录');
      await tap(tester, '导入并打开');
      for (var i = 0; i < 60 && chat.activeSessionId == owner; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(chat.activeSessionId, isNot(owner));
      final copy = chat.activeSession;
      expect(copy.title, '水印目录');
      expect(copy.agentId, 'shelf');
      expect(copy.usesDesktopSettings, false);
      expect(copy.transcriptDigest, hasLength(64));
      expect(chat.messages.map((m) => [m.isUser, m.text]), [
        for (final row in nativeRows) [row['role'] == 'user', row['text']],
      ]);
      final plain = jsonEncode([
        copy.toJson(),
        for (final m in chat.messages) m.toJson(),
      ]);
      for (final field in [
        native,
        bridge,
        cwd,
        'local-fixture',
        '127.0.0.1',
        'cli-native-model',
        'terminalSession',
      ]) {
        expect(plain, isNot(contains(field)));
      }
      expect(chat.sessions.length, 2);
      await tester.pumpAndSettle();
      await showReadOnlyPreview(tester);
      await tap(tester, '导入聊天副本');
      await tester.pumpAndSettle();
      await tap(tester, '打开已有会话');
      await awaitLabel(tester, '从电脑终端接入');
      await tester.pumpAndSettle();
      expect(chat.activeSessionId, copy.id);
      expect(chat.sessions.length, 2);
      expect(
        paths.every(
          (p) => ['capabilities', 'list', 'preview'].contains(p.split('/').last),
        ),
        isTrue,
      );
      await tester.pumpWidget(const SizedBox());
      chat.dispose();
      providers.dispose();
      await tester.runAsync(open);
      expect(
        chat.importedTranscriptSession('shelf', copy.transcriptDigest)?.id,
        copy.id,
      );
      expect(
        chat.messagesOf(copy.id).map((m) => m.text),
        nativeRows.map((r) => r['text']),
      );
      chat.switchSession(owner);
      expect(chat.currentDraft, '留在原对话里的草稿');
    });
  }

  testWidgets('Claude Code 的预览保留副本并提供原会话接入', (tester) async {
    await mountReadOnly(tester, 'claude');
    session
      ..['transport'] = 'print-session'
      ..['interactivePermissions'] = false;
    await showReadOnlyPreview(tester);
    expect(find.text('导入聊天副本'), findsOneWidget);
    expect(find.text('接入并打开'), findsOneWidget);
    expect(paths.where((p) => p.endsWith('/adopt')), isEmpty);
    expect(turns, isEmpty);
  });

  testWidgets('确认副本时来源正文或目标 Agent 已变化，保留当前聊天', (tester) async {
    final owner = chat.activeSessionId;
    await mountReadOnly(tester);
    await showReadOnlyPreview(tester);
    await tap(tester, '导入聊天副本');
    await tester.pumpAndSettle();
    nativeRows.last['text'] = '更正后的书目';
    await tap(tester, '导入并打开');
    await awaitLabel(tester, '电脑上的会话已更新，请重新预览。');
    await tester.pumpAndSettle();
    expect(chat.sessions.length, 1);
    await tap(tester, '返回会话列表');
    await tester.pumpAndSettle();
    await tap(tester, '夜间书目');
    await awaitLabel(tester, '浏览完整对话');
    await tap(tester, '导入聊天副本');
    await tester.pumpAndSettle();
    final target = providers.activeAgentById(chat.activeSession.agentId)!;
    providers.upsertAgent(target.copyWith(name: '修订后的称呼'));
    await tap(tester, '导入并打开');
    await awaitLabel(tester, '所选 Agent 的配置已更改，请重新选择。');
    expect(chat.activeSessionId, owner);
    expect(chat.sessions.length, 1);
    expect(chat.currentDraft, '留在原对话里的草稿');
  });

  testWidgets('只读来源的连接在保存前改变，迟到的 Host 预览保持原草稿', (tester) async {
    final owner = chat.activeSessionId;
    await mountReadOnly(tester);
    await showReadOnlyPreview(tester);
    await tap(tester, '导入聊天副本');
    await tester.pumpAndSettle();
    previewEntered = Completer<void>();
    releasePreview = Completer<void>();
    await tap(tester, '导入并打开');
    for (var i = 0; i < 80 && !previewEntered!.isCompleted; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(previewEntered!.isCompleted, isTrue);
    final target = providers.activeAgentById('desk')!;
    providers.upsertAgent(target.copyWith(harnessCwd: '/shelf'));
    await tester.pump();
    releasePreview!.complete();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    await tester.pumpAndSettle();
    expect(chat.activeSessionId, owner);
    expect(chat.sessions.length, 1);
    expect(chat.currentDraft, '留在原对话里的草稿');
    expect(
      paths.where((p) => p.endsWith('/adopt') || p.endsWith('/turns')),
      isEmpty,
    );
  });

  testWidgets('用组合表情查找同名风格的原生会话并打开原题', (tester) async {
    const name = '编排 👩🏽‍💻 · 👨‍👩‍👧 · می‌روم';
    const other = '编排 👩🏽💻 · 👨👩👧 · میروم';
    previewTitle = name;
    catalog = (_, _) => {
      'sessions': [
        {'native_session': native, 'title': name, 'selection': handle, 'updated_at': ''},
        {'native_session': 'other-notebook', 'title': other, 'selection': 'c' * 32, 'updated_at': ''},
      ],
      'next_cursor': '',
    };
    await tester.pumpWidget(
      OxThemeScope(
        tokens: OxThemes.paperInk,
        child: MaterialApp(
          home: Scaffold(
            body: OxRemoteConversations(
              runtime: chat, providers: providers, onOpen: (_) {}, onOpenSession: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, '从电脑终端接入');
    await tester.pumpAndSettle();
    await tap(tester, providers.activeAgentById('desk')!.name);
    await tap(tester, '浏览 AGY 会话');
    await awaitLabel(tester, other);
    final search = find.byWidgetPredicate(
      (widget) => widget is OxTextField && widget.hint == '查找标题或会话 ID',
    );
    await tester.enterText(find.descendant(of: search, matching: find.byType(EditableText)), '👩🏽‍💻');
    await tester.pumpAndSettle();
    expect(find.text(other), findsNothing);
    await tap(tester, name);
    await awaitLabel(tester, '浏览完整对话');
    expect(find.text(name), findsOneWidget);
  });

  testWidgets('设备阅读按层返回并保留搜索位置，显式关闭面板后可再次接入', (tester) async {
    nativeRows = [
      for (var i = 1; i <= 42; i++)
        {'role': i.isOdd ? 'user' : 'assistant', 'text': '潮汐观察第 $i 条'},
    ];
    final original = chat.activeSessionId;
    final opened = <String>[];
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 760);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      OxThemeScope(
        tokens: OxThemes.paperInk,
        child: MaterialApp(
          home: Scaffold(
            body: OxRemoteConversations(
              runtime: chat,
              providers: providers,
              onOpen: (_) {},
              onOpenSession: opened.add,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> list() async {
      await tap(tester, '从电脑终端接入');
      await tester.pumpAndSettle();
      await tap(tester, providers.activeAgentById('desk')!.name);
      await tap(tester, '浏览 AGY 会话');
      await awaitLabel(tester, '夜间书目');
    }
    Future<void> preview() async {
      await list();
      await tap(tester, '夜间书目');
      await awaitLabel(tester, '浏览完整对话');
    }
    Future<void> back() async {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }

    await preview();
    await tap(tester, '浏览完整对话');
    await tester.enterText(find.byType(EditableText), '潮汐');
    await tester.pumpAndSettle();
    await tap(tester, '下一页消息');
    final hit = find.text('用户 · 21');
    await tester.ensureVisible(hit);
    await tester.pumpAndSettle();
    final y = tester.getTopLeft(hit).dy;
    await tester.tap(hit);
    await tester.pumpAndSettle();
    expect(find.text('用户 · 21 / 42'), findsOneWidget);
    final reads = List.of(paths);
    await back();
    expect(tester.widget<EditableText>(find.byType(EditableText)).controller.text, '潮汐');
    expect(tester.getTopLeft(hit).dy, closeTo(y, 1));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('浏览完整对话'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('返回接入方式'), findsOneWidget);
    await back();
    expect(find.text('浏览 AGY 会话'), findsOneWidget);
    expect(paths, reads);
    await back();
    expect(find.bySemanticsLabel('关闭面板'), findsNothing);

    for (final backdrop in [false, true]) {
      await preview();
      await tap(tester, '浏览完整对话');
      await tap(tester, '用户 · 1');
      if (backdrop) {
        await tester.tapAt(const Offset(3, 5));
      } else {
        await tester.tap(find.bySemanticsLabel('关闭面板'));
      }
      await tester.pumpAndSettle();
      expect(find.byType(OxNativeConversationReader), findsNothing);
      expect(find.bySemanticsLabel('关闭面板'), findsNothing);
      expect(chat.activeSessionId, original);
      expect(opened, isEmpty);
    }

    await list();
    previewEntered = Completer<void>();
    releasePreview = Completer<void>();
    await tap(tester, '夜间书目');
    for (var i = 0; i < 64 && !previewEntered!.isCompleted; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 12)));
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(previewEntered!.isCompleted, isTrue);
    await back();
    expect(find.text('浏览 AGY 会话'), findsOneWidget);
    releasePreview!.complete();
    previewEntered = releasePreview = null;
    await tester.pumpAndSettle();
    expect(find.text('浏览完整对话'), findsNothing);
    await back();

    await preview();
    await tap(tester, '接入并打开');
    for (var i = 0; i < 64 && opened.isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 12)));
      await tester.pump(const Duration(milliseconds: 30));
    }
    await tester.pumpAndSettle();
    expect(opened, [chat.sessions.singleWhere((s) => s.id != original).id]);
    expect(find.bySemanticsLabel('关闭面板'), findsNothing);
  });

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

  Future<String> adoptAndOpen() async {
    final owner = await chat.acceptNativeConversation(
      'desk',
      await browse(),
      call: OxHarnessCall(),
    );
    chat.switchSession(owner);
    return owner;
  }

  Future<({int added, bool awaitingReply})> sync() =>
      chat.syncNativeHistory(chat.nativeHistoryTarget!, call: OxHarnessCall());

  testWidgets('Android 从聊天浏览并接入 Ubuntu OpenCode，通过原目录同步问答', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    session.addAll({
      'harness': 'opencode', 'transport': 'acp', 'interactivePermissions': true,
    });
    providers.upsertAgent(providers.activeAgentById('desk')!.copyWith(
      harness: 'opencode', harnessEndpoint: oxContainerHarnessEndpoint, harnessToken: '',
    ));
    providers.completeOnboarding();
    chat.createSession('读书笔记', agentId: 'desk');
    final initial = chat.activeSessionId;
    chat.saveDraft('稍后核对章节');
    await tester.runAsync(() async {
      chat.flushDraftNow();
      await providers.persistence!.flush(throwOnError: true);
    });
    await tester.pumpWidget(OxApp(providers: providers, persistence: providers.persistence));
    await tester.pumpAndSettle();
    final live = tester.widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage)).runtime!;
    expect(live.activeSessionId, initial);
    expect(live.localNativeHistoryConfig?.cwd, cwd);

    await tester.tap(find.bySemanticsLabel('更多操作'));
    await tester.pumpAndSettle();
    await tester.runAsync(() => tap(tester, '浏览 Ubuntu OpenCode 会话'));
    await awaitLabel(tester, '夜间书目');
    await tester.pumpAndSettle();
    await tester.runAsync(() => tap(tester, '夜间书目'));
    await awaitLabel(tester, '接入并打开');
    await tester.pumpAndSettle();
    expect(find.text('原生答复'), findsOneWidget);
    await tester.runAsync(() => tap(tester, '接入并打开'));
    for (var i = 0; i < 60 && live.activeSessionId == initial; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 30));
    }
    await tester.pumpAndSettle();
    expect(live.activeSession.usesUbuntuNativeSession, isTrue);
    expect(live.nativeHistoryTarget?.native, native);
    expect(nativeDirectories, [cwd, cwd, cwd, cwd]);
    expect(turns, isEmpty);
    expect(live.messages.last.text, '原生答复');

    nativeRows.addAll([
      {'role': 'user', 'text': '终端核对月份'},
      {'role': 'assistant', 'text': '下一版在六月归档。'},
    ]);
    await tester.tap(find.bySemanticsLabel('更多操作'));
    await tester.pumpAndSettle();
    await tester.runAsync(() => tap(tester, '同步 Ubuntu 终端消息'));
    await awaitLabel(tester, '已接收 2 条 Ubuntu 消息');
    expect(live.messages.last.text, '下一版在六月归档。');
    live.switchSession(initial);
    expect(live.currentDraft, '稍后核对章节');
  });

  testWidgets('Android 同步电脑消息同时报告新增问答和末尾待答', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 760);
    addTearDown(tester.view.reset);
    providers.completeOnboarding();
    final owner = (await tester.runAsync(adoptAndOpen))!;
    const draft = '手机上未发送的补充';
    await tester.runAsync(() async {
      chat.saveDraft(draft);
      chat.flushDraftNow();
      await providers.persistence!.flush(throwOnError: true);
    });
    await tester.pumpWidget(OxApp(providers: providers, persistence: providers.persistence));
    await tester.pumpAndSettle();
    final live = tester.widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage)).runtime!;
    final original = live.messages.map((m) => m.text).toList();

    Future<void> checkSync(String notice, List<String> appended) async {
      await tester.tap(find.bySemanticsLabel('更多操作'));
      await tester.pumpAndSettle();
      await tester.runAsync(() => tap(tester, '同步电脑消息'));
      await awaitLabel(tester, notice);
      expect(find.descendant(of: find.byType(SnackBar), matching: find.text(notice)), findsOneWidget);
      expect(live.messages.map((m) => m.text), [...original, ...appended]);
      expect(live.activeSessionId, owner);
      expect(live.nativeHistoryTarget?.native, native);
      expect(live.currentDraft, draft);
      expect(turns, isEmpty);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
    }

    const pair = ['核对月份', '六月归档'];
    const next = '核对日期';
    nativeRows.addAll([
      {'role': 'user', 'text': pair.first},
      {'role': 'assistant', 'text': pair.last},
      {'role': 'user', 'text': next},
    ]);
    await checkSync('已同步 2 条，末条待回复', pair);
    await checkSync('电脑还有提问正在等待回复', pair);
    nativeRows.add({'role': 'assistant', 'text': '六月三日'});
    const complete = [...pair, next, '六月三日'];
    await checkSync('已接收 2 条电脑消息', complete);
    await checkSync('已同步至最新', complete);
  });

  testWidgets('聊天同步分歧时对照两端原文，经归属确认另存副本，重复导入打开已有会话', (tester) async {
    providers.completeOnboarding();
    final owner = (await tester.runAsync(adoptAndOpen))!;
    await tester.runAsync(() async {
      await chat.sendMessageWithActiveConfig('查阅书目');
      await waitForTurn(owner);
      chat.saveDraft('只在手机的草稿');
      chat.flushDraftNow();
      await providers.persistence!.flush(throwOnError: true);
    });
    final before = chat.messagesOf(owner).map((m) => m.toJson()).toList();
    nativeRows[3]['text'] = '电脑修订的原答复';
    await tester.pumpWidget(OxApp(providers: providers, persistence: providers.persistence));
    await tester.pumpAndSettle();
    final live = tester.widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage)).runtime!;
    expect(live.activeSessionId, owner);
    Future<void> press(Finder target) async {
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }
    Future<void> waitFor(bool Function() ready) async {
      await tester.runAsync(() async {
        final timer = Stopwatch()..start();
        while (!ready() && timer.elapsed < const Duration(seconds: 5)) {
          await Future<void>.delayed(const Duration(milliseconds: 15));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();
      expect(ready(), isTrue);
    }
    Future<void> compare() async {
      await press(find.bySemanticsLabel('更多操作'));
      await tester.runAsync(() => tester.tap(find.text('同步电脑消息')));
      await waitFor(() => find.text('对话差异').evaluate().isNotEmpty);
    }
    await compare();
    expect(find.text('电脑修订的原答复'), findsOneWidget);
    await press(find.textContaining('手机 · AGY'));
    expect(find.text('AGY · 4 / 6'), findsOneWidget);
    await press(find.text('返回消息列表'));
    await press(find.text('返回会话预览'));
    await press(find.text('返回聊天'));
    expect(live.messagesOf(owner).map((m) => m.toJson()), before);
    expect(live.currentDraft, '只在手机的草稿');

    await compare();
    final profile = providers.activeAgentById('desk')!;
    providers.upsertAgent(profile.copyWith(harnessCwd: '/another-workspace'));
    providers.upsertAgent(profile);
    await tester.pumpAndSettle();
    expect(find.text('当前对话或连接已更改。'), findsOneWidget);
    expect(find.text('另存电脑对话'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(live.currentDraft, '只在手机的草稿');

    final recipient = providers.agents.firstWhere((agent) => agent.id != 'desk');
    final count = live.sessions.length;
    Future<void> chooseRecipient() async {
      await press(find.text('另存电脑对话'));
      await waitFor(() => find.textContaining('归属 Agent ·').evaluate().isNotEmpty);
      await press(find.textContaining('归属 Agent ·'));
      await press(find.text(recipient.name).last);
    }
    await compare();
    await chooseRecipient();
    await tester.runAsync(() => tester.tap(find.text('导入并打开')));
    await waitFor(() => live.activeSessionId != owner);
    final copy = live.activeSessionId;
    expect(live.activeSession.agentId, recipient.id);
    expect(live.activeSession.usesDesktopSettings, isFalse);
    expect(live.nativeHistoryTarget, isNull);
    expect(live.messages.map((m) => m.text), nativeRows.map((r) => r['text']));
    expect(live.messages.every((m) => m.toolChain.isEmpty && m.fromTranscript), isTrue);
    expect(live.currentDraft, isEmpty);
    live.switchSession(owner);
    await tester.pumpAndSettle();
    expect(live.messages.map((m) => m.toJson()), before);
    expect(live.currentDraft, '只在手机的草稿');
    paths.clear();
    previewTitle = '已改名的书目';
    previewRevision = 'c' * 64;
    await compare();
    await chooseRecipient();
    await tester.runAsync(() => tester.tap(find.text('打开已有会话')));
    await waitFor(() => live.activeSessionId == copy);
    expect(live.sessions.length, count + 1);
    expect(paths.where((p) => p.endsWith('/adopt') || p.endsWith('/turns')), isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  for (final backend in ['agy', 'codex', 'opencode']) {
    test('$backend 在确认独立副本前重新核对远端、工作区与会话', () async {
      session['harness'] = backend;
      if (backend == 'opencode') {
        session['transport'] = 'acp';
        session['interactivePermissions'] = true;
      }
      final agent = providers.activeAgentById('desk')!.copyWith(harness: backend);
      providers.upsertAgent(agent);
      final owner = await adoptAndOpen();
      nativeRows[3]['text'] = '电脑修订';
      late OxNativeHistoryDifference difference;
      try {
        await sync();
        fail('应收到可核对的分歧');
      } on OxNativeHistoryDifference catch (error) {
        difference = error;
      }
      expect((difference.localIndex, difference.remoteIndex), (3, 3));
      final copy = chat.prepareNativeDifferenceCopy(difference);
      final count = chat.sessions.length;
      nativeRows[3]['text'] = '电脑再次修订';
      await expectLater(copy.verify(OxHarnessCall()), throwsA(isA<OxHarnessException>()));
      nativeRows[3]['text'] = '电脑修订';
      await copy.verify(OxHarnessCall());
      session['cwd'] = '/closed-workspace';
      await expectLater(copy.verify(OxHarnessCall()), throwsA(isA<OxHarnessException>()));
      session['cwd'] = cwd;
      final stopped = OxHarnessCall()..cancel();
      await expectLater(copy.verify(stopped), throwsA(isA<OxHarnessCancelledException>()));
      providers.upsertAgent(agent.copyWith(harnessCwd: '/different'));
      await expectLater(copy.verify(OxHarnessCall()), throwsA(isA<OxHarnessException>()));
      providers.upsertAgent(agent);
      chat.switchSession(chat.sessions.firstWhere((s) => s.id != owner).id);
      chat.switchSession(owner);
      await expectLater(copy.verify(OxHarnessCall()), throwsA(isA<OxHarnessException>()));
      expect(chat.sessions.length, count);
      expect(chat.messagesOf(owner).last.text, '原生答复');
      expect(turns, isEmpty);
    });
  }

  test('已接入的历史超过同步上限仍可阅读和继续聊天', () async {
    final owner = await adoptAndOpen();
    chat.saveDraft('已接入的草稿');
    nativeRows.addAll(List.generate(509, (i) => {
      'role': i.isEven ? 'user' : 'assistant', 'text': '第 $i 条',
    }));
    await expectLater(browse(), throwsA(isA<OxHarnessException>()));
    browseOnly = true;
    final preview = await browse();
    expect(preview.messages, hasLength(513));
    expect(preview.canAdopt || preview.canCopy, isFalse);
    await expectLater(
      chat.acceptNativeConversation('desk', preview, call: OxHarnessCall()),
      throwsA(isA<OxHarnessException>()),
    );
    await expectLater(sync(), throwsA(isA<OxHarnessException>().having(
      (error) => error.message, '提示', contains('可继续聊天'),
    )));
    expect(chat.messagesOf(owner), hasLength(4));
    expect(chat.currentDraft, '已接入的草稿');
    expect(await chat.sendMessageWithActiveConfig('继续'), isTrue);
    await waitForTurn(owner);
    expect(chat.messagesOf(owner).last.text, '电脑继续回复');
    expect(turns.single['text'], '继续');
  });

  test('旧主机的空白片段不影响原文、接入回执和草稿', () async {
    nativeRows.insert(1, {'role': 'assistant', 'text': ' \t\n\uFEFF'});
    nativeRows.last['text'] = ' 原生答复\n';
    final preview = await browse();
    expect(preview.receipt, stamp);
    expect(preview.messages, hasLength(4));
    final owner = await chat.acceptNativeConversation('desk', preview, call: OxHarnessCall());
    expect(chat.messagesOf(owner).last.text, ' 原生答复\n');
    expect(chat.currentDraft, '留在原对话里的草稿');
    nativeRows[1]['role'] = 'tool';
    await expectLater(browse(), throwsA(isA<OxHarnessException>()));
  });

  test('旧版接入的会话使用绑定目录，主机默认目录改变后仍可同步', () async {
    providers.upsertAgent(
      providers.activeAgentById('desk')!.copyWith(harnessCwd: ''),
    );
    final owner = await adoptAndOpen();
    await providers.persistence!.flush(throwOnError: true);
    chat.dispose();
    providers.dispose();
    final file = File('${dir.path}/state.json');
    final document = jsonDecode(await file.readAsString()) as Map;
    final meta = (document['chatSessions'] as List).singleWhere(
      (row) => row['id'] == owner,
    ) as Map;
    meta.remove('nativeHistoryPrefix');
    await file.writeAsString(jsonEncode(document), flush: true);
    hostDefaultCwd = '/different';
    nativeRows.addAll([
      {'role': 'user', 'text': '笔记编号'},
      {'role': 'assistant', 'text': '六'},
    ]);
    await open();
    expect((await sync()).added, 2);
    session['native_session'] = 'another-notebook';
    paths.clear();
    await expectLater(sync(), throwsA(allOf(isA<OxHarnessException>(), isNot(isA<OxNativeHistoryDifference>()))));
    expect(paths, ['/v1/sessions/$bridge']);
    expect(chat.messagesOf(owner), hasLength(6));
    expect(turns, isEmpty);
  });

  test('分页重新定位原会话，只追加电脑问答并保留手机工具卡、时间与草稿', () async {
    final owner = await adoptAndOpen();
    expect(await chat.sendMessageWithActiveConfig('查阅书目'), isTrue);
    await waitForTurn(owner);
    expect(chat.messagesOf(owner).last.toolChain, isNotEmpty);
    final existing = chat.messagesOf(owner).map((r) => r.toJson()).toList();
    chat.saveDraft('待写的段落');
    chat.flushDraftNow();
    nativeRows.addAll([
      {'role': 'user', 'text': '查阅书目'},
      {'role': 'assistant', 'text': '新的电脑回复'},
      {'role': 'user', 'text': '尚未回复'},
    ]);
    secondPage = true;
    paths.clear();
    expect(await sync(), (added: 2, awaitingReply: true));
    expect(paths.where((p) => p.endsWith('/list')), hasLength(2));
    expect(
      paths.where(
        (p) =>
            p.endsWith('/adopt') ||
            p.endsWith('/turns') ||
            p.endsWith('/continuations'),
      ),
      isEmpty,
    );
    expect(chat.currentDraft, '待写的段落');
    expect(
      chat.messagesOf(owner).take(existing.length).map((r) => r.toJson()),
      existing,
    );
    final added = chat.messagesOf(owner).skip(existing.length).toList();
    expect(added.map((r) => r.text), ['查阅书目', '新的电脑回复']);
    expect(added.map((r) => r.createdAtMs), everyElement(0));
    expect(added.map((r) => r.timestampLabel), everyElement(isEmpty));
    await providers.persistence!.flush(throwOnError: true);
    chat.dispose();
    providers.dispose();
    await open();
    expect(await sync(), (added: 0, awaitingReply: true));
    nativeRows.add({'role': 'assistant', 'text': '回答'});
    expect(await sync(), (added: 2, awaitingReply: false));
    expect(await chat.sendMessageWithActiveConfig('仅发送这一问'), isTrue);
    await waitForTurn(owner);
    expect(turns.map((r) => r['text']), ['查阅书目', '仅发送这一问']);
    expect(
      turns.last.keys.toSet().intersection({
        'history',
        'system',
        'memory_context',
      }),
      isEmpty,
    );
  });

  test('原生历史改写、缩短和本机删除已同步末行时保留两边记录', () async {
    final owner = await adoptAndOpen();
    final before = chat.messagesOf(owner).map((r) => r.toJson()).toList();
    nativeRows.last['text'] = '更改的原答复';
    await expectLater(sync(), throwsA(isA<OxHarnessException>()));
    nativeRows.removeLast();
    await expectLater(sync(), throwsA(isA<OxNativeHistoryDifference>()
        .having((d) => (d.localIndex, d.remoteIndex), '两端首处差异', (3, 3))));
    expect(chat.messagesOf(owner).map((r) => r.toJson()), before);
    nativeRows.addAll([
      {'role': 'assistant', 'text': '原生答复'},
      {'role': 'user', 'text': '新的电脑问题'},
      {'role': 'assistant', 'text': '新的电脑答案'},
    ]);
    expect((await sync()).added, 2);
    chat.deleteMessage(chat.messagesOf(owner).last.id);
    await expectLater(sync(), throwsA(isA<OxNativeHistoryDifference>()
        .having((d) => (d.localIndex, d.remoteIndex), '手机末尾缺少已见消息', (5, 5))));
    expect(chat.messagesOf(owner).last.text, '新的电脑问题');
    expect(turns, isEmpty);
  });

  for (final change in ['session', 'send', 'config']) {
    test('读取期间改变 $change 会撤销迟到的同步', () async {
      final original = chat.activeSessionId, owner = await adoptAndOpen();
      nativeRows.addAll([
        {'role': 'user', 'text': '延迟的提问'},
        {'role': 'assistant', 'text': '延迟的回复'},
      ]);
      previewEntered = Completer<void>();
      releasePreview = Completer<void>();
      final cancelled = expectLater(
        sync(),
        throwsA(isA<OxHarnessCancelledException>()),
      );
      await previewEntered!.future.timeout(const Duration(seconds: 4));
      if (change == 'session') {
        chat.switchSession(original);
        chat.switchSession(owner);
      } else if (change == 'config') {
        final profile = providers.activeAgentById('desk')!;
        providers.upsertAgent(
          profile.copyWith(harnessToken: 'different-device'),
        );
        providers.upsertAgent(profile);
      } else {
        expect(await chat.sendMessageWithActiveConfig('手机先发送'), isTrue);
        await waitForTurn(owner);
      }
      releasePreview!.complete();
      await cancelled;
      expect(
        chat.messagesOf(owner).map((r) => r.text),
        isNot(contains('延迟的回复')),
      );
      expect(chat.syncingNativeHistory, isFalse);
    });
  }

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

  test('本机 Linux 使用原生会话续聊，冷启后保留原 ID', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    providers.upsertAgent(providers.activeAgentById('desk')!.copyWith(
      harnessEndpoint: oxDesktopHarnessEndpoint,
      harnessToken: '',
    ));
    final owner = await adoptAndOpen();
    await providers.persistence!.flush(throwOnError: true);
    chat.dispose();
    providers.dispose();
    await open();
    expect(chat.activeSessionId, owner);
    expect(chat.nativeHistoryTarget?.native, native);
    expect(await chat.sendMessageWithActiveConfig('继续查看书目'), isTrue);
    await waitForTurn(owner);
    expect(chat.messagesOf(owner).last.text, '电脑继续回复');
    expect(turns.single['text'], '继续查看书目');
    expect(turns.single, isNot(contains('history')));
    expect(paths.where((path) => path == '/v1/sessions'), isEmpty);
  });

  test('Ubuntu 接入沿用原生 ID 和原默认目录，冷启后仍使用原绑定', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final agent = providers.activeAgentById('desk')!;
    final local = agent.copyWith(
      harnessEndpoint: oxContainerHarnessEndpoint, harnessToken: '', harnessCwd: '',
    );
    providers.upsertAgent(local);
    final owner = await adoptAndOpen();
    expect(nativeDirectories, ['', '', cwd, cwd]);
    await providers.persistence!.flush(throwOnError: true);
    chat.dispose();
    providers.dispose();
    await open();
    expect(chat.activeSession.id, owner);
    expect(chat.activeSession.usesUbuntuNativeSession, isTrue);
    expect(chat.nativeHistoryTarget?.endpoint, oxContainerHarnessEndpoint);
    expect(chat.nativeHistoryTarget?.native, native);
    expect(await chat.sendMessageWithActiveConfig('续读书目'), isTrue);
    await waitForTurn(owner);
    expect(turns.single['text'], '续读书目');
    expect(turns.single, isNot(contains('history')));
    expect(chat.messagesOf(owner).last.nativeSession, native);
    expect(paths.where((path) => path == '/v1/sessions'), isEmpty);

    hostDefaultCwd = '/another-workspace';
    nativeDirectories.clear();
    expect(await sync(), (added: 0, awaitingReply: false));
    expect(nativeDirectories, [cwd, cwd, cwd]);
    expect(chat.remoteConversations, isEmpty);

    providers.upsertAgent(agent);
    expect(chat.nativeHistoryTarget, isNull);
    expect(chat.terminalReconnectTarget(owner), isNull);
    paths.clear();
    expect(await chat.sendMessageWithActiveConfig('续接原始书目'), isFalse);
    expect(chat.lastErrorMessage, contains('本机 Ubuntu'));
    expect(paths, isEmpty);
  });

  test('OpenCode 接入沿用预览目录，要求原模型和 ACP 交互审批回执一致', () async {
    session['harness'] = 'opencode';
    session['transport'] = 'acp';
    final profile = providers.activeAgentById('desk')!;
    providers.upsertAgent(
      profile.copyWith(harness: 'opencode', harnessCwd: ''),
    );
    final preview = await browse();
    hostDefaultCwd = '/another-workspace';
    Future<String> accept() =>
        chat.acceptNativeConversation('desk', preview, call: OxHarnessCall());
    await expectLater(accept(), throwsA(isA<OxHarnessException>()));
    session['interactivePermissions'] = true;
    session['model'] = 'changed-native-model';
    await expectLater(accept(), throwsA(isA<OxHarnessException>()));
    session['model'] = preview.model;
    expect(chat.sessions.length, 1);
    expect(await accept(), isNotEmpty);
    expect(turns, isEmpty);
  });

  for (final (backend, label, separator) in [
    ('codex', 'Codex', '\n\n'),
    ('claude', 'Claude Code', '\n\n'),
    ('agy', 'AGY', ''),
    ('opencode', 'OpenCode', ''),
  ]) {
    test('$label 原会话回读分段助手消息，保留本机工具卡并只追加电脑的新问答', () async {
      session['harness'] = backend;
      if (backend == 'opencode') {
        session['transport'] = 'acp';
        session['interactivePermissions'] = true;
      } else if (backend == 'claude') {
        session['transport'] = 'print-session';
        session['interactivePermissions'] = false;
      }
      providers.upsertAgent(
        providers.activeAgentById('desk')!.copyWith(harness: backend),
      );
      final owner = await adoptAndOpen();
      await chat.sendMessageWithActiveConfig('核对目录');
      await waitForTurn(owner);
      final before = chat.messagesOf(owner).map((row) => row.toJson()).toList();
      expect(chat.messagesOf(owner).last.text, '我先核对目录。$separator目录已经核对。');
      expect(chat.messagesOf(owner).last.toolChain, isNotEmpty);
      expect(chat.messagesOf(owner).last.nativeSession, native);
      nativeRows.addAll([
        {'role': 'user', 'text': '从电脑补上新章'},
        {'role': 'assistant', 'text': '已补入第七章。'},
      ]);
      paths.clear();
      expect(await sync(), (added: 2, awaitingReply: false));
      expect(paths, [
        '/v1/sessions/$bridge',
        '/v1/backends/$backend/native-sessions/capabilities',
        '/v1/backends/$backend/native-sessions/list',
        '/v1/backends/$backend/native-sessions/preview',
      ]);
      if (backend == 'opencode')
        expect(turns.single['interactive_permissions'], true);
      if (backend == 'claude') {
        expect(turns.single['interactive_permissions'], isNull);
        expect(turns.single['terminal_receipt'], isNull);
      }
      final messages = chat.messagesOf(owner);
      expect(messages.take(before.length).map((row) => row.toJson()), before);
      expect(messages.skip(before.length).map((row) => row.text), [
        '从电脑补上新章',
        '已补入第七章。',
      ]);
      expect(messages.last.id, '${owner}_cli_${nativeRows.length - 1}');
      await providers.persistence!.flush(throwOnError: true);
      chat.dispose();
      providers.dispose();
      await open();
      expect(chat.activeSessionId, owner);
      expect(await sync(), (added: 0, awaitingReply: false));
      nativeRows[5]['text'] = '电脑改写了一段文字。';
      await expectLater(sync(), throwsA(isA<OxHarnessException>()));
      expect(
        chat.messagesOf(owner).take(before.length).map((row) => row.toJson()),
        before,
      );
      expect(turns.map((turn) => turn['text']), ['核对目录']);
    });
  }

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
