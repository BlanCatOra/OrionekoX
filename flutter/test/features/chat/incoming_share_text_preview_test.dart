import 'dart:io';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/incoming_share_sheet.dart';
import 'package:orionekox/main.dart';

const _original = 'river';
const _destination = 'trail';
const _originalTitle = '河岸笔记';
const _destinationTitle = '山路记事';
const _originalDraft = '河岸还没写完的草稿';
const _destinationDraft = '准备补上山路观测';
final _android = TargetPlatformVariant.only(TargetPlatform.android);
final _review = find.byType(OxIncomingShareSheet);
final _reader = find.byType(OxExcerptReader);

Finder _reviewControl(String text) =>
    find.descendant(of: _review, matching: find.text(text));

Future<void> _tap(WidgetTester tester, Finder control) async {
  await tester.ensureVisible(control);
  await tester.pump();
  await tester.tap(control);
  await tester.pumpAndSettle();
}

class _Inbox {
  static const _channel = MethodChannel('orionekox/incoming_share');
  final _queue = <Map<String, Object?>>[];
  final finished = <(String, bool)>[];

  void attach(WidgetTester tester) {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      if (call.method == 'next') return _queue.firstOrNull;
      if (call.method == 'finish') {
        final arguments = call.arguments as Map;
        final share = _queue.removeAt(0);
        expect(arguments['id'], share['id']);
        finished.add((
          arguments['id'] as String,
          arguments['keepFile'] as bool,
        ));
        return true;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
  }

  Future<void> send(WidgetTester tester, String id, String text) async {
    _queue.add({'id': id, 'text': text});
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      _channel.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('available'),
      ),
      (_) {},
    );
    await tester.pumpAndSettle();
    expect(_review, findsOneWidget);
  }
}

Future<
  ({OxChatRuntimeController runtime, OxPersistenceService disk, _Inbox inbox})
>
_mount(WidgetTester tester, {required Size viewport, double scale = 1}) async {
  final directory = Directory.systemTemp.createTempSync('ox-share-preview-');
  addTearDown(() => directory.deleteSync(recursive: true));
  final disk = OxPersistenceService(filePath: '${directory.path}/state.json');
  const agent = 'notes';
  disk.saveSync({
    'onboardingCompleted': true,
    'agentId': agent,
    'agents': [OxAgentSummary(id: agent, name: '读记助手').toJson()],
    'activeChatSessionId': _original,
    'chatSessions': [
      for (final (id, title) in [
        (_original, _originalTitle),
        (_destination, _destinationTitle),
      ])
        OxChatSessionMeta(
          id: id,
          title: title,
          agentId: agent,
          updatedAt: '',
        ).toJson(),
    ],
    'chatDrafts': {_original: _originalDraft, _destination: _destinationDraft},
    'chatMessages': {_original: [], _destination: []},
  });
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = viewport;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final inbox = _Inbox()..attach(tester);
  await tester.pumpWidget(OxApp(persistence: disk));
  await tester.pumpAndSettle();
  final runtime = tester
      .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
      .runtime!;
  expect(runtime.activeSessionId, _original);
  return (runtime: runtime, disk: disk, inbox: inbox);
}

RenderParagraph _previewParagraph(WidgetTester tester, String text) =>
    tester.renderObject<RenderParagraph>(_reviewControl(text));

