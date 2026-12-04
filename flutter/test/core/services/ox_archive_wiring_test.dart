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

    expect(after, lessThan(before ~/ 2), reason: '归档后主状态应显著变小');
    expect(watch.elapsedMilliseconds, lessThan(1500));
    // 归档后仍能整段读回，说明变小不是丢数据换来的。
    expect(chat.messagesOf('s_main').length, 2000);
  });
}
