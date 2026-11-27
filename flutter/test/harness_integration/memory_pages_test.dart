import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/memory/memory_source_page.dart';
import 'package:orionekox/features/memory/memory_timeline_page.dart';

void main() {
  late Directory dir;
  late OxAppProviders providers;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('mempages_');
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
    String sourceSession = '',
    OxMemoryLayer layer = OxMemoryLayer.l2,
  }) {
    return OxMemoryRecord(
      id: id,
      layer: layer,
      content: content,
      agentId: providers.currentAgentId,
      updatedAt: updatedAt,
      sourceSession: sourceSession,
    );
  }

  group('记忆时间线', () {
    testWidgets('无记忆时显示空态而非演示条目', (tester) async {
      await pump(tester, MemoryTimelinePage(providers: providers));
      expect(find.textContaining('还没有记忆记录'), findsOneWidget);
      // 演示条目不能出现。
      expect(find.textContaining('material_ui 导入规范'), findsNothing);
    });

    testWidgets('显示真实记忆内容', (tester) async {
      providers.memoryStore.upsert(
        makeRecord(id: 'm1', content: '示例记录条目一'),
      );
      await pump(tester, MemoryTimelinePage(providers: providers));
      expect(find.text('示例记录条目一'), findsOneWidget);
    });

    testWidgets('按更新时间倒序', (tester) async {
      providers.memoryStore.upsert(
        makeRecord(id: 'old', content: '旧记录', updatedAt: '2026-11-10T10:00:00'),
      );
      providers.memoryStore.upsert(
        makeRecord(id: 'new', content: '新记录', updatedAt: '2026-11-16T10:00:00'),
      );
      await pump(tester, MemoryTimelinePage(providers: providers));
      final texts = tester
          .widgetList<Text>(find.byType(Text))
          .map((w) => w.data)
          .whereType<String>()
          .toList();
      final newIdx = texts.indexOf('新记录');
      final oldIdx = texts.indexOf('旧记录');
      expect(newIdx, greaterThanOrEqualTo(0));
      expect(oldIdx, greaterThanOrEqualTo(0));
      expect(newIdx, lessThan(oldIdx), reason: '新的应排在前面');
    });

    testWidgets('大字窄屏可读后续日期，打开摘录仍取得本 Agent 的完整记录', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 740);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final prefix = List.filled(79, '展').join();
      const emoji = '🧑🏽‍🔧';
      final content =
          '\n\n$prefix$emoji\n${List.filled(180, '展签原文').join('\n')}';
      final note = makeRecord(
        id: 'long',
        content: content,
        sourceSession: 'work',
      ).copyWith(sourceTurnId: 'turn');
      providers.memoryStore.upsert(note);
      providers.memoryStore.upsert(
        note.copyWith(agentId: 'second', content: '另一份记录'),
      );
      providers.memoryStore.upsert(
        makeRecord(
          id: 'older',
          content: '下一日期的记忆',
          updatedAt: '2026-11-15T09:00:00',
        ).copyWith(javaSource: OxJavaMemorySource('archive', 'memory.md', {})),
      );
      OxMemoryRecord? opened;
      await pump(
        tester,
        MediaQuery(
          data: MediaQueryData.fromView(tester.view)
              .copyWith(textScaler: TextScaler.linear(2)),
          child: MemoryTimelinePage(
            providers: providers,
            chatTitles: (owner) => {
              'work': owner == note.agentId ? '装架班次' : '其他班次',
            },
            onOpenSource: (record) => opened = record,
          ),
        ),
      );
      final excerpt = find.text('$prefix$emoji…');
      expect(tester.widget<Text>(excerpt).maxLines, 3);
      expect(find.text(content), findsNothing);
      expect(find.text('来源 · 装架班次'), findsOneWidget);
      expect(find.text('来源 · memory.md'), findsOneWidget);
      expect(find.text('另一份记录'), findsNothing);
      final nextDate = find.text('下一日期的记忆');
      expect(nextDate.hitTestable(), findsOneWidget);
      await tester.tap(excerpt);
      expect(opened?.agentId, note.agentId);
      expect(opened?.id, note.id);
      expect(opened?.content, content);
      expect(opened?.sourceSession, 'work');
      expect(opened?.sourceTurnId, 'turn');
      expect(tester.takeException(), isNull);
    });

    testWidgets('没有原文入口时长文仍然完整可读', (tester) async {
      final content = List.filled(180, '整理记录').join('\n');
      providers.memoryStore.upsert(
        makeRecord(id: 'standalone', content: content, sourceSession: 's_gone'),
      );
      await pump(tester, MemoryTimelinePage(providers: providers));
      expect(tester.widget<Text>(find.text(content)).maxLines, isNull);
      expect(find.textContaining('s_gone'), findsNothing);
    });

    testWidgets('未传 providers 时用演示数据', (tester) async {
      await pump(tester, const MemoryTimelinePage());
      expect(find.textContaining('material_ui 导入规范'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('记忆来源追溯', () {
    testWidgets('无记忆时说明无法追溯', (tester) async {
      await pump(tester, MemorySourcePage(providers: providers));
      expect(find.textContaining('无法追溯来源'), findsOneWidget);
    });

    testWidgets('显示真实记忆的来源会话与时间', (tester) async {
      providers.memoryStore.upsert(
        makeRecord(
          id: 'm1',
          content: '真实记忆内容',
          sourceSession: 's_abc',
          updatedAt: '2026-11-16T12:34:00',
        ),
      );
      await pump(
        tester,
        MemorySourcePage(providers: providers, memoryId: 'm1'),
      );
      expect(find.text('真实记忆内容'), findsOneWidget);
      expect(find.textContaining('s_abc'), findsOneWidget);
      expect(find.textContaining('2026-11-16T12:34:00'), findsOneWidget);
    });

    testWidgets('来源会话为空时显示未记录', (tester) async {
      providers.memoryStore.upsert(makeRecord(id: 'm1', content: '无来源'));
      await pump(
        tester,
        MemorySourcePage(providers: providers, memoryId: 'm1'),
      );
      expect(find.textContaining('未记录'), findsOneWidget);
    });

    testWidgets('id 不存在时说明可能已删除', (tester) async {
      providers.memoryStore.upsert(makeRecord(id: 'm1'));
      await pump(
        tester,
        MemorySourcePage(providers: providers, memoryId: 'nope'),
      );
      expect(find.textContaining('可能已被删除'), findsOneWidget);
    });

    testWidgets('未传 providers 时用演示数据', (tester) async {
      await pump(tester, const MemorySourcePage());
      expect(find.textContaining('原话摘录'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
