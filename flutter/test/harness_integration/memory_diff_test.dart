import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/memory/memory_diff_page.dart';

void main() {
  late Directory dir;
  late OxAppProviders providers;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('memdiff_');
    providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
    );
  });

  tearDown(() async {
    providers.dispose();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Future<void> pump(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: Builder(builder: (context) => page),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 200));
  }

  OxMemoryRecord makeRecord({
    required String id,
    String content = '内容',
    String updatedAt = '2026-11-16T10:00:00',
  }) {
    return OxMemoryRecord(
      id: id,
      layer: OxMemoryLayer.l2,
      content: content,
      agentId: providers.currentAgentId,
      updatedAt: updatedAt,
    );
  }

  testWidgets('无记忆时说明无法对比', (tester) async {
    await pump(tester, MemoryDiffPage(providers: providers));
    expect(find.textContaining('无法对比版本'), findsOneWidget);
    // 演示的 v1/v2 差异不能出现。
    expect(find.textContaining('OxGlassSurface'), findsNothing);
  });

  testWidgets('显示真实记忆内容与时间', (tester) async {
    providers.memoryStore.upsert(
      makeRecord(id: 'm1', content: '真实记忆内容', updatedAt: '2026-11-16T15:20:00'),
    );
    await pump(tester, MemoryDiffPage(providers: providers, memoryId: 'm1'));
    expect(find.text('真实记忆内容'), findsOneWidget);
    expect(find.textContaining('2026-11-16T15:20:00'), findsOneWidget);
  });

  testWidgets('如实说明无历史版本', (tester) async {
    providers.memoryStore.upsert(makeRecord(id: 'm1'));
    await pump(tester, MemoryDiffPage(providers: providers, memoryId: 'm1'));
    expect(find.text('无历史版本'), findsOneWidget);
    expect(find.textContaining('不保留逐条版本链'), findsOneWidget);
  });

  testWidgets('时间未知时如实标注', (tester) async {
    providers.memoryStore.upsert(
      makeRecord(id: 'm1', updatedAt: ''),
    );
    await pump(tester, MemoryDiffPage(providers: providers, memoryId: 'm1'));
    expect(find.textContaining('时间未知'), findsOneWidget);
  });

  testWidgets('未传 providers 时用演示数据', (tester) async {
    await pump(tester, const MemoryDiffPage());
    expect(find.textContaining('OxGlassSurface'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
