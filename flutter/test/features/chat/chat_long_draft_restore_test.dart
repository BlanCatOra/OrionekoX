import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show StringCodec, SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_v4_drawer.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/main.dart';

const _origin = 'walk';
const _other = 'water';
const _originTitle = '步道巡查';
const _otherTitle = '潮位复核';
const _agent = 'field-notes';
const _otherDraft = '记下下一次的潮位。';
const _reply = '已收到记录。';
final _input = find.descendant(
  of: find.byKey(const ValueKey('chat_composer')),
  matching: find.byType(EditableText),
);

class _LoopbackBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

OxChatRuntimeController _runtime(WidgetTester tester) =>
    tester.widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage)).runtime!;

String _editorText(WidgetTester tester) =>
    tester.widget<EditableText>(_input).controller.text;

String? _savedDraft(String path, String session) {
  final drafts =
      OxPersistenceService(filePath: path).loadSync()['chatDrafts'] as Map?;
  return drafts?[session] as String?;
}

Future<void> _openConversation(WidgetTester tester, String name) async {
  final navigation = find.bySemanticsLabel('打开 OrionekoX 导航面板').hitTestable();
  expect(navigation, findsOneWidget);
  await tester.tap(navigation);
  await tester.pumpAndSettle();
  final row = find.descendant(
    of: find.byType(OxV4DrawerPanel),
    matching: find.text(name),
  );
  await tester.ensureVisible(row);
  expect(row.hitTestable(), findsOneWidget);
  await tester.tap(row);
  await tester.pumpAndSettle();
}

