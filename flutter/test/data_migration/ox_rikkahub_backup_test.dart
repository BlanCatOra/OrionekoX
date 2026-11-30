import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/backup/ox_rikkahub_backup.dart';
import 'package:orionekox/core/services/credentials/ox_credential_vault.dart';
import 'package:orionekox/core/services/harness/harness_digest.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart'
    show OxChatMessage;
import 'package:sqlite3/sqlite3.dart';

import 'synthetic_keyed_vault.dart';

const _first = '2025-02-20T03:45:12.875Z';
const _sameTitle = '潮位记录';
const _assistant = 'assist-1';

const _profiles = <String, dynamic>{
  'chatModelId': 'model-a',
  'assistants': [
    {
      'id': _assistant,
      'name': '记录员',
      'systemPrompt': '核对潮位记录。',
      'avatar': {
        'type': 'me.rerere.rikkahub.data.model.Avatar.Emoji',
        'content': '🌊',
      },
      'mcpServers': ['remote-1'],
      'temperature': 0.4,
      'topP': 0.9,
      'maxTokens': 2048,
      'presetMessages': [
        {
          'role': 'assistant',
          'parts': [
            {'type': 'text', 'text': '开始记录。'},
          ],
        },
      ],
    },
    {
      'id': 'assist-2',
      'name': '同名记录员',
      'chatModelId': 'model-c',
      'customHeaders': [
        {'key': 'Authorization', 'value': 'Bearer fixture-assistant'},
      ],
    },
    {'id': 'unbound', 'name': '离线记录员', 'chatModelId': 'deleted-model'},
    {'id': 'oauth', 'name': '旧账号', 'chatModelId': 'account-model'},
  ],
  'providers': [
    {
      'id': 'provider-1',
      'type': 'openai',
      'name': '潮位服务',
      'baseUrl': 'https://survey.example.invalid/v1/',
      'useResponseApi': true,
      'apiKey': 'fixture-source-key',
      'customHeaders': [
        {'key': 'X-Project', 'value': 'fixture-scope'},
      ],
      'models': [
        {
          'id': 'model-a',
          'modelId': 'survey-a',
          'abilities': ['TOOL', 'REASONING'],
          'inputModalities': ['TEXT', 'IMAGE'],
        },
        {'id': 'model-b', 'modelId': 'survey-b', 'abilities': []},
        {
          'id': 'model-c',
          'modelId': 'survey-c',
          'providerOverwrite': {
            'id': 'provider-overwrite',
            'type': 'claude',
            'baseUrl': 'https://field.example.invalid/v1',
            'apiKey': 'fixture-overwrite-key',
            'customHeaders': [
              {'key': 'x-binding', 'value': 'fixture-overwrite-scope'},
            ],
          },
        },
      ],
    },
    {
      'id': 'account-provider',
      'type': 'chatgpt',
      'credential': {'accessToken': 'fixture-unsupported-oauth'},
      'models': [
        {'id': 'account-model', 'modelId': 'account-chat'},
      ],
    },
  ],
  'mcpServers': [
    {
      'id': 'remote-1',
      'type': 'streamable_http',
      'url': 'https://tools.example.invalid/mcp',
      'commonOptions': {
        'name': '潮位查询',
        'enable': true,
        'headers': [
          {'first': 'Authorization', 'second': 'Bearer fixture-mcp'},
        ],
      },
    },
    {'type': 'sse', 'url': 'https://tools.example.invalid/sse'},
    {
      'id': 'unsupported-oauth',
      'type': 'streamable_http',
      'url': 'https://tools.example.invalid/oauth',
      'commonOptions': {
        'oauth': {'enabled': true, 'accessToken': 'fixture-mcp-oauth'},
      },
    },
  ],
};

List<Map<String, dynamic>> _list(Map data, String field) =>
    (data[field] as List).cast<Map<String, dynamic>>();
Map<String, dynamic> _row(Map data, String field, Object? identity) =>
    _list(data, field).singleWhere((row) => row['id'] == identity);
Map _messages(Map data) => data['chatMessages'] as Map;
String _backup(Map data) => jsonEncode({
  'format': 'orionekox.backup',
  'version': 1,
  'scope': 'all',
  'data': data,
});

void _splitSchema(Database db) => db.execute('''
  CREATE TABLE ConversationEntity (
    id TEXT PRIMARY KEY NOT NULL, assistant_id TEXT NOT NULL,
    title TEXT NOT NULL, nodes TEXT NOT NULL DEFAULT '[]',
    create_at INTEGER NOT NULL, update_at INTEGER NOT NULL,
    config TEXT NOT NULL DEFAULT ''
  );
  CREATE TABLE message_node (
    id TEXT PRIMARY KEY NOT NULL, conversation_id TEXT NOT NULL,
    node_index INTEGER NOT NULL, messages TEXT NOT NULL, select_index INTEGER NOT NULL
  );
''');

