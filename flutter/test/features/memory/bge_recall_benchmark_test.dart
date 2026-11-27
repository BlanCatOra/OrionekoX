import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/memory/ox_bge_index.dart';
import 'package:orionekox/core/services/memory/ox_bge_package.dart';
import 'package:orionekox/core/services/memory/ox_memory_recall.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';

void main() {
  final archive = Platform.environment['OX_BGE_TEST_ZIP'];
  test(
    '冻结中文样本对照全文、原文精确匹配、神经检索和混合检索',
    () async {
      final fixture = File('test/fixtures/memory/bge_zh_retrieval.json')
          .readAsBytesSync();
      final suite = jsonDecode(utf8.decode(fixture)) as Map;
      final queries = suite['queries'] as List;
      final depth = suite['retrievalDepth'] as int;
      expect(queries.length, 100);
      expect(queries.map((q) => q['query']).toSet(), hasLength(100));
      final directory = Directory.systemTemp.createTempSync(
        'ox-bge-evaluation-',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final store = OxMemoryStore.withStateFile(
        '${directory.path}/state.json',
        () => {},
      );
      addTearDown(store.dispose);
      final package = OxBgePackage(
        '${File(store.markdownPath!).parent.path}/recall',
      );
      await package.install(archivePath: archive!);
      final rows = <OxBgeRow>[];
      for (final r in suite['records']) {
        final id = r['id'] as String,
            layer = r['layer'] as String,
            body = r['content'] as String;
        rows.add((id: id, layer: layer, content: body));
        store.upsert(
          OxMemoryRecord(
            id: id,
            agentId: 'library',
            layer: layer == 'l3' ? OxMemoryLayer.l3 : OxMemoryLayer.l2,
            content: body,
            sourceSession: 'evaluation',
          ),
        );
      }
      const privateBody = '橘湾旧库的登记号ZR119由管理员保管。';
      store.upsert(
        const OxMemoryRecord(
          id: 'other-agent',
          agentId: 'other',
          layer: OxMemoryLayer.l2,
          content: privateBody,
          sourceSession: 'evaluation',
        ),
      );
      final original = store.recordsOf('library').first;
      final obsolete = OxMemoryRecord(
        id: original.id,
        agentId: 'library',
        layer: original.layer,
        content: '星芒旧编号QZ884由管理员保管。',
        sourceSession: 'evaluation',
      );
      store.upsert(obsolete, replacing: original);
      store.upsert(
        original,
        replacing: store
            .recordsOf('library')
            .firstWhere((r) => r.id == original.id),
      );
      final index = OxBgeIndex();
      final report = <String, dynamic>{
        'fixtureSha256': sha256.convert(fixture).toString(),
        'depth': depth,
        'minimumCosine': OxBgePackage.minSimilarity,
        'modelRevision': OxBgePackage.graphRevision,
      };
      final start = Stopwatch()..start();
      final ready = await store.recall(
        'library',
        '',
        model: OxBgePackage.model,
        rebuild: true,
      );
      expect(ready.description, contains('512 维'));
      report['buildMs'] = start.elapsedMilliseconds;
      for (final method in ['fts5', 'exact+fts5', 'bge', 'hybrid']) {
        var relevantHits = 0,
            positives = 0,
            negativeHits = 0,
            negatives = 0,
            stale = 0;
        var reciprocal = 0.0;
        final elapsed = <int>[];
        final perQuery = <Map<String, Object>>[];
        for (final sample in queries) {
          final q = sample['query'] as String;
          final relevant = List<String>.from(sample['relevant'] as List);
          final timer = Stopwatch()..start();
          late List<String> ids;
          if (method == 'bge') {
            final result = await index.search(
              package: package,
              agent: 'library',
              rows: rows,
              query: q,
              rebuild: false,
              cancelled: () => false,
              sourceIsCurrent: () => true,
              progress: (_, _) {},
            );
            ids = [
              for (final hit
                  in result
                      .where((h) => h.similarity >= OxBgePackage.minSimilarity)
                      .take(depth))
                rows[hit.row].id,
            ];
          } else {
            final result = await store.recall(
              'library',
              q,
              limit: depth,
              model: method == 'hybrid' ? OxBgePackage.model : oxFullTextModel,
            );
            if (method == 'hybrid') {
              expect(result.description, contains('512 维'));
            }
            stale += result.hits
                .where(
                  (hit) =>
                      hit.id == 'other-agent' ||
                      hit.snippet.contains('QZ884') ||
                      hit.snippet.contains('ZR119'),
                )
                .length;
            final hits = result.hits.map((hit) => hit.id);
            ids =
                (method == 'exact+fts5'
                        ? {
                            ...rows
                                .where((r) => r.content.contains(q))
                                .map((r) => r.id),
                            ...hits,
                          }
                        : hits)
                    .take(depth)
                    .toList();
          }
          elapsed.add(timer.elapsedMicroseconds);
          final rank = ids.indexWhere(relevant.contains) + 1;
          if (relevant.isEmpty) {
            negatives++;
            if (ids.isNotEmpty) negativeHits++;
          } else {
            positives++;
            if (rank > 0) {
              relevantHits++;
              reciprocal += 1 / rank;
            }
          }
          perQuery.add({
            'query': q,
            'ids': ids,
            'rank': rank,
            'us': elapsed.last,
          });
        }
        elapsed.sort();
        report[method] = {
          'positive': positives,
          'hitsAt6': relevantHits,
          'recallAt6': relevantHits / positives,
          'mrrAt6': reciprocal / positives,
          'unanswerable': negatives,
          'unanswerableWithHits': negativeHits,
          'staleOrForeignHits': stale,
          'warmP50us': elapsed[(elapsed.length * .50).ceil() - 1],
          'warmP95us': elapsed[(elapsed.length * .95).ceil() - 1],
          'queries': perQuery,
        };
        expect(stale, 0);
      }
      final output = Platform.environment['OX_BGE_BENCHMARK_OUT'];
      if (output != null) {
        File(
          output,
        ).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(report));
      }
      expect((report['hybrid'] as Map)['hitsAt6'], greaterThan(0));
    },
    timeout: const Timeout(Duration(minutes: 4)),
    skip: archive == null
        ? 'Set OX_BGE_TEST_ZIP to run the CPU retrieval evaluation.'
        : false,
  );
}
