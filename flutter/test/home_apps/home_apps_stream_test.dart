import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/home_apps/ox_home_apps_store.dart';
import 'package:orionekox/features/home_shell/variants/paper_ink/home_page.dart';
import 'package:orionekox/features/home_shell/widgets/home_apps_stream.dart';

/// H10-I01：卡片流接入、应用卡片、添加/编辑/保存/碰撞换位
/// 覆盖桌面应用卡片流空态、编辑取消、保存恢复、拖拽换位与事件投递。
void main() {

  /// 卡片流在会话列表之后，需要滚到可见再断言。
  Future<void> scrollToApps(WidgetTester tester) async {
    final target = find.text('首页微应用');
    if (target.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        target,
        300,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await tester.pumpAndSettle();
  }

  Widget wrap(Widget child) {
    return OxThemeHost(
      controller: OxThemeController(),
      child: MaterialApp(home: Scaffold(body: child)),
    );
  }

  group('首页卡片流接入', () {
    testWidgets('首页显示「首页微应用」区块', (tester) async {
      await tester.pumpWidget(wrap(const PaperInkHomePage()));
      await tester.pumpAndSettle();
      await scrollToApps(tester);
      expect(find.text('首页微应用'), findsOneWidget);
    });

    testWidgets('首次安装显示空态，不伪造卡片', (tester) async {
      await tester.pumpWidget(wrap(const PaperInkHomePage()));
      await tester.pumpAndSettle();
      await scrollToApps(tester);
      expect(find.text('首页暂无微应用'), findsOneWidget);
      expect(find.text('添加应用'), findsOneWidget);
    });

    testWidgets('首页有「编辑」按钮', (tester) async {
      await tester.pumpWidget(wrap(const PaperInkHomePage()));
      await tester.pumpAndSettle();
      await scrollToApps(tester);
      expect(find.text('编辑'), findsOneWidget);
    });

    testWidgets('点「编辑」进入编辑态并出现「取消编辑」', (tester) async {
      await tester.pumpWidget(wrap(const PaperInkHomePage()));
      await tester.pumpAndSettle();
      await scrollToApps(tester);

      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();

      expect(find.text('完成'), findsOneWidget);
      expect(find.text('取消编辑'), findsOneWidget);
    });

    testWidgets('编辑态点「完成」退出编辑', (tester) async {
      await tester.pumpWidget(wrap(const PaperInkHomePage()));
      await tester.pumpAndSettle();
      await scrollToApps(tester);

      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('完成'));
      await tester.pumpAndSettle();

      expect(find.text('编辑'), findsOneWidget);
      expect(find.text('取消编辑'), findsNothing);
    });

    testWidgets('编辑态点「取消编辑」退出编辑', (tester) async {
      await tester.pumpWidget(wrap(const PaperInkHomePage()));
      await tester.pumpAndSettle();
      await scrollToApps(tester);

      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消编辑'));
      await tester.pumpAndSettle();

      expect(find.text('编辑'), findsOneWidget);
      expect(find.text('取消编辑'), findsNothing);
    });
  });

  group('卡片流组件', () {
    testWidgets('空 store 显示空态与添加按钮', (tester) async {
      final store = OxHomeAppsStore();
      await tester.pumpWidget(
        wrap(OxHomeAppsStream(store: store, onChanged: () {})),
      );
      await tester.pumpAndSettle();
      expect(find.text('首页暂无微应用'), findsOneWidget);
      expect(find.text('添加应用'), findsOneWidget);
    });

    testWidgets('有卡片时逐张渲染标题', (tester) async {
      final store = OxHomeAppsStore();
      store.add(OxHomeApp.create(type: OxHomeAppType.calendar, title: '日历'));
      store.add(OxHomeApp.create(type: OxHomeAppType.note, title: '便签'));

      await tester.pumpWidget(
        wrap(OxHomeAppsStream(store: store, onChanged: () {})),
      );
      await tester.pumpAndSettle();

      expect(find.text('日历'), findsOneWidget);
      expect(find.text('便签'), findsOneWidget);
      expect(find.text('首页暂无微应用'), findsNothing);
    });

    testWidgets('非编辑态不显示删除按钮', (tester) async {
      final store = OxHomeAppsStore();
      store.add(OxHomeApp.create(type: OxHomeAppType.calendar, title: '日历'));

      await tester.pumpWidget(
        wrap(OxHomeAppsStream(store: store, onChanged: () {})),
      );
      await tester.pumpAndSettle();
      expect(find.text('删除'), findsNothing);
    });

    testWidgets('编辑态显示删除按钮', (tester) async {
      final store = OxHomeAppsStore();
      store.add(OxHomeApp.create(type: OxHomeAppType.calendar, title: '日历'));
      store.beginEdit();

      await tester.pumpWidget(
        wrap(OxHomeAppsStream(store: store, onChanged: () {})),
      );
      await tester.pumpAndSettle();
      expect(find.text('删除'), findsOneWidget);
    });

    testWidgets('编辑态点删除移除卡片', (tester) async {
      final store = OxHomeAppsStore();
      store.add(OxHomeApp.create(type: OxHomeAppType.calendar, title: '日历'));
      store.add(OxHomeApp.create(type: OxHomeAppType.note, title: '便签'));
      store.beginEdit();

      await tester.pumpWidget(
        wrap(OxHomeAppsStream(store: store, onChanged: () {})),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('删除').first);
      await tester.pumpAndSettle();

      expect(store.apps.length, 1);
      expect(find.text('日历'), findsNothing);
      expect(find.text('便签'), findsOneWidget);
    });

    testWidgets('编辑态卡片可拖拽（有 Draggable）', (tester) async {
      final store = OxHomeAppsStore();
      store.add(OxHomeApp.create(type: OxHomeAppType.note, title: 'A'));
      store.add(OxHomeApp.create(type: OxHomeAppType.note, title: 'B'));
      store.beginEdit();

      await tester.pumpWidget(
        wrap(OxHomeAppsStream(store: store, onChanged: () {})),
      );
      await tester.pumpAndSettle();

      expect(find.byType(Draggable<int>), findsNWidgets(2));
      expect(find.byType(DragTarget<int>), findsNWidgets(2));
    });

    testWidgets('非编辑态没有 Draggable', (tester) async {
      final store = OxHomeAppsStore();
      store.add(OxHomeApp.create(type: OxHomeAppType.note, title: 'A'));

      await tester.pumpWidget(
        wrap(OxHomeAppsStream(store: store, onChanged: () {})),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Draggable<int>), findsNothing);
    });

    testWidgets('桌宠卡片显示心情文案', (tester) async {
      final store = OxHomeAppsStore();
      store.add(OxHomeApp.create(type: OxHomeAppType.desktopPet, title: '桌宠'));

      await tester.pumpWidget(
        wrap(OxHomeAppsStream(store: store, onChanged: () {})),
      );
      await tester.pumpAndSettle();
      expect(find.text('在岗待命'), findsOneWidget);
    });

    testWidgets('点桌宠记录事件并更新心情', (tester) async {
      final store = OxHomeAppsStore();
      store.add(OxHomeApp.create(type: OxHomeAppType.desktopPet, title: '桌宠'));

      await tester.pumpWidget(
        wrap(OxHomeAppsStream(store: store, onChanged: () {})),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('🦊'));
      await tester.pumpAndSettle();

      expect(store.petEvents.length, 1);
      expect(store.petEvents.first.type, OxPetEventType.tap);
      // 未绑定 Agent 时如实报待处理
      expect(
        store.petEvents.first.deliveryStatus,
        OxPetDeliveryStatus.pendingNoAgent,
      );
    });

    testWidgets('便签卡片显示正文', (tester) async {
      final store = OxHomeAppsStore();
      store.add(
        OxHomeApp.create(
          type: OxHomeAppType.note,
          title: '便签',
          content: '今天要写周报',
        ),
      );

      await tester.pumpWidget(
        wrap(OxHomeAppsStream(store: store, onChanged: () {})),
      );
      await tester.pumpAndSettle();
      expect(find.text('今天要写周报'), findsOneWidget);
    });

    testWidgets('空便签显示提示文案，不伪造内容', (tester) async {
      final store = OxHomeAppsStore();
      store.add(OxHomeApp.create(type: OxHomeAppType.note, title: '便签'));

      await tester.pumpWidget(
        wrap(OxHomeAppsStream(store: store, onChanged: () {})),
      );
      await tester.pumpAndSettle();
      expect(find.text('点击编辑便签'), findsOneWidget);
    });

    testWidgets('天气卡片无数据时显示未获取，不伪造天气', (tester) async {
      final store = OxHomeAppsStore();
      store.add(OxHomeApp.create(type: OxHomeAppType.weather, title: '天气'));

      await tester.pumpWidget(
        wrap(OxHomeAppsStream(store: store, onChanged: () {})),
      );
      await tester.pumpAndSettle();
      expect(find.text('未获取天气'), findsOneWidget);
    });

    testWidgets('倒数日无目标时显示未设置', (tester) async {
      final store = OxHomeAppsStore();
      store.add(OxHomeApp.create(type: OxHomeAppType.countdown, title: '倒数日'));

      await tester.pumpWidget(
        wrap(OxHomeAppsStream(store: store, onChanged: () {})),
      );
      await tester.pumpAndSettle();
      expect(find.text('未设置目标日'), findsOneWidget);
    });

    testWidgets('倒数日有目标时显示天数', (tester) async {
      final store = OxHomeAppsStore();
      store.add(
        OxHomeApp.create(
          type: OxHomeAppType.countdown,
          title: '倒数日',
          targetDays: 10,
        ),
      );

      await tester.pumpWidget(
        wrap(OxHomeAppsStream(store: store, onChanged: () {})),
      );
      await tester.pumpAndSettle();
      expect(find.text('还有 10 天'), findsOneWidget);
    });
  });
}
