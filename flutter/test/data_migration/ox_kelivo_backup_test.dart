import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/design_tokens/ox_skin_importer.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/backup/ox_backup_workspace.dart';
import 'package:orionekox/core/services/backup/ox_kelivo_backup.dart';
import 'package:orionekox/core/services/memory/ox_memory_record.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:sqlite3/sqlite3.dart';

typedef Json = Map<String, Object?>;

List<Json> _list(Object? value) => (value as List).cast<Json>();

List<Json> _messages(Json result, String title) {
  final session = _list(result['chatSessions'])
      .singleWhere((row) => row['title'] == title);
  return _list((result['chatMessages'] as Map)[session['id']]);
}

Json _bytesRecord(String text) => {
  'bytes': utf8.encode(text).length,
  'sha256': sha256.convert(utf8.encode(text)).toString(),
};

void main() {
  test('旧 Ox Chatbox v2 按原 Agent ID 接回会话、线程、记忆和主题', () async {
    final messages = [
      {
        'id': 'prompt',
        'role': 'system',
        'contentParts': [
          {'type': 'text', 'text': 'Original role'},
        ],
      },
      {
        'id': 'q',
        'role': 'user',
        'timestamp': 1794000000000,
        'contentParts': [
          {'type': 'text', 'text': 'Read the card.'},
        ],
      },
      {
        'id': 'a',
        'role': 'assistant',
        'timestamp': 1794000000010,
        'contentParts': [
          {'type': 'text', 'text': 'Blue'},
          {'type': 'image', 'storageKey': 'archive-image'},
          {'type': 'text', 'text': ' card.'},
        ],
      },
    ];
    final source = <String, Object?>{
      'manifest.json': {
        'format': 'chatbox-backup',
        'formatVersion': 2,
        'exportedAt': '2026-11-14T00:00:00Z',
        'data': {
          'copilots': {'path': 'copilots.json'},
          'settings': {'path': 'settings.json'},
        },
        'sessions': [
          {
            'id': 'orchard-history',
            'path': 'sessions/orchard-history/session.json',
          },
        ],
      },
      'copilots.json': [
        {
          'id': 'orchard-card',
          'orionekoAgentId': 'orchard',
          'name': 'Reader',
          'prompt': 'Original role',
        },
        {
          'id': 'other-card',
          'orionekoAgentId': 'other',
          'name': 'Reader',
          'prompt': 'Independent role',
        },
      ],
      'settings.json': {
        'theme': 'dark',
        'activeProviderId': 'foreign',
        'orionekoGlobalTheme': {
          'backgroundArgb': 0xffddeeff,
          'fontPath': '/outside/font.ttf',
        },
      },
      'sessions/orchard-history/session.json': {
        'id': 'orchard-history',
        'orionekoAgentId': 'orchard',
        'name': 'Reader',
        'threadName': 'Current',
        'settings': {'modelId': 'fixture-model'},
        'orionekoMemory': 'The original reading list.',
        'orionekoTheme': {
          'inBubbleArgb': 0xffabcabc,
          'backgroundMode': 'image',
          'backgroundImage': 'data:image/png;base64,AAAA',
        },
        'messages': messages,
        'threads': [
          {
            'id': 'previous',
            'name': 'Earlier',
            'messages': [
              {
                'id': 'previous-question',
                'role': 'user',
                'content': 'Earlier note.',
              },
            ],
          },
        ],
      },
      'skills/archive-review/SKILL.md': '---\nname: archive-review\ndescription: Review notes\n---\nReview the notes.',
    };
    final result = oxConvertKelivoBackup(source);
    final agents = _list(result['agents']);
    expect(agents, hasLength(2));
    final agent = agents.singleWhere(
      (row) => row['systemPrompt'] == 'Original role',
    );
    expect(agent['id'], isNot('orchard'));
    final sessions = _list(result['chatSessions']);
    expect(sessions.map((row) => row['agentId']).toSet(), {agent['id']});
    final current = sessions.singleWhere((row) => row['title'] == 'Current');
    final replies = _list((result['chatMessages'] as Map)[current['id']]);
    expect(replies.map((row) => row['text']), ['Read the card.', 'Blue card.']);
    expect(replies.last['createdAtMs'], 1794000000010);
    final missing = _list(replies.last['attachments']).single;
    expect(missing, isNot(contains('archiveEntry')));
    expect(OxChatAttachment.fromJson(missing).hasLocalFile, isFalse);
    final skill = _list((result['skillStore'] as Map)['skills']).single;
    expect(
      (skill['name'], skill['enabled'], skill['body']),
      ('archive-review', false, 'Review the notes.'),
    );
    expect(result, isNot(contains('theme')));
    expect(result, isNot(contains('activeProviderId')));
    expect(oxConvertKelivoBackup(source), result);
    final envelope = {
      'format': 'orionekox.backup',
      'scope': 'all',
      'data': result,
    };
    final workspace = OxBackupWorkspace.inspect(envelope, result)!;
    final owned = workspace.files.singleWhere(
      (file) => file.ownerId.isNotEmpty,
    );
    expect(owned.ownerId, agent['id']);
    expect(owned.content, isNot(contains('data:image')));
    expect(
      OxSkinImporter.importJson(owned.content).hasEffectiveStyleChanges,
      isTrue,
    );
    final global = workspace.files.singleWhere((file) => file.ownerId.isEmpty);
    expect(global.content, isNot(contains('/outside/')));
    expect(
      OxSkinImporter.importJson(global.content).hasEffectiveStyleChanges,
      isTrue,
    );
    final backupService = OxBackupService(readState: () => {'theme': 'light'});
    final encoded = jsonEncode(envelope);
    final preflight = await backupService.preflightDocument(encoded);
    expect(preflight.ok, isTrue, reason: preflight.message);
    expect(preflight.workspace?.added, 2);
    final restored = backupService.prepareImport(encoded);
    expect(restored.state['theme'], 'light');
    final memory = _list(
      (restored.incomingMemory!['agents'] as Map)[agent['id']],
    ).single;
    final recovered = OxMemoryRecord.fromJson(Map<String, dynamic>.of(memory));
    expect(
      (
        recovered.agentId,
        recovered.layer,
        recovered.content,
        recovered.recallPaused,
      ),
      (agent['id'], OxMemoryLayer.l2, 'The original reading list.', true),
    );
  });

  test('Chatbox v2 仅恢复会话清单内唯一的图片与上传原件', () {
    Json resource(String id, String kind, String path, String mime) {
      final data = _bytesRecord('data:$mime;base64,YQ==');
      return {
        'id': id,
        'kind': kind,
        'path': path,
        'scope': 'session',
        'sessionIds': ['alpha'],
        'originalStorageKeys': ['key-$id'],
        'encoding': 'data-url-base64',
        'mimeType': mime,
        'size': data['bytes'],
        'checksum': {'algorithm': 'sha256', 'value': data['sha256']},
      };
    }

    final picture = resource(
      'picture',
      'image',
      'resources/a.png',
      'image/png',
    );
    final file = resource(
      'file',
      'raw-attachment',
      'resources/b.csv',
      'text/csv',
    );
    final absent = resource('absent', 'image', 'resources/c.png', 'image/png');
    final manifest = <String, Object?>{
      'format': 'chatbox-backup',
      'formatVersion': 2,
      'sessions': [
        {
          'id': 'alpha',
          'path': 'sessions/alpha/session.json',
          'resourceIds': ['picture', 'file', 'absent', 'duplicate'],
        },
        {
          'id': 'beta',
          'path': 'sessions/beta/session.json',
          'resourceIds': ['picture'],
        },
      ],
      'resources': [picture, file, absent],
    };
    final source = <String, Object?>{
      'manifest.json': manifest,
      'sessions/alpha/session.json': {
        'id': 'alpha',
        'name': 'Photos',
        'messages': [
          {
            'id': 'first',
            'role': 'user',
            'contentParts': [
              {'type': 'image', 'storageKey': 'key-picture'},
              {'type': 'image', 'storageKey': 'key-absent'},
              {
                'type': 'file',
                'fileName': 'table.csv',
                'storageKey': 'key-file',
              },
            ],
            'files': [
              {'name': 'table.csv', 'rawStorageKey': 'key-file'},
            ],
            'pictures': [
              {'url': 'https://example.test/remote.png?token=unused-fixture'},
            ],
          },
        ],
      },
      'sessions/beta/session.json': {
        'id': 'beta',
        'name': 'Other photos',
        'messages': [
          {
            'id': 'other',
            'role': 'user',
            'pictures': [
              {'storageKey': 'key-picture'},
            ],
          },
        ],
      },
      'resources/a.png': null,
      'resources/b.csv': null,
      'resources/same/a.png': null,
    };
    final result = oxConvertKelivoBackup(source);
    final message = _messages(result, 'Photos').single;
    final attachments = _list(message['attachments']);
    expect(message['text'], '');
    expect(attachments.map((row) => row['archiveEntry']), [
      'resources/a.png',
      null,
      'resources/b.csv',
      null,
    ]);
    expect(attachments.first['archiveEncoding'], 'data-url-base64');
    expect(attachments.first['archiveBytes'], picture['size']);
    expect(
      attachments.first['archiveSha256'],
      (picture['checksum'] as Map)['value'],
    );
    expect(
      (attachments[2]['name'], attachments[2]['mime']),
      ('table.csv', 'text/csv'),
    );
    expect(
      _list(_messages(result, 'Other photos').single['attachments']).single,
      isNot(contains('archiveEntry')),
    );
    expect(jsonEncode(result), isNot(contains('https://example.test')));
    final disputed = oxConvertKelivoBackup({
      ...source,
      'manifest.json': {
        ...manifest,
        'resources': [
          picture,
          file,
          absent,
          {...picture, 'id': 'duplicate', 'path': 'resources/same/a.png'},
        ],
      },
    });
    final disputedFile = _list(
      _messages(disputed, 'Photos').single['attachments'],
    ).first;
    expect(disputedFile, isNot(contains('archiveEntry')));
    expect(disputedFile['id'], attachments.first['id']);
  });

  test('Kelivo chats.json 读取实际归属、排序与所选回复版本', () {
    final result = oxConvertKelivoBackup({
      'settings.json': {
        'assistants_v1': jsonEncode([
          {
            'id': 'keeper',
            'name': 'Keeper',
            'chatModelProvider': 'orchard',
            'chatModelId': 'model',
          },
          {'id': 'reader', 'name': 'Reader'},
        ]),
        'provider_configs_v1': jsonEncode({
          'orchard': {
            'baseUrl': 'https://example.test/v1',
            'models': ['model'],
            'apiKey': 'unused-fixture-secret',
          },
        }),
        'mcp_servers_v1': jsonEncode([
          {
            'id': 'remote',
            'name': 'Catalogue',
            'transport': 'http',
            'url': 'https://example.test/mcp',
            'enabled': true,
            'headers': {'Authorization': 'unused-fixture-secret'},
          },
          {
            'id': 'local',
            'transport': 'stdio',
            'command': 'unused-fixture-program',
          },
        ]),
      },
      'chats.json': {
        'version': 1,
        'conversations': [
          {
            'id': 'day-one',
            'title': 'Readings',
            'assistantId': 'keeper',
            'updatedAt': '2026-11-14T12:00:00Z',
            'messageIds': ['q', 'a0', 'a1'],
            'versionSelections': {'a0': 0},
          },
        ],
        'messages': [
          {
            'id': 'a1',
            'conversationId': 'day-one',
            'role': 'assistant',
            'groupId': 'a0',
            'version': 1,
            'content': 'Later revision',
          },
          {
            'id': 'a0',
            'conversationId': 'day-one',
            'role': 'assistant',
            'version': 0,
            'senderId': 'reader',
            'parts': [
              {
                'kind': 'text',
                'payload': 'Selected revision\n[image:upload/example.png]',
              },
            ],
          },
          {
            'id': 'q',
            'conversationId': 'day-one',
            'role': 'user',
            'content':
                'Question\r\n'
                '[image:/old/phone/upload/photo.png]\r\n'
                '[file:file:///data/user/0/com.psyche.kelivo/app_flutter/files/notes/book.pdf|book.pdf|application/pdf]\r\n'
                '```text\r\n[image:upload/example.png]\r\n```',
            'timestamp': '2026-11-14T03:00:00Z',
          },
        ],
      },
      'upload/photo.png': null,
      'upload/example.png': null,
      'files/notes/book.pdf': null,
    });
    final agent = _list(result['agents'])
        .singleWhere((entry) => entry['name'] == 'Keeper');
    final provider = _list(result['providers']).single;
    expect(agent['providerId'], provider['id']);
    final session = _list(result['chatSessions']).single;
    expect(
      (session['agentId'], session['updatedAt']),
      (agent['id'], '2026-11-14 12:00'),
    );
    final messages = _list((result['chatMessages'] as Map)[session['id']]);
    expect(messages.map((row) => row['text']), [
      'Question\r\n```text\r\n[image:upload/example.png]\r\n```',
      'Selected revision\n[image:upload/example.png]',
    ]);
    expect(
      messages.first['createdAtMs'],
      DateTime.utc(2026, 11, 14, 3).millisecondsSinceEpoch,
    );
    final attachments = _list(messages.first['attachments']);
    expect(attachments.map((row) => row['archiveEntry']), [
      null,
      'files/notes/book.pdf',
    ]);
    expect(messages.last, isNot(contains('attachments')));
    expect(jsonEncode(result), isNot(contains('/data/user/0/')));
    expect(messages.last['transcriptAuthor'], 'Reader');
    final server = _list(result['mcpServers']).single;
    expect((server['transport'], server['enabled']), ('streamableHttp', false));
    expect(jsonEncode(result), isNot(contains('unused-fixture')));
  });

  test('Kelivo SQLite v3 校验清单并读取真实行结构与微秒时间', () {
    final bytes = _sqliteFixture();
    const actual = 'upload/labels/Café card.png';
    const duplicate = 'images/labels/Café card.png';
    final photo = _bytesRecord('fixture PNG bytes');
    final source = <String, Object?>{
      'manifest.json': {
        'format': 'kelivo-backup',
        'formatVersion': 3,
        'includeChats': true,
        'database': {'entry': 'database/kelivo.db', 'schemaVersion': 5},
        'entries': {
          'database/kelivo.db': {
            'bytes': bytes.length,
            'sha256': sha256.convert(bytes).toString(),
          },
          actual: photo,
          duplicate: _bytesRecord('other picture'),
        },
      },
      'settings.json': {'assistants_v1': '[{"id":"garden","name":"Gardener"}]'},
      'database/kelivo.db': bytes,
      actual: null,
      duplicate: null,
      'upload/unlisted.pdf': null,
    };
    final result = oxConvertKelivoBackup(source);
    final agent = _list(result['agents']).single;
    final session = _list(result['chatSessions']).single;
    expect(
      (agent['name'], session['agentId'], session['modelOverride']),
      ('Gardener', agent['id'], 'fixture-model'),
    );
    final messages = _list((result['chatMessages'] as Map)[session['id']]);
    expect(messages.map((row) => row['text']), ['First.', 'Next page.']);
    expect(messages.last['createdAtMs'], 1794000000001);
    expect(messages.last['outputTokens'], 7);
    final attachments = _list(messages.first['attachments']);
    expect(attachments.map((row) => row['archiveEntry']), [
      actual,
      null,
      null,
      null,
    ]);
    expect(attachments.first['archiveBytes'], photo['bytes']);
    expect(attachments.first['archiveSha256'], photo['sha256']);
    expect(attachments.first, isNot(contains('archiveEncoding')));
    expect(OxChatAttachment.fromJson(attachments.first).name, 'Café card.png');
    expect(messages.last, isNot(contains('attachments')));
    final different = Uint8List.fromList(bytes);
    different[different.length - 1] ^= 1;
    expect(
      () => oxConvertKelivoBackup({...source, 'database/kelivo.db': different}),
      throwsFormatException,
    );
  });

  test('升级专用 Hive 文件要求从 Kelivo 导出可读取的聊天备份', () {
    expect(
      () => oxConvertKelivoBackup({
        'settings.json': {
          'assistants_v1': '[{"id":"garden","name":"Gardener"}]',
        },
        'messages.hive': null,
        'conversations.hive': null,
      }),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('Hive'),
        ),
      ),
    );
  });
}

