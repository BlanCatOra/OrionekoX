import 'dart:io';

import 'package:flutter/rendering.dart' show MatrixUtils, RenderParagraph;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_search_field.dart';
import 'package:orionekox/core/widgets/ox_toolbar_surface.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/widgets/ox_chat_search_match.dart';
import 'package:orionekox/main.dart';

const _originId = 'river-notes';
const _targetId = 'mountain-notes';
const _targetTitle = '山间观察';
const _originDraft = '河谷记录的草稿';
final _android = TargetPlatformVariant.only(TargetPlatform.android);
final _chat = find.byType(ChatWorkbenchPage);

Future<({OxChatRuntimeController runtime, OxRouter router})> _openChat(
  WidgetTester tester,
  List<OxChatMessage> messages, {
  double width = 360,
}) async {
  final directory = Directory.systemTemp.createTempSync('ox-search-match-');
  addTearDown(() => directory.deleteSync(recursive: true));
  final disk = OxPersistenceService(filePath: '${directory.path}/state.json');
  final providers = OxAppProviders(persistence: disk);
  final router = OxRouter();
  addTearDown(providers.dispose);
  addTearDown(router.dispose);
  disk.saveSync({
    'onboardingCompleted': true,
    'activeChatSessionId': _originId,
    'chatSessions': [
      for (final (id, title) in [
        (_originId, '河谷记录'),
        (_targetId, _targetTitle),
      ])
        OxChatSessionMeta(
          id: id,
          title: title,
          agentId: providers.currentAgentId,
          updatedAt: '',
        ).toJson(),
    ],
    'chatMessages': {
      _originId: [],
      _targetId: messages.map((message) => message.toJson()).toList(),
    },
  });

  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 760);
  tester.view.padding = const FakeViewPadding(top: 24);
  tester.platformDispatcher.textScaleFactorTestValue = 1.8;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    OxApp(persistence: disk, providers: providers, router: router),
  );
  await tester.pumpAndSettle();
  expect(
    MediaQuery.textScalerOf(tester.element(_chat)).scale(10),
    closeTo(18, 0.1),
  );
  final runtime = tester.widget<ChatWorkbenchPage>(_chat).runtime!;
  expect(runtime.activeSessionId, _originId);
  runtime.saveDraft(_originDraft);
  await tester.pumpAndSettle();
  expect(find.byType(OxChatSearchMatch), findsNothing);
  return (runtime: runtime, router: router);
}

Finder _queryField() => find.descendant(
  of: find.byType(OxSearchField),
  matching: find.byType(EditableText),
);

Finder _result(int number) =>
    find.text('$_targetTitle > 第 $number 条消息', findRichText: true);

Future<void> _search(WidgetTester tester, String term) async {
  await tester.tap(find.bySemanticsLabel('全局搜索'));
  await tester.pumpAndSettle();
  await tester.enterText(_queryField(), term);
  await tester.pumpAndSettle();
}

Future<void> _openResult(WidgetTester tester, int number) async {
  final result = _result(number);
  expect(result, findsOneWidget);
  await tester.ensureVisible(result);
  await tester.pump();
  await tester.tap(result);
  await tester.pumpAndSettle();
}

Finder _messageContaining(String text) => find.descendant(
  of: find.byType(OxChatSearchMatch),
  matching: find.byWidgetPredicate(
    (widget) =>
        widget is RichText &&
        widget.text.toPlainText(includeSemanticsLabels: false).contains(text),
  ),
);

List<Rect> _wordBoxes(WidgetTester tester, String word) {
  final message = _messageContaining(word);
  expect(message, findsOneWidget);
  final paragraph = tester.renderObject<RenderParagraph>(message);
  final start = paragraph.text
      .toPlainText(includeSemanticsLabels: false)
      .indexOf(word);
  final transform = paragraph.getTransformTo(null);
  final boxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: start, extentOffset: start + word.length),
  );
  expect(boxes, isNotEmpty);
  return boxes
      .map((box) => MatrixUtils.transformRect(transform, box.toRect()))
      .toList(growable: false);
}

Rect _readingArea(WidgetTester tester) {
  final toolbar = find.descendant(
    of: _chat,
    matching: find.byType(OxToolbarSurface),
  );
  final viewport = find.descendant(
    of: _chat,
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is CustomScrollView &&
          widget.center == const ValueKey('search-target'),
    ),
  );
  final composer = find.byKey(const ValueKey('chat_composer'));
  return Rect.fromLTRB(
    tester.getRect(viewport).left,
    tester.getRect(toolbar).bottom,
    tester.getRect(viewport).right,
    tester.getRect(composer).top,
  );
}

