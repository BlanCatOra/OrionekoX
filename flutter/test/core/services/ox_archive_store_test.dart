import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/chat_features/ox_archive_store.dart';

void main() {
  Map<String, dynamic> row(int i) => <String, dynamic>{
    'id': 'm$i',
    'role': i.isEven ? 'user' : 'assistant',
    'text': '第 $i 条',
    'tools': <String>['t$i'],
  };

  List<Map<String, dynamic>> rows(int count) =>
      <Map<String, dynamic>>[for (var i = 0; i < count; i++) row(i)];

  test('归档后按 seq 升序完整读回', () {
    final store = OxArchiveStore();
    addTearDown(store.close);
    store.archiveAll(sessionId: 's1', rows: rows(12), agentId: 'ox');

    expect(store.readAll('s1'), rows(12));
    expect(store.countOf('s1'), 12);
    final meta = store.sessionOf('s1')!;
    expect(meta.messageCount, 12);
    expect(meta.archivedThroughSeq, 11);
    expect(meta.agentId, 'ox');
    expect(meta.kind, 'standard');
  });

  test('触顶分页从新到旧，段内仍升序', () {
    final store = OxArchiveStore();
    addTearDown(store.close);
    store.archiveAll(sessionId: 's1', rows: rows(12));

    expect(
      store.page(sessionId: 's1', limit: 5).map((r) => r['id']),
      <String>['m7', 'm8', 'm9', 'm10', 'm11'],
    );
    expect(
      store.page(sessionId: 's1', beforeSeq: 7, limit: 5).map((r) => r['id']),
      <String>['m2', 'm3', 'm4', 'm5', 'm6'],
    );
    expect(
      store.page(sessionId: 's1', beforeSeq: 2, limit: 5).map((r) => r['id']),
      <String>['m0', 'm1'],
    );
    expect(store.page(sessionId: 's1', beforeSeq: 0), isEmpty);
    expect(store.page(sessionId: 's1', limit: 0), isEmpty);
  });

  test('重复归档为整体替换，不残留旧行', () {
    final store = OxArchiveStore();
    addTearDown(store.close);
    store.archiveAll(sessionId: 's1', rows: rows(8));
    store.archiveAll(sessionId: 's1', rows: rows(3));

    expect(store.countOf('s1'), 3);
    expect(store.readAll('s1'), rows(3));
    expect(store.sessions().length, 1);
  });

  test('readRange 只取闭区间', () {
    final store = OxArchiveStore();
    addTearDown(store.close);
    store.archiveAll(sessionId: 's1', rows: rows(10));

    expect(
      store.readRange(sessionId: 's1', fromSeq: 2, toSeq: 5).map((r) => r['id']),
      <String>['m2', 'm3', 'm4', 'm5'],
    );
    expect(store.readRange(sessionId: 's1', fromSeq: 9, toSeq: 20).length, 1);
  });

  test('会话类别可改，drop 同时清原文与元数据', () {
    final store = OxArchiveStore();
    addTearDown(store.close);
    store.archiveAll(sessionId: 's1', rows: rows(4));
    store.setKind('s1', 'assistantEphemeral');
    expect(store.sessionOf('s1')!.kind, 'assistantEphemeral');

    store.drop('s1');
    expect(store.contains('s1'), isFalse);
    expect(store.countOf('s1'), 0);
    expect(store.readAll('s1'), isEmpty);
  });

  test('冷库侧检索命中正文，按 seq 升序返回', () {
    final store = OxArchiveStore();
    addTearDown(store.close);
    store.archiveAll(sessionId: 's1', rows: rows(12));
    // ignore: avoid_print
    print('fts5 trigram index: ${store.searchIndexed}');
    store.archiveAll(
      sessionId: 's2',
      rows: <Map<String, dynamic>>[
        <String, dynamic>{'id': 'x1', 'text': '这里提到合同条款'},
      ],
    );

    final hits = store.search('s1', '第 7 条');
    expect(hits.length, 1);
    expect(hits.single.seq, 7);
    expect(store.search('s2', '合同').single.seq, 0);
    expect(store.search('s1', '合同'), isEmpty, reason: '检索不应跨会话串味');
    expect(store.search('s1', '   '), isEmpty);
    expect(store.search('s1', '第 7 条', limit: 0), isEmpty);

    store.drop('s1');
    expect(store.search('s1', '第 7 条'), isEmpty, reason: '删库后索引也要一起清');
  });

  test('落盘库重开后仍可读，且占用大于零', () {    final dir = Directory.systemTemp.createTempSync('ox-archive-store-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/archive.db';

    final first = OxArchiveStore(dbPath: path);
    first.archiveAll(sessionId: 's1', rows: rows(2), agentId: 'ox');
    expect(first.byteSize, greaterThan(0));
    first.close();

    final second = OxArchiveStore(dbPath: path);
    addTearDown(second.close);
    expect(second.readAll('s1'), rows(2));
    expect(second.sessionOf('s1')!.messageCount, 2);
  });
}