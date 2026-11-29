import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/memory/ox_bge_package.dart';
import 'package:orionekox/core/services/memory/ox_memory_recall.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/main.dart';

import 'pump_memory_recall.dart';

void main() {
  final archive = Platform.environment['OX_BGE_TEST_ZIP'];
  for (final (standalone, model) in [
    (false, oxFullTextModel),
    (true, oxFullTextModel),
    (false, OxBgePackage.model),
    (true, OxBgePackage.model),
  ]) {
    final useBge = model == OxBgePackage.model;
    final route = standalone ? 'ox://memory/recall' : '设置中的召回测试';
    testWidgets('$route 冷启动通过 $model 召回压缩摘要，恢复原文后更新结果', (tester) async {
      final directory = Directory.systemTemp.createTempSync(
        'ox-summary-recall-',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final path = '${directory.path}/state.json';
      final seedDisk = OxPersistenceService(filePath: path);
      final seed = OxAppProviders(persistence: seedDisk)..restoreFromDisk();
      const other = OxAgentSummary(id: 'river-library', name: '河流资料库');
      expect(
        await tester.runAsync(() => seed.addCharacterCardAgent(other)),
        isTrue,
      );
      final seedRuntime = OxChatRuntimeController(
        persistence: seedDisk,
        appProviders: seed,
        seedInitialDemo: false,
      );
      final owner = seed.currentAgentId;
      const query = 'rivercatalog';
      const original = 'rivercatalog 记录了旧渡口。';
      seed.setEmbeddingModel(model);
      seed.memoryStore.upsert(
        OxMemoryRecord(
          id: 'ferry-note',
          agentId: owner,
          layer: OxMemoryLayer.l2,
          content: 'rivercatalog 另有一条长期笔记。',
        ),
      );
      Future<OxChatMessage> compact(
        String agent,
        String title,
        String text,
      ) async {
        seedRuntime.createSession(title, agentId: agent);
        seedRuntime.messages.addAll([
          OxChatMessage(id: 'ferry', isUser: true, text: text),
          OxChatMessage(id: 'ferry-reply', isUser: false, text: '已登记渡口。'),
          OxChatMessage(id: 'next', isUser: true, text: '请登记下一处。'),
        ]);
        expect(
          (await seedRuntime.requestLocalSessionCompaction(keepRecent: 2)).ok,
          isTrue,
        );
        return seedRuntime.messages.first;
      }

      final otherSummary = await compact(
        other.id,
        '另一个渡口',
        'rivercatalog 记录了外库渡口。',
      );
      final summary = await compact(owner, '渡口登记', original);
      final sessionId = seedRuntime.activeSessionId;
      expect(summary.localOriginalCount, 1);
      expect(summary.text, contains(original));
      final pathToMarkdown = seed.memoryStore.markdownPath!;
      final markdown = File(pathToMarkdown).readAsStringSync();
      if (useBge) {
        final bge = OxBgePackage('${File(pathToMarkdown).parent.path}/recall');
        await tester.runAsync(() => bge.install(archivePath: archive!));
        expect(bge.installed, isTrue);
      }
      seedRuntime.dispose();
      seed.dispose();

      final disk = OxPersistenceService(filePath: path);
      final app = OxAppProviders(persistence: disk);
      final router = OxRouter();
      addTearDown(app.dispose);
      addTearDown(router.dispose);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(690, 960);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        OxApp(persistence: disk, providers: app, router: router),
      );
      await tester.pumpAndSettle();
      final runtime = tester
          .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
          .runtime!;
      expect(runtime.activeSessionId, sessionId);
      expect(runtime.messages.first.id, summary.id);
      expect(runtime.messages.first, isNot(same(summary)));
      expect(runtime.messages.first.localOriginalCount, 1);
      expect(app.embeddingModel, model);
      expect(
        runtime
            .memoryConversationRecords(other.id, includeOriginals: false)
            .single
            .sourceTurnId,
        otherSummary.id,
      );

      if (standalone) {
        router.openDeepLink('ox://memory/recall');
        await tester.pumpAndSettle();
        expect(router.activeSubEntry?.subRoute, OxSubRouteId.memoryRecall);
      } else {
        router.switchTab(OxMainTab.settings);
        await tester.pumpAndSettle();
        final entry = find.text('记忆系统').first;
        await tester.ensureVisible(entry);
        await tester.tap(entry);
        await tester.pumpAndSettle();
        expect(router.activeSubEntry?.subRoute, OxSubRouteId.memoryWorkbench);
        await tester.tap(find.text('召回测试').first);
        await tester.pumpAndSettle();
      }

      await tester.enterText(find.byType(EditableText).first, query);
      await pumpMemoryRecall(tester);
      final hit = find.textContaining('旧渡口', findRichText: true);
      final note = find.textContaining('长期笔记', findRichText: true);
      final outside = find.textContaining('外库渡口', findRichText: true);
      expect(note, findsOneWidget);
      expect(hit, findsOneWidget);
      expect(outside, findsNothing);
      Future<void> openComparison() async {
        await tester.tap(find.text('查看检索对照'));
        await tester.pumpAndSettle();
      }

      if (useBge) {
        await openComparison();
        expect(find.textContaining('共检索 2 条记忆'), findsOneWidget);
        expect(find.textContaining('关键词 · 2 条'), findsOneWidget);
        expect(outside, findsNothing);
        final candidate = find.textContaining('渡口登记 · L1 · 余弦相似度');
        await tester.ensureVisible(candidate);
        await tester.pumpAndSettle();
        await tester.tap(candidate);
      } else {
        await tester.tap(hit);
      }
      await tester.pumpAndSettle();
      expect(find.text('会话摘要'), findsAtLeastNWidgets(1));
      final reader = tester.widget<OxExcerptReader>(
        find.byType(OxExcerptReader).last,
      );
      expect(reader.text, summary.text);
      expect(reader.initialQuery, query);
      await tester.tap(find.text('渡口登记').last);
      await tester.pumpAndSettle();
      expect(find.text('压缩前原文'), findsOneWidget);
      expect(find.text(original), findsOneWidget);

      expect(
        runtime
            .restoreLocalCompaction(
              sessionId: sessionId,
              agentId: owner,
              summaryId: summary.id,
            )
            .ok,
        isTrue,
      );
      await tester.pumpAndSettle();
      expect(find.text(original), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('此条来源已变化。'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final elapsed = Stopwatch()..start();
        final pending = find.text('正在检索记忆…');
        while (pending.evaluate().isNotEmpty) {
          if (elapsed.elapsed > const Duration(seconds: 6)) fail('召回更新超时');
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();
      expect(hit, findsNothing);
      expect(note, findsOneWidget);
      expect(outside, findsNothing);
      final description = useBge
          ? 'SQLite 全文检索与 BGE 中文神经向量 · CPU · 512 维'
          : 'SQLite 全文检索';
      expect(find.text('命中 1 条 · $description'), findsOneWidget);
      if (useBge) {
        await openComparison();
        expect(find.textContaining('共检索 1 条记忆'), findsOneWidget);
        expect(find.text('关键词 · 1 条'), findsOneWidget);
        expect(find.textContaining('1 条候选中有'), findsOneWidget);
        expect(outside, findsNothing);
        expect(hit, findsNothing);
      }
      expect(runtime.messages.first.text, original);
      expect(File(pathToMarkdown).readAsStringSync(), markdown);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }, skip: useBge && archive == null);
  }
}
