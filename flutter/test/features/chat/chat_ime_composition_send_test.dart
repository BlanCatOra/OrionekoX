import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart'
    show TextEditingValue, TextRange, TextSelection;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/main.dart';

const _prefix = '沿河记录';
const _inProgress = '$_prefix shu';
const _attachmentName = '水位.txt';
const _attachmentBody = '今日水位稳定。';
const _reply = '已收到。';
const _hint = '请先确认或取消输入法候选';
const _viewport = Size(412, 860);
const _keyboard = FakeViewPadding(bottom: 280);
final _input = find.descendant(
  of: find.byKey(const ValueKey('chat_composer')),
  matching: find.byType(EditableText),
);
final _send = find.bySemanticsLabel('发送').hitTestable();
final _android = TargetPlatformVariant.only(TargetPlatform.android);

typedef _Post = ({String method, String path, String content});

class _LoopbackBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

class _Fixture {
  _Fixture(
    this.disk,
    this.runtime,
    this.session,
    this.requests,
    this.attachment,
  );

  final OxPersistenceService disk;
  final OxChatRuntimeController runtime;
  final OxChatSessionMeta session;
  final List<_Post> requests;
  final OxChatAttachment? attachment;

  static Future<_Fixture> open(
    WidgetTester tester, {
    required bool attach,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = _viewport;
    addTearDown(tester.view.reset);
    final root = Directory.systemTemp.createTempSync('ox-ime-send-');
    addTearDown(() => root.deleteSync(recursive: true));
    final disk = OxPersistenceService(filePath: '${root.path}/state.json');
    disk.saveSync({'onboardingCompleted': true});
    final requests = <_Post>[];
    final server = (await tester.runAsync(() async {
      final host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      host.listen((request) async {
        final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
        final user = (body['messages'] as List).lastWhere(
          (row) => row['role'] == 'user',
        );
        requests.add((
          method: request.method,
          path: request.uri.path,
          content: user['content'] as String,
        ));
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        request.response.write(
          'data: {"choices":[{"index":0,"delta":{"content":"$_reply"},'
          '"finish_reason":"stop"}]}\n\ndata: [DONE]\n\n',
        );
        await request.response.close();
      });
      return host;
    }))!;
    addTearDown(() => server.close(force: true));
    final providers = OxAppProviders(persistence: disk)
      ..restoreFromDisk()
      ..upsertProvider(
        OxProviderConfig(
          id: 'trail-local',
          name: '本机回复服务',
          endpoint: 'http://127.0.0.1:${server.port}/v1',
          protocol: 'openai',
          models: const ['trail-model'],
          selectedModel: 'trail-model',
          supportsTools: false,
          authType: 'none',
        ),
      )
      ..upsertAgent(
        const OxAgentSummary(
          id: 'trail-desk',
          name: '沿河资料员',
          providerId: 'trail-local',
          model: 'trail-model',
        ),
      );
    addTearDown(providers.dispose);
    await tester.pumpWidget(OxApp(providers: providers, persistence: disk));
    await tester.pumpAndSettle();
    final runtime = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    final session = runtime.createSession('沿河笔记', agentId: 'trail-desk');
    runtime.messages.clear();
    OxChatAttachment? attachment;
    if (attach) {
      final file = File('${root.path}/$_attachmentName')
        ..writeAsStringSync(_attachmentBody);
      attachment = OxChatAttachment.local(
        id: 'water-level',
        name: _attachmentName,
        path: file.path,
        mime: 'text/plain',
        bytes: file.lengthSync(),
      );
      expect(
        runtime.addPendingAttachments([attachment], session: session),
        isTrue,
      );
    }
    await tester.pumpAndSettle();
    return _Fixture(disk, runtime, session, requests, attachment);
  }

  Map<String, dynamic> readDisk() =>
      OxPersistenceService(filePath: disk.filePath).loadSync();
}

Future<void> _observeNetwork(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 40)),
  );
  await tester.pumpAndSettle();
}