void _expectMarkedAndReadable(WidgetTester tester, List<Rect> boxes) {
  final mark = find.byType(OxChatSearchMatch);
  expect(mark, findsOneWidget);
  final paint = find.descendant(of: mark, matching: find.byType(CustomPaint));
  expect(tester.widget<CustomPaint>(paint.first).foregroundPainter, isNotNull);
  final readingArea = _readingArea(tester).inflate(0.5);
  for (final box in boxes) {
    expect(readingArea.contains(box.topLeft), isTrue);
    expect(readingArea.contains(box.bottomRight), isTrue);
  }
}

void main() {
  testWidgets('窄屏大字号搜索直接显示长消息命中并保留返回位置', (tester) async {
    const term = 'PINEVIEW';
    const head = '观测记录开头';
    final (runtime: runtime, router: router) = await _openChat(tester, [
      OxChatMessage(
        id: 'long-note',
        isUser: true,
        text: [
          head,
          for (var line = 1; line <= 38; line++) '第 $line 行的山间观测记录。',
          term,
          for (var line = 1; line <= 9; line++) '命中后的第 $line 行观测记录。',
        ].join('\n'),
      ),
      OxChatMessage(
        id: 'short-reply',
        isUser: false,
        text: '$term 是山间的观测站。',
      ),
    ]);

    await _search(tester, term);
    final searchPage = router.activeSubEntry;
    await _openResult(tester, 1);
    expect(runtime.activeSessionId, _targetId);
    expect(runtime.highlightedMessageId, 'long-note');
    _expectMarkedAndReadable(tester, _wordBoxes(tester, term));
    expect(
      _wordBoxes(tester, head).last.bottom,
      lessThan(_readingArea(tester).top),
    );

    final position = Scrollable.of(
      tester.element(_messageContaining(term)),
    ).position;
    final openedAt = position.pixels;
    final middle = _readingArea(tester).center;
    await tester.dragFrom(middle, const Offset(0, 128));
    await tester.pumpAndSettle();
    final earlier = position.pixels;
    expect(earlier, lessThan(openedAt));
    await tester.dragFrom(middle, const Offset(0, -184));
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(earlier));

    await tester.tap(find.bySemanticsLabel('返回搜索结果'));
    await tester.pumpAndSettle();
    expect(router.activeSubEntry, same(searchPage));
    expect(runtime.activeSessionId, _originId);
    expect(runtime.currentDraft, _originDraft);
    expect(tester.widget<EditableText>(_queryField()).controller.text, term);
    expect(_result(1), findsOneWidget);

    await _openResult(tester, 2);
    expect(runtime.highlightedMessageId, 'short-reply');
    _expectMarkedAndReadable(tester, _wordBoxes(tester, term));
    final shortPosition = Scrollable.of(
      tester.element(_messageContaining(term)),
    ).position;
    expect(shortPosition.pixels, closeTo(0, 0.5));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: _android);

  testWidgets('Markdown 长回复里跨行命中定位在可阅读区', (tester) async {
    const heading = '山峰天气与观测说明';
    const term = '松林尽头的山脊在晨光里逐渐显露出深浅交错的轮廓';
    final app = await _openChat(tester, [
      OxChatMessage(
        id: 'markdown-reply',
        isUser: false,
        text: [
          '# $heading',
          for (var line = 1; line <= 32; line++) '第 $line 段记录了林间的风声。',
          '**$term**',
          for (var line = 1; line <= 7; line++) '随后记录到的第 $line 次变化。',
        ].join('\n\n'),
      ),
    ], width: 340);

    await _search(tester, term);
    await _openResult(tester, 1);
    expect(app.runtime.activeSessionId, _targetId);
    expect(app.runtime.highlightedMessageId, 'markdown-reply');
    final boxes = _wordBoxes(tester, term);
    expect(boxes.map((box) => box.top).toSet().length, greaterThan(1));
    _expectMarkedAndReadable(tester, boxes);
    expect(
      _wordBoxes(tester, heading).last.bottom,
      lessThan(_readingArea(tester).top),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: _android);
}
