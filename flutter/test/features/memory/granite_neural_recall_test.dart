import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/memory/ox_bge_package.dart';
import 'package:orionekox/core/services/memory/ox_memory_recall.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  final graniteArchive = Platform.environment['OX_GRANITE_TEST_ZIP'];
  final bgeArchive = Platform.environment['OX_BGE_TEST_ZIP'];
  const graniteModel = OxBgePackage.graniteModel;
  late Directory directory;
  late OxMemoryStore store;
  late OxBgePackage granite;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('ox-granite-');
    store = OxMemoryStore.withStateFile('${directory.path}/state.json', () => {});
    final memory = File(store.markdownPath!);
    granite = OxBgePackage(
      '${memory.parent.path}/recall',
      modelId: graniteModel,
    );
    addTearDown(() {
      store.dispose();
      directory.deleteSync(recursive: true);
    });
  });

  void remember(String agent, String id, String content) => store.upsert(
    OxMemoryRecord(
      id: id,
      agentId: agent,
      layer: OxMemoryLayer.l2,
      content: content,
      sourceSession: 'fixture',
    ),
  );

  test('Granite 缺失时按原文检索当前 Agent', () async {
    remember('atrium', 'steps', 'Close the hatch after the exercise.');
    remember('outside', 'shared-id', 'Close the hatch after inspection.');
    final result = await store.recall(
      'atrium',
      'Close the hatch',
      model: graniteModel,
      literalFallback: true,
      compareBge: true,
    );
    expect(result.hits.map((hit) => hit.id), ['steps']);
    expect(result.hits.single.similarity, isNull);
    expect(result.description, contains('全文检索'));
    expect(result.bgeProblem, isNotNull);
    expect(result.comparison!.model, graniteModel);
    expect(result.comparison!.minSimilarity, .80);
    expect(granite.installed, isFalse);
  });

  test(
    '官方 Granite 导入、跨语言召回、索引隔离和损坏修复',
    () async {
      final bge = OxBgePackage(granite.root);
      final installProgress = <(int, int)>[];
      final id = await granite.installInWorker(
        archivePath: graniteArchive!,
        operation: OxBgeInstall(),
        progress: (done, total) => installProgress.add((done, total)),
      );
      expect(id, graniteModel);
      expect(granite.installed, isTrue);
      expect(bge.installed, isFalse);
      expect(installProgress.last, (
        granite.downloadBytes,
        granite.downloadBytes,
      ));
      await granite.verifyForUse();
      await bge.install(archivePath: bgeArchive!);
      expect(granite.directory.path, isNot(bge.directory.path));
      await expectLater(
        granite.installInWorker(
          archivePath: bgeArchive,
          operation: OxBgeInstall(),
          progress: (_, _) {},
        ),
        throwsA(isA<FormatException>()),
      );
      expect(granite.installed, isTrue);

      remember(
        'cove',
        'key',
        'The lighthouse cabinet uses a brass key. The spare is kept in an orange pouch inside the watch desk.',
      );
      remember(
        'cove',
        'paths',
        'The coastal boardwalk permits bicycles between dawn and noon. Foot traffic takes priority.',
      );
      remember('cove', 'weather', '斜坡上的气象箱用橡胶密封圈防水。');
      remember('bay', 'key', '灯塔的备用钥匙放在哪里？备用钥匙放在入口处。');
      final saved = File(store.markdownPath!).readAsStringSync();
      final progress = <(int, int)>[];
      await store.recall(
        'cove',
        '',
        model: graniteModel,
        rebuild: true,
        job: OxMemoryRecallJob(
          onProgress: (done, count) => progress.add((done, count)),
        ),
      );
      expect(progress.last, (3, 3));

      Future<OxMemoryRecallResult> search(
        String agent,
        String query,
        String model,
      ) => store.recall(agent, query, model: model, compareBge: true);

      const chineseQuery = '灯塔的备用钥匙放在哪里？';
      final manual = await search('cove', chineseQuery, graniteModel);
      expect(manual.description, contains('384 维'));
      expect(manual.comparison!.keywords, isEmpty);
      expect(manual.hits.first.id, 'key');
      expect(manual.hits.first.matchKind, 'semantic');
      expect(manual.hits.first.snippet, contains('orange pouch'));
      final reverse = await search(
        'cove',
        'How is the weather box waterproofed?',
        graniteModel,
      );
      expect(reverse.hits.first.id, 'weather');
      expect(reverse.hits.first.matchKind, 'semantic');

      final db = sqlite3.open('${granite.root}/embeddings.sqlite');
      addTearDown(db.close);
      final initial = db.select(
        'SELECT active FROM builds WHERE agent=? AND dim=384',
        ['cove'],
      ).single['active'];
      final bgeResult = await search('cove', '气象箱', OxBgePackage.model);
      expect(bgeResult.description, contains('512 维'));
      final alternate = await search('bay', chineseQuery, graniteModel);
      expect(alternate.hits.single.snippet, contains('备用钥匙放在入口处'));
      final again = await search('cove', chineseQuery, graniteModel);
      expect(again.hits.first.snippet, contains('orange pouch'));
      expect(
        db.select('SELECT active FROM builds WHERE agent=? AND dim=384', [
          'cove',
        ]).single['active'],
        initial,
      );
      expect(
        db
            .select(
              'SELECT DISTINCT agent,dim,length(vec) AS bytes FROM vectors ORDER BY agent,dim',
            )
            .map((row) => (row['agent'], row['dim'], row['bytes'])),
        [('bay', 384, 1536), ('cove', 384, 1536), ('cove', 512, 2048)],
      );

      final literal = await store.recall(
        'cove',
        'Foot traffic takes priority',
        model: graniteModel,
        literalFallback: true,
        purpose: OxMemoryRecallPurpose.modelTool,
      );
      expect(literal.hits.single.id, 'paths');
      expect(literal.hits.single.isLiteral, isTrue);
      expect(literal.hitSources.containsKey(('paths', 'L2')), isTrue);

      const missingDetail =
          'What colour is the watch desk that stores the lighthouse cabinet key?';
      final near = await search('cove', missingDetail, graniteModel);
      expect(near.hits.first.id, 'key');
      expect(near.hits.first.similarity, greaterThan(.93));
      final automatic = await store.recall(
        'cove',
        missingDetail,
        model: graniteModel,
        purpose: OxMemoryRecallPurpose.modelTool,
        literalFallback: true,
      );
      expect(automatic.description, 'SQLite 全文检索');
      expect(automatic.hits, isEmpty);
      expect(automatic.hitSources, isEmpty);

      final file = File('${granite.directory.path}/tokenizer.json');
      final data = file.readAsBytesSync();
      data[0] ^= 1;
      file.writeAsBytesSync(data);
      final fallback = await search(
        'cove',
        'Foot traffic takes priority',
        graniteModel,
      );
      expect(fallback.bgeProblem, contains('SHA-256'));
      expect(fallback.hits.single.id, 'paths');
      expect(fallback.hits.single.similarity, isNull);
      await granite.install(archivePath: graniteArchive);
      expect(
        (await search('cove', chineseQuery, graniteModel)).hits.first.matchKind,
        'semantic',
      );
      expect(File(store.markdownPath!).readAsStringSync(), saved);
      expect(bge.installed, isTrue);
    },
    skip: graniteArchive == null || bgeArchive == null
        ? 'Set OX_GRANITE_TEST_ZIP and OX_BGE_TEST_ZIP for the pinned model integration.'
        : false,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
