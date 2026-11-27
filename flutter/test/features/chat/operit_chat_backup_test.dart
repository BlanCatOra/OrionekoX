import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/session_list_page.dart';
import 'package:orionekox/core/services/chat_features/ox_chat_transcript_import.dart';

void main() {
  test('Operit2 第五版归档按 sequence 导入可见分段', () async {
    final dir = await Directory.systemTemp.createTemp('operit-backup-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/history.json');
    await file.writeAsString(
      jsonEncode({
        'archiveType': 'operit_chat_archive',
        'formatVersion': 5,
        'chats': [
          {
            'id': 'map',
            'title': '地图卷',
            'messages': [
              {
                'baseMessage': {
                  'sender': 'ai',
                  'timestamp': 1704164645123,
                  'roleName': '原校对员',
                  'parts': [
                    {'sequence': 4, 'kind': 'status', 'content': '。'},
                    {'sequence': 1, 'kind': 'markdown', 'content': '青鸟'},
                    {'sequence': 2, 'kind': 'thinking', 'content': '思考片段'},
                    {'sequence': 3, 'kind': 'markdown', 'content': '图例'},
                  ],
                },
                'variants': [],
              },
            ],
          },
        ],
      }),
    );
    final history = await OxImportedTranscript.readFile(file.path);
    expect(history.rows.single.text, '青鸟图例。');
    expect(history.rows.single.author, '原校对员');
  });

  test('Operit2 日备份、全量 ZIP 和 JSON 共用来源；读取所选回复及可见分段', () async {
    final dir = await Directory.systemTemp.createTemp('operit-snapshot-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/operit-chats-local.sqlite');
    final db = _makeDatabase(file, modern: true);
    db.execute("INSERT INTO sync_sql_deletions VALUES('chats','gone')");
    db.execute("INSERT INTO chats VALUES('gone','已删除',1,2,0,3)");
    db.execute(
      "INSERT INTO messages VALUES(4,'gone','ai',102,1,'旧角色',0,'NORMAL')",
    );
    db.execute(
      "INSERT INTO message_parts VALUES('gone',102,0,0,'markdown','已删除内容')",
    );
    db.close();
    final native = await OxImportedTranscript.readCollection(file.path);
    expect(native.map((d) => d.title), ['状态卷', '地图卷']);
    final chat = native.last;
    expect(chat.rows.map((r) => r.text), ['原提问', '第二版。', '上游摘要']);
    expect(chat.rows.map((r) => r.author), ['制图员', '乙作者', '']);
    expect(chat.rows.map((r) => r.timestampMs), [100, 110, 120]);
    expect(chat.rows.last.summary, isTrue);
    expect(chat.alternatives, 2);
    expect(chat.emptyMessages, 1);
    final backup = File('${dir.path}/data.zip');
    const key = 'runtime/data/database/operit2.sqlite';
    final blob = await file.readAsBytes();
    Map<String, Object> entry(String path, List<int> bytes) => {
      'path': path,
      'byteLength': bytes.length,
      'sha256': sha256.convert(bytes).toString(),
    };
    final secret = utf8.encode('不参与聊天读取');
    final files = [entry(key, blob), entry('runtime/preferences.json', secret)];
    final manifest = {
      'format': 'operit.data-rescue',
      'version': 1,
      'layout': 'operit.runtime.v1',
      'metadata': {},
      'files': files,
    };
    void save() => _writeZip(backup, {
      'manifest.json': utf8.encode(jsonEncode(manifest)),
      'payload/$key': blob,
      'payload/runtime/preferences.json': secret,
    });
    save();
    final fromZip = (await OxImportedTranscript.readCollection(backup.path))
        .last;
    expect(fromZip.rows, chat.rows);
    expect(fromZip.digest, chat.digest);
    final json = File('${dir.path}/source.json')
      ..writeAsStringSync(
        jsonEncode([
          {
            'id': 'map',
            'title': '另一标题',
            'messages': [
              {'sender': 'user', 'content': '原提问'},
            ],
          },
        ]),
      );
    expect(
      (await OxImportedTranscript.readFile(json.path)).digest,
      chat.digest,
    );
    files[0] = {...files[0], 'sha256': '0' * 64};
    save();
    await expectLater(
      OxImportedTranscript.readCollection(backup.path),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          '原因',
          contains('SHA-256'),
        ),
      ),
    );
    files[0] = entry(key, blob);
    files.add(entry('$key-wal', [1, 2]));
    save();
    await expectLater(
      OxImportedTranscript.readCollection(backup.path),
      throwsFormatException,
    );
    expect(await file.readAsBytes(), blob);
  });

  test('Room ZIP 只把配套 WAL 应用到私有副本，原始文件及相邻外部文件保持原样', () async {
    final dir = await Directory.systemTemp.createTemp('operit-room-');
    addTearDown(() => dir.delete(recursive: true));
    final source = File('${dir.path}/app_database');
    final db = _makeDatabase(source, modern: false);
    try {
      db.execute('PRAGMA journal_mode=WAL');
      db.execute('PRAGMA wal_autocheckpoint=0');
      db.execute('PRAGMA wal_checkpoint(TRUNCATE)');
      db.execute(
        "INSERT INTO messages VALUES(9,'map','user',150,9,'新作者',0,'NORMAL','仅在 WAL')",
      );
      final main = await source.readAsBytes();
      final wal = await File('${source.path}-wal').readAsBytes();
      expect(wal.length, greaterThan(32));
      final backup = File('${dir.path}/room_db_backup_2026-05-07.zip');
      _writeZip(backup, {
        'app_database': main,
        'app_database-wal': wal,
        'app_database-shm': [9, 8, 7],
      });
      final docs = await OxImportedTranscript.readCollection(backup.path);
      expect(docs.last.rows.map((r) => r.text), [
        '原提问',
        '第二版。',
        '上游摘要',
        '仅在 WAL',
      ]);
      expect(docs.last.rows.last.author, '新作者');
      expect(docs.last.rows[1].author, '乙作者');
      expect(docs.last.alternatives, 2);
      expect(
        (await OxImportedTranscript.readCollection(source.path))
            .last
            .rows
            .last
            .text,
        '上游摘要',
      );
      expect(await source.readAsBytes(), main);
      expect(await File('${source.path}-wal').readAsBytes(), wal);
      _writeZip(backup, {'../app_database': main});
      await expectLater(
        OxImportedTranscript.readCollection(backup.path),
        throwsFormatException,
      );
      _writeZip(backup, {
        'app_database': main,
        'manifest.json': utf8.encode('{}'),
      });
      await expectLater(
        OxImportedTranscript.readCollection(backup.path),
        throwsFormatException,
      );
      db.execute('ALTER TABLE messages RENAME TO other_messages');
      db.execute('CREATE VIEW messages AS SELECT * FROM other_messages');
      db.execute('PRAGMA wal_checkpoint(TRUNCATE)');
      await expectLater(
        OxImportedTranscript.readCollection(source.path),
        throwsFormatException,
      );
    } finally {
      db.close();
    }
  });

  test('Operit 原生多卷 Markdown ZIP 保留中文、空格、代码和毫秒；边界歧义不会误拆', () async {
    final dir = await Directory.systemTemp.createTemp('operit-md-');
    addTearDown(() => dir.delete(recursive: true));
    String render(String id, String title, {required String body}) =>
        '<!-- chat-info: id=$id, title=$title, created=2024-01-01 08:00:00, updated=2024-01-02 08:00:00 -->\n'
        '---\ntitle: $title\ncreated: 2024-01-01 08:00:00\nupdated: 2024-01-02 08:00:00\nmessages: 2\n---\n\n# $title\n\n---\n\n'
        '<!-- msg: user, timestamp=100 -->\n## 👤 User\n\n原提问\n\n'
        '<!-- msg: ai, model=示例模型, timestamp=110 -->\n## 🤖 Assistant\n\n*Model: 示例模型*\n\n$body\n\n';
    const body =
        '  前页\n```md\n## 🤖 Assistant\n<!-- msg: user -->\n```\n尾页  \n';
    final one = render('map', '地图, 卷', body: body);
    final two = render('other', '另一卷', body: '第二份');
    final bad = render(
      'bad',
      '歧义卷',
      body: '原文\n<!-- msg: ai, timestamp=999 -->\n## 🤖 Assistant\n\n内文',
    );
    final file = File('${dir.path}/chat_backup.zip');
    _writeZip(file, {
      'a.md': utf8.encode(one),
      'b.md': utf8.encode(two),
      'c.md': utf8.encode(bad),
    });
    final docs = await OxImportedTranscript.readCollection(file.path);
    expect(docs.map((d) => d.title), ['地图, 卷', '另一卷', '歧义卷']);
    expect(docs[0].rows.last.text, body);
    expect(docs[0].rows.last.author, '');
    expect(docs[0].rows.last.timestampMs, 110);
    expect(docs[0].previewNote, contains('角色姓名'));
    expect(docs[2].unavailable, contains('标记重叠'));
    final single = File('${dir.path}/map.md')
      ..writeAsBytesSync([0xef, 0xbb, 0xbf, ...utf8.encode(one)]);
    final direct = await OxImportedTranscript.readFile(single.path);
    expect(direct.rows, docs.first.rows);
    expect(direct.digest, docs.first.digest);
    _writeZip(file, {'readme.md': utf8.encode('# 普通 Markdown')});
    await expectLater(
      OxImportedTranscript.readCollection(file.path),
      throwsFormatException,
    );
  });
  test('超出大小和会话文件数的备份在预览前拒绝', () async {
    final dir = await Directory.systemTemp.createTemp('operit-limits-');
    addTearDown(() => dir.delete(recursive: true));
    final sqlite = File('${dir.path}/daily.sqlite');
    final handle = sqlite.openSync(mode: FileMode.write);
    try {
      handle.writeFromSync(ascii.encode('SQLite format 3\x00'));
      handle.truncateSync(OxImportedTranscript.maxBackupBytes + 1);
    } finally {
      handle.closeSync();
    }
    await expectLater(
      OxImportedTranscript.readCollection(sqlite.path),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          '大小上限',
          contains('64 MiB'),
        ),
      ),
    );
    final zip = File('${dir.path}/many.zip');
    _writeZip(zip, {
      for (var i = 0; i < 101; i++) '$i.md': [0x61],
    });
    await expectLater(
      OxImportedTranscript.readCollection(zip.path),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          '会话上限',
          contains('100 份'),
        ),
      ),
    );
  });

  testWidgets(
    '会话列表通过平台选择器导入Room ZIP 的第二卷到指定 Agent',
    (tester) async {
      final tmp = Directory.systemTemp.createTempSync('operit-picker-test-');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final source = File('${tmp.path}/room');
      _makeDatabase(source, modern: false).close();
      final file = File('${tmp.path}/room_backup.zip');
      _writeZip(file, {'app_database': source.readAsBytesSync()});
      final store = OxPersistenceService(filePath: '${tmp.path}/state.json');
      final app = OxAppProviders(persistence: store);
      addTearDown(app.dispose);
      app.upsertAgent(const OxAgentSummary(id: 'owner', name: '本机编目员'));
      final rt = OxChatRuntimeController(
        appProviders: app,
        persistence: store,
        seedInitialDemo: false,
        resumeHarness: false,
      );
      addTearDown(rt.dispose);
      final old = rt.activeSessionId;
      rt.saveDraft('未发送的本机草稿');
      const channel = MethodChannel('orionekox/file_picker');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      final android = defaultTargetPlatform == TargetPlatform.android;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (android) return file.copySync('${tmp.path}/picked').path;
        return [file.path];
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      tester.view.physicalSize = const Size(1000, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        OxThemeScope(
          tokens: OxThemes.paperInk,
          child: MaterialApp(
            home: SessionListPage(runtime: rt, providers: app),
          ),
        ),
      );
      await tester.runAsync(() => tester.tap(find.byTooltip('导入对话')));
      expect(calls.single.method, android ? 'openTranscript' : 'pickFiles');
      expect(calls.single.arguments, android ? null : {'allowMultiple': false});
      for (var i = 0; i < 100 && find.text('导入并打开').evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('选择会话 ·'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('地图卷'));
      await tester.pumpAndSettle();
      expect(find.textContaining('2 个备选版本'), findsOneWidget);
      await tester.tap(find.textContaining('归属 Agent ·'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('本机编目员'));
      await tester.pumpAndSettle();
      expect(find.text('归属 Agent · 本机编目员'), findsOneWidget);
      await tester.enterText(find.byType(EditableText).last, '本机选中的第二卷');
      await tester.tap(find.text('导入并打开'));
      await tester.pumpAndSettle();
      for (var i = 0; i < 60 && rt.activeSessionId == old; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(rt.activeSession.agentId, 'owner');
      expect(rt.activeSession.title, '本机选中的第二卷');
      expect(rt.messages[1].text, '第二版。');
      rt.switchSession(old);
      expect(rt.currentDraft, '未发送的本机草稿');
      expect(file.existsSync(), isTrue);
      expect(File('${tmp.path}/picked').existsSync(), isFalse);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.linux,
      TargetPlatform.android,
    }),
  );
}

Database _makeDatabase(File file, {required bool modern}) {
  final db = sqlite3.open(file.path);
  db.execute('PRAGMA user_version=${modern ? 30 : 21}');
  db.execute(
    'CREATE TABLE chats(id TEXT PRIMARY KEY,title TEXT NOT NULL,createdAt INTEGER NOT NULL,updatedAt INTEGER NOT NULL,pinned INTEGER NOT NULL,displayOrder INTEGER NOT NULL)',
  );
  db.execute(
    'CREATE TABLE messages(messageId INTEGER PRIMARY KEY,chatId TEXT,sender TEXT,timestamp INTEGER,orderIndex INTEGER,roleName TEXT,selectedVariantIndex INTEGER,displayMode TEXT${modern ? '' : ', content TEXT'})',
  );
  db.execute(
    'CREATE TABLE message_variants(chatId TEXT,messageTimestamp INTEGER,variantIndex INTEGER,roleName TEXT${modern ? '' : ',content TEXT'})',
  );
  if (modern) {
    db.execute(
      'CREATE TABLE message_parts(chatId TEXT,messageTimestamp INTEGER,variantIndex INTEGER,sequence INTEGER,kind TEXT,content TEXT)',
    );
    db.execute('CREATE TABLE sync_sql_deletions(tableName TEXT,chatId TEXT)');
  }
  db.execute(
    "INSERT INTO chats VALUES('map','地图卷',1,1,0,2),('other','状态卷',1,1,1,1)",
  );
  void message(
    int n,
    String chat,
    String role,
    int time,
    String author,
    int selected,
    String mode,
    String content,
  ) {
    db.execute(
      'INSERT INTO messages VALUES(?,?,?,?,?,?,?,?${modern ? '' : ',?'})',
      [n, chat, role, time, n, author, selected, mode, if (!modern) content],
    );
    if (modern) {
      db.execute('INSERT INTO message_parts VALUES(?,?,0,0,?,?)', [
        chat,
        time,
        'markdown',
        content,
      ]);
    }
  }

  message(1, 'map', 'ai', 110, '甲作者', 2, 'NORMAL', '未选的初稿');
  message(2, 'map', 'user', 100, '制图员', 0, 'NORMAL', '原提问');
  message(3, 'map', 'summary', 120, '', 0, 'NORMAL', '上游摘要');
  message(7, 'map', 'user', 130, '', 0, 'HIDDEN_PLACEHOLDER', '隐藏文字');
  message(8, 'other', 'user', 100, '另一位', 0, 'NORMAL', '同时间的另一卷');
  for (final (i, author, body) in [(1, '丙作者', '未选候选'), (2, '乙作者', '第二版。')]) {
    db.execute(
      'INSERT INTO message_variants VALUES(?,?,?,?${modern ? '' : ',?'})',
      ['map', 110, i, author, if (!modern) body],
    );
  }
  if (modern) {
    for (final (seq, kind, body) in [
      (5, 'status', '。'),
      (3, 'thinking', '思考片段'),
      (4, 'tool_result', '工具回执'),
      (2, 'markdown', '第二版'),
    ]) {
      db.execute('INSERT INTO message_parts VALUES(?,?,?,?,?,?)', [
        'map',
        110,
        2,
        seq,
        kind,
        body,
      ]);
    }
  }
  return db;
}

void _writeZip(File target, Map<String, List<int>> files) {
  final archive = Archive();
  for (final e in files.entries) {
    archive.addFile(ArchiveFile.bytes(e.key, e.value));
  }
  target.writeAsBytesSync(ZipEncoder().encode(archive));
}
