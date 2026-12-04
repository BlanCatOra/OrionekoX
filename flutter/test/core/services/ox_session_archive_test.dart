import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/chat_features/ox_archive_store.dart';
import 'package:orionekox/core/services/chat_features/ox_session_archive.dart';

void main() {
  Map<String, dynamic> row(int i) => <String, dynamic>{
    'id': 'm$i',
    'role': i.isEven ? 'user' : 'assistant',
    'text': '第 $i 条',
  };

  List<Map<String, dynamic>> rows(int count) =>
      <Map<String, dynamic>>[for (var i = 0; i < count; i++) row(i)];

  Map<String, dynamic> stateOf({int count = 8}) => <String, dynamic>{
    'chatSessions': <Map<String, dynamic>>[
      <String, dynamic>{'id': 's1', 'agentId': 'ox', 'title': '长会话'},
    ],
    'chatMessages': <String, dynamic>{'s1': rows(count)},
  };

  Map<String, dynamic> sessionOf(Map<String, dynamic> state) =>
      (state['chatSessions'] as List).single as Map<String, dynamic>;

  Map<String, dynamic> messagesOf(Map<String, dynamic> state) =>
      state['chatMessages'] as Map<String, dynamic>;

  test('归档同步完成即标记，落库后才释放内存，原文逐条一致', () async {
    final store = OxArchiveStore();
    addTearDown(store.close);
    final archive = OxSessionArchive(store);
    final state = stateOf();

    final receipt = archive.archive(state, 's1');
    expect(receipt.archived, isTrue);
    expect(receipt.queued, isTrue);
    expect(receipt.messageCount, 8);
    expect(receipt.archivedThroughSeq, 7);
    expect(receipt.elapsed.inMilliseconds, lessThan(50));

    final session = sessionOf(state);
    expect(session['archived'], isTrue);
    expect(session['archivedThroughSeq'], 7);
    expect(session['sessionKind'], 'standard');
    expect(archive.isArchived(state, 's1'), isTrue);

    expect(archive.isPending('s1'), isTrue);
    expect(messagesOf(state).containsKey('s1'), isTrue);

    await archive.flush();
    expect(archive.isPending('s1'), isFalse);
    expect(messagesOf(state).containsKey('s1'), isFalse);
    expect(store.readAll('s1'), rows(8));
    expect(store.sessionOf('s1')!.archivedThroughSeq, 7);
    expect(archive.lastError, isNull);
  });

  test('只读回看不解档，也不重新驻留内存', () async {
    final store = OxArchiveStore();
    addTearDown(store.close);
    final archive = OxSessionArchive(store);
    final state = stateOf();
    archive.archive(state, 's1');
    await archive.flush();

    expect(
      archive.page('s1', limit: 3).map((r) => r['id']),
      <String>['m5', 'm6', 'm7'],
    );
    expect(archive.isArchived(state, 's1'), isTrue);
    expect(messagesOf(state).containsKey('s1'), isFalse);
  });

  test('从 L0 恢复逐条一致，游标保留以免重复归纳', () async {
    final store = OxArchiveStore();
    addTearDown(store.close);
    final archive = OxSessionArchive(store);
    final state = stateOf();
    archive.archive(state, 's1');
    await archive.flush();

    expect(archive.restore(state, 's1'), isTrue);
    expect(messagesOf(state)['s1'], rows(8));
    final session = sessionOf(state);
    expect(session['archived'], isFalse);
    expect(session['archivedThroughSeq'], 7);
    expect(session['restoredAt'], isNotNull);
  });

  test('空会话不产生假归档', () {
    final store = OxArchiveStore();
    addTearDown(store.close);
    final archive = OxSessionArchive(store);
    final state = <String, dynamic>{
      'chatSessions': <Map<String, dynamic>>[
        <String, dynamic>{'id': 's2'},
      ],
      'chatMessages': <String, dynamic>{},
    };

    final receipt = archive.archive(state, 's2');
    expect(receipt.archived, isFalse);
    expect(receipt.queued, isFalse);
    expect(store.contains('s2'), isFalse);
    expect(archive.restore(state, 's2'), isFalse);
  });

  test('语音会话按 assistantEphemeral 落库', () async {
    final store = OxArchiveStore();
    addTearDown(store.close);
    final archive = OxSessionArchive(store);
    final state = stateOf(count: 3);

    archive.archive(state, 's1', kind: OxSessionKind.assistantEphemeral);
    await archive.flush();

    expect(store.sessionOf('s1')!.kind, 'assistantEphemeral');
    expect(archive.kindOf(state, 's1'), OxSessionKind.assistantEphemeral);
  });

  test('导出合成回填冷库原文，且不污染原状态', () async {
    final store = OxArchiveStore();
    addTearDown(store.close);
    final archive = OxSessionArchive(store);
    final state = stateOf();
    archive.archive(state, 's1');
    await archive.flush();

    final export = archive.rehydrateForExport(state);
    expect(
      (export['chatMessages'] as Map<String, dynamic>)['s1'],
      rows(8),
    );
    expect(messagesOf(state).containsKey('s1'), isFalse);
    expect(export['chatSessions'], state['chatSessions']);
  });

  test('会话彻底删除时清库', () async {
    final store = OxArchiveStore();
    addTearDown(store.close);
    final archive = OxSessionArchive(store);
    final state = stateOf();
    archive.archive(state, 's1');
    await archive.flush();

    archive.forget(state, 's1');
    expect(store.contains('s1'), isFalse);
    expect(store.countOf('s1'), 0);
  });
}