import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/agents/ox_agent_presence.dart';
import 'package:orionekox/core/services/agents/ox_agent_reading_store.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_documents.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:sqlite3/sqlite3.dart' show Database, sqlite3;

Future<String> _databasePath(String statePath) async {
  final parent = File(statePath).parent;
  final staging = await parent.createTemp('edition-');
  final directory = await staging.rename('$statePath.agent-reading');
  return '${directory.path}/reading.sqlite3';
}

Database _createVersionOne(String path) {
  final db = sqlite3.open(path);
  db.execute('''
    CREATE TABLE reading_items(
      agent_id TEXT NOT NULL,
      id TEXT NOT NULL,
      path TEXT NOT NULL,
      title TEXT NOT NULL,
      digest TEXT NOT NULL,
      source_length INTEGER NOT NULL CHECK(source_length>0),
      added_at_ms INTEGER NOT NULL,
      started_at_ms INTEGER,
      finished_at_ms INTEGER,
      page_start INTEGER NOT NULL DEFAULT 0 CHECK(page_start>=0),
      page_end INTEGER NOT NULL DEFAULT 0 CHECK(page_end<=source_length),
      page_token TEXT,
      previous_token TEXT,
      reflection TEXT NOT NULL DEFAULT '',
      CHECK((started_at_ms IS NULL AND page_token IS NULL AND page_start=0 AND page_end=0)
        OR (started_at_ms IS NOT NULL AND page_token IS NOT NULL AND page_start<page_end)),
      CHECK((finished_at_ms IS NULL AND reflection='')
        OR (finished_at_ms IS NOT NULL AND page_end=source_length AND reflection!='')),
      PRIMARY KEY(agent_id, id),
      UNIQUE(agent_id, path, digest)
    ) STRICT;
    CREATE INDEX reading_added ON reading_items(agent_id, added_at_ms);
    CREATE INDEX reading_started ON reading_items(agent_id, started_at_ms);
    CREATE INDEX reading_finished ON reading_items(agent_id, finished_at_ms);
    ''');
  db.userVersion = 1;
  return db;
}

String _textDigest(String body) => '0:${sha256.convert(utf8.encode(body))}';

