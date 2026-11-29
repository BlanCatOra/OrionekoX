import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/memory/memory_passage.dart';
import 'package:orionekox/features/memory/memory_timeline_page.dart';
import 'package:orionekox/main.dart';

import '../features/memory/pump_memory_recall.dart';

void main() {
  for (final route in [
    OxSubRouteId.search,
    OxSubRouteId.memoryRecall,
    OxSubRouteId.memoryWorkbench,
  ]) {
    testWidgets('从 ${route.name} 查看长记忆的命中段，翻页后返回同一次搜索', (tester) async {
      final router = OxRouter();
      final providers = OxAppProviders();
      addTearDown(router.dispose);
      addTearDown(providers.dispose);
      tester.view.physicalSize = const Size(700, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const query = 'lice42';
      const token = 'Slice42Tag';
      const other = 'Slice42Appendix';
      final text = "开头${'🌙x' * 1201}$token${'z🍊' * 1201}$other　结尾";
      providers.memoryStore.upsert(
        OxMemoryRecord(
          agentId: providers.currentAgentId,
          id: 'book',
          layer: OxMemoryLayer.l2,
          content: text,
        ),
      );
      await tester.pumpWidget(OxApp(router: router, providers: providers));
      await tester.pumpAndSettle();
      router.pushSubRoute(OxSubRouteId.about);
      router.pushSubRoute(route);
      await tester.pumpAndSettle();
      if (route == OxSubRouteId.memoryWorkbench) {
        await tester.tap(find.text('召回测试').first);
        await tester.pumpAndSettle();
      }
      final field = find.byType(EditableText).first;
      await tester.enterText(field, query);
      await tester.pumpAndSettle();
      if (route != OxSubRouteId.search) await pumpMemoryRecall(tester);
      final hit = find.textContaining(token, findRichText: true);
      await tester.ensureVisible(hit.last);
      await tester.tap(hit.last);
      await tester.pumpAndSettle();
      expect(router.activeSubEntry?.subRoute, OxSubRouteId.memorySource);
      final passage = find.byType(OxMemoryPassage).first;
      String body() {
        final texts = tester.widgetList<Text>(
          find.descendant(of: passage, matching: find.byType(Text)),
        );
        return texts
            .map((t) => t.data ?? t.textSpan!.toPlainText())
            .reduce((a, b) => a.length >= b.length ? a : b);
      }

      final focus = body();
      expect(focus, contains(token));
      expect(focus.indexOf(token), inInclusiveRange(0, 90));
      expect(focus, isNot(contains('开头')));
      final marked = tester
          .widgetList<Text>(
            find.descendant(of: passage, matching: find.byType(Text)),
          )
          .map((t) => t.textSpan)
          .whereType<TextSpan>()
          .expand((s) => s.children ?? <InlineSpan>[])
          .whereType<TextSpan>()
          .where((s) => s.style?.backgroundColor != null);
      expect(marked.single.text, 'lice42');
      if (route == OxSubRouteId.search) {
        Future<void> press(Finder button) async {
          await tester.ensureVisible(button);
          await tester.tap(button);
          await tester.pumpAndSettle();
        }

        Finder arrow(String tip) => find.byTooltip(tip).first;
        expect(find.text('1 / 2'), findsOneWidget);
        await press(arrow('下一处匹配'));
        expect(body(), contains(other));
        expect(body(), isNot(contains(token)));
        expect(find.text('2 / 2'), findsOneWidget);
        await press(arrow('上一处匹配'));
        expect(body(), focus);
        while (!body().startsWith('开头')) {
          await press(arrow('上一段原文'));
        }
        final pages = StringBuffer(body());
        while (!body().endsWith('结尾')) {
          await press(arrow('下一段原文'));
          final page = body();
          expect(utf8.decode(utf8.encode(page)), page);
          pages.write(page);
        }
        expect(pages.toString(), text);
        await press(find.text('定位匹配处').first);
        expect(body(), focus);
        await press(find.byTooltip('在正文中查找'));
        final localField = find.byType(EditableText).last;
        expect(tester.widget<EditableText>(localField).controller.text, query);
        await tester.enterText(localField, '结尾');
        await tester.pump(const Duration(milliseconds: 200));
        expect(body(), contains('结尾'));
        expect(marked.single.text, '结尾');
        await tester.enterText(localField, '读者附注');
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('未找到'), findsOneWidget);
        await press(find.byTooltip('关闭正文查找'));
        expect(find.text('1 / 2'), findsOneWidget);
        expect(body(), focus);
      }
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(router.activeSubEntry?.subRoute, route);
      expect(tester.widget<EditableText>(field).controller.text, query);
      if (route != OxSubRouteId.search) {
        await tester.runAsync(() async {
          final timer = Stopwatch()..start();
          while (hit.evaluate().isEmpty &&
              timer.elapsed < const Duration(seconds: 6)) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
            await tester.pump();
          }
        });
      }
      expect(hit, findsWidgets);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  }
  for (final route in [OxSubRouteId.memoryWorkbench, OxSubRouteId.memoryRecall]) {
    testWidgets('${route.name} 改词与清空后撤回旧结果，键盘检索与查看来源保留滚动位置', (tester) async {
      final providers = OxAppProviders();
      final router = OxRouter();
      addTearDown(providers.dispose);
      addTearDown(router.dispose);
      tester.view.physicalSize = const Size(390, 630);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      void record(String id, String text) => providers.memoryStore.upsert(
        OxMemoryRecord(agentId: providers.currentAgentId, id: id,
            layer: OxMemoryLayer.l2, content: text, sourceSession: '书签'),
      );
      for (var i = 0; i < 18; i++) {
        record('harbor-$i', 'harbor · 港口记录 ${i.toString().padLeft(2, '0')}');
      }
      await tester.pumpWidget(OxApp(router: router, providers: providers));
      await tester.pumpAndSettle();
      final runtime = tester.widget<ChatWorkbenchPage>(
        find.byType(ChatWorkbenchPage),
      ).runtime!;
      runtime.createSession('苗圃会话', agentId: providers.currentAgentId);
      const origin = '苗圃里保留两排新苗。';
      runtime.messages.add(OxChatMessage(id: 'seed', isUser: true, text: origin));
      providers.memoryStore.upsert(OxMemoryRecord(
        agentId: providers.currentAgentId,
        id: 'old',
        layer: OxMemoryLayer.l2,
        content: 'orchard · 苗圃记录',
        sourceSession: runtime.activeSessionId,
        sourceTurnId: 'seed',
        sourceMessageDigest: OxMemoryRecord.digestSourceMessage(origin),
      ));
      router.pushSubRoute(route);
      await tester.pumpAndSettle();
      if (route == OxSubRouteId.memoryWorkbench) {
        await tester.tap(find.text('召回测试').first);
        await tester.pumpAndSettle();
      }
      final field = find.byType(EditableText).first;
      final old = find.textContaining('苗圃记录');
      await tester.enterText(field, 'orchard');
      await pumpMemoryRecall(tester);
      expect(old, findsOneWidget);
      expect(find.textContaining('来源待核对 · 苗圃会话'), findsNothing);
      runtime.editMessage('seed', '苗圃里的新苗已移入温室。');
      await tester.pumpAndSettle();
      expect(find.textContaining('来源待核对 · 苗圃会话'), findsOneWidget);
      await tester.enterText(field, 'harbor');
      await tester.pump();
      expect(old, findsNothing);
      expect(find.textContaining('港口记录'), findsNothing);
      expect(tester.widget<EditableText>(field).textInputAction, TextInputAction.search);
      Future<void> keyboardSearch() async {
        await tester.runAsync(() async {
          await tester.testTextInput.receiveAction(TextInputAction.search);
          await tester.pump();
          final elapsed = Stopwatch()..start();
          while (find.text('正在检索记忆…').evaluate().isNotEmpty) {
            if (elapsed.elapsed > const Duration(seconds: 6)) fail('检索超时');
            await Future<void>.delayed(const Duration(milliseconds: 12));
            await tester.pump();
          }
        });
        await tester.pumpAndSettle();
      }
      await keyboardSearch();
      expect(find.textContaining('港口记录'), findsNWidgets(18));
      expect(find.textContaining('书签 · L2'), findsNWidgets(18));
      await tester.tap(find.bySemanticsLabel('清除“检索记忆”的输入内容'));
      await tester.pumpAndSettle();
      expect(find.textContaining('港口记录'), findsNothing);
      expect(tester.widget<EditableText>(field).controller.text, isEmpty);
      await tester.enterText(field, 'harbor');
      await keyboardSearch();
      final hit = find.textContaining('港口记录').at(14);
      final text = tester.widget<Text>(hit).textSpan!.toPlainText();
      await tester.ensureVisible(hit);
      await tester.pumpAndSettle();
      final y = tester.getTopLeft(hit).dy;
      await tester.tap(hit);
      await tester.pumpAndSettle();
      expect(router.activeSubEntry?.subRoute, OxSubRouteId.memorySource);
      expect(find.descendant(of: find.byType(OxMemoryPassage).first,
          matching: find.textContaining(text.substring(text.indexOf('港口记录')), findRichText: true)), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final elapsed = Stopwatch()..start();
        while (find.text(text).evaluate().isEmpty) {
          if (elapsed.elapsed > const Duration(seconds: 6)) fail('返回检索超时');
          await Future<void>.delayed(const Duration(milliseconds: 12));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();
      expect(router.activeSubEntry?.subRoute, route);
      expect(tester.getTopLeft(find.text(text)).dy, closeTo(y, 1));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  }
  testWidgets('从时间线查看较早的记忆，返回原来的日期位置', (tester) async {
    final router = OxRouter();
    final providers = OxAppProviders();
    addTearDown(router.dispose);
    addTearDown(providers.dispose);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(380, 720);
    addTearDown(tester.view.reset);
    for (var i = 1; i <= 24; i++) {
      providers.memoryStore.upsert(OxMemoryRecord(
        agentId: providers.currentAgentId,
        id: 'day-$i',
        layer: OxMemoryLayer.l2,
        content: '库房日记第 $i 天',
        updatedAt: '2026-11-${i.toString().padLeft(2, '0')}T08:00:00',
      ));
    }
    providers.memoryStore.upsert(OxMemoryRecord(
      id: 'previous', agentId: providers.currentAgentId, layer: OxMemoryLayer.l1,
      content: '前一个月的摘录', updatedAt: '2026-10-09T09:00:00',
    ));
    providers.memoryStore.upsert(OxMemoryRecord(
      id: 'undated', agentId: providers.currentAgentId, layer: OxMemoryLayer.l1,
      content: '没有登记日期的摘录',
    ));
    await tester.pumpWidget(OxApp(router: router, providers: providers));
    await tester.pumpAndSettle();
    router.pushSubRoute(OxSubRouteId.memoryWorkbench, onTab: OxMainTab.settings);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('记忆时间线'));
    await tester.pumpAndSettle();
    final calendar = find.byTooltip('按月份查看');
    await tester.tap(calendar);
    await tester.pumpAndSettle();
    final november = MaterialLocalizations.of(tester.element(calendar)).formatMonthYear(DateTime(2026, 11));
    await tester.tap(find.text(november));
    await tester.pumpAndSettle();
    final rows = tester.widget<ListView>(find.descendant(
      of: find.byType(MemoryTimelinePage), matching: find.byType(ListView),
    ));
    expect(rows.childrenDelegate, isA<SliverChildBuilderDelegate>());
    expect(rows.childrenDelegate.estimatedChildCount, 24);
    final note = find.text('库房日记第 5 天');
    final scroll = find.descendant(
      of: find.byType(MemoryTimelinePage), matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(note, 350, scrollable: scroll.first);
    await tester.pumpAndSettle();
    final position = tester.getTopLeft(note).dy;
    await tester.tap(note);
    await tester.pumpAndSettle();
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.memorySource);
    expect(router.activeSubEntry?.params['agent'], providers.currentAgentId);
    expect(router.activeSubEntry?.targetId, 'day-5');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.memoryTimeline);
    expect(tester.getTopLeft(note).dy, closeTo(position, 1));
    expect(find.text(november), findsOneWidget);
    await tester.tap(calendar);
    await tester.pumpAndSettle();
    await tester.tap(find.text('日期未知'));
    await tester.pumpAndSettle();
    expect(find.text('没有登记日期的摘录'), findsOneWidget);
    expect(note, findsNothing);
    await tester.tap(calendar);
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部月份'));
    await tester.pumpAndSettle();
    expect(find.text('库房日记第 24 天'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.memoryWorkbench);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('密集和相隔很远的匹配保留原文位置，更换记录后忽略旧查询', (tester) async {
    Future<void> show(String text, String query) => tester.pumpWidget(
      OxThemeScope(
        tokens: OxThemes.paperInk,
        child: MaterialApp(home: Scaffold(body: SingleChildScrollView(
          child: OxMemoryPassage(text: text, query: query, finding: true, style: const TextStyle()),
        ))),
      ),
    );
    Future<void> awaitCount(String label) async {
      await tester.runAsync(() async {
        final deadline = DateTime.now().add(const Duration(seconds: 4));
        while (find.text(label).evaluate().isEmpty && DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 15));
          await tester.pump();
        }
      });
      expect(find.text(label), findsOneWidget);
    }
    final text = "İz 开头 ${'x🌿' * 20000} ${'iz ' * 33}附录";
    await show(text, 'iz');
    await awaitCount('1 / 34');
    Future<void> next() async {
      await tester.tap(find.byTooltip('下一处匹配'));
      await tester.pump();
    }
    for (var i = 1; i < 34; i++) await next();
    expect(find.text('34 / 34'), findsOneWidget);
    expect(find.textContaining('附录', findRichText: true), findsWidgets);
    expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.keyboard_arrow_down_rounded)).onPressed, isNull);
    await show(text, 'x');
    await show('替换后的短记录', '短记录');
    await awaitCount('1 / 1');
    expect(find.textContaining('替换后的短记录', findRichText: true), findsWidgets);
  });

}
