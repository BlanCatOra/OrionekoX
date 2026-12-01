import 'package:flutter/rendering.dart' show RenderClipRRect;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:ox_glass/ox_glass.dart' show OxRefractiveBackdrop;

void main() {
  Future<void> openChat(
    WidgetTester tester, {
    bool reduced = false,
    double textScale = 1,
    Size size = const Size(390, 844),
    TextDirection textDirection = TextDirection.ltr,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    final providers = OxAppProviders();
    addTearDown(providers.dispose);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: OxMotionScope(
          config: OxMotionConfig(reduceMotion: reduced),
          child: Scaffold(
            resizeToAvoidBottomInset: false,
            body: Directionality(
              textDirection: textDirection,
              child: ChatWorkbenchPage(providers: providers, showTopBar: false),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder add() => find.bySemanticsLabel('添加附件');
  Finder close() => find.bySemanticsLabel('收起附件面板');
  final image = find.text('相册图片');
  double inputY(WidgetTester tester) =>
      tester.getCenter(find.byType(EditableText)).dy;

  Rect outline(WidgetTester tester) {
    final render = tester.renderObject<RenderClipRRect>(
      find
          .descendant(
            of: find.byType(OxAnchoredReveal),
            matching: find.byType(ClipRRect),
          )
          .first,
    );
    final bounds = render.clipper!.getClip(render.size).outerRect;
    return render.localToGlobal(bounds.topLeft) & bounds.size;
  }

  for (final direction in TextDirection.values) {
    testWidgets('宽窗 ${direction.name} 从输入框加号展开并缩回原处', (tester) async {
      await openChat(
        tester,
        size: const Size(1280, 844),
        textDirection: direction,
      );
      await tester.tap(add());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 70));
      final opening = outline(tester);
      expect(opening.width, inExclusiveRange(0.0, 65.0));
      expect(opening.center.dx, closeTo(tester.getCenter(close()).dx, 8));
      final backdrop = tester.getRect(
        find.descendant(
          of: find.byType(OxAnchoredReveal),
          matching: find.byType(OxRefractiveBackdrop),
        ),
      );
      expect(backdrop.topLeft, opening.topLeft);
      expect(backdrop.size, opening.size);
      expect(find.semantics.byLabel('相册图片'), findsNothing);
      expect(image.hitTestable(), findsNothing);
      await tester.pumpAndSettle();
      expect(outline(tester).width, greaterThan(1000));
      expect(image.hitTestable(), findsOneWidget);

      await tester.tap(close());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 225));
      final closing = outline(tester);
      expect(closing.width, inExclusiveRange(0.0, 65.0));
      expect(closing.center.dx, closeTo(tester.getCenter(add()).dx, 8));
      expect(image.hitTestable(), findsNothing);
      await tester.pumpAndSettle();
      expect(find.byType(OxAnchoredReveal), findsNothing);
    });
  }

  testWidgets('收起过程中保留面板内容并屏蔽操作，可从当前高度重新展开', (tester) async {
    await openChat(tester);
    final closedY = inputY(tester);
    await tester.tap(add());
    await tester.pumpAndSettle();
    final openedY = inputY(tester);
    expect(find.semantics.byLabel('相册图片'), findsOne);
    expect(closedY - openedY, inInclusiveRange(125, 170));
    await tester.tap(close());
    await tester.pump();
    expect(image, findsOneWidget);
    expect(find.semantics.byLabel('相册图片'), findsNothing);
    await tester.pump(const Duration(milliseconds: 96));
    final midway = inputY(tester);
    expect(midway, greaterThan(openedY));
    expect(midway, lessThan(closedY));
    expect(image.hitTestable(), findsNothing);
    final midOutline = outline(tester);
    await tester.tap(add());
    await tester.pump();
    expect(inputY(tester), closeTo(midway, 1));
    expect(outline(tester).width, closeTo(midOutline.width, 1));
    await tester.pumpAndSettle();
    expect(image, findsOneWidget);
    expect(inputY(tester), closeTo(openedY, 1));
    await tester.tap(close());
    await tester.pumpAndSettle();
    expect(image, findsNothing);
    expect(inputY(tester), closeTo(closedY, 1));
  });

  testWidgets('键盘与附件共用底部空间，交接期间输入框保持在键盘上方', (tester) async {
    await openChat(tester);
    await tester.showKeyboard(find.byType(EditableText));
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();
    final keyboardY = inputY(tester);
    await tester.tap(add());
    await tester.pump();
    expect(inputY(tester), closeTo(keyboardY, 1));
    tester.view.viewInsets = const FakeViewPadding(bottom: 150);
    await tester.pump(const Duration(milliseconds: 36));
    expect(inputY(tester), closeTo(keyboardY, 1));
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(inputY(tester), closeTo(keyboardY, 1));
    await tester.showKeyboard(find.byType(EditableText));
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pump();
    expect(inputY(tester), closeTo(keyboardY, 1));
    await tester.pumpAndSettle();
    expect(image, findsNothing);
  });

  testWidgets('面板交给系统键盘时先等原生高度，短键盘和硬件键盘都能释放空间', (tester) async {
    await openChat(tester);
    final closed = inputY(tester);
    await tester.tap(add());
    await tester.pumpAndSettle();
    final opened = inputY(tester);
    await tester.showKeyboard(find.byType(EditableText));
    await tester.pump();
    final input = tester.widget<EditableText>(find.byType(EditableText));
    expect(input.focusNode.hasFocus, isTrue);
    expect(find.semantics.byLabel('相册图片'), findsNothing);
    await tester.pump(const Duration(milliseconds: 80));
    expect(inputY(tester), closeTo(opened, 1));
    tester.view.viewInsets = const FakeViewPadding(bottom: 52);
    await tester.pump(const Duration(milliseconds: 45));
    expect(inputY(tester), closeTo(opened, 1));
    tester.view.viewInsets = const FakeViewPadding(bottom: 112);
    await tester.pump(const Duration(milliseconds: 45));
    expect(inputY(tester), closeTo(opened, 1));
    await tester.pump(const Duration(milliseconds: 550));
    await tester.pumpAndSettle();
    expect(inputY(tester), closeTo(closed - 112, 1));

    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    await tester.tap(add());
    await tester.pumpAndSettle();
    await tester.showKeyboard(find.byType(EditableText));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(inputY(tester), closeTo(closed, 1));
    expect(image, findsNothing);
  });

  testWidgets('窄屏两倍字号保留两列并可滚动至文件选择', (tester) async {
    await openChat(tester, size: const Size(320, 620), textScale: 2);
    await tester.tap(add());
    await tester.pumpAndSettle();
    final grid = find.byType(GridView);
    final layout = tester.widget<GridView>(grid).gridDelegate
        as SliverGridDelegateWithFixedCrossAxisCount;
    expect(layout.crossAxisCount, 2);
    final scrollable = find.descendant(
      of: grid,
      matching: find.byType(Scrollable),
    );
    final row = find.text('文件');
    await tester.scrollUntilVisible(row, 80, scrollable: scrollable);
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    expect(row.hitTestable(), findsOneWidget);
    expect(find.text('会话设置'), findsNothing);
    expect(find.text('生成图片'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('面板尚在展开时点击输入框，等待键盘期间保持当前高度', (tester) async {
    await openChat(tester);
    final input = find.byType(EditableText);
    final closed = inputY(tester);
    await tester.tap(add());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final opening = inputY(tester);
    expect(opening, lessThan(closed));

    await tester.tap(input);
    await tester.pump();
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.pump(const Duration(milliseconds: 150));
    expect(inputY(tester), closeTo(opening, 1));

    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();
    expect(inputY(tester), closeTo(closed - 280, 1));
    expect(image, findsNothing);
  });

  testWidgets('矮横屏的高键盘与附件面板交接时输入框保持原位', (tester) async {
    await openChat(tester, size: const Size(700, 360), textScale: 1.5);
    tester.view.viewPadding = const FakeViewPadding(bottom: 16);
    tester.view.viewInsets = const FakeViewPadding(bottom: 239);
    await tester.showKeyboard(find.byType(EditableText));
    await tester.pumpAndSettle();
    final y = inputY(tester);

    await tester.tap(add());
    await tester.pump();
    tester.view.viewInsets = FakeViewPadding.zero;
    tester.view.padding = const FakeViewPadding(bottom: 16);
    await tester.pumpAndSettle();
    expect(inputY(tester), closeTo(y, 1));
    expect(find.text('文件').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('键盘有系统导航区时，交接只保留一份底部安全距离', (tester) async {
    await openChat(tester);
    tester.view.viewPadding = const FakeViewPadding(bottom: 24);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.showKeyboard(find.byType(EditableText));
    await tester.pumpAndSettle();
    final y = inputY(tester);
    await tester.tap(add());
    await tester.pump();
    tester.view.viewInsets = FakeViewPadding.zero;
    tester.view.padding = const FakeViewPadding(bottom: 24);
    await tester.pumpAndSettle();
    expect(inputY(tester), closeTo(y, 1));
    expect(find.text('文件').hitTestable(), findsOneWidget);
  });

  testWidgets('从键盘打开附件后收起，恢复输入焦点和底部占位', (tester) async {
    await openChat(tester);
    final input = find.byType(EditableText);
    await tester.showKeyboard(input);
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();
    final y = inputY(tester);
    await tester.tap(add());
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(input).focusNode.hasFocus, isFalse);

    await tester.tap(close());
    await tester.pump();
    expect(tester.widget<EditableText>(input).focusNode.hasFocus, isTrue);
    expect(inputY(tester), closeTo(y, 1));
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();
    expect(inputY(tester), closeTo(y, 1));
    expect(image, findsNothing);
  });

  testWidgets('减弱动效时附件面板立即收起', (tester) async {
    await openChat(tester, reduced: true);
    await tester.tap(add());
    await tester.pump();
    expect(image.hitTestable(), findsOneWidget);
    await tester.tap(close());
    await tester.pump();
    expect(image, findsNothing);
  });

  testWidgets('收起时开启系统减少动态效果会立即完成，后续展开直接到位', (tester) async {
    await openChat(tester);
    final closed = inputY(tester);
    await tester.tap(add());
    await tester.pumpAndSettle();
    await tester.tap(close());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(OxAnchoredReveal), findsOneWidget);

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pump();
    expect(find.byType(OxAnchoredReveal), findsNothing);
    expect(inputY(tester), closeTo(closed, 1));

    await tester.tap(add());
    await tester.pump();
    expect(image.hitTestable(), findsOneWidget);
    expect(find.semantics.byLabel('相册图片'), findsOne);
  });
}
