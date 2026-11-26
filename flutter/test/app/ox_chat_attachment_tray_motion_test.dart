import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';

void main() {
  Future<void> openChat(
    WidgetTester tester, {
    bool reduced = false,
    double textScale = 1,
    Size size = const Size(390, 844),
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
            body: ChatWorkbenchPage(providers: providers, showTopBar: false),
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

  testWidgets('收起过程中保留面板内容并屏蔽操作，可从当前高度重新展开', (tester) async {
    await openChat(tester);
    final closedY = inputY(tester);
    await tester.tap(add());
    await tester.pumpAndSettle();
    final openedY = inputY(tester);
    expect(find.semantics.byLabel('相册图片'), findsOne);
    expect(closedY - openedY, greaterThan(200));
    await tester.tap(close());
    await tester.pump();
    expect(image, findsOneWidget);
    expect(find.semantics.byLabel('相册图片'), findsNothing);
    await tester.pump(const Duration(milliseconds: 96));
    final midway = inputY(tester);
    expect(midway, greaterThan(openedY));
    expect(midway, lessThan(closedY));
    expect(image.hitTestable(), findsNothing);
    await tester.tap(add());
    await tester.pump();
    expect(inputY(tester), closeTo(midway, 1));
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
    await tester.pump(const Duration(milliseconds: 80));
    expect(inputY(tester), closeTo(opened, 1));
    tester.view.viewInsets = const FakeViewPadding(bottom: 52);
    await tester.pump(const Duration(milliseconds: 45));
    expect(inputY(tester), closeTo(opened, 1));
    tester.view.viewInsets = const FakeViewPadding(bottom: 160);
    await tester.pump(const Duration(milliseconds: 45));
    expect(inputY(tester), closeTo(opened, 1));
    await tester.pump(const Duration(milliseconds: 550));
    await tester.pumpAndSettle();
    expect(inputY(tester), closeTo(closed - 160, 1));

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

  testWidgets('窄屏两倍字号可滚动到所有附件操作', (tester) async {
    await openChat(tester, size: const Size(320, 620), textScale: 2);
    await tester.tap(add());
    await tester.pumpAndSettle();
    final grid = find.byType(GridView);
    final scrollable = find.descendant(
      of: grid,
      matching: find.byType(Scrollable),
    );
    final row = find.text('会话设置');
    await tester.scrollUntilVisible(row, 80, scrollable: scrollable);
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    expect(row.hitTestable(), findsOneWidget);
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
    expect(find.text('会话设置').hitTestable(), findsOneWidget);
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
}
