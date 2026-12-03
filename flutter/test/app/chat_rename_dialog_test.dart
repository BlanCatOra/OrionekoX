import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_v4_drawer.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/session_list_page.dart';
import 'package:orionekox/main.dart';

void main() {
  testWidgets('桌面对话重命名选中原标题，空白错误保留编辑并只保存目标标题', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(960, 650);
    addTearDown(tester.view.reset);
    final root = Directory.systemTemp.createTempSync('ox-rename-dialog-');
    final disk = OxPersistenceService(filePath: '${root.path}/state.json');
    final router = OxRouter();
    final providers = OxAppProviders(persistence: disk);
    addTearDown(() {
      router.dispose();
      providers.dispose();
      root.deleteSync(recursive: true);
    });
    const active = 'current-thread';
    const other = 'second-thread';
    const original = '散步记录';
    const otherTitle = '待核对资料';
    disk.saveSync({
      'onboardingCompleted': true,
      'sessionId': active,
      'activeChatSessionId': active,
      'chatSessions': [
        for (final (id, title) in [(active, original), (other, otherTitle)])
          OxChatSessionMeta(
            id: id,
            title: title,
            agentId: providers.currentAgentId,
            updatedAt: '刚刚',
          ).toJson(),
      ],
      'chatMessages': {
        active: [
          OxChatMessage(id: 'one', isUser: true, text: '去河边散步。').toJson(),
          OxChatMessage(id: 'two', isUser: false, text: '已记下。').toJson(),
        ],
      },
    });
    await tester.pumpWidget(
      OxApp(router: router, persistence: disk, providers: providers),
    );
    await tester.pumpAndSettle();
    final runtime = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    expect(runtime.activeSessionId, active);

    String storedTitle(String id) {
      final sessions = disk.loadSync()['chatSessions'] as List;
      return sessions.singleWhere((session) => session['id'] == id)['title']
          as String;
    }

    final dialog = find.byType(Dialog);
    final save = find.descendant(of: dialog, matching: find.text('保存'));
    final error = find.descendant(of: dialog, matching: find.text('请输入会话标题。'));
    final field = find.descendant(
      of: dialog,
      matching: find.byType(EditableText),
    );
    EditableText input() => tester.widget<EditableText>(field);
    void expectSelected(String expected) {
      expect(input().focusNode.hasPrimaryFocus, isTrue);
      expect(input().controller.text, expected);
      expect(
        input().controller.selection,
        TextSelection(baseOffset: 0, extentOffset: expected.length),
      );
    }

    Future<void> openFromHeading(String title) async {
      final heading = find.bySemanticsLabel('会话标题：$title，点击重命名');
      await tester.tap(heading.hitTestable());
      await tester.pumpAndSettle();
      expectSelected(title);
    }

    Future<void> inputText(String text) async {
      expect(input().focusNode.hasPrimaryFocus, isTrue);
      await tester.enterText(field, text);
      await tester.pumpAndSettle();
      expect(input().controller.text, text);
    }

    Future<void> keyboardSubmit() async {
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }

    const edited = '早晨的散步记录';
    await openFromHeading(original);
    await inputText(edited);
    await keyboardSubmit();
    expect(dialog, findsNothing);
    expect(runtime.activeSession.title, edited);
    expect(storedTitle(active), edited);

    await openFromHeading(edited);
    await inputText('取消用草稿');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    expect(storedTitle(active), edited);

    await openFromHeading(edited);
    await inputText('');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(dialog, findsOneWidget);
    expect(error, findsOneWidget);
    expect(storedTitle(active), edited);
    await inputText(' 　');
    await keyboardSubmit();
    expect(dialog, findsOneWidget);
    expect(error, findsOneWidget);
    expect(storedTitle(active), edited);
    await inputText('  河岸笔记  ');
    expect(error, findsNothing);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    expect(storedTitle(active), '河岸笔记');
    expect(storedTitle(other), otherTitle);

    router.pushSubRoute(OxSubRouteId.chatSessions);
    await tester.pumpAndSettle();
    final historyRow = find.descendant(
      of: find.byType(SessionListPage),
      matching: find.text(otherTitle),
    );
    await tester.longPress(historyRow.hitTestable());
    await tester.pumpAndSettle();
    expectSelected(otherTitle);
    await inputText('历史侧标题');
    await keyboardSubmit();
    expect(dialog, findsNothing);
    expect(runtime.activeSessionId, active);
    expect(storedTitle(active), '河岸笔记');
    expect(storedTitle(other), '历史侧标题');

    expect(router.pop(), isTrue);
    await tester.pumpAndSettle();
    final nav = find.bySemanticsLabel('打开 OrionekoX 导航面板');
    await tester.tap(nav.hitTestable());
    await tester.pumpAndSettle();
    final drawerRow = find.descendant(
      of: find.byType(OxV4DrawerPanel),
      matching: find.text('历史侧标题'),
    );
    await tester.longPress(drawerRow.hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.text('重命名此对话'));
    await tester.pumpAndSettle();
    expectSelected('历史侧标题');
    await inputText('侧栏标题');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    expect(storedTitle(active), '河岸笔记');
    expect(storedTitle(other), '侧栏标题');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
