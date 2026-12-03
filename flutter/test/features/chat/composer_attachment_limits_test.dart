import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/semantics.dart' show SemanticsProperties;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_segmented_control.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';

const _draft = '继续编写观测笔记。';
const _textModel = 'fixture-text';
const _imageModel = 'fixture-image';
const _reply = '已收到。';
const _channel = MethodChannel('orionekox/file_picker');
const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';
final _android = TargetPlatformVariant.only(TargetPlatform.android);

class _RealHttp extends HttpOverrides {}

typedef _Request = ({String path, Map<String, dynamic> body});

class _Fixture {
  _Fixture(this.endpoint, this.requests) {
    directory = Directory.systemTemp.createTempSync('ox-draft-attachment-');
    disk = OxPersistenceService(filePath: '${directory.path}/state.json');
    providers = OxAppProviders(persistence: disk)
      ..upsertProvider(
        OxProviderConfig(
          id: 'local',
          name: '本机',
          endpoint: endpoint,
          protocol: 'openai',
          models: const [_textModel, _imageModel],
          selectedModel: _imageModel,
          supportsVision: true,
          modelCapabilities: const {
            _textModel: OxModelCapabilities(supportsVision: false),
            _imageModel: OxModelCapabilities(supportsVision: true),
          },
        ),
      )
      ..upsertAgent(
        const OxAgentSummary(
          id: 'reader',
          name: '校对',
          providerId: 'local',
          model: _imageModel,
        ),
      );
    runtime = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
      seedCardGreeting: false,
      resumeHarness: false,
    );
    session = runtime
        .createSession('观测笔记', agentId: 'reader', modelOverride: _textModel)
        .id;
    runtime.saveDraft(_draft);
    runtime.flushDraftNow();
    addTearDown(() {
      runtime.dispose();
      providers.dispose();
      directory.deleteSync(recursive: true);
    });
  }

  static Future<_Fixture> open(WidgetTester tester) async {
    final requests = <_Request>[];
    final server = (await tester.runAsync(() async {
      final listener = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      listener.listen((request) async {
        final payload = await utf8.decoder.bind(request).join();
        requests.add((
          path: request.uri.path,
          body: jsonDecode(payload) as Map<String, dynamic>,
        ));
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        request.response.write(
          'data: {"choices":[{"delta":{"content":"$_reply"}}]}\n\ndata: [DONE]\n\n',
        );
        await request.response.close();
      });
      return listener;
    }))!;
    addTearDown(() => server.close(force: true));
    return _Fixture('http://127.0.0.1:${server.port}/v1', requests);
  }

  final String endpoint;
  final List<_Request> requests;
  late final Directory directory;
  late final OxPersistenceService disk;
  late final OxAppProviders providers;
  late final OxChatRuntimeController runtime;
  late final String session;

  File file(String name) => File('${directory.path}/$name');

  Future<void> mount(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 850);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      OxMotionScope(
        config: const OxMotionConfig(reduceMotion: true),
        child: OxThemeScope(
          tokens: OxThemes.paperInk,
          child: MaterialApp(
            home: Scaffold(
              body: ChatWorkbenchPage(
                providers: providers,
                runtime: runtime,
                filePicker: OxFilePickerService(useDesktopPicker: false),
                showTopBar: false,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pick(
    WidgetTester tester,
    File file, {
    bool album = false,
  }) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call.method);
      return [file.path];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
    await _press(tester, find.bySemanticsLabel('添加附件'));
    await _press(tester, find.text(album ? '相册图片' : '文件'));
    await _waitFor(
      tester,
      find.bySemanticsLabel(
        RegExp('预览附件 ${RegExp.escape(file.uri.pathSegments.last)}'),
      ),
    );
    expect(calls, [album ? 'pickImages' : 'pickFiles']);
    expect(runtime.pendingAttachments.single.bytes, file.lengthSync());
  }

  SemanticsProperties sendControl(WidgetTester tester) => tester
      .widget<Semantics>(
        find.byWidgetPredicate(
          (widget) => widget is Semantics && widget.properties.label == '发送',
        ),
      )
      .properties;

  void expectBlocked(WidgetTester tester, File selected) {
    expect(sendControl(tester).enabled, isFalse);
    expect(sendControl(tester).onTap, isNull);
    expect(requests, isEmpty);
    expect(runtime.currentDraft, _draft);
    expect(runtime.lastErrorMessage, isNull);
    final reloaded = OxPersistenceService(filePath: disk.filePath).loadSync();
    expect(reloaded['chatDrafts'][session], _draft);
    expect(
      (reloaded['chatPendingAttachments'][session] as List).single['path'],
      selected.path,
    );
  }

  Future<void> send(WidgetTester tester) async {
    final control = sendControl(tester);
    expect(control.enabled, isTrue);
    await tester.runAsync(
      () => HttpOverrides.runWithHttpOverrides(
        control.onTap! as Future<void> Function(),
        _RealHttp(),
      ).timeout(const Duration(seconds: 7)),
    );
    await tester.pumpAndSettle();
    expect(runtime.messages.last.deliveryState, 'sent');
    expect(runtime.messages.last.text, _reply);
    expect(runtime.pendingAttachments, isEmpty);
    expect(runtime.currentDraft, isEmpty);
  }
}

Future<void> _press(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _waitFor(WidgetTester tester, Finder target) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (target.evaluate().isEmpty && DateTime.now().isBefore(deadline)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
  expect(target, findsWidgets);
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
  expect(tester.takeException(), isNull);
}

void main() {
  testWidgets('等待系统文件回执时禁用发送，读完后原正文和附件同批发出', (tester) async {
    final fixture = await _Fixture.open(tester);
    const fileText = '合成文件包含待核对的读数。';
    final file = fixture.file('reading.txt')..writeAsStringSync(fileText);
    final result = Completer<List<String>?>();
    final pickerCalls = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) {
      pickerCalls.add(call.method);
      return result.future;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(_channel, null);
      if (!result.isCompleted) result.complete(null);
    });

    await fixture.mount(tester);
    final previousSend = fixture.sendControl(tester).onTap!;
    await _press(tester, find.bySemanticsLabel('添加附件'));
    await _press(tester, find.text('文件'));
    expect(find.text('正在读取附件，完成后可发送'), findsOneWidget);
    expect(fixture.sendControl(tester).enabled, isFalse);
    expect(fixture.sendControl(tester).onTap, isNull);
    for (final label in ['相册图片', '拍照']) {
      await tester.tap(find.text(label), warnIfMissed: false);
    }
    await tester.tap(find.byKey(const ValueKey('send')), warnIfMissed: false);
    await tester.runAsync(
      () => HttpOverrides.runWithHttpOverrides(
        previousSend as Future<void> Function(),
        _RealHttp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(pickerCalls, ['pickFiles']);
    expect(fixture.requests, isEmpty);
    expect(fixture.runtime.messagesOf(fixture.session), isEmpty);
    expect(fixture.runtime.currentDraft, _draft);
    expect(fixture.runtime.pendingAttachments, isEmpty);

    result.complete([file.path]);
    await _waitFor(
      tester,
      find.bySemanticsLabel(
        RegExp('预览附件 ${RegExp.escape(file.uri.pathSegments.last)}'),
      ),
    );
    expect(find.text('正在读取附件，完成后可发送'), findsNothing);
    expect(fixture.runtime.pendingAttachments.single.path, file.path);
    expect(fixture.runtime.pendingAttachments.single.sha256, hasLength(64));
    await fixture.send(tester);
    final request = fixture.requests.single;
    final rows = (request.body['messages'] as List).cast<Map>();
    final content = jsonEncode(
      rows.singleWhere((row) => row['role'] == 'user')['content'],
    );
    expect(request.path, '/v1/chat/completions');
    expect(content, allOf(contains(_draft), contains(fileText)));
    final sent = fixture.runtime
        .messagesOf(fixture.session)
        .singleWhere((row) => row.isUser);
    expect(sent.text, _draft);
    expect(sent.attachments.single.path, file.path);
    expect(pickerCalls, ['pickFiles']);
    await _unmount(tester);
  }, variant: _android);

  testWidgets('选件占用属于发起会话，另一个会话可发送，取消后原正文可发送', (tester) async {
    final fixture = await _Fixture.open(tester);
    final result = Completer<List<String>?>();
    final calls = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) {
      calls.add(call.method);
      return result.future;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(_channel, null);
      if (!result.isCompleted) result.complete(null);
    });

    await fixture.mount(tester);
    await _press(tester, find.bySemanticsLabel('添加附件'));
    await _press(tester, find.text('文件'));
    expect(fixture.sendControl(tester).enabled, isFalse);
    const otherDraft = '另一条会话的待发文字。';
    final other = fixture.runtime
        .createSession('另一条会话', agentId: 'reader', modelOverride: _textModel)
        .id;
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), otherDraft);
    await _press(tester, find.bySemanticsLabel('添加附件'));
    expect(find.text('正在为其他会话读取附件'), findsOneWidget);
    await tester.tap(find.text('相册图片'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(calls, ['pickFiles']);
    expect(fixture.sendControl(tester).enabled, isTrue);
    await fixture.send(tester);
    expect(fixture.requests, hasLength(1));
    expect(
      fixture.runtime.messagesOf(other).singleWhere((row) => row.isUser).text,
      otherDraft,
    );
    expect(fixture.runtime.messagesOf(fixture.session), isEmpty);

    fixture.runtime.switchSession(fixture.session);
    await tester.pumpAndSettle();
    expect(find.text('正在读取附件，完成后可发送'), findsOneWidget);
    expect(fixture.sendControl(tester).enabled, isFalse);
    expect(fixture.runtime.currentDraft, _draft);
    result.complete(null);
    await tester.pumpAndSettle();
    expect(find.text('正在读取附件，完成后可发送'), findsNothing);
    expect(fixture.runtime.pendingAttachments, isEmpty);
    expect(fixture.runtime.currentDraft, _draft);
    await fixture.send(tester);
    expect(fixture.requests, hasLength(2));
    final original = fixture.runtime
        .messagesOf(fixture.session)
        .singleWhere((row) => row.isUser);
    expect(original.text, _draft);
    expect(original.attachments, isEmpty);
    expect(jsonEncode(fixture.requests.last.body), isNot(contains(otherDraft)));
    await _unmount(tester);
  }, variant: _android);

  testWidgets('超长文本选入时给出上限和摘录入口，边界大小仍可发送', (tester) async {
    final fixture = await _Fixture.open(tester);
    final oversized = fixture.file('长记录.txt')
      ..writeAsStringSync('Selected sample.'.padRight(65 * 1024, 'x'));
    final withinLimit = fixture.file('边界记录.txt')
      ..writeAsStringSync('At byte limit.'.padRight(64 * 1024, 'x'));
    await fixture.mount(tester);

    await fixture.pick(tester, oversized);
    expect(find.textContaining('每份 UTF-8 文本最多 64 KiB'), findsOneWidget);
    fixture.expectBlocked(tester, oversized);
    await _press(tester, find.text('预览并摘录'));
    await _waitFor(tester, find.text('阅读全文'));
    await _press(tester, find.text('阅读全文'));
    await _waitFor(tester, find.byType(OxExcerptReader));
    final region = find.descendant(
      of: find.byType(OxExcerptReader),
      matching: find.byType(SelectableRegion),
    );
    tester
        .state<SelectableRegionState>(region)
        .selectAll(SelectionChangedCause.keyboard);
    await tester.pump();
    await _press(tester, find.text('用选区替换待发附件'));
    expect(find.textContaining('8000 字符上限'), findsOneWidget);
    expect(fixture.runtime.pendingAttachments.single.name, '长记录.txt');
    expect(fixture.runtime.currentDraft, _draft);
    tester.state<SelectableRegionState>(region).clearSelection();
    await tester.pump();
    final body = find.descendant(
      of: region,
      matching: find.byWidgetPredicate(
        (w) =>
            w is RichText &&
            w.text.toPlainText().startsWith('Selected sample.'),
      ),
    );
    final paragraph = tester.renderObject<RenderParagraph>(body);
    final letter = paragraph
        .getBoxesForSelection(
          const TextSelection(baseOffset: 1, extentOffset: 2),
        )
        .first;
    await tester.longPressAt(paragraph.localToGlobal(letter.toRect().center));
    await tester.pumpAndSettle();
    expect(find.text('已选片段'), findsOneWidget);
    await _press(tester, find.text('用选区替换待发附件'));
    expect(find.byType(OxExcerptReader), findsNothing);
    expect(fixture.runtime.currentDraft, '$_draft\n\nSelected');
    expect(fixture.runtime.pendingAttachments, isEmpty);
    expect(find.textContaining('每份 UTF-8 文本最多 64 KiB'), findsNothing);
    await fixture.send(tester);
    final excerptRequest = jsonEncode(fixture.requests.single.body);
    expect(excerptRequest, contains(_draft));
    expect(excerptRequest, contains('Selected'));
    expect(excerptRequest, isNot(contains('sample.')));
    expect(excerptRequest, isNot(contains('长记录.txt')));

    await fixture.pick(tester, withinLimit);
    expect(find.textContaining('每份 UTF-8 文本最多 64 KiB'), findsNothing);
    await fixture.send(tester);
    expect(fixture.requests, hasLength(2));
    expect(jsonEncode(fixture.requests.last.body), contains('At byte limit.'));
    expect(oversized.lengthSync(), 65 * 1024);
    await _unmount(tester);
  }, variant: _android);

  testWidgets('模型覆盖拒绝图片发送并给出可用视觉模型，切换后发送同一图片', (tester) async {
    final fixture = await _Fixture.open(tester);
    final photo = fixture.file('观测图.png')..writeAsBytesSync(base64Decode(_png));
    await fixture.mount(tester);
    expect(fixture.runtime.activeEffectiveModel, _textModel);

    await fixture.pick(tester, photo, album: true);
    expect(find.textContaining('当前模型未启用视觉输入'), findsOneWidget);
    fixture.expectBlocked(tester, photo);
    await _press(tester, find.text('观测图.png'));
    await _waitFor(tester, find.textContaining('${photo.lengthSync()} 字节'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final original = fixture.runtime.pendingAttachments.single;

    await _press(tester, find.text('切换模型'));
    expect(find.text('切换到支持图片的模型'), findsOneWidget);
    final choices = find.byWidgetPredicate(
      (widget) =>
          widget is OxChoiceChipGroup<String> &&
          widget.items.any((item) => item.value == _imageModel),
    );
    expect(
      tester
          .widget<OxChoiceChipGroup<String>>(choices)
          .items
          .map((item) => item.value),
      [_imageModel],
    );
    await _press(
      tester,
      find.descendant(of: choices, matching: find.text(_imageModel)),
    );
    expect(fixture.runtime.activeEffectiveModel, _imageModel);
    expect(fixture.runtime.currentDraft, _draft);
    expect(fixture.runtime.pendingAttachments.single, same(original));
    expect(find.textContaining('当前模型未启用视觉输入'), findsNothing);
    await fixture.send(tester);
    final request = fixture.requests.single.body;
    expect(request['model'], _imageModel);
    expect(jsonEncode(request), contains('data:image/png;base64,$_png'));
    expect(jsonEncode(request), contains(_draft));
    await _unmount(tester);
  }, variant: _android);

  testWidgets('同名视觉模型仍向选中的服务商发送图片', (tester) async {
    final fixture = await _Fixture.open(tester);
    final sibling = fixture.runtime.createSession('另一条观测记录', agentId: 'reader', select: false);
    fixture.providers.upsertProvider(
      OxProviderConfig(
        id: 'alternate',
        name: '另一个服务商',
        endpoint: '${fixture.endpoint}/visual-route',
        protocol: 'openai',
        models: const [_textModel],
        selectedModel: _textModel,
        modelCapabilities: const {
          _textModel: OxModelCapabilities(supportsVision: true),
        },
      ),
    );
    final photo = fixture.file('观测图.png')..writeAsBytesSync(base64Decode(_png));
    await fixture.mount(tester);
    await fixture.pick(tester, photo, album: true);
    fixture.expectBlocked(tester, photo);
    await _press(tester, find.text('切换模型'));
    final otherChoices = find.byWidgetPredicate(
      (widget) =>
          widget is OxChoiceChipGroup<String> &&
          widget.items.any((item) => item.value == _textModel),
    );
    await _press(
      tester,
      find.descendant(of: otherChoices, matching: find.text(_textModel)),
    );
    expect(fixture.runtime.activeEffectiveModel, _textModel);
    expect(fixture.runtime.apiProviderOf(fixture.runtime.activeSession)?.id, 'alternate');
    expect(fixture.runtime.apiProviderOf(sibling)?.id, 'local');
    expect(
      fixture.providers.activeAgentById('reader')!.providerId,
      'local',
    );
    await fixture.send(tester);
    final request = fixture.requests.single;
    expect(request.path, '/v1/visual-route/chat/completions');
    expect(request.body['model'], _textModel);
    expect(jsonEncode(request.body), contains('data:image/png;base64,$_png'));
    await _unmount(tester);
  }, variant: _android);
}
