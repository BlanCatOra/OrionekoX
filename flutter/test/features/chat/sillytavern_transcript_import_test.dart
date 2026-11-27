import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/chat_features/ox_chat_transcript_import.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('ox-tavern-'));
  tearDown(() => dir.delete(recursive: true));
  const id = '8c39a4a0-ec35-415a-a174-ad6450fae8b5';
  Map header({String slug = id, Map other = const {}}) => {
    'chat_metadata': {'integrity': slug, ...other},
    'user_name': 'unused',
    'character_name': 'unused',
  };
  Map row(
    String body, {
    bool user = false,
    bool hidden = false,
    String? author,
    Object? date = '2026-07-01T01:02:03.045Z',
    Map extra = const {},
  }) => {
    'mes': body,
    'name': author ?? (user ? '顾客' : '守柜人'),
    'is_user': user,
    'is_system': hidden,
    'send_date': date,
    if (extra.isNotEmpty) 'extra': extra,
  };
  Future<OxImportedTranscript> read(
    List records, {
    String name = 'document',
    bool bom = false,
  }) async {
    final f = File('${dir.path}/$name')
      ..writeAsStringSync(
        '${bom ? '\ufeff\r\n' : ''}${records.map(jsonEncode).join('\r\n')}',
      );
    return OxImportedTranscript.readFile(f.path);
  }

  Matcher fails(String containsText) => throwsA(
    isA<FormatException>().having(
      (ex) => ex.message,
      '原因',
      contains(containsText),
    ),
  );

  test('无扩展名与大首行，保留显示文本、已编辑的当前回复、角色和时间', () async {
    final doc = await read([
      header(other: {'prompt': '私密设定' * 1600}),
      row(
        '核对书号',
        user: true,
        extra: {
          'files': [
            {'url': '文件引用', 'text': '附件正文'},
          ],
          'fileLength': 100,
        },
      ),
      {
        ...row('修订后的正文'),
        'swipe_id': 1,
        'swipes': ['旧备选', '修订前的选中原文'],
      },
      row(
        '原始译文',
        author: '馆员',
        extra: {'display_text': '可见译文', 'reasoning': '思考'},
      ),
      row('隐藏内容', hidden: true, user: true),
      row(
        '工具正文',
        extra: {
          'tool_invocations': [
            {'result': '工具输出'},
          ],
        },
      ),
      row('没有显示的底稿', extra: {'display_text': ''}),
      row(
        '',
        extra: {
          'media': [
            {'url': '图片', 'title': '附件说明'},
          ],
        },
      ),
      row(
        '可见旁白',
        author: '旁白',
        extra: {'type': 'narrator', 'isSmallSys': true},
      ),
    ], bom: true);
    expect(doc.rows.map((r) => r.text), ['核对书号', '修订后的正文', '可见译文', '可见旁白']);
    expect(doc.rows.map((r) => r.author), ['顾客', '守柜人', '馆员', '旁白']);
    expect(doc.rows.first.user, isTrue);
    expect(doc.rows.last.user, isFalse);
    expect(
      doc.rows[2].timestampMs,
      DateTime.utc(2026, 7, 1, 1, 2, 3, 45).millisecondsSinceEpoch,
    );
    expect(doc.title, '核对书号');
    expect(doc.alternatives, 1);
    expect(doc.emptyMessages, 2);
    expect(doc.previewNote, contains('2 条系统、工具或隐藏消息'));
  });

  test('只补全明确选中的缺失正文，未知时间留空', () async {
    final selected = {
      'name': '乙',
      'is_user': false,
      'swipe_id': 1,
      'swipes': ['另一轮文字', '选中正文'],
      'swipe_info': [
        {
          'extra': {'display_text': '另一轮显示'},
        },
        {
          'send_date': '2024-6-5 @14h 56m 50s 682ms',
          'extra': {'display_text': '选中显示'},
        },
      ],
    };
    final doc = await read([
      header(),
      selected,
      row('原稿', date: '2026-02-31T10:00:00Z'),
    ]);
    expect(doc.rows.map((r) => r.text), ['选中显示', '原稿']);
    expect(
      doc.rows.first.timestampMs,
      DateTime.utc(2024, 6, 5, 14, 56, 50, 682).millisecondsSinceEpoch,
    );
    expect(doc.rows.last.timestampMs, 0);
    await expectLater(
      read([
        header(),
        {...selected, 'swipe_id': 8},
      ]),
      fails('第 2 行'),
    );
    final empty = File('${dir.path}/none')
      ..writeAsStringSync(
        [header(), row('隐藏', hidden: true)].map(jsonEncode).join('\n'),
      );
    expect(
      (await OxImportedTranscript.readCollection(empty.path))
          .single
          .unavailable,
      contains('没有可导入'),
    );
  });

  test('旧角色头与无头群聊按内容识别，可区分同名来源及旧分支', () async {
    const older = {
      'user_name': '顾客',
      'character_name': '书店',
      'create_date': '1687100000000',
    };
    final a = row('封面', user: true, date: 'June 19, 2023 2:20pm');
    final b = row('版权页', author: '店员甲', date: 1687100000000);
    final doc = await read([older, a, b]);
    expect(doc.title, '书店');
    expect(
      doc.rows.first.timestampMs,
      DateTime(2023, 6, 19, 14, 20).millisecondsSinceEpoch,
    );
    final group = await read([a, b, row('校稿', author: '店员乙')]);
    expect(group.rows.map((r) => r.author), ['顾客', '店员甲', '店员乙']);
    expect(
      (await read([
        a,
        b,
        row('校稿', author: '店员乙'),
      ], name: 'rename.jsonl')).digest,
      group.digest,
    );
    expect((await read([older, a, row('另一次购书')])).digest, isNot(doc.digest));
    final br = header(other: {'main_chat': '相同父对话'});
    expect((await read([br, b])).digest, isNot((await read([br, a])).digest));
    expect(
      (await read([br, b])).digest,
      isNot((await read([header(), b])).digest),
    );
  });

  test('无法可靠识别的 JSONL、截断、上限与 Codex 大首行兼容', () async {
    await expectLater(
      read([
        {'name': '书店', 'mes': '标签'},
      ], name: 'unknown.jsonl'),
      fails('无法识别'),
    );
    await expectLater(
      read([
        {'chat_metadata': {}},
      ], name: 'unknown.jsonl'),
      fails('无法识别'),
    );
    final f = File('${dir.path}/bad')
      ..writeAsStringSync(
        '${jsonEncode(header())}\n${jsonEncode(row('先前可见'))}\n{',
      );
    await expectLater(OxImportedTranscript.readFile(f.path), fails('第 3 行'));
    final large = File('${dir.path}/large')
      ..writeAsStringSync('${jsonEncode(header())}\n');
    final handle = large.openSync(mode: FileMode.append);
    handle.truncateSync(OxImportedTranscript.maxBackupBytes + 1);
    handle.closeSync();
    await expectLater(
      OxImportedTranscript.readFile(large.path),
      fails('64 MiB'),
    );
    await expectLater(
      read([header(), ...List.filled(10001, row('略', hidden: true))]),
      fails('10000'),
    );
    final codex = await read([
      {
        'payload': {'id': id, 'notes': 'x' * 5000},
        'type': 'session_meta',
      },
      {
        'type': 'event_msg',
        'payload': {'type': 'user_message', 'message': '保持 Codex 正文'},
      },
    ], name: 'rollout.jsonl');
    expect(codex.rows.single.text, '保持 Codex 正文');
  });

  test('原会话草稿、冷开本地编辑与重复导入按归属保留', () async {
    final persistence = OxPersistenceService(
      filePath: '${dir.path}/state.json',
    );
    var app = OxAppProviders(persistence: persistence);
    app.upsertAgent(const OxAgentSummary(id: 'shelf', name: '书架'));
    OxChatRuntimeController boot() => OxChatRuntimeController(
      appProviders: app,
      persistence: persistence,
      seedInitialDemo: false,
      resumeHarness: false,
    );
    var chat = boot();
    addTearDown(() {
      chat.dispose();
      app.dispose();
    });
    final old = chat.activeSessionId, owner = chat.activeSession.agentId;
    chat.saveDraft('未发出的订书单');
    chat.flushDraftNow();
    final original = await read([header(), row('馆藏说明', user: true)]);
    final imported = chat.importTranscript(
      original,
      agentId: 'shelf',
      title: '书目',
    );
    expect(chat.activeSessionId, old);
    expect(chat.currentDraft, '未发出的订书单');
    chat.switchSession(imported.id);
    chat.editMessage(chat.messages.first.id, '本机订正');
    chat.saveDraft('尚待核对');
    chat.flushDraftNow();
    chat.dispose();
    app.dispose();
    app = OxAppProviders(persistence: persistence)..restoreFromDisk();
    chat = boot();
    final renamed = await read([
      header(),
      row('馆藏说明', user: true),
      row('来源新增'),
    ], name: 'other-name.jsonl');
    expect(renamed.digest, original.digest);
    expect(
      chat.importTranscript(renamed, agentId: 'shelf', title: '来源改名').id,
      imported.id,
    );
    expect(chat.messages.single.text, '本机订正');
    expect(chat.currentDraft, '尚待核对');
    final second = chat.importTranscript(renamed, agentId: owner, title: '书目');
    expect(second.id, isNot(imported.id));
    expect(second.title, isNot(imported.title));
    expect(chat.messagesOf(second.id).map((r) => r.text), ['馆藏说明', '来源新增']);
    chat.switchSession(old);
    expect(chat.currentDraft, '未发出的订书单');
  });
}
