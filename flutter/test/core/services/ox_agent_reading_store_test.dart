import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/agents/ox_agent_presence.dart';
import 'package:orionekox/core/services/agents/ox_agent_reading_store.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_documents.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';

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

  void source(String body, {String name = path}) =>
      workspace.upsert(OxWorkspaceFile(path: name, content: body));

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