void main() {
  const reader = 'agent-a';
  const other = 'agent-b';
  const path = 'notes.md';
  const invalidToken = 'AAAAAAAAAAAAAAAAAAAAAAAA';
  final readingError = throwsA(isA<OxAgentReadingException>());
  late OxWorkspaceStore workspace;
  late DateTime time;

  setUp(() {
    workspace = OxWorkspaceStore();
    addTearDown(workspace.dispose);
    time = DateTime.utc(2026, 2, 1, 23, 59);
  });

  OxAgentReadingStore store([String? statePath]) {
    final result = OxAgentReadingStore(statePath, workspace, now: () => time);
    addTearDown(result.dispose);
    return result;
  }

  void source(String body, {String name = path, String ownerId = ''}) =>
      workspace.upsert(
        OxWorkspaceFile(path: name, ownerId: ownerId, content: body),
      );

  test('阅读状态只服从自己的操作，原件修订时立即结束', () async {
    source('最早打开的资料。');
    source('当前阅读资料。', name: 'current.md');
    final reading = store();
    final presence = OxAgentPresence(reading, workspace);
    addTearDown(presence.dispose);
    final a = await reading.enqueue(reader, path);
    final b = await reading.enqueue(reader, 'current.md');
    final c = await reading.enqueue(other, path);
    final pa = (await reading.readPage(reader, itemId: a.id))!;
    final pb = (await reading.readPage(reader, itemId: b.id))!;
    final pc = (await reading.readPage(other, itemId: c.id))!;
    final (first, second, otherTurn) = (Object(), Object(), Object());
    expect(presence.readingFor(reader), isNull);
    presence.beginReading(first, pa.item);
    presence.beginReading(second, pb.item);
    presence.beginReading(otherTurn, pc.item);
    presence.end(first);
    expect(presence.readingFor(reader)?.id, b.id);
    expect(presence.readingFor(other)?.id, c.id);
    source('原件改成新版本。', name: 'current.md');
    expect(presence.readingFor(reader), isNull);
    presence.beginReading(second, pb.item);
    expect(presence.readingFor(reader), isNull);
    await reading.remove(other, c.id);
    expect(presence.readingFor(other), isNull);
  });

  test('仅接受工作区就绪的 UTF-8 非空文本，并沿用字节上限', () async {
    const markdown = OxWorkspaceFile(path: path, content: '# 松树\n');
    const html = OxWorkspaceFile(
      path: 'map.html',
      kind: OxWorkspaceFileKind.html,
      content: '<p>地图</p>',
      utf8Bom: true,
    );
    const code = OxWorkspaceFile(path: 'index.dart', content: 'void main() {}');
    expect(
      [markdown, html, code].map(OxAgentReadingStore.supports),
      everyElement(isTrue),
    );
    final unsupported = [
      markdown.copyWith(content: ' \n\t '),
      markdown.copyWith(content: '\u0000binary'),
      markdown.copyWith(content: '\ud800'),
      markdown.copyWith(path: 'fake.PDF'),
      markdown.copyWith(kind: OxWorkspaceFileKind.image),
      markdown.copyWith(content: '%PDF-1.4'),
      markdown.copyWith(status: OxWorkspaceStatus.noPermission),
      const OxWorkspaceFile(
        path: 'legacy.txt',
        ownerId: reader,
        original: OxWorkspaceOriginal(
          sourceAgentId: 'legacy-reader',
          relativePath: 'legacy.txt',
          byteCount: 2048,
        ),
      ),
      markdown.copyWith(
        content: '灯' * (OxWorkspaceDocuments.maxBytes ~/ 3 + 1),
      ),
    ];
    for (final file in unsupported) {
      expect(OxAgentReadingStore.supports(file), isFalse);
    }
    final reading = store();
    await expectLater(reading.enqueue(reader, path), readingError);
    workspace.upsert(html);
    final item = await reading.enqueue(reader, html.path);
    expect((await reading.readPage(reader))!.text, html.content);
    expect(item.title, html.path);
    expect(await reading.items(reader, limit: 0), isEmpty);
    await expectLater(reading.items(reader, limit: -1), readingError);
    await expectLater(reading.items(reader, limit: 201), readingError);
    await expectLater(reading.items(reader, offset: -1), readingError);
    await expectLater(reading.enqueue('a' * 257, html.path), readingError);
  });

  test('按 Agent 和文件版本去重，移除后重新加入会获得新标识', () async {
    source('第一版');
    final reading = store();
    final duplicates = await Future.wait([
      reading.enqueue(reader, path),
      reading.enqueue(reader, path),
    ]);
    final first = duplicates.first;
    final otherItem = await reading.enqueue(other, path);
    expect(duplicates.last.id, first.id);
    expect(otherItem.id, isNot(first.id));
    expect(await reading.find(other, first.id), isNull);
    expect(await reading.readPage(other, itemId: first.id), isNull);
    expect(await reading.remove(other, first.id), isFalse);

    final firstPage = (await reading.readPage(reader, itemId: first.id))!;
    expect(reading.stillReadable(firstPage), isTrue);
    workspace.setStatus(path, OxWorkspaceStatus.missingOriginal);
    expect(reading.sourceAvailable(first), isFalse);
    expect(reading.stillReadable(firstPage), isFalse);
    await expectLater(reading.readPage(reader, itemId: first.id), readingError);
    workspace.setStatus(path, OxWorkspaceStatus.ready);
    expect(reading.sourceAvailable(first), isTrue);

    final original = workspace.byPath(path)!;
    workspace.upsert(original.copyWith(utf8Bom: true));
    expect(reading.sourceAvailable(first), isFalse);
    final second = await reading.enqueue(reader, path);
    expect(second.id, isNot(first.id));
    expect(
      (await reading.items(reader, limit: 1, offset: 1)).single.id,
      second.id,
    );
    expect((await reading.readPage(reader))?.item.id, second.id);

    source('\ufeff第一版');
    expect(reading.sourceAvailable(second), isFalse);
    final literalBom = await reading.enqueue(reader, path);
    expect(literalBom.id, isNot(second.id));
    expect((await reading.readPage(reader))?.text, '\ufeff第一版');

    workspace.updateContent(path, '第三版');
    expect(reading.sourceAvailable(second), isFalse);
    expect(await reading.readPage(reader), isNull);
    workspace.remove(path);
    expect(reading.sourceAvailable(second), isFalse);
    await expectLater(
      reading.finish(reader, first.id, firstPage.token, '读后感'),
      readingError,
    );

    workspace.upsert(original);
    expect(await reading.remove(reader, first.id), isTrue);
    final replacement = await reading.enqueue(reader, path);
    expect(replacement.id, isNot(first.id));
    expect(await reading.find(reader, first.id), isNull);
    expect(reading.stillReadable(firstPage), isFalse);
    await expectLater(
      reading.readPage(reader, previousPage: firstPage.token),
      readingError,
    );
    expect(await reading.find(other, otherItem.id), isNotNull);
  });

  test('共享与专属同路径资料独立阅读，同名原件不跨归属补位', () async {
    const body = '文件目录。';
    source(body);
    source(body, ownerId: reader);
    source(body, ownerId: other);
    final reading = store();
    final shared = await reading.enqueue(reader, path);
    final owned = await reading.enqueue(reader, path, ownerId: reader);
    final another = await reading.enqueue(other, path, ownerId: other);
    expect(shared.workspaceOwnerId, isEmpty);
    expect(owned.workspaceOwnerId, reader);
    expect(another.workspaceOwnerId, other);
    expect(owned.id, isNot(shared.id));
    expect((await reading.enqueue(reader, path, ownerId: reader)).id, owned.id);
    expect((await reading.items(reader)).map((item) => item.id), [
      shared.id,
      owned.id,
    ]);
    await expectLater(
      reading.enqueue(reader, path, ownerId: other),
      readingError,
    );
    expect(await reading.readPage(other, itemId: owned.id), isNull);

    final sharedPage = (await reading.readPage(reader, itemId: shared.id))!;
    final ownedPage = (await reading.readPage(reader, itemId: owned.id))!;
    final anotherPage = (await reading.readPage(other, itemId: another.id))!;
    expect(reading.isReading(ownedPage.item), isTrue);
    expect(reading.stillReadable(ownedPage), isTrue);
    await expectLater(
      reading.readPage(other, previousPage: ownedPage.token),
      readingError,
    );
    workspace.remove(path, ownerId: reader);
    expect(reading.sourceAvailable(owned), isFalse);
    expect(reading.isReading(ownedPage.item), isFalse);
    expect(reading.stillReadable(ownedPage), isFalse);
    expect(reading.isReading(sharedPage.item), isTrue);
    expect(reading.stillReadable(anotherPage), isTrue);
    await expectLater(reading.readPage(reader, itemId: owned.id), readingError);
    await expectLater(
      reading.finish(reader, owned.id, ownedPage.token, '整理目录。'),
      readingError,
    );

    source(body, ownerId: reader);
    expect(
      (await reading.readPage(reader, itemId: owned.id))!.token,
      ownedPage.token,
    );
    workspace.remove(path);
    expect(reading.sourceAvailable(shared), isFalse);
    expect(reading.isReading(sharedPage.item), isFalse);
    expect(reading.stillReadable(sharedPage), isFalse);
    expect(reading.sourceAvailable(owned), isTrue);
    expect(reading.isReading(ownedPage.item), isTrue);
    expect(reading.stillReadable(ownedPage), isTrue);
  });

  test('v1 阅读库保留全部共享条目与续页凭据，升级后可加入同名专属资料', () async {
    final directory = await Directory.systemTemp.createTemp(
      'ox-agent-reading-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final statePath = '${directory.path}/state.json';
    final dbPath = await _databasePath(statePath);
    const activeId = 'RRRRRRRRRRRRRRRRRRRRRRRR';
    const finishedId = 'SSSSSSSSSSSSSSSSSSSSSSSS';
    const previous = 'ABCDEFGHIJKLMNOPQRSTUVWX';
    const pending = 'YZ0123456789abcdefghijkl';
    const finalToken = 'TTTTTTTTTTTTTTTTTTTTTTTT';
    const donePath = 'guide.md';
    const doneBody = '导览手册。';
    final body = '${'a' * 8192}结束。';
    source(body);
    source(body, ownerId: reader);
    source(doneBody, name: donePath);

    final old = _createVersionOne(dbPath);
    const insert = '''
      INSERT INTO reading_items(
        rowid, agent_id, id, path, title, digest, source_length, added_at_ms,
        started_at_ms, finished_at_ms, page_start, page_end, page_token, previous_token, reflection
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ''';
    late List<Map<String, Object?>> before;
    try {
      old.execute(insert, [
        51,
        reader,
        finishedId,
        donePath,
        donePath,
        _textDigest(doneBody),
        doneBody.length,
        10,
        22,
        29,
        0,
        doneBody.length,
        finalToken,
        null,
        '已核对导览。',
      ]);
      old.execute(insert, [
        23,
        reader,
        activeId,
        path,
        path,
        _textDigest(body),
        body.length,
        10,
        20,
        null,
        4096,
        8192,
        pending,
        previous,
        '',
      ]);
      before = [
        for (final row in old.select(
          'SELECT rowid,* FROM reading_items ORDER BY rowid',
        ))
          Map<String, Object?>.of(row),
      ];
    } finally {
      old.close();
    }

    final reading = store(statePath);
    final parallel = store(statePath);
    final listings = await Future.wait([
      reading.items(reader),
      parallel.items(reader),
    ]);
    for (final items in listings) {
      expect(items.map((item) => item.id), [activeId, finishedId]);
      expect(items.map((item) => item.workspaceOwnerId), everyElement(isEmpty));
      expect(items.first.addedAtMs, 10);
      expect(items.first.startedAtMs, 20);
      expect(items.first.progress, 4096 * 100 ~/ body.length);
      expect(items.last.finishedAtMs, 29);
      expect(items.last.reflection, '已核对导览。');
    }
    final upgraded = sqlite3.open(dbPath);
    try {
      expect(upgraded.userVersion, 2);
      expect([
        for (final row in upgraded.select(
          'SELECT rowid,* FROM reading_items ORDER BY rowid',
        ))
          Map<String, Object?>.of(row)..remove('workspace_owner_id'),
      ], before);
    } finally {
      upgraded.close();
    }

    final replay = (await reading.readPage(reader, previousPage: previous))!;
    expect(replay.item.id, activeId);
    expect(replay.token, pending);
    expect(replay.text, 'a' * 4096);
    final last = (await parallel.readPage(reader, previousPage: pending))!;
    expect(last.text, '结束。');
    expect(last.last, isTrue);
    expect(
      (await reading.finish(
        reader,
        finishedId,
        finalToken,
        '再次提交。',
      )).reflection,
      '已核对导览。',
    );
    expect((await reading.enqueue(reader, path)).id, activeId);
    final owned = await reading.enqueue(reader, path, ownerId: reader);
    expect(owned.id, isNot(activeId));
    expect((await parallel.find(reader, owned.id))!.workspaceOwnerId, reader);
  });

  test('v1 迁移中断时保留原表，冲突解除后可再次升级', () async {
    final directory = await Directory.systemTemp.createTemp(
      'ox-agent-reading-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final statePath = '${directory.path}/state.json';
    final dbPath = await _databasePath(statePath);
    const item = 'RRRRRRRRRRRRRRRRRRRRRRRR';
    const body = '文件目录。';
    source(body);
    final old = _createVersionOne(dbPath);
    try {
      old.execute('''
        DROP INDEX reading_finished;
        CREATE TABLE other_records(value TEXT NOT NULL) STRICT;
        CREATE INDEX reading_finished ON other_records(value);
        ''');
      old.execute(
        '''
        INSERT INTO reading_items(agent_id,id,path,title,digest,source_length,added_at_ms)
        VALUES (?,?,?,?,?,?,?)
        ''',
        [reader, item, path, path, _textDigest(body), body.length, 1],
      );
    } finally {
      old.close();
    }
    final reading = store(statePath);
    await expectLater(reading.items(reader), readingError);
    final interrupted = sqlite3.open(dbPath);
    try {
      expect(interrupted.userVersion, 1);
      expect(
        interrupted.select('SELECT * FROM reading_items').single['id'],
        item,
      );
      expect(
        interrupted
            .select('PRAGMA table_info(reading_items)')
            .map((row) => row['name']),
        isNot(contains('workspace_owner_id')),
      );
      expect(
        interrupted.select(
          "SELECT name FROM sqlite_schema WHERE name='reading_items_v1'",
        ),
        isEmpty,
      );
      interrupted.execute('DROP TABLE other_records');
    } finally {
      interrupted.close();
    }
    final recovered = (await reading.items(reader)).single;
    expect(recovered.id, item);
    expect(recovered.workspaceOwnerId, isEmpty);
  });

  test('遇到更高版本的阅读库时保留其内容和版本', () async {
    final directory = await Directory.systemTemp.createTemp(
      'ox-agent-reading-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final statePath = '${directory.path}/state.json';
    final file = File(await _databasePath(statePath));
    final future = sqlite3.open(file.path);
    try {
      future.execute(
        "CREATE TABLE other_records(value TEXT NOT NULL); INSERT INTO other_records VALUES ('目录');",
      );
      future.userVersion = 3;
    } finally {
      future.close();
    }
    final before = await file.readAsBytes();
    final reading = store(statePath);
    await expectLater(reading.items(reader), readingError);
    expect(await file.readAsBytes(), before);
  });

  test('分页保留非 BMP 字符，重复和并行确认只推进一次', () async {
    final root = await Directory.systemTemp.createTemp('ox-agent-reading-');
    addTearDown(() => root.delete(recursive: true));
    final statePath = '${root.path}/state.json';
    final body = '${'a' * 4095}🦉${'b' * 4094}界\n';
    source(body);
    final reading = store(statePath);
    final parallel = store(statePath);
    final queued = await Future.wait([
      reading.enqueue(reader, path),
      parallel.enqueue(reader, path),
    ]);
    final item = queued.first;
    expect(queued.last.id, item.id);
    final firstPages = await Future.wait([
      reading.readPage(reader),
      parallel.readPage(reader, itemId: item.id),
    ]);
    final first = firstPages.first!;
    expect(firstPages.last!.token, first.token);
    expect(first.start, 0);
    expect(first.end, 4095);
    expect(first.item.progress, 0);
    expect(first.last, isFalse);
    await expectLater(
      reading.finish(reader, item.id, first.token, '读后感'),
      readingError,
    );
    await expectLater(
      reading.readPage(reader, itemId: item.id, previousPage: invalidToken),
      readingError,
    );
    await expectLater(
      reading.readPage(other, previousPage: first.token),
      readingError,
    );

    final secondPages = await Future.wait([
      reading.readPage(reader, itemId: item.id, previousPage: first.token),
      parallel.readPage(reader, previousPage: first.token),
    ]);
    final second = secondPages.first!;
    expect(secondPages.last!.token, second.token);
    expect(second.token, isNot(first.token));
    expect(second.text, startsWith('🦉'));
    expect(second.start, first.end);
    expect(second.end, 8191);
    expect(second.item.progress, 4095 * 100 ~/ body.length);
    expect(second.last, isFalse);
    expect(reading.stillReadable(first), isTrue);

    final last = (await reading.readPage(reader, previousPage: second.token))!;
    expect(last.last, isTrue);
    expect(last.start, second.end);
    expect(last.end, body.length);
    expect(last.text, '界\n');
    expect(first.text + second.text + last.text, body);
    expect((await reading.readPage(reader))?.token, last.token);
    expect(reading.stillReadable(first), isTrue);
    expect(reading.stillReadable(second), isTrue);
    await expectLater(
      reading.readPage(reader, previousPage: first.token),
      readingError,
    );
    await expectLater(
      reading.readPage(reader, previousPage: last.token),
      readingError,
    );

    await expectLater(
      reading.finish(reader, item.id, last.token, ' '),
      readingError,
    );
    await expectLater(
      reading.finish(reader, item.id, last.token, '字' * 4097),
      readingError,
    );
    time = time.add(const Duration(minutes: 2));
    final finished = await reading.finish(
      reader,
      item.id,
      last.token,
      '\n我留意了段落与结构。\n',
    );
    expect(finished.finishedAtMs, time.millisecondsSinceEpoch);
    expect(finished.progress, 100);
    final replay = await parallel.finish(reader, item.id, last.token, '替代读后感。');
    expect(replay.reflection, '\n我留意了段落与结构。\n');
    expect(replay.finishedAtMs, finished.finishedAtMs);
    expect(reading.stillReadable(last), isTrue);
    expect(await reading.readPage(reader), isNull);
  });

  test('优先续读已开始的材料，再按加入顺序开始阅读', () async {
    source('图书目录');
    source('导览手册', name: 'guide.txt');
    final reading = store();
    final first = await reading.enqueue(reader, path);
    final second = await reading.enqueue(reader, 'guide.txt');
    final last = (await reading.readPage(reader, itemId: second.id))!;
    expect((await reading.readPage(reader))!.token, last.token);
    await reading.finish(reader, second.id, last.token, '按楼层查看索引。');
    expect((await reading.readPage(reader))!.item.id, first.id);
  });

  test('在 SQLite 中跨重启续读，按实际日界查询开始和完成', () async {
    final root = await Directory.systemTemp.createTemp('ox-agent-reading-');
    addTearDown(() => root.delete(recursive: true));
    final statePath = '${root.path}/state.json';
    const marker = '独立于阅读记录的工作区正文。';
    source('$marker${'a' * 4083}');
    final start = time.millisecondsSinceEpoch;
    late OxAgentReadingItem item;
    late OxAgentReadingPage last;
    final initial = OxAgentReadingStore(statePath, workspace, now: () => time);
    try {
      item = await initial.enqueue(reader, path);
      await initial.enqueue(other, path);
      expect(
        await initial.activityForDay(reader, startMs: start, endMs: start + 1),
        isEmpty,
      );
      final first = (await initial.readPage(reader))!;
      last = (await initial.readPage(reader, previousPage: first.token))!;
      expect(last.last, isTrue);
      expect(last.item.progress, greaterThan(0));
    } finally {
      initial.dispose();
    }

    final reopened = store(statePath);
    final resumed = (await reopened.readPage(reader))!;
    expect(resumed.item.id, item.id);
    expect(resumed.start, last.start);
    expect(resumed.token, last.token);
    expect(resumed.item.progress, last.item.progress);
    time = time.add(const Duration(minutes: 2));
    final end = time.millisecondsSinceEpoch;
    await reopened.finish(reader, item.id, resumed.token, '已查阅目录。');
    final started = (await reopened.activityForDay(
      reader,
      startMs: start,
      endMs: end,
    )).single;
    expect(started.atMs, start);
    expect(started.finished, isFalse);
    final completed = (await reopened.activityForDay(
      reader,
      startMs: end,
      endMs: end + 1,
    )).single;
    expect(completed.atMs, end);
    expect(completed.finished, isTrue);
    expect(completed.item.reflection, '已查阅目录。');
    expect(
      await reopened.activityForDay(other, startMs: start, endMs: end + 1),
      isEmpty,
    );

    final file = File('$statePath.agent-reading/reading.sqlite3');
    final stored = utf8.decode(await file.readAsBytes(), allowMalformed: true);
    expect(stored, contains('已查阅目录。'));
    expect(stored, isNot(contains(marker)));
    expect(stored, isNot(contains('a' * 50)));
  });

  test('取消确认和原件撤回会回滚同一事务', () async {
    const cancelled = OxAgentReadingException('会话已取消。');
    void Function() cancelAtCommit() {
      var checks = 0;
      return () {
        if (++checks == 3) throw cancelled;
      };
    }

    source('小径。${'a' * 4096}');
    final original = workspace.byPath(path)!;
    final reading = store();
    var updates = 0;
    reading.addListener(() => updates++);
    await expectLater(
      reading.enqueue(reader, path, checkCurrent: cancelAtCommit()),
      throwsA(same(cancelled)),
    );
    expect(await reading.items(reader), isEmpty);
    final item = await reading.enqueue(reader, path);
    var checks = 0;
    await expectLater(
      reading.readPage(
        reader,
        checkCurrent: () {
          if (++checks == 3) workspace.remove(path);
        },
      ),
      readingError,
    );
    expect(updates, 1);
    expect((await reading.find(reader, item.id))!.startedAtMs, isNull);
    workspace.upsert(original);
    final first = (await reading.readPage(reader))!;
    await expectLater(
      reading.readPage(
        reader,
        previousPage: first.token,
        checkCurrent: cancelAtCommit(),
      ),
      throwsA(same(cancelled)),
    );
    expect((await reading.find(reader, item.id))!.progress, 0);
    expect((await reading.readPage(reader))!.token, first.token);
    final last = (await reading.readPage(reader, previousPage: first.token))!;
    expect(last.last, isTrue);
    await expectLater(
      reading.finish(
        reader,
        item.id,
        last.token,
        '绘出路径。',
        checkCurrent: cancelAtCommit(),
      ),
      throwsA(same(cancelled)),
    );
    final unfinished = (await reading.find(reader, item.id))!;
    expect(unfinished.finishedAtMs, isNull);
    expect(unfinished.reflection, isEmpty);
    expect(updates, 3);
    expect((await reading.readPage(reader))!.token, last.token);
  });
}
