import 'dart:io';

import 'package:flutter/gestures.dart'
    show PointerDeviceKind, PointerScrollEvent;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_v4_drawer.dart';
import 'package:orionekox/core/services/agents/ox_agent_presence.dart';
import 'package:orionekox/core/widgets/ox_toolbar_surface.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/main.dart';

void main() {
  testWidgets('窄窗聊天标题随滚动衔接并保留原入口', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(300, 760);
    // Without a top viewInset, the status bar contributes equally to both.
    const statusBar = FakeViewPadding(top: 24);
    tester.view.viewPadding = statusBar;
    tester.view.padding = statusBar;
    addTearDown(tester.view.reset);

    final temp = Directory.systemTemp.createTempSync('ox-compact-title-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final disk = OxPersistenceService(filePath: '${temp.path}/state.json');
    final router = OxRouter();
    final providers = OxAppProviders(persistence: disk);
    addTearDown(router.dispose);
    addTearDown(providers.dispose);
    final owner = providers.currentAgentId;
    const firstId = 'harbor';
    const secondId = 'trail';
    const firstTitle = '港湾日记';
    const secondTitle = '山道会话';
    const sessions = {firstId: firstTitle, secondId: secondTitle};
    disk.saveSync({
      'onboardingCompleted': true,
      'activeChatSessionId': firstId,
      'chatSessions': [
        for (final session in sessions.entries)
          OxChatSessionMeta(
            id: session.key,
            title: session.value,
            agentId: owner,
            updatedAt: '',
          ).toJson(),
      ],
      'chatMessages': {
        for (final id in sessions.keys)
          id: List.generate(
            24,
            (i) => OxChatMessage(
              id: '$id-$i',
              isUser: i.isEven,
              text: '第 $i 段观察记录。\n这里有两行独立的阅读内容。',
            ).toJson(),
          ),
      },
    });
    await tester.pumpWidget(
      OxApp(persistence: disk, providers: providers, router: router),
    );
    await tester.pumpAndSettle();

    final workbench = find.byType(ChatWorkbenchPage);
    final chat = tester.widget<ChatWorkbenchPage>(workbench).runtime!;
    final viewport = find.descendant(
      of: workbench,
      matching: find.byWidgetPredicate(
        (widget) => widget is ScrollView && widget.controller != null,
      ),
    );
    ScrollPosition history() =>
        tester.widget<ScrollView>(viewport).controller!.position;
    Finder messageRow(String id) => find.descendant(
      of: viewport,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is RepaintBoundary &&
            widget.key is ValueKey<String> &&
            (widget.key! as ValueKey<String>).value == id,
      ),
    );
    Finder titleText(String title) =>
        find.descendant(of: workbench, matching: find.text(title));
    Finder titleButton(String title) =>
        find.bySemanticsLabel('会话标题：$title，点击重命名');
    final brand = find.bySemanticsLabel('打开 OrionekoX 导航面板');
    final search = find.bySemanticsLabel('全局搜索');
    final more = find.bySemanticsLabel('更多操作');
    final drawer = find.byType(OxV4DrawerPanel);
    double toolbarBottom() =>
        tester.getCenter(brand).dy + ChatWorkbenchPage.navigationHeight / 2;

    Future<void> scroll(double delta) async {
      await tester.sendEventToBinding(
        PointerScrollEvent(
          kind: PointerDeviceKind.mouse,
          position: tester.getCenter(viewport),
          scrollDelta: Offset(0, delta),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> startReading() async {
      history().jumpTo(history().maxScrollExtent);
      await tester.pumpAndSettle();
      await scroll(-180);
      expect(history().extentAfter, greaterThan(100));
      history().jumpTo(history().minScrollExtent);
      await tester.pumpAndSettle();
      expect(history().extentBefore, 0);
    }

    void checkCompact(String title) {
      final button = titleButton(title);
      expect(button.hitTestable(), findsOneWidget);
      expect(tester.getTopLeft(button).dy, greaterThanOrEqualTo(statusBar.top));
      expect(
        tester.getCenter(button).dy,
        closeTo(tester.getCenter(brand).dy, 1),
      );
      expect(
        tester.getBottomRight(button).dy,
        lessThanOrEqualTo(toolbarBottom()),
      );
      expect(tester.getSize(button).height, greaterThanOrEqualTo(44));
      expect(
        tester.getTopLeft(button).dx,
        greaterThan(tester.getTopRight(brand).dx),
      );
      expect(
        tester.getTopRight(button).dx,
        lessThan(tester.getTopLeft(search).dx),
      );
      expect(
        tester
            .renderObject<RenderParagraph>(titleText(title))
            .didExceedMaxLines,
        isFalse,
      );
      expect(
        find.descendant(of: brand, matching: find.text('OrionekoX')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: brand, matching: find.byType(Icon)),
        findsNothing,
      );
      for (final control in [brand, search, more]) {
        expect(control.hitTestable(), findsOneWidget);
        expect(tester.getSize(control).shortestSide, greaterThanOrEqualTo(44));
      }
    }

    expect(chat.activeSessionId, firstId);
    expect(tester.getSize(workbench).width, 300);
    await startReading();
    final heading = titleText(firstTitle);
    final element = tester.element(heading);
    final expanded = tester.getRect(heading);
    final expandedSize = tester.widget<Text>(heading).style!.fontSize!;
    expect(
      tester.getTopLeft(titleButton(firstTitle)).dy,
      greaterThan(toolbarBottom()),
    );
    expect(expanded.top, greaterThan(toolbarBottom()));

    await scroll(31);
    expect(history().extentBefore, closeTo(31, 1));
    expect(tester.element(heading), same(element));
    final middle = tester.getRect(heading);
    final middleSize = tester.widget<Text>(heading).style!.fontSize!;
    final surface = find.descendant(
      of: workbench,
      matching: find.byType(OxToolbarSurface),
    );
    expect(tester.widget<OxToolbarSurface>(surface).scrolledUnder, isTrue);
    expect(tester.widget<OxToolbarSurface>(surface).dividerVisibility, 0);
    expect(middle.top, lessThan(expanded.top));
    expect(middleSize, lessThan(expandedSize));
    await scroll(160);
    expect(history().extentBefore, greaterThan(110));
    expect(tester.element(heading), same(element));
    expect(tester.getRect(heading).top, lessThan(middle.top));
    expect(tester.widget<Text>(heading).style!.fontSize!, lessThan(middleSize));
    expect(tester.widget<OxToolbarSurface>(surface).dividerVisibility, 1);
    checkCompact(firstTitle);

    await tester.tap(titleButton(firstTitle));
    await tester.pumpAndSettle();
    expect(find.text('重命名对话'), findsOneWidget);
    expect(drawer, findsNothing);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    final originalOffset = history().extentBefore;
    for (final width in [360.0, 300.0]) {
      tester.view.physicalSize = Size(width, 760);
      await tester.pumpAndSettle();
      expect(tester.getSize(workbench).width, width);
      expect(history().extentBefore, closeTo(originalOffset, 1));
      checkCompact(firstTitle);
    }

    final readingRows = <Finder, double>{};
    for (final message in chat.messages) {
      final row = messageRow(message.id);
      if (row.evaluate().isEmpty) continue;
      final top = tester.getTopLeft(row).dy;
      if (top > toolbarBottom() + 12 &&
          top < tester.getBottomLeft(viewport).dy - 140) {
        readingRows[row] = top;
      }
    }
    expect(readingRows, isNotEmpty);
    await tester.tap(search);
    await tester.pumpAndSettle();
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.search);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(router.activeSubEntry, isNull);
    for (final row in readingRows.entries) {
      expect(row.key, findsOneWidget);
      expect(tester.getTopLeft(row.key).dy, closeTo(row.value, 2));
    }
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.text('会话历史').hitTestable(), findsOneWidget);
    final scrim = tester.getBottomLeft(workbench) + const Offset(12, -24);
    await tester.tapAt(scrim);
    await tester.pumpAndSettle();
    expect(find.text('会话历史').hitTestable(), findsNothing);
    expect(viewport.hitTestable(), findsOneWidget);
    expect(chat.activeSessionId, firstId);

    await scroll(-history().extentBefore - 100);
    expect(history().extentBefore, 0);
    expect(tester.getRect(heading), expanded);
    await tester.tap(brand);
    await tester.pumpAndSettle();
    expect(drawer, findsOneWidget);
    expect(find.text('重命名对话'), findsNothing);
    await tester.tap(
      find
          .descendant(of: drawer, matching: find.text(secondTitle))
          .hitTestable(),
    );
    await tester.pumpAndSettle();
    expect(chat.activeSessionId, secondId);
    expect(drawer, findsNothing);
    await startReading();
    expect(
      tester.getTopLeft(titleButton(secondTitle)).dy,
      greaterThan(toolbarBottom()),
    );
    await scroll(180);
    checkCompact(secondTitle);
    expect(titleButton(firstTitle), findsNothing);

    final operation = Object();
    providers.agentPresence.beginActivity(
      operation,
      OxAgentActivityKind.memory,
      agentId: owner,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 280));
    final activity = find.bySemanticsLabel('正在整理记忆');
    expect(activity.hitTestable(), findsOneWidget);
    expect(tester.getSize(activity).shortestSide, greaterThanOrEqualTo(44));
    expect(titleButton(secondTitle).hitTestable(), findsOneWidget);
    expect(
      tester.getTopRight(titleButton(secondTitle)).dx,
      lessThan(tester.getTopLeft(activity).dx),
    );
    providers.agentPresence.end(operation);
    await tester.pumpAndSettle();
    expect(activity, findsNothing);
    checkCompact(secondTitle);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
