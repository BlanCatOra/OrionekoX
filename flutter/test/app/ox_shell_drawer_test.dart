import 'dart:ui' show PointerDeviceKind, Tristate;

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_shell.dart';
import 'package:orionekox/app/ox_v4_drawer.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_dialog.dart';
import 'package:orionekox/core/widgets/ox_icon_button.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/main.dart';

Future<OxRouter> _mountShell(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = OxRouter();
  final providers = OxAppProviders();
  addTearDown(router.dispose);
  addTearDown(providers.dispose);
  await tester.pumpWidget(OxApp(router: router, providers: providers));
  await tester.pumpAndSettle();
  return router;
}

void main() {
  final drawer = find.byType(OxV4DrawerPanel);
  final title = find.text('OrionekoX');
  final openNavigation = find.semantics.byLabel('打开 OrionekoX 导航面板');
  final navigationRegion = find.semantics.byLabel('主导航');
  final search = find.descendant(of: drawer, matching: find.byType(TextField));

  testWidgets('桌面标题支持键盘进入主导航，关闭后归还焦点', (tester) async {
    final router = await _mountShell(tester, const Size(1120, 720));
    final titleInk = find.ancestor(of: title, matching: find.byType(InkWell));
    final titleFocus = tester.widget<InkWell>(titleInk).focusNode!;
    final settings = find.semantics.byLabel('设置');
    expect(openNavigation, findsOne);
    expect(
      openNavigation.evaluate().single.getSemanticsData().hasAction(
        SemanticsAction.tap,
      ),
      isTrue,
    );
    expect(settings, findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(titleFocus.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(
      tester.getTopLeft(drawer).dx,
      inExclusiveRange(-OxV4DrawerPanel.widthFor(1120), 0),
    );
    await tester.pumpAndSettle();

    expect(drawer, findsOneWidget);
    expect(navigationRegion, findsOne);
    expect(
      navigationRegion.evaluate().single.getSemanticsData().hasAction(
        SemanticsAction.dismiss,
      ),
      isTrue,
    );
    expect(openNavigation, findsNothing);
    expect(find.semantics.byLabel('全局搜索'), findsNothing);
    final scope = FocusScope.of(tester.element(drawer));
    expect(scope.hasFocus, isTrue);
    for (var i = 0; i < 15; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(scope.hasFocus, isTrue);
      expect(scope.hasPrimaryFocus, isFalse);
    }

    final railIndicator = find.descendant(
      of: drawer,
      matching: find.byType(OxLiquidIndicator),
    );
    final selectedPosition = tester.widget<OxLiquidIndicator>(railIndicator);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text('设置')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<OxLiquidIndicator>(railIndicator).targetStart,
      selectedPosition.targetStart,
    );
    expect(
      find.semantics.byLabel('对话').evaluate().single.flagsCollection.isSelected,
      Tristate.isTrue,
    );
    expect(
      settings.evaluate().single.flagsCollection.isSelected,
      Tristate.isFalse,
    );
    await mouse.removePointer();

    await tester.enterText(search, '旅行');
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(drawer, findsNothing);
    expect(openNavigation, findsOne);
    expect(titleFocus.hasPrimaryFocus, isTrue);
    expect(tester.testTextInput.isVisible, isFalse);
    expect(router.tab, OxMainTab.chat);

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(drawer, findsOneWidget);
    await tester.tapAt(const Offset(600, 160));
    await tester.pumpAndSettle();
    expect(drawer, findsNothing);
    expect(titleFocus.hasPrimaryFocus, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('桌面状态提示显示时导航的关闭和新建仍可操作', (tester) async {
    for (final viewport in [const Size(1280, 800), const Size(600, 760)]) {
      final router = await _mountShell(tester, viewport);
      final narrow = viewport.width < OxV4DrawerPanel.wideBreakpoint;
      final chat = tester.widget<ChatWorkbenchPage>(
        find.byType(ChatWorkbenchPage),
      ).runtime!;
      final sessionCount = chat.sessions.length;
      if (narrow) {
        tester.view.viewInsets = const FakeViewPadding(bottom: 240);
        await tester.pumpAndSettle();
      }
      router.switchTab(OxMainTab.settings);
      await tester.pumpAndSettle();

      const feedback = '同步设置已保存';
      var actionCount = 0;
      OxToast.show(
        tester.element(find.byType(OxShell)),
        feedback,
        tone: OxToastTone.success,
        actionLabel: '查看详情',
        onAction: () => actionCount++,
        duration: const Duration(seconds: 30),
      );
      await tester.pumpAndSettle();
      final toast = find.byType(SnackBar);
      final surface = find
          .descendant(of: toast, matching: find.byType(Material))
          .first;
      final noticeBounds = tester.getRect(surface);
      expect(find.text(feedback), findsOneWidget);
      expect(noticeBounds.width, lessThan(viewport.width));

      final titleButton = find.descendant(
        of: find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              widget.properties.label == '打开 OrionekoX 导航面板',
        ),
        matching: find.byType(InkWell),
      );
      final newChat = find.widgetWithText(OxButton, '新建对话');
      final close = find.byWidgetPredicate(
        (widget) => widget is OxIconButton && widget.semanticLabel == '关闭导航',
      );
      Future<void> openDrawer() async {
        await tester.tap(titleButton, kind: PointerDeviceKind.mouse);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 55));
        expect(
          tester.getTopLeft(drawer).dx,
          inExclusiveRange(-OxV4DrawerPanel.widthFor(viewport.width), 0),
        );
        expect(tester.getRect(surface), noticeBounds);
        await tester.pumpAndSettle();
        expect(tester.getRect(surface), noticeBounds);
        expect(noticeBounds.overlaps(tester.getRect(newChat)), isFalse);
        expect(noticeBounds.overlaps(tester.getRect(close)), isFalse);
        expect(FocusScope.of(tester.element(drawer)).hasFocus, isTrue);
      }

      Future<void> activate(Finder control) async {
        final hitArea = find.descendant(
          of: control,
          matching: find.byType(GestureDetector),
        ).first;
        if (narrow) {
          final node = Focus.of(tester.element(hitArea));
          for (var i = 0; i < 40 && !node.hasPrimaryFocus; i++) {
            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.pump();
          }
          expect(node.hasPrimaryFocus, isTrue);
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        } else {
          await tester.tap(hitArea, kind: PointerDeviceKind.mouse);
        }
        await tester.pumpAndSettle();
      }

      await openDrawer();
      await activate(close);
      expect(drawer, findsNothing);
      expect(find.text(feedback), findsOneWidget);
      await openDrawer();
      await activate(newChat);
      expect(chat.sessions.length, sessionCount + 1);
      expect(router.tab, OxMainTab.chat);
      expect(drawer, findsNothing);
      expect(find.text(feedback), findsOneWidget);
      await tester.tap(find.text('查看详情'));
      await tester.pumpAndSettle();
      expect(actionCount, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      tester.view.resetViewInsets();
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('边缘滑动可打开导航，拖出边界后反向移动仍跟手', (tester) async {
    const viewport = Size(390, 780);
    final router = await _mountShell(tester, viewport);
    final width = OxV4DrawerPanel.widthFor(viewport.width);
    final edgeDrag = await tester.startGesture(const Offset(10, 150));
    await edgeDrag.moveBy(
      const Offset(28, 0),
      timeStamp: const Duration(milliseconds: 40),
    );
    await tester.pump();
    final firstPosition = tester.getTopLeft(drawer).dx;
    await edgeDrag.moveBy(
      Offset(width * 0.60, 0),
      timeStamp: const Duration(milliseconds: 300),
    );
    await tester.pump();
    expect(
      tester.getTopLeft(drawer).dx,
      closeTo(firstPosition + width * 0.60, 0.5),
    );
    await edgeDrag.up(timeStamp: const Duration(milliseconds: 550));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(drawer).dx, closeTo(0, 0.5));

    final drag = await tester.startGesture(const Offset(375, 150));
    await drag.moveBy(
      const Offset(-28, 0),
      timeStamp: const Duration(milliseconds: 40),
    );
    await drag.moveBy(
      Offset(-width * 1.05, 0),
      timeStamp: const Duration(milliseconds: 300),
    );
    await tester.pump();
    expect(tester.getTopLeft(drawer).dx, closeTo(-width, 0.5));

    await drag.moveBy(
      Offset(width * 0.60, 0),
      timeStamp: const Duration(milliseconds: 550),
    );
    await tester.pump();
    expect(tester.getTopLeft(drawer).dx, closeTo(-width * 0.40, 0.5));
    expect(tester.getSize(drawer).width, width);
    await drag.up(timeStamp: const Duration(milliseconds: 800));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(drawer).dx, closeTo(0, 0.5));

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.getTopLeft(drawer).dx, inExclusiveRange(-width, 0));
    await tester.pumpAndSettle();
    expect(drawer, findsNothing);
    expect(router.tab, OxMainTab.chat);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('手机导航将分区和操作放在下沿，重复进入终端保留当前页', (tester) async {
    const viewport = Size(390, 844);
    final router = await _mountShell(tester, viewport);
    await tester.tap(title);
    await tester.pumpAndSettle();

    final terminal = find.descendant(of: drawer, matching: find.text('终端'));
    final newChat = find.descendant(of: drawer, matching: find.text('新建对话'));
    final close = find.byWidgetPredicate(
      (widget) => widget is OxIconButton && widget.semanticLabel == '关闭导航',
    );
    expect(tester.getSize(drawer).width, 362);
    expect(tester.getCenter(terminal).dy, greaterThan(viewport.height * 0.60));
    expect(
      tester.getCenter(newChat).dy,
      closeTo(tester.getCenter(close).dy, 1),
    );
    expect(
      tester.getBottomLeft(search).dy,
      lessThan(tester.getTopLeft(newChat).dy),
    );

    await tester.tap(terminal);
    await tester.pumpAndSettle();
    final first = router.activeSubEntry;
    expect(first?.subRoute, OxSubRouteId.terminal);
    await tester.tap(title);
    await tester.pumpAndSettle();
    await tester.tap(terminal);
    await tester.pumpAndSettle();
    expect(router.activeSubEntry, same(first));
    expect(drawer, findsNothing);

    await tester.tap(title);
    await tester.pumpAndSettle();
    await tester.tap(search);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    final input = find.descendant(
      of: search,
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(input).focusNode.hasFocus, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('系统减弱动效时立即展开和关闭，保留手势与导航语义', (tester) async {
    final dispatcher = tester.platformDispatcher;
    dispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
    final router = await _mountShell(tester, const Size(360, 760));

    await tester.tap(title);
    await tester.pump();
    expect(tester.getTopLeft(drawer).dx, 0);
    expect(navigationRegion, findsOne);
    expect(find.semantics.byLabel('关闭导航'), findsOne);
    expect(openNavigation, findsNothing);

    final drag = await tester.startGesture(const Offset(260, 120));
    await drag.moveBy(const Offset(-28, 0));
    await drag.moveBy(const Offset(-180, 0));
    await tester.pump();
    expect(tester.getTopLeft(drawer).dx, 0);
    await drag.up();
    await tester.pump();
    expect(drawer, findsNothing);
    expect(openNavigation, findsOne);
    expect(router.tab, OxMainTab.chat);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