void main() {
  testWidgets('系统分享可读到末行，返回保留目标并仅追加草稿', (tester) async {
    final (:runtime, :disk, :inbox) = await _mount(
      tester,
      viewport: const Size(360, 760),
    );
    const id = 'share-river-notes';
    const tail = '末行的观测记录';
    final body = [
      for (var i = 1; i <= 28; i++) '第 $i 行的步道观测记录。',
      tail,
    ].join('\n');
    await inbox.send(tester, id, body);
    expect(_previewParagraph(tester, body).didExceedMaxLines, isTrue);
    final reviewElement = tester.element(_review);

    await _tap(tester, _reviewControl(_originalTitle));
    await _tap(tester, find.widgetWithText(OxListTile, _destinationTitle).last);
    final openAfterMerge = find.descendant(
      of: _review,
      matching: find.byType(OxSwitch),
    );
    await _tap(tester, openAfterMerge);
    expect(tester.widget<OxSwitch>(openAfterMerge).value, isFalse);
    expect(_reviewControl(_destinationDraft), findsOneWidget);

    await _tap(tester, _reviewControl('阅读全文'));
    expect(find.text('分享正文'), findsOneWidget);
    final editor = find.descendant(
      of: _reader,
      matching: find.byType(EditableText),
    );
    final editable = tester.state<EditableTextState>(editor);
    expect(editable.widget.controller.text, body);
    final readingView = find.descendant(
      of: _reader,
      matching: find.byType(SingleChildScrollView),
    );
    final scroll = find
        .descendant(of: readingView, matching: find.byType(Scrollable))
        .first;
    final position = tester.state<ScrollableState>(scroll).position;
    expect(position.maxScrollExtent, greaterThan(0));
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    final render = editable.renderEditable;
    final selection = TextSelection(
      baseOffset: body.indexOf(tail),
      extentOffset: body.length,
    );
    final boxes = render.getBoxesForSelection(selection);
    expect(boxes, isNotEmpty);
    final bounds = tester.getRect(readingView).inflate(0.5);
    for (final box in boxes) {
      expect(
        bounds.contains(render.localToGlobal(box.toRect().topLeft)),
        isTrue,
      );
      expect(
        bounds.contains(render.localToGlobal(box.toRect().bottomRight)),
        isTrue,
      );
    }
    expect(runtime.hasAcceptedShare(id), isFalse);
    expect(inbox.finished, isEmpty);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_reader, findsNothing);
    expect(tester.element(_review), same(reviewElement));
    expect(_reviewControl(_destinationTitle), findsOneWidget);
    expect(_reviewControl(_destinationDraft), findsOneWidget);
    expect(tester.widget<OxSwitch>(openAfterMerge).value, isFalse);
    expect(runtime.currentDraft, _originalDraft);
    expect(runtime.savedDraftOf(_destination), _destinationDraft);

    await _tap(tester, _reviewControl('追加到草稿'));
    expect(_review, findsNothing);
    expect(runtime.activeSessionId, _original);
    expect(runtime.currentDraft, _originalDraft);
    expect(runtime.savedDraftOf(_destination), '$_destinationDraft\n\n$body');
    expect(
      disk.loadSync()['chatDrafts'][_destination],
      '$_destinationDraft\n\n$body',
    );
    expect(runtime.messagesOf(_destination), isEmpty);
    expect(inbox.finished, [(id, false)]);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: _android);

  testWidgets('分享正文按实际换行决定是否提供阅读全文', (tester) async {
    final (:runtime, disk: _, :inbox) = await _mount(
      tester,
      viewport: const Size(760, 760),
      scale: 1.8,
    );
    const short = '一\n二\n三\n四\n五';
    await inbox.send(tester, 'five-lines', short);
    expect(_previewParagraph(tester, short).didExceedMaxLines, isFalse);
    expect(_reviewControl('阅读全文'), findsNothing);
    await _tap(tester, _reviewControl('取消'));

    final wrapped = '山' * 90;
    await inbox.send(tester, 'wrapped-line', wrapped);
    expect(_previewParagraph(tester, wrapped).didExceedMaxLines, isFalse);
    expect(_reviewControl('阅读全文'), findsNothing);

    tester.view.physicalSize = const Size(320, 760);
    await tester.pumpAndSettle();
    expect(_previewParagraph(tester, wrapped).didExceedMaxLines, isTrue);
    expect(_reviewControl('阅读全文'), findsOneWidget);
    await _tap(tester, _reviewControl('阅读全文'));
    expect(
      find.descendant(of: _reader, matching: find.byType(SelectableText)),
      findsOneWidget,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    tester.view.physicalSize = const Size(760, 760);
    await tester.pumpAndSettle();
    expect(_previewParagraph(tester, wrapped).didExceedMaxLines, isFalse);
    expect(_reviewControl('阅读全文'), findsNothing);
    await _tap(tester, _reviewControl('取消'));
    expect(runtime.currentDraft, _originalDraft);
    expect(runtime.messagesOf(_original), isEmpty);
    expect(inbox.finished, [('five-lines', false), ('wrapped-line', false)]);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: _android);
}