Map<String, dynamic> _message(String role, String text) => {
  'role': role,
  'parts': [
    {'type': 'text', 'text': text},
  ],
};

void main() {
  late Directory tmp;
  late File file;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('ox-rikka-backup-test.');
    file = File('${tmp.path}/rikka_hub.db');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  test('仓库 RikkaHub ZIP 中的会话独立保留，并关联原助手', () {
    final zipped = File('../tools/import-fixtures/rikka-backup.zip');
    final archive = ZipDecoder().decodeBytes(zipped.readAsBytesSync());
    final raw = archive.findFile('settings.json')!.content;
    final settings = jsonDecode(utf8.decode(raw)) as Map<String, dynamic>;
    file.writeAsBytesSync(archive.findFile('rikka_hub.db')!.content);
    final data = oxConvertRikkaBackup(settings, database: file);
    expect(_list(data, 'agents').map((row) => row['id']), [
      'rikka_rk_a1',
      'rikka_rk_a2',
    ]);
    expect(
      _list(
        data,
        'agents',
      ).every((row) => row['providerId'] == oxLegacyOfflineProviderId),
      isTrue,
    );
    expect(_list(data, 'agents').first['avatar'], 'emoji:❄️');
    final sessions = _list(data, 'chatSessions');
    expect(sessions.map((row) => row['id']).toSet(), hasLength(2));
    final byOwner = {for (final row in sessions) row['agentId']: row['id']};
    expect(
      (_messages(data)[byOwner['rikka_rk_a1']] as List).map(
        (row) => row['text'],
      ),
      ['你好', '你好。', '今天冷吗', '冷。多穿点。'],
    );
    expect(
      (_messages(data)[byOwner['rikka_rk_a2']] as List).map(
        (row) => row['text'],
      ),
      ['在吗', '在的。'],
    );
    expect(data.containsKey('mcpServers'), isFalse);
    final service = OxBackupService(readState: () => const {});
    expect(service.preflight(_backup(data)).ok, isTrue);
    expect(service.prepareImport(_backup(data)).state, data);
    expect(oxConvertRikkaBackup(settings, database: file), data);
  });

  test('按源模型选择服务商与覆盖凭据，远程 MCP 配置通过凭据库停用导入', () async {
    final data = oxConvertRikkaBackup(_profiles);
    final a = _row(data, 'agents', 'rikka_$_assistant');
    final provider = _row(data, 'providers', a['providerId']);
    expect(provider['protocol'], 'openai-responses');
    expect(provider['endpoint'], 'https://survey.example.invalid/v1');
    expect(provider['selectedModel'], 'survey-a');
    expect(provider['models'], ['survey-a', 'survey-b']);
    expect(provider['apiKey'], 'fixture-source-key');
    expect(provider['customHeaders'], {'x-project': 'fixture-scope'});
    expect(provider['modelCapabilities']['survey-a']['supportsVision'], isTrue);
    expect(provider['modelCapabilities']['survey-b']['supportsTools'], isFalse);
    expect(a['systemPrompt'], '核对潮位记录。');
    expect(a['topPOverride'], 0.9);
    expect(a['maxTokens'], 2048);
    expect(
      jsonDecode(a['characterCardJson'] as String)['data']['first_mes'],
      '开始记录。',
    );

    final b = _row(data, 'agents', 'rikka_assist-2');
    final binding = _row(data, 'providers', b['providerId']);
    expect(binding['protocol'], 'anthropic');
    expect(binding['endpoint'], 'https://field.example.invalid/v1');
    expect(binding['apiKey'], 'fixture-overwrite-key');
    expect(binding['customHeaders'], {
      'x-binding': 'fixture-overwrite-scope',
      'authorization': 'Bearer fixture-assistant',
    });
    expect(binding['authType'], 'custom');
    expect(
      _row(data, 'agents', 'rikka_unbound')['providerId'],
      oxLegacyOfflineProviderId,
    );
    expect(
      _row(data, 'agents', 'rikka_oauth')['providerId'],
      oxLegacyOfflineProviderId,
    );
    final mcp = _list(data, 'mcpServers').single;
    expect(mcp['endpoint'], 'https://tools.example.invalid/mcp');
    expect(mcp['transport'], 'streamableHttp');
    expect(mcp['headers'], {'authorization': 'Bearer fixture-mcp'});
    expect(mcp['agentIds'], [a['id']]);
    expect(mcp['enabled'], isFalse);
    expect(mcp.containsKey('launchGrant'), isFalse);
    expect(jsonEncode(data), isNot(contains('fixture-unsupported-oauth')));
    expect(jsonEncode(data), isNot(contains('fixture-mcp-oauth')));

    final vault = SyntheticKeyedVault();
    final wrapped = await vault.wrapBatch(
      OxStateSecretCodec.extractSlots(data),
    );
    final sealed = OxStateSecretCodec.buildDiskSafeState(
      data,
      resolveDiskValue: (slot, _) => wrapped[slot] ?? '',
    );
    OxStateSecretCodec.assertNoPlaintextSecrets(sealed);
    final unwrapped = await vault.unwrapBatch(wrapped);
    final opened = OxStateSecretCodec.hydrateLogicalState(
      sealed,
      resolveMemoryValue: (slot, _) => unwrapped[slot]?.value ?? '',
    );
    expect(
      _row(opened, 'providers', provider['id'])['apiKey'],
      'fixture-source-key',
    );
    expect(_row(opened, 'mcpServers', mcp['id'])['headers'], mcp['headers']);
  });

  test('服务商更换地址时沿用助手标识并创建新凭据绑定', () {
    final old = oxConvertRikkaBackup(_profiles);
    final changed = jsonDecode(jsonEncode(_profiles)) as Map<String, dynamic>;
    changed['providers'][0]['baseUrl'] =
        'https://new-survey.example.invalid/v1';
    changed['providers'][0]['apiKey'] = '';
    changed['providers'][0]['customHeaders'] = [];
    final data = oxConvertRikkaBackup(changed);
    final oldId = _row(old, 'agents', 'rikka_$_assistant')['providerId'];
    final newId = _row(data, 'agents', 'rikka_$_assistant')['providerId'];
    expect(newId, isNot(oldId));
    final combined = OxBackupService(readState: () => old)
        .prepareImport(_backup(data))
        .state;
    expect(_row(combined, 'providers', newId)['apiKey'], '');
    expect(_row(combined, 'providers', oldId)['apiKey'], 'fixture-source-key');
  });

  test('现行消息表按顺序读取选中变体、保留时间，并允许同名会话', () {
    final db = sqlite3.open(file.path);
    _splitSchema(db);
    const oldest = 1739955600000;
    for (final id in ['shore-one', "shore'two"]) {
      db.execute(
        'INSERT INTO ConversationEntity(id, assistant_id, title, create_at, update_at, config) VALUES (?,?,?,?,?,?)',
        [
          id,
          _assistant,
          _sameTitle,
          oldest,
          oldest + 500,
          '{"chatModelId":"model-b"}',
        ],
      );
    }
    void insert(
      String id,
      String session,
      int i,
      List<Map> messages,
      int selected,
    ) {
      db.execute('INSERT INTO message_node VALUES (?,?,?,?,?)', [
        id,
        session,
        i,
        jsonEncode(messages),
        selected,
      ]);
    }

    insert('selected-node', 'shore-one', 1, [
      _message('assistant', '旧变体'),
      {
        'role': 'assistant',
        'createdAt': _first,
        'modelSnapshot': {'modelId': 'snapshot-model'},
        'parts': [
          {'type': 'reasoning', 'reasoning': '核对记录。'},
          {'type': 'text', 'text': '选中变体。'},
        ],
        'usage': {'promptTokens': 15, 'completionTokens': 12},
      },
    ], 1);
    insert('question-node', 'shore-one', 0, [
      {
        'role': 'user',
        'parts': [
          {'type': 'text', 'text': '今天的潮位？'},
          {
            'type': 'document',
            'fileName': 'survey notes.txt',
            'url': 'file:///data/user/0/me.example/files/upload/source%20notes.txt',
            'mime': 'text/plain',
          },
          {'type': 'image', 'url': 'content://example/upload/rock%20pool.png'},
        ],
      },
    ], 0);
    insert('system-node', 'shore-one', 2, [_message('system', '历史系统消息。')], 0);
    insert('other-node', "shore'two", 0, [_message('user', '另一条记录。')], 0);
    db.close();

    final bytes = OxHarnessDigest.sha256HexBytes(file.readAsBytesSync());
    final data = oxConvertRikkaBackup(_profiles, database: file);
    expect(OxHarnessDigest.sha256HexBytes(file.readAsBytesSync()), bytes);
    expect(tmp.listSync().map((entry) => entry.path), [file.path]);
    final sessions = _list(data, 'chatSessions');
    expect(sessions, hasLength(2));
    expect(
      sessions.every(
        (row) =>
            row['title'] == _sameTitle &&
            row['agentId'] == 'rikka_$_assistant' &&
            row['modelOverride'] == 'survey-b',
      ),
      isTrue,
    );
    final rows = _messages(
      data,
    ).values.singleWhere((value) => (value as List).length == 3) as List;
    expect(rows.map((item) => item['text']), ['今天的潮位？', '选中变体。', '历史系统消息。']);
    expect(rows.first['createdAtMs'], oldest);
    final chosen = OxChatMessage.fromJson(rows[1] as Map<String, dynamic>);
    expect(chosen.createdAtMs, DateTime.parse(_first).millisecondsSinceEpoch);
    expect(chosen.model, 'snapshot-model');
    expect(chosen.thinkingText, '核对记录。');
    expect(chosen.inputTokens, 15);
    expect(chosen.outputTokens, 12);
    expect(rows.last['historicalOnly'], isTrue);
    expect(rows.first['attachments'].map((row) => row['name']), [
      'survey notes.txt',
      'rock pool.png',
    ]);
    expect(
      rows.first['attachments'].every((row) => !row.containsKey('path')),
      isTrue,
    );
    expect(rows.first['attachments'].map((row) => row['archiveEntry']), [
      'upload/source notes.txt',
      null,
    ]);

    final reopened = sqlite3.open(file.path);
    reopened.execute('UPDATE message_node SET select_index = ? WHERE id = ?', [
      0,
      'selected-node',
    ]);
    reopened.close();
    final second = oxConvertRikkaBackup(_profiles, database: file);
    final merged = OxBackupService(readState: () => data)
        .prepareImport(_backup(second))
        .state;
    final again = _messages(
      merged,
    ).values.singleWhere((value) => (value as List).length == 3) as List;
    expect(again[1]['id'], chosen.id);
    expect(again[1]['text'], '旧变体');
  });

  test('早期内嵌会话按参数查找，并为缺失助手保留离线归属', () {
    final db = sqlite3.open(file.path);
    db.execute(
      'CREATE TABLE ConversationEntity(id TEXT PRIMARY KEY, assistant_id TEXT, title TEXT, create_at INTEGER, nodes TEXT)',
    );
    db.execute('INSERT INTO ConversationEntity VALUES (?,?,?,?,?)', [
      "legacy'conversation",
      'absent-assistant',
      '旧会话',
      1710000000000,
      jsonEncode([
        {
          'id': 'node-a',
          'selectIndex': 1,
          'messages': [
            _message('assistant', '第一个分支'),
            {
              'role': 'assistant',
              'parts': [
                {
                  'type': 'me.rerere.ai.ui.UIMessagePart.Text',
                  'text': '内嵌选中分支。',
                },
              ],
            },
          ],
        },
      ]),
    ]);
    db.close();
    final data = oxConvertRikkaBackup({'assistants': []}, database: file);
    final session = _list(data, 'chatSessions').single;
    expect(session['agentId'], 'rikka_absent-assistant');
    expect(
      _list(data, 'agents').single['providerId'],
      oxLegacyOfflineProviderId,
    );
    expect((_messages(data)[session['id']] as List).single['text'], '内嵌选中分支。');
  });

  test('拒绝非普通消息表与超出大小上限的单条记录', () {
    var db = sqlite3.open(file.path);
    db.execute(
      'CREATE TABLE conversationentity(id TEXT, assistant_id TEXT, create_at INTEGER)',
    );
    db.execute('CREATE VIEW message_node AS SELECT 1 AS id');
    db.close();
    expect(
      () => oxConvertRikkaBackup(_profiles, database: file),
      throwsFormatException,
    );
    file.deleteSync();
    db = sqlite3.open(file.path);
    _splitSchema(db);
    db.execute(
      "INSERT INTO ConversationEntity(id, assistant_id, title, create_at, update_at) VALUES ('one', 'assist-1', '记录', 1, 2)",
    );
    db.execute(
      "INSERT INTO message_node VALUES ('one', 'one', 0, zeroblob(?), 0)",
      [4 * 1024 * 1024 + 1],
    );
    db.close();
    expect(
      () => oxConvertRikkaBackup(_profiles, database: file),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('超过导入上限'),
        ),
      ),
    );
  });

  test('拒绝未合并的 WAL，并保留原数据库文件', () {
    final db = sqlite3.open(file.path);
    _splitSchema(db);
    try {
      db.execute('PRAGMA journal_mode=WAL');
      db.execute(
        "INSERT INTO ConversationEntity(id, assistant_id, title, create_at, update_at) VALUES ('one', 'assist-1', '记录', 1, 2)",
      );
      final wal = File('${file.path}-wal');
      final digest = OxHarnessDigest.sha256HexBytes(wal.readAsBytesSync());
      expect(
        () => oxConvertRikkaBackup(_profiles, database: file),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('未合并的日志'),
          ),
        ),
      );
      expect(OxHarnessDigest.sha256HexBytes(wal.readAsBytesSync()), digest);
    } finally {
      db.close();
    }
  });
}