void main() {
  _LoopbackBinding();
  testWidgets('长草稿从真实会话入口往返并冷开保留，明确发送一轮', (tester) async {
    final root = Directory.systemTemp.createTempSync('ox-draft-restore-');
    addTearDown(() => root.deleteSync(recursive: true));
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 860);
    addTearDown(tester.view.reset);
    Future<void> lifecycle(AppLifecycleState state) async {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        SystemChannels.lifecycle.name,
        const StringCodec().encodeMessage(state.toString()),
        null,
      );
    }

    await lifecycle(AppLifecycleState.resumed);
    addTearDown(() => lifecycle(AppLifecycleState.resumed));
    final submitted = <({String path, String body})>[];
    final host = (await tester.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
        final latest = (body['messages'] as List).lastWhere(
          (row) => row['role'] == 'user',
        );
        submitted.add((
          path: request.uri.path,
          body: latest['content'] as String,
        ));
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        request.response.write(
          'data: {"choices":[{"delta":{"content":"$_reply"},'
          '"finish_reason":"stop"}]}\n\ndata: [DONE]\n\n',
        );
        await request.response.close();
      });
      return server;
    }))!;
    addTearDown(() => host.close(force: true));

    final disk = OxPersistenceService(filePath: '${root.path}/state.json');
    final seed = '${'a' * 7990}TAILSEED0';
    disk.saveSync({
      'onboardingCompleted': true,
      'activeChatSessionId': _origin,
      'sessionId': _origin,
      'agentId': _agent,
      'chatSessions': [
        {'id': _origin, 'title': _originTitle, 'agentId': _agent},
        {'id': _other, 'title': _otherTitle, 'agentId': _agent},
      ],
      'chatDrafts': {_origin: seed, _other: _otherDraft},
    });
    final providers = OxAppProviders(persistence: disk)
      ..restoreFromDisk()
      ..upsertProvider(
        OxProviderConfig(
          id: 'field-local',
          name: '本机回复服务',
          endpoint: 'http://127.0.0.1:${host.port}/v1',
          protocol: 'openai',
          models: const ['field-model'],
          selectedModel: 'field-model',
          authType: 'none',
          supportsTools: false,
        ),
      )
      ..upsertAgent(
        const OxAgentSummary(
          id: _agent,
          name: '现场记录员',
          providerId: 'field-local',
          model: 'field-model',
        ),
      );
    addTearDown(providers.dispose);
    await tester.pumpWidget(OxApp(providers: providers, persistence: disk));
    await tester.pumpAndSettle();
    expect(_runtime(tester).activeSessionId, _origin);
    expect(_editorText(tester) == seed, isTrue, reason: '旧槽中的 7999 字草稿可以恢复');
    final original = _runtime(tester).activeSession;
    final overLimit = _runtime(tester).appendSystemShare(
      id: 'extra-share',
      session: original,
      agent: _agent,
      text: '注',
    );
    expect(overLimit, contains('8000 字符上限'));
    expect(_runtime(tester).hasAcceptedShare('extra-share'), isFalse);
    expect(_savedDraft(disk.filePath, _origin) == seed, isTrue);

    final edited = seed.replaceRange(140, 140, 'BM');
    await tester.enterText(_input, edited);
    await tester.pump();
    expect(find.text('8001 字'), findsOneWidget);
    await _openConversation(tester, _otherTitle);
    expect(_runtime(tester).activeSessionId, _other);
    expect(_editorText(tester), _otherDraft);
    expect(
      _savedDraft(disk.filePath, _origin) == edited,
      isTrue,
      reason: '切换写盘保留 8001 字',
    );
    await _openConversation(tester, _originTitle);
    expect(_runtime(tester).activeSessionId, _origin);
    expect(_editorText(tester) == edited, isTrue, reason: '切回原会话仍有最后一位尾标');
    expect(find.text('8001 字'), findsOneWidget);

    final beforeWait = '${'水' * 7999}👨‍👩‍👧‍👦';
    final afterWait = '${beforeWait}尾';
    await tester.enterText(_input, beforeWait);
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      _savedDraft(disk.filePath, _origin) == edited,
      isTrue,
      reason: '编辑未停满节流时间',
    );
    await tester.enterText(_input, afterWait);
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      _savedDraft(disk.filePath, _origin) == edited,
      isTrue,
      reason: '连续编辑合并到下一次写入',
    );
    await tester.pump(const Duration(milliseconds: 201));
    expect(
      _savedDraft(disk.filePath, _origin) == afterWait,
      isTrue,
      reason: '节流写指向最后一版完整正文',
    );

    final background = '${afterWait}背景保存';
    await tester.enterText(_input, background);
    await tester.pump();
    expect(_savedDraft(disk.filePath, _origin) == afterWait, isTrue);
    await lifecycle(AppLifecycleState.paused);
    expect(
      _savedDraft(disk.filePath, _origin) == background,
      isTrue,
      reason: '进入后台时立即保存完整草稿',
    );
    await lifecycle(AppLifecycleState.resumed);
    await tester.pump();

    final lastEdit = '$background\n末尾仍在';
    await tester.enterText(_input, lastEdit);
    await tester.pump();
    expect(_savedDraft(disk.filePath, _origin) == background, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    final cold = OxPersistenceService(filePath: disk.filePath);
    await tester.pumpWidget(OxApp(persistence: cold));
    await tester.pumpAndSettle();
    expect(_runtime(tester).activeSessionId, _origin);
    expect(_editorText(tester) == lastEdit, isTrue, reason: '冷开恢复并保留末次编辑及组合表情');
    expect(_savedDraft(disk.filePath, _other), _otherDraft);
    expect(submitted.length, 0);

    final send = find.bySemanticsLabel('发送').hitTestable();
    expect(send, findsOneWidget);
    await tester.runAsync(() => tester.tap(send));
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (_runtime(tester).messages.lastOrNull?.deliveryState != 'sent' &&
        DateTime.now().isBefore(deadline)) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(submitted.length, 1);
    expect(submitted.single.path, '/v1/chat/completions');
    expect(
      submitted.single.body == lastEdit,
      isTrue,
      reason: '明确发送一次，回环收件正文无损',
    );
    final runtime = _runtime(tester);
    final user = runtime.messages.singleWhere((message) => message.isUser);
    expect(user.text == lastEdit, isTrue, reason: '用户消息正文与完整草稿一致');
    expect(runtime.messages.last.text, _reply);
    expect(_savedDraft(disk.filePath, _origin), isNull);
    expect(_savedDraft(disk.filePath, _other), _otherDraft);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
