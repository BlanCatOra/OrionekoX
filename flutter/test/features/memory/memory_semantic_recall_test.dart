import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_bge_package.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/memory/memory_source_page.dart';
import 'package:orionekox/features/memory/memory_workbench_page.dart';
import 'package:orionekox/features/memory/memory_recall_controller.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/memory/ox_local_lsa.dart';
import 'package:orionekox/core/services/memory/ox_memory_recall.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';

import 'pump_memory_recall.dart';

const _corpus = [
  'train station',
  'train rail commute',
  'station metro',
  'rail metro',
  'passenger track',
  'station track passenger',
  'passenger commute',
  'orchid petal',
];
OxMemoryRecord _note(String agent, int index, String content) => OxMemoryRecord(
  id: 'n$index',
  agentId: agent,
  layer: OxMemoryLayer.l2,
  content: content,
);
void _fill(OxMemoryStore store, String agent) {
  for (var i = 0; i < _corpus.length; i++) {
    store.upsert(_note(agent, i, _corpus[i]));
  }
}

void main() {
  test('本地 SVD 在交通语料中找出与查询共现但没有共享词的记录', () {
    final space = OxLocalLsa.train(_corpus)!;
    expect(space.rank, 8);
    final scores = {
      for (final hit in space.nearest('metro')!) hit.row: hit.similarity,
    };
    expect(_corpus[4].split(' '), isNot(contains('metro')));
    // 独立 SVD 分解同一 TF-IDF 矩阵后，目标记录的余弦为 1 / sqrt(3)。
    expect(scores[4], closeTo(0.5773502691896253, 1e-6));
    expect(scores.containsKey(7), isFalse);
    expect(space.nearest('not-in-corpus'), isNull);
    expect(OxLocalLsa.train(_corpus.take(7).toList()), isNull);
  });
  test('小语料走实际的 FTS，达到门槛后扩展召回，外部模型和未知版本明确回退', () async {
    final store = OxMemoryStore();
    addTearDown(store.dispose);
    for (var i = 0; i < 7; i++) {
      store.upsert(_note('rail', i, _corpus[i]));
    }
    var result = await store.recall('rail', 'metro', model: OxLocalLsa.model);
    expect(result.description, contains('至少需要 8 条'));
    expect(result.hits.map((h) => h.id), unorderedEquals(['n2', 'n3']));
    store.upsert(_note('rail', 7, _corpus[7]));
    result = await store.recall('rail', 'metro', model: OxLocalLsa.model);
    final vector = result.hits.singleWhere((h) => h.id == 'n4');
    expect(vector.snippet, 'passenger track');
    expect(vector.similarity, closeTo(0.577350269, 1e-6));
    expect(result.hits.where((h) => h.id == 'n7'), isEmpty);
    for (final model in [
      oxFullTextModel,
      'bge-small-zh-v1.5',
      'ox-lsa-local-2',
    ]) {
      result = await store.recall('rail', 'metro', model: model);
      expect(result.description, contains('全文检索'));
      expect(result.hits.map((h) => h.id), unorderedEquals(['n2', 'n3']));
    }
    result = await store.recall('rail', 'plum', model: OxLocalLsa.model);
    expect(result.hits, isEmpty);
    expect(result.description, contains('词表'));
    store.upsert(_note('garden', 4, 'metro flower patch'));
    final pairs = await Future.wait([
      store.recall('rail', 'metro', model: OxLocalLsa.model),
      store.recall('garden', 'metro', model: OxLocalLsa.model),
    ]);
    expect(
      pairs[0].hits.singleWhere((h) => h.id == 'n4').snippet,
      'passenger track',
    );
    expect(pairs[1].hits.single.snippet, contains('flower'));
    store.upsert(_note('rail', 4, 'saffron quartz'));
    result = await store.recall('rail', 'metro', model: OxLocalLsa.model);
    expect(result.hits.where((h) => h.id == 'n4'), isEmpty);
    store.remove('rail', 'n7', OxMemoryLayer.l2);
    result = await store.recall('rail', 'metro', model: OxLocalLsa.model);
    expect(result.description, contains('当前 7 条'));
  });

  test('磁盘改动使旧空间失效，备份保留未安装模型的偏好', () async {
    final dir = Directory.systemTemp.createTempSync('ox-semantic-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final state = '${dir.path}/state.json';
    final p = OxAppProviders(
      persistence: OxPersistenceService(filePath: state),
    );
    p.restoreFromDisk();
    addTearDown(p.dispose);
    _fill(p.memoryStore, 'rail');
    final first = await p.memoryStore.recall(
      'rail',
      'metro',
      model: OxLocalLsa.model,
    );
    expect(first.hits.any((h) => h.id == 'n4'), isTrue);
    final source = File(p.memoryStore.markdownPath!);
    source.writeAsStringSync(
      source.readAsStringSync().replaceFirst(
        '    passenger track\n',
        '    marble quartz\n',
      ),
    );
    final next = await p.memoryStore.recall(
      'rail',
      'metro',
      model: OxLocalLsa.model,
    );
    expect(next.hits.any((h) => h.id == 'n4'), isFalse);
    await p.importBackupJson(
      '{"format":"orionekox.backup","version":1,"data":{"embeddingModel":"nomic-embed-text-v1.5"}}',
    );
    expect(p.embeddingModel, 'nomic-embed-text-v1.5');
    final reopened = OxAppProviders(
      persistence: OxPersistenceService(filePath: state),
    );
    reopened.restoreFromDisk();
    addTearDown(reopened.dispose);
    expect(reopened.embeddingModel, 'nomic-embed-text-v1.5');
    expect(
      (await reopened.memoryStore.recall(
        'rail',
        'metro',
        model: reopened.embeddingModel,
      )).description,
      contains('模型不可用'),
    );
  });
  test('工具沿用所选模型与当前正文，旧版本在恢复后才能被召回', () async {
    final p = OxAppProviders()..ensureBuiltinTools();
    addTearDown(p.dispose);
    final agent = p.currentAgentId;
    _fill(p.memoryStore, agent);
    Future<String> search(String query) async {
      final result = await p.toolExecutor.execute(
        callId: 'find',
        toolName: 'memory_search',
        arguments: {'query': query},
        context: (agentId: agent, sessionId: 'local'),
        confirmed: true,
      );
      expect(result.ok, isTrue, reason: result.error);
      return result.output;
    }

    expect(p.embeddingModel, OxLocalLsa.model);
    expect(await search('metro'), contains('passenger track'));
    p.setEmbeddingModel(oxFullTextModel);
    expect(await search('metro'), isNot(contains('passenger track')));
    final literal = jsonDecode(await search('assenge')) as List;
    expect(literal.first['content'], 'passenger track');
    p.setEmbeddingModel(OxLocalLsa.model);
    final previous = p.memoryStore.recordsForLink(agent, id: 'n4').single;
    p.memoryStore.upsert(
      previous.copyWith(content: 'amber quartz'),
      replacing: previous,
    );
    final edited = p.memoryStore.recordsForLink(agent, id: 'n4').single;
    expect(edited.history.single.content, 'passenger track');
    expect(await search('metro'), isNot(contains('passenger track')));
    expect(await search('passenger track'), isNot(contains('"id":"n4"')));
    p.memoryStore.restoreVersion(edited, previous.version);
    expect(await search('metro'), contains('passenger track'));
    expect(await search('quartz'), contains('未检索到'));
  });

  test('冷打开让后台读 Markdown，工具的子串查找和来源解析能看到外部更新', () async {
    final dir = Directory.systemTemp.createTempSync('ox-semantic-cold-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/runtime.json';
    final initial = OxMemoryStore.withStateFile(path, () => {});
    addTearDown(initial.dispose);
    _fill(initial, 'rail');
    final cold = OxMemoryStore.withStateFile(
      path,
      () => throw StateError('冷打开查询不需要在主线程加载状态'),
    );
    addTearDown(cold.dispose);
    final first = await cold.recall('rail', 'metro', model: OxLocalLsa.model);
    expect(first.hits.any((hit) => hit.id == 'n4'), isTrue);
    final source = File(initial.markdownPath!);
    source.writeAsStringSync(
      source.readAsStringSync().replaceFirst(
        '    passenger track\n',
        '    telescope\n',
      ),
    );
    final removed = await cold.recall(
      'rail',
      'assenger trac',
      model: oxFullTextModel,
      literalFallback: true,
    );
    expect(removed.hits, isEmpty);
    final current = await cold.recall(
      'rail',
      'lesco',
      model: oxFullTextModel,
      literalFallback: true,
    );
    expect(current.hits.single.isLiteral, isTrue);
    expect(current.hits.single.snippet, 'telescope');
    expect(
      initial.resolveRecallHit('rail', current.hits.single)?.content,
      'telescope',
    );
    source.deleteSync();
    await expectLater(
      cold.recall('rail', 'metro', model: OxLocalLsa.model),
      throwsA(isA<OxMemoryStorageException>()),
    );
  });

  test('关闭正在启动或已经就绪的检索库后，等待中的请求能结束', () async {
    final starting = OxMemoryStore();
    final pending = starting.recall('rail', 'metro', model: OxLocalLsa.model);
    starting.dispose();
    await expectLater(pending, throwsA(isA<OxMemoryStorageException>()));
    final ready = OxMemoryStore();
    await ready.recall('rail', 'metro', model: OxLocalLsa.model);
    final again = ready.recall('rail', 'metro', model: OxLocalLsa.model);
    ready.dispose();
    await expectLater(again, throwsA(isA<OxMemoryStorageException>()));
  });

  test('页面只接受最后一次查询，关闭时不投递遗留结果', () async {
    final store = OxMemoryStore();
    addTearDown(store.dispose);
    _fill(store, 'rail');
    final view = MemoryRecallController();
    final first = view.search(store, 'rail', OxLocalLsa.model, 'metro');
    final second = view.search(store, 'rail', oxFullTextModel, 'orchid');
    await Future.wait([first, second]);
    expect(view.query, 'orchid');
    expect(view.result!.hits.single.id, 'n7');
    final old = view.search(store, 'rail', OxLocalLsa.model, 'metro');
    expect(view.loading, isTrue);
    view.edit('orchid');
    expect(view.loading, isFalse);
    expect(view.query, isEmpty);
    final replacement = view.search(store, 'rail', oxFullTextModel, 'orchid');
    await Future.wait([old, replacement]);
    expect(view.result?.hits.single.id, 'n7');
    final cleared = view.search(store, 'rail', oxFullTextModel, 'orchid');
    view.edit('');
    await cleared;
    expect(view.result, isNull);
    expect(view.error, isNull);
    expect(view.needsRefresh(store, OxLocalLsa.model), isFalse);
    final discarded = view.search(store, 'rail', OxLocalLsa.model, 'metro');
    view.dispose();
    await discarded;
    expect(view.result, isNull);
  });

  testWidgets('模型页显示未安装的已存偏好，切换 LSA 后召回共现项，全文仅命中字面', (tester) async {
    final p = OxAppProviders();
    addTearDown(p.dispose);
    final agent = p.currentAgentId;
    _fill(p.memoryStore, agent);
    p.setEmbeddingModel('bge-small-zh-v1.5');
    OxMemoryRecord? opened;
    tester.view.physicalSize = const Size(600, 1050);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: p.themeController,
          child: Scaffold(
            body: MemoryWorkbenchPage(
              providers: p,
              onOpenSource: (record) => opened = record,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      final text = find.text(label).first;
      await tester.ensureVisible(text);
      await tester.tap(text);
      await tester.pumpAndSettle();
    }

    await tap('向量模型');
    expect(find.textContaining('bge-small-zh-v1.5 未就绪 · 使用全文检索'), findsOneWidget);
    expect(find.text('Qwen3-Embedding-0.6B'), findsNothing);
    await tap('本地 LSA');
    expect(p.embeddingModel, OxLocalLsa.model);
    await tap('召回测试');
    await tester.enterText(find.byType(TextField).first, 'metro');
    await tester.pump();
    await pumpMemoryRecall(tester);
    expect(find.textContaining('本地 LSA · 8 个有效维度'), findsOneWidget);
    expect(find.textContaining('语义命中 · 余弦相似度 0.58'), findsOneWidget);
    expect(find.textContaining('全文命中'), findsNWidgets(2));
    await tap('passenger track');
    expect((opened?.agentId, opened?.id), (agent, 'n4'));
    await tap('向量模型');
    await tap('SQLite 全文检索');
    await tap('召回测试');
    await pumpMemoryRecall(tester);
    expect(find.text('passenger track'), findsNothing);
    expect(find.textContaining('metro'), findsWidgets);
  });

  final archive = Platform.environment['OX_BGE_TEST_ZIP'];
  testWidgets(
    '记忆工作台用真实 BGE 对照关键词并实时核对候选来源',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('ox-recall-comparison-');
      final disk = OxPersistenceService(filePath: '${dir.path}/state.json');
      final providers = OxAppProviders(persistence: disk)..restoreFromDisk();
      addTearDown(() {
        providers.dispose();
        dir.deleteSync(recursive: true);
      });
      final store = providers.memoryStore;
      final agent = providers.currentAgentId;
      final runtime = OxChatRuntimeController(
        persistence: disk,
        appProviders: providers,
        seedInitialDemo: false,
      );
      addTearDown(runtime.dispose);
      const query = '看音乐会要出示什么凭证？';
      const ticket = '演出入场时出示纸质票。';
      const changed = '本场演出仅查验电子票。';
      runtime.createSession('票务会话', agentId: agent);
      final session = runtime.activeSessionId;
      runtime.messages.add(OxChatMessage(id: 'ticket', isUser: true, text: ticket));
      store.upsert(
        OxMemoryRecord(
          id: 'concert',
          agentId: agent,
          layer: OxMemoryLayer.l2,
          content: ticket,
          sourceSession: session,
          sourceTurnId: 'ticket',
          sourceMessageDigest: OxMemoryRecord.digestSourceMessage(ticket),
        ),
      );
      store.upsert(
        OxMemoryRecord(
          id: 'clock',
          agentId: agent,
          layer: OxMemoryLayer.l2,
          content: '石英钟搁在玄关右侧。',
          sourceSession: 's_clock',
        ),
      );
      store.upsert(_note('outside', 0, '$query 其他记忆库的答案。'));
      final package = OxBgePackage(
        '${File(store.markdownPath!).parent.path}/recall',
      );
      await tester.runAsync(() => package.install(archivePath: archive!));
      providers.setEmbeddingModel(OxBgePackage.model);
      OxMemoryRecord? opened;
      tester.view.physicalSize = const Size(390, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.35),
            ),
            child: child!,
          ),
          home: OxThemeHost(
            controller: providers.themeController,
            child: Builder(
              builder: (context) => MemoryWorkbenchPage(
                providers: providers,
                runtime: runtime,
                chatTitles: (owner) => {
                  ...runtime.memoryChatTitles(owner),
                  's_clock': '钟表会话',
                },
                onOpenSource: (record) {
                  opened = record;
                  if (record.id != 'concert') return;
                  Navigator.of(context).push<void>(MaterialPageRoute(
                    builder: (context) => MemorySourcePage(
                      providers: providers,
                      runtime: runtime,
                      agentId: record.agentId,
                      memoryId: record.id,
                      layer: record.layer.key,
                    ),
                  ));
                },
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('召回测试'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, query);
      await pumpMemoryRecall(tester);
      expect(find.text(ticket), findsOneWidget);
      expect(find.text('石英钟搁在玄关右侧。'), findsNothing);
      await tester.tap(find.text('查看检索对照'));
      await tester.pumpAndSettle();
      expect(find.text('BGE 与关键词对照'), findsOneWidget);
      expect(find.text('未找到关键词匹配。'), findsOneWidget);
      expect(find.textContaining('2 条候选中有 1 条达到召回阈值'), findsOneWidget);
      expect(find.textContaining('票务会话 · L2 · 余弦相似度'), findsOneWidget);
      expect(find.textContaining('其他记忆库的答案'), findsNothing);
      expect(find.textContaining('来源待核对'), findsNothing);
      final markdown = File(store.markdownPath!).readAsStringSync();
      final saved = store.recordsOf(agent).where((row) => row.id == 'concert').single;
      expect(runtime.memorySourceAvailable(saved), isTrue);
      runtime.editMessage('ticket', changed);
      await tester.pumpAndSettle();
      expect(runtime.memorySourceAvailable(saved), isFalse);
      expect(find.textContaining('来源待核对 · 票务会话 · L2 · 余弦相似度'), findsOneWidget);
      runtime.editMessage('ticket', ticket);
      await tester.pumpAndSettle();
      expect(find.textContaining('来源待核对'), findsNothing);
      runtime.deleteMessage('ticket');
      await tester.pumpAndSettle();
      expect(find.textContaining('来源待核对 · 票务会话 · L2 · 余弦相似度'), findsOneWidget);
      expect(File(store.markdownPath!).readAsStringSync(), markdown);

      final candidate = find.ancestor(
        of: find.textContaining('低于召回阈值'),
        matching: find.byType(OxListTile),
      );
      await tester.ensureVisible(candidate);
      await tester.tap(candidate);
      await tester.pumpAndSettle();
      expect((opened?.agentId, opened?.id, opened?.sourceSession), (
        agent,
        'clock',
        's_clock',
      ));
      expect(find.text('BGE 与关键词对照'), findsNothing);
      expect(find.textContaining('来源待核对 · 票务会话'), findsOneWidget);
      await tester.tap(find.text(ticket));
      await tester.pumpAndSettle();
      expect(opened?.sourceTurnId, 'ticket');
      expect(find.text('当前关联消息无法核对，记忆暂不参与召回。'), findsOneWidget);
      expect(find.text('改用手动来源'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('返回'));
      await tester.pumpAndSettle();

      final tokenizer = File('${package.directory.path}/tokenizer.json');
      tokenizer.writeAsBytesSync(List<int>.filled(tokenizer.lengthSync(), 0));
      await tester.tap(find.text('向量模型'));
      await tester.pumpAndSettle();
      final rebuild = find.text('重建索引');
      await tester.ensureVisible(rebuild);
      await tester.pumpAndSettle();
      final progress = find.byWidgetPredicate(
        (widget) =>
            widget is LinearProgressIndicator &&
            widget.semanticsLabel == '索引重建进度',
      );
      await tester.runAsync(() async {
        await tester.tap(rebuild);
        await tester.pump();
        final elapsed = Stopwatch()..start();
        while (progress.evaluate().isNotEmpty) {
          if (elapsed.elapsed > const Duration(seconds: 5)) fail('重建索引未返回');
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();
      expect(find.textContaining('BGE 索引未同步。'), findsOneWidget);
      expect(
        find.textContaining('全文检索 · tokenizer.json 缺失或 SHA-256 校验失败'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
    skip: archive == null,
  );
}
