import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/services/tools/ox_tool_executor.dart';

void main() {
  late OxAppProviders app;
  setUp(() {
    app = OxAppProviders();
    for (final id in ['garden', 'rail']) {
      app.upsertAgent(OxAgentSummary(id: id, name: id));
    }
    app.ensureBuiltinTools();
    addTearDown(app.dispose);
  });

  Future<OxToolExecutionResult> read(
    Map<String, dynamic> args, {
    String owner = 'garden',
  }) => app.toolExecutor.execute(
    callId: 'read',
    toolName: 'memory_search',
    arguments: args,
    context: (agentId: owner, sessionId: 'journal'),
  );

  final body = "${'叶' * 239}🌱${'茶' * 3854}🍵\r\n${'苔' * 4100} 完";
  const target = {'record_id': 'note', 'layer': 'L2'};
  void note(
    String id,
    String content,
    String time, {
    String owner = 'garden',
    OxMemoryLayer layer = OxMemoryLayer.l2,
  }) {
    app.memoryStore.upsert(
      OxMemoryRecord(
        id: id,
        agentId: owner,
        layer: layer,
        content: content,
        updatedAt: time,
      ),
    );
  }

  test('最近记录按更新时间返回有界预览，同 ID 分层续读可以复原整篇', () async {
    note('note', body, '2026-04-01T10:00:00+08:00');
    note('older', '旧记录', '2026-04-01T01:00:00Z');
    note('note', '同一标识的短期事实', '', layer: OxMemoryLayer.l1);
    note('note', '另一座花园', '', owner: 'rail');
    final recentReply = await read({'limit': 1});
    expect(recentReply.memorySources!.agent, 'garden');
    expect(recentReply.memorySources!.records, [(id: 'note', layer: 'L2')]);
    final recent = jsonDecode(recentReply.output);
    expect(recent.single['id'], 'note');
    expect(recent.single['truncated'], true);
    expect(recent.single['content'], '叶' * 239);
    final pageReply = await read(target);
    expect(
      pageReply.memorySources!.records,
      recentReply.memorySources!.records,
    );
    var page = jsonDecode(pageReply.output);
    expect(page['content'], body.substring(0, 4095));
    final joined = StringBuffer(page['content']);
    var count = 1;
    while (page['next_cursor'] != null) {
      page = jsonDecode(
        (await read({...target, 'cursor': page['next_cursor']})).output,
      );
      joined.write(page['content']);
      expect(++count, lessThanOrEqualTo(3));
    }
    expect(count, 3);
    expect(joined.toString(), body);
    expect(
      jsonDecode((await read({...target, 'layer': 'L1'})).output)['content'],
      '同一标识的短期事实',
    );
    expect(
      jsonDecode((await read(target, owner: 'rail')).output)['content'],
      '另一座花园',
    );
  });

  test('续读核对原始版本、层级与所属 Agent，每次重新检查读取授权', () async {
    note('note', body, '');
    note('note', body, '', owner: 'rail');
    note('note', body, '', layer: OxMemoryLayer.l1);
    final cursor =
        jsonDecode((await read(target)).output)['next_cursor'] as String;
    final args = {...target, 'cursor': cursor};
    expect((await read(args, owner: 'rail')).ok, isFalse);
    expect((await read({...args, 'layer': 'L1'})).ok, isFalse);
    expect((await read({'cursor': cursor})).ok, isFalse);
    expect((await read({'record_id': 'note'})).ok, isFalse);
    app.toolRegistry.setPolicy('memory_search', OxToolPolicy.ask);
    expect((await read(args)).needsConfirmation, isTrue);
    app.toolRegistry.setPolicy('memory_search', OxToolPolicy.deny);
    expect((await read(args)).denied, isTrue);
    app.toolRegistry.setPolicy('memory_search', OxToolPolicy.auto);
    final opened = app.memoryStore
        .recordsForLink('garden', id: 'note', layer: 'L2')
        .single;
    final relabeled = app.memoryStore
        .saveNote(
          opened.copyWith(sourceSession: 'paper catalogue'),
          replacing: opened,
        )
        .saved;
    expect(relabeled.version, opened.version);
    expect(relabeled.content, body);
    expect((await read(args)).error, contains('当前记忆版本'));
    final newCursor = jsonDecode((await read(target)).output)['next_cursor'];
    expect((await read({...target, 'cursor': newCursor})).ok, isTrue);
    note('note', '修订后的文章', '');
    expect(
      (await read({...target, 'cursor': newCursor})).error,
      contains('当前记忆版本'),
    );
    expect(jsonDecode((await read(target)).output)['content'], '修订后的文章');
    expect((await read({...target, 'record_id': 'missing'})).ok, isFalse);
  });

  test('旧版来源已删除的条目保留手动搜索，自动检索返回当前条目', () async {
    app.memoryStore.upsert(
      OxMemoryRecord(
        id: 'archive',
        agentId: 'garden',
        layer: OxMemoryLayer.l2,
        content: 'orchard archive',
        updatedAt: '2026-04-02T12:00:00Z',
        javaSource: OxJavaMemorySource('legacy', 'memory.md', {
          'id': 'archive',
          'source_deleted': true,
        }),
      ),
    );
    note('current', 'orchard current', '2026-04-01T12:00:00Z');

    final manual = app.memoryStore.search('garden', 'orchard');
    expect(
      manual.map((hit) => hit.id),
      unorderedEquals(['archive', 'current']),
    );
    expect(
      manual.singleWhere((hit) => hit.id == 'archive').recallPaused,
      isFalse,
    );
    expect(
      app.memoryStore
          .search('garden', 'orchard', limit: 1, includePaused: false)
          .single
          .id,
      'current',
    );
    final query = await read({'query': 'orchard', 'limit': 1});
    expect(query.memorySources!.records.single.id, 'current');
    final recent = await read({'limit': 1});
    expect(recent.memorySources!.records.single.id, 'current');
    final page = await read({'record_id': 'archive', 'layer': 'L2'});
    expect(page.ok, isFalse);
  });

  test('升级旧记忆工具的参数后保留原来的停用状态与询问策略', () {
    final saved = app.toolRegistry.byName('memory_search')!;
    app.toolRegistry.upsert(
      saved.copyWith(
        enabled: false,
        policy: OxToolPolicy.ask,
        inputSchema: {
          'type': 'object',
          'properties': {
            'query': {'type': 'string'},
          },
        },
      ),
    );
    app.ensureBuiltinTools();
    final updated = app.toolRegistry.byName('memory_search')!;
    expect(updated.enabled, isFalse);
    expect(updated.policy, OxToolPolicy.ask);
    expect(
      updated.toParametersSchema()['properties'].keys,
      containsAll(['query', 'record_id', 'layer', 'cursor']),
    );
  });
}
