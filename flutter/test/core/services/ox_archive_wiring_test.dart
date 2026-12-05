import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/chat_features/ox_archive_store.dart';
import 'package:orionekox/core/services/chat_features/ox_session_archive.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

void main() {
  test('归档后主 JSON 不再保存该会话原文，冷库留存并可整段恢复', () {
    final dir = Directory.systemTemp.createTempSync('ox-archive-wiring-');
    final disk = OxPersistenceService(filePath: '${dir.path}/state.json');
    disk.saveSync(<String, dynamic>{
      'chatSessions': <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 's_main',
          'agentId': 'ox',
          'title': '归档试验',
          'updatedAt': '2026-12-05T00:00:00.000Z',
        },
      ],
      'chatMessages': <String, dynamic>{
        's_main': <Map<String, dynamic>>[
          <String, dynamic>{'id': 'm0', 'isUser': true, 'text': '归档前第一条'},
          <String, dynamic>{'id': 'm1', 'isUser': false, 'text': '归档前第二条'},
        ],
      },
    });
    final chat = OxChatRuntimeController(
      persistence: disk,
      seedInitialDemo: false,
    );
    addTearDown(() {
      chat.dispose();
      dir.deleteSync(recursive: true);
    });

    final session = chat.activeSession;
    expect(chat.messagesOf(session.id).length, 2);

    chat.organizeSessions([session], OxSessionAction.archive);

    final saved = disk.loadSync();
    expect(
      (saved['chatMessages'] as Map).containsKey(session.id),
      isFalse,
      reason: '归档会话不应再写进主 JSON',
    );

    final store = OxArchiveStore(dbPath: '${dir.path}/chat_archive.db');
    addTearDown(store.close);
    expect(store.readAll(session.id).length, 2, reason: '冷库应保留全部原文');
    expect(store.sessionOf(session.id)?.archivedThroughSeq, 1);

    chat.organizeSessions([session], OxSessionAction.restore);
    expect(chat.messagesOf(session.id).length, 2);
    expect(
      ((disk.loadSync()['chatMessages'] as Map).containsKey(session.id)),
      isTrue,
      reason: '恢复后应重新回到主 JSON',
    );
  });

  test('备份导出会把冷库原文并回快照', () {
    final dir = Directory.systemTemp.createTempSync('ox-archive-export-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = OxArchiveStore(dbPath: '${dir.path}/chat_archive.db');
    addTearDown(store.close);
    final archive = OxSessionArchive(store);
    store.archiveAll(
      sessionId: 's1',
      rows: <Map<String, dynamic>>[
        <String, dynamic>{'id': 'm0', 'role': 'user', 'text': '归档一'},
        <String, dynamic>{'id': 'm1', 'role': 'assistant', 'text': '归档二'},
      ],
      agentId: 'ox',
    );

    final disk = OxPersistenceService(filePath: '${dir.path}/state.json');
    disk.saveSync(<String, dynamic>{
      'chatSessions': <Map<String, dynamic>>[
        <String, dynamic>{'id': 's1', 'agentId': 'ox', 'archiveMark': ['m1', 2]},
      ],
      'chatMessages': <String, dynamic>{'s1': <Map<String, dynamic>>[]},
    });
    disk.archiveForBackup = archive;

    final exported = disk.loadForBackupExportSync();
    final rows = (exported['chatMessages'] as Map)['s1'] as List;
    expect(rows.length, 2);
    expect((rows.last as Map)['text'], '归档二');
  });

  test('大会话归档后主状态体积显著下降', () {
    final dir = Directory.systemTemp.createTempSync('ox-archive-volume-');
    final statePath = '${dir.path}/state.json';
    final disk = OxPersistenceService(filePath: statePath);
    final rows = <Map<String, dynamic>>[
      for (var i = 0; i < 2000; i++)
        <String, dynamic>{
          'id': 'm$i',
          'isUser': i.isEven,
          'text': '第 $i 条消息，用来把主状态撑大。$i$i$i$i$i$i$i$i',
        },
    ];
    disk.saveSync(<String, dynamic>{
      'chatSessions': <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 's_main',
          'agentId': 'ox',
          'title': '两千条',
          'updatedAt': '2026-12-05T00:00:00.000Z',
        },
      ],
      'chatMessages': <String, dynamic>{'s_main': rows},
    });
    final chat = OxChatRuntimeController(
      persistence: disk,
      seedInitialDemo: false,
    );
    addTearDown(() {
      chat.dispose();
      dir.deleteSync(recursive: true);
    });

    final before = File(statePath).lengthSync();
    final watch = Stopwatch()..start();
    chat.organizeSessions([chat.activeSession], OxSessionAction.archive);
    watch.stop();
    final after = File(statePath).lengthSync();
    // ignore: avoid_print
    print('archive 2000 rows: ${watch.elapsedMilliseconds}ms, '
        'state ${before ~/ 1024}KB -> ${after ~/ 1024}KB');

    expect(after, lessThan(before ~/ 2), reason: '归档后主状态应显著变小');
    expect(watch.elapsedMilliseconds, lessThan(1500));

    // 归档后只驻留尾部热窗，更早的按下标一页页取，取完仍是完整 2000 条。
    final hot = chat.messagesOf('s_main');
    expect(hot.length, OxChatRuntimeController.archiveHotWindow);
    expect(hot.last.id, 'm1999');
    expect(chat.olderHistoryCount('s_main'), 2000 - hot.length);
    var pages = 0;
    while (chat.loadOlderHistory('s_main') > 0) {
      pages++;
      expect(pages, lessThan(30), reason: '分页不应无限循环');
    }
    final all = chat.messagesOf('s_main');
    expect(all.length, 2000);
    expect(all.first.id, 'm0');
    expect(all.last.id, 'm1999');
    expect(chat.hasOlderHistory('s_main'), isFalse);
  });

  test('.oxbak 导出快照带上归档原文，换机导入后历史仍完整', () {
    final dir = Directory.systemTemp.createTempSync('ox-archive-roundtrip-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final rows = <Map<String, dynamic>>[
      for (var i = 0; i < 300; i++)
        <String, dynamic>{
          'id': 'm$i',
          'isUser': i.isEven,
          'text': '第 $i 条，归档后经备份往返。',
        },
    ];
    final source = OxPersistenceService(filePath: '${dir.path}/source/state.json');
    source.saveSync(<String, dynamic>{
      'chatSessions': <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 's_main',
          'agentId': 'ox',
          'title': '往返试验',
          'updatedAt': '2026-12-05T00:00:00.000Z',
        },
      ],
      'chatMessages': <String, dynamic>{'s_main': rows},
    });
    final chat = OxChatRuntimeController(persistence: source, seedInitialDemo: false);
    addTearDown(chat.dispose);
    chat.organizeSessions([chat.activeSession], OxSessionAction.archive);
    expect(chat.messagesOf('s_main').length, OxChatRuntimeController.archiveHotWindow);
    while (chat.loadOlderHistory('s_main') > 0) {}
    expect(chat.messagesOf('s_main').length, 300);

    final exported = source.loadForBackupExportSync();
    expect(
      ((exported['chatMessages'] as Map)['s_main'] as List).length,
      300,
      reason: '导出快照必须带回冷库原文，否则换机后历史缺段',
    );

    // 模拟导入落盘：快照写进新目录，冷库为空，热窗重新分页补齐。
    final target = OxPersistenceService(filePath: '${dir.path}/target/state.json');
    target.saveSync(exported);
    final restored = OxChatRuntimeController(persistence: target, seedInitialDemo: false);
    addTearDown(restored.dispose);
    // 导入后的快照本身就带全量原文，历史不应缺段。
    expect(restored.messagesOf('s_main').length, 300);
    expect(restored.messagesOf('s_main').last.id, 'm299');
  });

  test('冷库写完但主 JSON 未重写就重启：按主 JSON 读，下一次落盘自愈', () {
    final dir = Directory.systemTemp.createTempSync('ox-archive-crash-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final rows = <Map<String, dynamic>>[
      <String, dynamic>{'id': 'm0', 'isUser': true, 'text': '崩溃前第一条'},
      <String, dynamic>{'id': 'm1', 'isUser': false, 'text': '崩溃前第二条'},
    ];
    final store = OxArchiveStore(dbPath: '${dir.path}/chat_archive.db');
    addTearDown(store.close);
    store.archiveAll(sessionId: 's_main', rows: rows, agentId: 'ox');

    // 模拟崩溃现场：冷库已写，主 JSON 里归档标记和原文都还在。
    final disk = OxPersistenceService(filePath: '${dir.path}/state.json');
    disk.saveSync(<String, dynamic>{
      'chatSessions': <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 's_main',
          'agentId': 'ox',
          'title': '崩溃现场',
          'updatedAt': '2026-12-05T00:00:00.000Z',
          'archiveMark': <dynamic>['m1', 2],
          'archivedAt': '2026-12-05T00:00:00.000Z',
          'archivedThroughSeq': 1,
        },
      ],
      'chatMessages': <String, dynamic>{'s_main': rows},
    });

    final chat = OxChatRuntimeController(persistence: disk, seedInitialDemo: false);
    addTearDown(chat.dispose);
    expect(chat.messagesOf('s_main').length, 2, reason: '重启后先按主 JSON 读，不丢原文');

    chat.renameSession('s_main', '崩溃后修复');
    final saved = disk.loadSync();
    expect(
      (saved['chatMessages'] as Map).containsKey('s_main'),
      isFalse,
      reason: '下一次落盘应把归档会话从主 JSON 摘掉',
    );
    expect(store.readAll('s_main').length, 2, reason: '冷库原文不能被误删');
    expect(chat.messagesOf('s_main').length, 2);
  });

  test('正文检索覆盖冷库更早的页，命中后能把那条原文取回内存', () {
    final dir = Directory.systemTemp.createTempSync('ox-archive-search-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final rows = <Map<String, dynamic>>[
      for (var i = 0; i < 300; i++)
        <String, dynamic>{'id': 'm$i', 'isUser': i.isEven, 'text': '第 $i 条正文'},
    ];
    final disk = OxPersistenceService(filePath: '${dir.path}/state.json');
    disk.saveSync(<String, dynamic>{
      'chatSessions': <Map<String, dynamic>>[
        <String, dynamic>{'id': 's_main', 'agentId': 'ox', 'title': '检索试验'},
      ],
      'chatMessages': <String, dynamic>{'s_main': rows},
    });
    final chat = OxChatRuntimeController(persistence: disk, seedInitialDemo: false);
    addTearDown(chat.dispose);
    chat.organizeSessions([chat.activeSession], OxSessionAction.archive);

    expect(chat.messagesOf('s_main').length, OxChatRuntimeController.archiveHotWindow);
    final searchable = chat.searchMessagesOf('s_main');
    expect(searchable.length, 300, reason: '检索必须看到热窗之外的原文');
    expect(searchable.first.id, 'm0');
    expect(searchable.last.id, 'm299');

    expect(chat.messagesOf('s_main').any((r) => r.id == 'm5'), isFalse);
    expect(chat.ensureMessageLoaded('s_main', 'm5'), isTrue);
    expect(chat.messagesOf('s_main').any((r) => r.id == 'm5'), isTrue);
  });

  test('归档后异步归纳：摘要写回冷库，状态从整理中变为已生成本地提要', () async {
    final dir = Directory.systemTemp.createTempSync('ox-archive-summary-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final disk = OxPersistenceService(filePath: '${dir.path}/state.json');
    disk.saveSync(<String, dynamic>{
      'chatSessions': <Map<String, dynamic>>[
        <String, dynamic>{'id': 's_main', 'agentId': 'ox', 'title': '归纳试验'},
      ],
      'chatMessages': <String, dynamic>{
        's_main': <Map<String, dynamic>>[
          <String, dynamic>{'id': 'm0', 'isUser': true, 'text': '帮我把归档拆库的方案定下来'},
          <String, dynamic>{'id': 'm1', 'isUser': false, 'text': '先落库再释放内存，失败就回滚。'},
          <String, dynamic>{'id': 'm2', 'isUser': true, 'text': '那检索怎么办'},
          <String, dynamic>{'id': 'm3', 'isUser': false, 'text': '检索走冷库，热窗只负责首屏。'},
        ],
      },
    });
    final chat = OxChatRuntimeController(persistence: disk, seedInitialDemo: false);
    addTearDown(chat.dispose);

    chat.organizeSessions([chat.activeSession], OxSessionAction.archive);
    await chat.settleArchiveSummaries();

    final store = OxArchiveStore(dbPath: '${dir.path}/chat_archive.db');
    addTearDown(store.close);
    final archived = store.sessionOf('s_main')!;
    // 没有挂 App 依赖时只生成本地提要，绝不冒充“已入记忆库”。
    expect(archived.summaryStatus, 'local');
    expect(archived.summary, contains('共 4 条'));
    expect(archived.summary, contains('开头问的是'));
    expect(archived.summary, contains('最后说到'));
    final archivedMeta = chat.sessions.where((s) => s.id == 's_main').first;
    expect(archivedMeta.archiveSummaryStatus, 'local');
    // 摘要同时成为记忆候选，确认后才算入库。
    final candidates = chat.memoryCandidates();
    expect(candidates.length, 1);
    expect(candidates.single.text, archived.summary);
    expect(candidates.single.status, 'pending');
    chat.resolveMemoryCandidate(candidates.single.id, 'accepted');
    expect(chat.memoryCandidates().single.status, 'accepted');
    final sessions = (disk.loadSync()['chatSessions'] as List).cast<Map>();
    expect(
      sessions.where((s) => s['id'] == 's_main').first['archiveSummaryStatus'],
      'local',
    );
  });
}
