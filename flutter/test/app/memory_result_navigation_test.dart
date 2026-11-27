import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/features/memory/memory_passage.dart';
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
      final text = "开头${'🌙x' * 1201}$token${'z🍊' * 1201}结尾";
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
}