Uint8List _sqliteFixture() {
  final directory = Directory.systemTemp.createTempSync('ox-kelivo-fixture-');
  try {
    final file = File('${directory.path}/fixture.db');
    final database = sqlite3.open(file.path);
    try {
      database.userVersion = 5;
      database.execute('''CREATE TABLE conversation_rows(
        id TEXT, title TEXT, assistant_id TEXT, created_at INT, updated_at INT,
        version_selections_json TEXT, chat_model_id TEXT
      )''');
      database.execute('''CREATE TABLE message_rows(
        id TEXT, conversation_id TEXT, role TEXT, timestamp INT, group_id TEXT,
        version INT, is_streaming INT, model_id TEXT, prompt_tokens INT,
        completion_tokens INT, duration_ms INT, message_order INT, sender_id TEXT
      )''');
      database.execute('''CREATE TABLE message_part_rows(
        conversation_id TEXT, revision_id TEXT, kind TEXT, payload TEXT, ordinal INT
      )''');
      database.execute('''INSERT INTO conversation_rows VALUES
        ('catalogue', 'Catalogue', 'garden', 1794000000000000, 1794000000001000, '{}', 'fixture-model')
      ''');
      database.execute('''INSERT INTO message_rows VALUES
        ('a', 'catalogue', 'assistant', 1794000000001000, NULL, 0, 0, 'fixture-model', 16, 7, 140, 1, 'garden'),
        ('q', 'catalogue', 'user', 1794000000000000, NULL, 0, 0, NULL, NULL, NULL, NULL, 0, NULL)
      ''');
      database.execute('''INSERT INTO message_part_rows VALUES
        ('catalogue', 'a', 'text', 'page.', 1),
        ('catalogue', 'a', 'text', 'Next ', 0),
        ('elsewhere', 'a', 'text', 'Invalid ownership.', 2),
        ('elsewhere', 'a', 'image', '{"uri":"kelivo-file:///images/labels/Caf%C3%A9%20card.png"}', 3),
        ('catalogue', 'q', 'text', 'First.', 0),
        ('catalogue', 'q', 'image', '{"uri":"kelivo-file:///upload/labels/Caf%C3%A9%20card.png","mime":"image/png"}', 1),
        ('catalogue', 'q', 'image', '{"uri":"kelivo-file:///upload/missing/Caf%C3%A9%20card.png"}', 2),
        ('catalogue', 'q', 'image', '{"uri":"kelivo-file:///upload/labels%2FCaf%C3%A9%20card.png"}', 3),
        ('catalogue', 'q', 'file', '{"uri":"kelivo-file:///upload/unlisted.pdf","name":"Unlisted.pdf"}', 4)
      ''');
    } finally {
      database.close();
    }
    return file.readAsBytesSync();
  } finally {
    directory.deleteSync(recursive: true);
  }
}
