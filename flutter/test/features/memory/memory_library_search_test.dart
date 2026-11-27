import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_list_tile.dart';
import 'package:orionekox/features/memory/memory_library_rows.dart';
import 'package:orionekox/features/memory/memory_workbench_page.dart';

void main() {
  late Directory dir;
  late OxAppProviders providers;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('memory_library_');
    providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
    );
    for (final id in ['gallery', 'garden']) {
      providers.upsertAgent(OxAgentSummary(id: id, name: id));
    }
    providers.setAgent('gallery');
  });
  tearDown(() {
    providers.dispose();
    dir.deleteSync(recursive: true);
  });

  void add(
    String id,
    String text,
    OxMemoryLayer layer, {
    String agent = 'gallery',
    String session = '',
  }) {
    providers.memoryStore.upsert(
      OxMemoryRecord(
        agentId: agent,
        id: id,
        content: text,
        layer: layer,
        sourceSession: session,
      ),
    );
  }

  final rows = find.descendant(
    of: find.byType(MemoryLibraryRows),
    matching: find.byType(OxListTile),
  );
  Future<void> settleFilter(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pumpAndSettle();
  }

  testWidgets('翻页后的记录可按正文或来源找到，打开正文保留字面匹配位置', (tester) async {
    for (var i = 0; i < 38; i++) {
      add('row$i', '馆藏编号 $i', OxMemoryLayer.l1);
    }
    add(
      'original',
      '${'卷首目录' * 90}İ·标记🧭𠮷桥 后页',
      OxMemoryLayer.l2,
      session: 'west',
    );
    add(
      'other',
      '另一位的🧭𠮷桥',
      OxMemoryLayer.l2,
      agent: 'garden',
      session: 'west',
    );
    final opened = <(String, String, String)>[];
    OxMemoryLibraryView? view;
    await tester.pumpWidget(
      MaterialApp(
        home: MemoryWorkbenchPage(
          providers: providers,
          chatTitles: (agent) => {'west': agent == 'gallery' ? '西廊清点' : '花园清点'},
          onLibraryViewChanged: (value) => view = value,
          onOpenLibraryMatch: (record, query) =>
              opened.add((record.agentId, record.id, query)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(rows, findsNWidgets(30));
    final more = find.text('显示更多（30 / 39）');
    await tester.ensureVisible(more);
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(rows, findsNWidgets(39));
    expect(view?.limit, 60);

    final field = find.byType(EditableText);
    Future<void> search(String text) async {
      await tester.ensureVisible(field);
      await tester.pumpAndSettle();
      await tester.enterText(field, text);
      await settleFilter(tester);
    }

    await search('🧭𠮷桥');
    expect(rows, findsOneWidget);
    final summary = tester.widget<OxListTile>(rows);
    expect(summary.title, contains('标记🧭𠮷桥'));
    expect(summary.title, startsWith('…'));
    expect(view?.limit, 30);
    Future<void> open() async {
      final source = find.byTooltip('查看来源');
      await tester.ensureVisible(source);
      await tester.pumpAndSettle();
      await tester.tap(source);
      await tester.pump();
    }

    await open();
    expect(opened.single, ('gallery', 'original', '🧭𠮷桥'));

    await search('西廊清点');
    expect(rows, findsOneWidget);
    await open();
    expect(opened.last, ('gallery', 'original', ''));
    final layer = find.text('L1 (38)');
    await tester.ensureVisible(layer);
    await tester.pumpAndSettle();
    await tester.tap(layer);
    await settleFilter(tester);
    expect(find.text('没有匹配的记忆'), findsOneWidget);
    expect(view?.layer, 'l1');
    providers.setAgent('garden');
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(field).controller.text, isEmpty);
    expect(tester.widget<OxListTile>(rows).title, '另一位的🧭𠮷桥');
  });

  testWidgets('从库内返回恢复筛选条件，编辑后使用最新记录重新匹配', (tester) async {
    add('near', '旧地图乙', OxMemoryLayer.l2);
    add('other-layer', '旧地图甲', OxMemoryLayer.l1);
    await tester.pumpWidget(
      MaterialApp(
        home: MemoryWorkbenchPage(
          providers: providers,
          initialLibraryView: (query: '旧图', layer: 'l2', limit: 60),
        ),
      ),
    );
    await settleFilter(tester);
    expect(find.text('没有匹配的记忆'), findsOneWidget);
    add('near', '旧图乙', OxMemoryLayer.l2);
    providers.notifyMemoryChanged();
    await settleFilter(tester);
    expect(tester.widget<OxListTile>(rows).title, '旧图乙');
    add('near', '新图乙', OxMemoryLayer.l2);
    providers.notifyMemoryChanged();
    await settleFilter(tester);
    expect(rows, findsNothing);
    expect(find.text('没有匹配的记忆'), findsOneWidget);
  });
}