void main() {
  _LoopbackBinding();
  for (final (label, confirmed, attach) in [
    ('候选选字', '$_prefix 书', true),
    ('取消候选', _prefix, false),
    ('原样确认拼音', _inProgress, false),
  ]) {
    testWidgets('$label之前阻止发送，组合结束后只发送一次', (tester) async {
      final fixture = await _Fixture.open(tester, attach: attach);
      final pending = TextEditingValue(
        text: _inProgress,
        selection: TextSelection.collapsed(offset: _inProgress.length),
        composing: TextRange(
          start: _prefix.length + 1,
          end: _inProgress.length,
        ),
      );
      await tester.showKeyboard(_input);
      tester.view.viewInsets = _keyboard;
      tester.testTextInput.updateEditingValue(pending);
      await tester.pumpAndSettle();
      final originalEditor = tester.widget<EditableText>(_input);
      final focus = originalEditor.focusNode;
      expect(focus.hasPrimaryFocus, isTrue);
      expect(originalEditor.controller.value, pending);
      expect(_send, findsOneWidget);
      expect(find.text(_hint), findsNothing);

      await tester.runAsync(() => tester.tap(_send));
      await _observeNetwork(tester);
      expect(find.text(_hint).hitTestable(), findsOneWidget);
      expect(
        tester.getRect(find.text(_hint)).bottom,
        lessThan(_viewport.height - _keyboard.bottom),
      );
      expect(tester.widget<EditableText>(_input).focusNode, same(focus));
      expect(focus.hasPrimaryFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);
      expect(originalEditor.controller.value, pending);
      expect(fixture.runtime.messages.where((row) => row.isUser), isEmpty);
      expect(fixture.requests, isEmpty);
      if (fixture.attachment case final attached?) {
        expect(fixture.runtime.pendingAttachments.single, same(attached));
        expect(find.text(_attachmentName).hitTestable(), findsOneWidget);
      }
      fixture.runtime.flushDraftNow();
      final blockedState = fixture.readDisk();
      expect(blockedState['chatDrafts'][fixture.session.id], _inProgress);
      final blockedHistory =
          blockedState['chatMessages'][fixture.session.id] as List? ?? const [];
      expect(blockedHistory.where((row) => row['isUser'] == true), isEmpty);
      if (fixture.attachment case final attached?) {
        final files =
            blockedState['chatPendingAttachments'][fixture.session.id] as List;
        expect(files.single['path'], attached.path);
      }

      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: confirmed,
          selection: TextSelection.collapsed(offset: confirmed.length),
        ),
      );
      await _observeNetwork(tester);
      expect(find.text(_hint), findsNothing);
      expect(originalEditor.controller.value.composing, TextRange.empty);
      expect(fixture.requests, isEmpty);
      expect(_send, findsOneWidget);
      await tester.runAsync(() => tester.tap(_send));
      final end = DateTime.now().add(const Duration(seconds: 5));
      while (fixture.runtime.messages.lastOrNull?.deliveryState != 'sent' &&
          DateTime.now().isBefore(end)) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 40));
      }
      final content = attach
          ? '$confirmed\n\n[附件: $_attachmentName]\n$_attachmentBody'
          : confirmed;
      expect(fixture.requests, [
        (method: 'POST', path: '/v1/chat/completions', content: content),
      ]);
      final user = fixture.runtime.messages.singleWhere((row) => row.isUser);
      expect(user.text, confirmed);
      expect(fixture.runtime.messages.last.text, _reply);
      expect(fixture.runtime.messages.last.deliveryState, 'sent');
      expect(fixture.runtime.pendingAttachments, isEmpty);
      if (fixture.attachment case final attached?) {
        expect(user.attachments.single.path, attached.path);
      }
      final saved = fixture.readDisk();
      final savedUser = (saved['chatMessages'][fixture.session.id] as List)
          .singleWhere((row) => row['isUser'] == true);
      expect((savedUser['id'], savedUser['text']), (user.id, confirmed));
      if (fixture.attachment case final attached?) {
        expect(
          (savedUser['attachments'] as List).single['path'],
          attached.path,
        );
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }, variant: _android);
  }
}
