import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart'
    show TextEditingValue, TextRange, TextSelection;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_dialog.dart';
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
  testWidgets('发送后保留输入，消息操作与详情从屏幕底部进场', (tester) async {
    final fixture = await _Fixture.open(tester, attach: false);
    tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 24);
    Future<void> inset(double height) async {
      tester.view.padding = FakeViewPadding(
        top: 24,
        bottom: height == 0 ? 24 : 0,
      );
      tester.view.viewInsets = FakeViewPadding(bottom: height);
      await tester.pump(const Duration(milliseconds: 16));
    }

    fixture.runtime.messages.addAll([
      for (var i = 0; i < 60; i++)
        OxChatMessage(id: 'turn-$i', isUser: i.isEven, text: '记录 $i'),
    ]);
    fixture.runtime.notifyListeners();
    await tester.pumpAndSettle();
    await tester.showKeyboard(_input);
    for (final height in [0, 6, 24, 64, 124, 203, 245, 268, 279, 280]) {
      await inset(height.toDouble());
    }
    await tester.enterText(_input, _prefix);
    await tester.pumpAndSettle();
    final field = tester.widget<EditableText>(_input);
    final before = tester.getRect(_input);
    await tester.runAsync(() => tester.tap(_send));
    final end = DateTime.now().add(const Duration(seconds: 5));
    while (fixture.runtime.messages.lastOrNull?.text != _reply &&
        DateTime.now().isBefore(end)) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 16)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();
    expect(fixture.runtime.messages.last.text, _reply);
    expect((tester.getCenter(_input) - before.center).distance, lessThan(0.5));
    final keptFocus = field.focusNode.hasPrimaryFocus;
    await tester.enterText(_input, '下一条');
    await tester.pumpAndSettle();
    final sent = find.text(_prefix, findRichText: true);
    expect(sent.hitTestable(), findsOneWidget);
    await tester.longPress(sent);
    await tester.pump();
    final action = find.text('消息操作');
    final positions = <double>[];
    for (final height in [
      280,
      280,
      280,
      280,
      278,
      263,
      244,
      215,
      178,
      139,
      98,
      64,
      39,
      24,
      7,
      0,
    ]) {
      await inset(height.toDouble());
      positions.add(tester.getTopLeft(action).dy);
    }
    await tester.pumpAndSettle();
    positions.add(tester.getTopLeft(action).dy);
    final detail = find.text('查看消息详情');
    await tester.ensureVisible(detail);
    await tester.tap(detail);
    await tester.pumpAndSettle();
    expect(find.text('消息详情'), findsOneWidget);
    expect(field.focusNode.hasPrimaryFocus, isFalse);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.showKeyboard(_input);
    await inset(280);
    await tester.pumpAndSettle();
    expect(field.controller.text, '下一条');
    expect((tester.getCenter(_input) - before.center).distance, lessThan(0.5));
    expect(keptFocus, isTrue);
    for (var i = 1; i < positions.length; i++) {
      expect(positions[i], lessThanOrEqualTo(positions[i - 1] + 1));
    }
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: _android);

  testWidgets('弹层中的编辑框接手未收完的键盘', (tester) async {
    await _Fixture.open(tester, attach: false);
    await tester.enterText(_input, '原草稿');
    tester.view.viewInsets = _keyboard;
    await tester.pumpAndSettle();
    OxSheet.show<void>(
      tester.element(_input),
      title: '编辑',
      child: const TextField(autofocus: true),
    );
    await tester.pumpAndSettle();
    final editor = find.byType(EditableText).last;
    expect(
      tester.widget<EditableText>(editor).focusNode.hasPrimaryFocus,
      isTrue,
    );
    expect(
      tester.getRect(editor).bottom,
      lessThan(_viewport.height - _keyboard.bottom),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: _android);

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
      expect(focus.hasPrimaryFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);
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
