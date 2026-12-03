import 'dart:io';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_list_tile.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/session_list_page.dart';
import 'package:orionekox/main.dart';

Future<({OxChatRuntimeController runtime, OxRouter router})> history(
  WidgetTester tester,
) async {
  final dir = Directory.systemTemp.createTempSync('ox-history-navigation-');
  addTearDown(() => dir.deleteSync(recursive: true));
  final disk = OxPersistenceService(filePath: '${dir.path}/state.json');
  final router = OxRouter();
  addTearDown(router.dispose);
  final rows = <String, dynamic>{};
  for (final session in ['home', 'south']) {
    final place = session == 'home' ? '北岸' : '南岸';
    final messages = <OxChatMessage>[
      for (var i = 0; i < 15; i++)
        OxChatMessage(
          createdAtMs: 0,
          id: 'note-$i',
          isUser: i.isEven,
          text: '$place 第 $i 段观测。',
        ),
      OxChatMessage(
        createdAtMs: 0,
        id: 'shared',
        isUser: true,
        text: '${'记录。' * 200}暗礁 · $place水尺读数完整。',
      ),
      for (var i = 0; i < 12; i++)
        OxChatMessage(
          createdAtMs: 0,
          id: 'buoy-$i',
          isUser: false,
          text: '暗礁 · $place 第 $i 号浮标。',
        ),
      for (var i = 15; i < 65; i++)
        OxChatMessage(
          createdAtMs: 0,
          id: 'note-$i',
          isUser: i.isEven,
          text: '$place 第 $i 段观测。',
        ),
    ];
    rows[session] = messages.map((m) => m.toJson()).toList();
  }
  disk.saveSync({
    'onboardingCompleted': true,
    'agents': [
      OxAgentSummary(id: 'north', name: '北岸').toJson(),
      OxAgentSummary(id: 'tide', name: '南岸').toJson(),
    ],
    'agentId': 'north',
    'activeChatSessionId': 'home',
    'chatSessions': [
      for (final (id, agent) in [('home', 'north'), ('south', 'tide')])
        OxChatSessionMeta(
          id: id,
          title: '观测日志',
          agentId: agent,
          updatedAt: '',
        ).toJson(),
    ],
    'chatMessages': rows,
  });
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(960, 760);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(OxApp(persistence: disk, router: router));
  await tester.pumpAndSettle();
  final runtime = tester
      .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
      .runtime!;
  runtime.saveDraft('北岸的草稿');
  await tester.tap(find.bySemanticsLabel('更多操作'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('会话历史'));
  await tester.pumpAndSettle();
  await tester.enterText(
    find.descendant(
      of: find.byType(SessionListPage),
      matching: find.byType(TextField),
    ),
    '暗礁',
  );
  await tester.pumpAndSettle();
  return (runtime: runtime, router: router);
}

Finder hit(String text) => find.byWidgetPredicate(
  (w) =>
      w is OxListTile &&
      w.title == '观测日志' &&
      w.subtitle?.contains(text) == true,
);

void main() {
  testWidgets('从聊天菜单查看附件来源，返回后可单独移除待发送附件', (tester) async {
    final (:runtime, :router) = await history(tester);
    router.pop();
    await tester.pumpAndSettle();
    const filename = '北岸历年观测站分布与到访路线说明图及文字备注.txt';
    const file = OxChatAttachment(
      id: 'map', name: filename, kind: OxAttachmentKind.file, sizeLabel: '5 B',
    );
    runtime.messages.add(OxChatMessage(
      id: 'map-source', isUser: true, text: '沿岸地图', attachments: [file],
    ));
    runtime.addPendingAttachment(file);
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('更多操作'));
    await tester.pumpAndSettle();
    final entry = find.text('已发送的附件');
    await tester.ensureVisible(entry);
    await tester.tap(entry);
    await tester.pumpAndSettle();
    final origin = router.activeSubEntry;
    expect(origin?.subRoute, OxSubRouteId.chatAttachments);
    expect(find.text(filename), findsNWidgets(2));
    expect(find.text('TXT · 5 B'), findsNWidgets(2));
    expect(find.text('删除'), findsOneWidget);
    await tester.tap(find.text(filename).last);
    await tester.pumpAndSettle();
    expect(find.text('附件预览 · $filename'), findsOneWidget);
    expect(find.text('本机找不到可预览的文件。'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('查看原消息'));
    await tester.pumpAndSettle();
    expect(router.memoryVisit?.sessionId, 'home');
    expect(runtime.highlightedMessageId, 'map-source');
    await tester.tap(find.bySemanticsLabel('返回会话附件'));
    await tester.pumpAndSettle();
    expect(router.activeSubEntry, same(origin));
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(find.text(filename), findsOneWidget);
    expect(find.text('删除'), findsNothing);
    expect(runtime.messages.last.attachments.single.id, 'map');
    expect(runtime.currentDraft, '北岸的草稿');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('历史正文多条命中按会话与消息定位，返回查询锚点与原草稿', (tester) async {
    final (:runtime, :router) = await history(tester);
    final historyScroll = find
        .descendant(
          of: find.byType(SessionListPage),
          matching: find.byType(Scrollable),
        )
        .first;
    final south = hit('南岸水尺读数');
    expect(hit('北岸水尺读数'), findsOneWidget);
    final origin = router.activeSubEntry;
    await tester.scrollUntilVisible(south, 380, scrollable: historyScroll);
    expect(hit('南岸 第 2 号浮标'), findsOneWidget);
    await tester.pumpAndSettle();
    final top = tester.getTopLeft(south).dy;
    await tester.tap(south);
    await tester.pumpAndSettle();
    expect(runtime.activeSessionId, 'south');
    expect(runtime.activeSession.agentId, 'tide');
    expect(runtime.highlightedMessageId, 'shared');
    expect(find.bySemanticsLabel('返回会话历史'), findsOneWidget);
    final message = find.textContaining('南岸水尺读数完整', findRichText: true);
    expect(message, findsOneWidget);
    final paragraph = tester.renderObject<RenderParagraph>(message);
    final offset = paragraph.text.toPlainText().indexOf('暗礁');
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: offset, extentOffset: offset + 2),
    );
    expect(boxes, isNotEmpty);
    final composer = tester.getRect(find.byKey(const ValueKey('chat_composer')));
    for (final box in boxes) {
      expect(paragraph.localToGlobal(box.toRect().topLeft).dy, greaterThan(0));
      expect(paragraph.localToGlobal(box.toRect().bottomRight).dy, lessThan(composer.top));
    }
    runtime.saveDraft('南岸的草稿');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(router.activeSubEntry, same(origin));
    expect(runtime.activeSessionId, 'home');
    expect(runtime.currentDraft, '北岸的草稿');
    expect(tester.getTopLeft(south).dy, closeTo(top, 1));
    final north = hit('北岸水尺读数');
    await tester.scrollUntilVisible(north, -300, scrollable: historyScroll);
    await tester.pumpAndSettle();
    await tester.tap(north);
    await tester.pumpAndSettle();
    expect(runtime.activeSessionId, 'home');
    expect(runtime.highlightedMessageId, 'shared');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final field = find.descendant(
      of: find.byType(SessionListPage),
      matching: find.byType(TextField),
    );
    await tester.ensureVisible(find.byType(SessionListPage));
    final list = find
        .descendant(
          of: find.byType(SessionListPage),
          matching: find.byType(Scrollable),
        )
        .first;
    tester.state<ScrollableState>(list).position.jumpTo(0);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, '暗礁');
    runtime.switchSession('south');
    expect(runtime.currentDraft, '南岸的草稿');
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('点选前编辑与切会话后首帧删除都不会定位到另一条消息', (tester) async {
    final (:runtime, :router) = await history(tester);
    final origin = router.activeSubEntry;
    final north = hit('北岸水尺读数');
    final staleTap = tester.widget<OxListTile>(north).onTap!;
    runtime.editMessage('shared', '北岸水尺已经更正');
    staleTap();
    await tester.pumpAndSettle();
    expect(router.activeSubEntry, same(origin));
    expect(runtime.highlightedMessageId, isNull);
    expect(north, findsNothing);
    final south = hit('南岸水尺读数');
    final scroll = find
        .descendant(
          of: find.byType(SessionListPage),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(south, 380, scrollable: scroll);
    tester.widget<OxListTile>(south).onTap!();
    expect(runtime.activeSessionId, 'south');
    runtime.deleteMessage('shared');
    await tester.pumpAndSettle();
    expect(router.activeSubEntry, same(origin));
    expect(runtime.activeSessionId, 'home');
    expect(runtime.currentDraft, '北岸的草稿');
    expect(runtime.highlightedMessageId, isNull);
    expect(south, findsNothing);
    expect(find.bySemanticsLabel('返回会话历史'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('只匹配标题时仍可返回原查询，多选按会话去重', (tester) async {
    final (:runtime, :router) = await history(tester);
    final list = find.byType(SessionListPage);
    await tester.tap(find.text('多选'));
    await tester.pumpAndSettle();
    final rows = find.descendant(of: list, matching: find.byType(OxListTile));
    expect(rows, findsNWidgets(2));
    await tester.tap(rows.first);
    await tester.pumpAndSettle();
    expect(find.text('删除 1'), findsOneWidget);
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    final field = find.descendant(of: list, matching: find.byType(TextField));
    await tester.enterText(field, '观测日志');
    await tester.pumpAndSettle();
    expect(rows, findsNWidgets(2));
    final origin = router.activeSubEntry;
    await tester.tap(hit('南岸'));
    await tester.pumpAndSettle();
    expect(runtime.activeSessionId, 'south');
    expect(runtime.highlightedMessageId, isNull);
    await tester.tap(find.bySemanticsLabel('返回会话历史'));
    await tester.pumpAndSettle();
    expect(router.activeSubEntry, same(origin));
    expect(tester.widget<TextField>(field).controller!.text, '观测日志');
    expect(runtime.activeSessionId, 'home');
    await tester.tap(hit('南岸'));
    await tester.pumpAndSettle();
    runtime.createSession('续写', agentId: 'tide');
    await tester.pumpAndSettle();
    expect(router.memoryVisit, isNull);
    expect(find.bySemanticsLabel('返回会话历史'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('批量删除须确认，取消时保留选中与会话', (tester) async {
    final (:runtime, :router) = await history(tester);
    await tester.tap(find.text('多选'));
    await tester.pumpAndSettle();
    await tester.tap(hit('南岸'));
    await tester.pumpAndSettle();
    expect(tester.widget<OxListTile>(hit('南岸')).selected, isTrue);

    await tester.tap(find.text('删除 1'));
    await tester.pumpAndSettle();
    expect(find.text('删除对话'), findsOneWidget);
    expect(runtime.sessions.map((session) => session.id), containsAll(['home', 'south']));
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('删除 1'), findsOneWidget);

    await tester.tap(find.text('删除 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除').last);
    await tester.pumpAndSettle();
    expect(runtime.sessions.map((session) => session.id), ['home']);
    expect(runtime.currentDraft, '北岸的草稿');
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.chatSessions);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('跨筛选核对删除对象，取消保留原选择，只删除最终勾选项', (tester) async {
    final (:runtime, :router) = await history(tester);
    runtime.renameSession('home', '海湾测站');
    runtime.renameSession('south', '山地测站');
    final field = find.descendant(of: find.byType(SessionListPage), matching: find.byType(TextField));
    await tester.tap(find.text('多选'));
    Future<void> select(String title) async {
      await tester.enterText(field, title);
      await tester.pumpAndSettle();
      await tester.tap(find.byWidgetPredicate((w) => w is OxListTile && w.title == title));
      await tester.pumpAndSettle();
    }
    await select('海湾测站');
    await select('山地测站');
    expect(find.text('已选中筛选结果外的 1 个对话'), findsOneWidget);
    Future<void> review() async {
      await tester.tap(find.text('删除 2'));
      await tester.pumpAndSettle();
    }
    await review();
    final outside = find.byWidgetPredicate((w) => w is OxListTile && w.subtitle == '筛选结果外 · 北岸');
    expect(tester.widget<OxListTile>(outside).title, '海湾测站');
    expect(find.text('已选 2 个对话，其中 1 个在筛选结果外。消息也会删除。'), findsOneWidget);
    await tester.tap(outside);
    await tester.pumpAndSettle();
    expect(find.text('已选 1 个对话。消息也会删除。'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(runtime.sessions, hasLength(2));
    await review();
    expect(tester.widget<OxListTile>(outside).selected, isTrue);
    await tester.tap(outside);
    await tester.pumpAndSettle();
    final inside = find.byWidgetPredicate((w) => w is OxListTile && w.title == '山地测站' && w.subtitle == '南岸');
    await tester.tap(inside);
    await tester.pumpAndSettle();
    final remove = find.byWidgetPredicate((w) => w is OxButton && w.label == '删除');
    expect(tester.widget<OxButton>(remove).onPressed, isNull);
    await tester.tap(inside);
    await tester.pumpAndSettle();
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(runtime.sessions.map((s) => s.id), ['home']);
    expect(runtime.currentDraft, '北岸的草稿');
    expect(tester.widget<TextField>(field).controller!.text, '山地测站');
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.chatSessions);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant({TargetPlatform.android, TargetPlatform.linux}));

  testWidgets('删除全部勾选对话后保留空会话', (tester) async {
    final (:runtime, :router) = await history(tester);
    await tester.tap(find.text('多选'));
    await tester.pumpAndSettle();
    await tester.tap(hit('北岸'));
    await tester.tap(hit('南岸'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除 2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除').last);
    await tester.pumpAndSettle();
    expect(runtime.sessions, hasLength(1));
    expect(runtime.activeSession.title, '新对话');
    expect(runtime.messages, isEmpty);
    expect(runtime.currentDraft, isEmpty);
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.chatSessions);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('大段历史后台检索只发布最新查询的命中和原文片段', (tester) async {
    final (:runtime, :router) = await history(tester);
    runtime.editMessage('note-25', '${'雨' * 64000}曾经有灯塔');
    final field = find.descendant(
      of: find.byType(SessionListPage),
      matching: find.byType(TextField),
    );
    await tester.enterText(field, '灯塔');
    await tester.enterText(field, '水尺');
    for (var i = 0; i < 60 && hit('北岸水尺读数').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(hit('北岸水尺读数'), findsOneWidget);
    expect(hit('灯塔'), findsNothing);
    expect(router.activeSubEntry!.subRoute, OxSubRouteId.chatSessions);
    await tester.enterText(field, '灯塔');
    for (var i = 0; i < 60 && hit('曾经有灯塔').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    final match = hit('曾经有灯塔');
    expect(match, findsOneWidget);
    expect(tester.widget<OxListTile>(match).subtitle!.length, lessThan(160));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
