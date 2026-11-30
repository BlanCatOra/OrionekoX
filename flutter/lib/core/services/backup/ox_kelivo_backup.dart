import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../../features/chat/chat_runtime_state.dart'
    show OxAttachmentKind, OxChatAttachment;
import '../attachments/ox_workspace_store.dart';
import '../memory/ox_memory_record.dart';
import '../tools/ox_skill_document.dart';

const _databaseEntry = 'database/kelivo.db';
const _maximumDatabaseBytes = 64 * 1024 * 1024;
final _sessionEntry = RegExp(r'^sessions/[^/]+(?:/session)?\.json$');
final _skillEntry = RegExp(r'^skills/[^/]+/SKILL\.md$');
const _uploadRoots = {'upload', 'images', 'files'};
const _kelivoFilePrefix = 'kelivo-file:///';
final _unsafeFileName = RegExp(r'[\x00-\x1f\x7f/\\]');
final _sha256Hex = RegExp(r'^[0-9a-f]{64}$');
final _mediaType = RegExp(r'^[\w!#$&^.+-]+/[\w!#$&^.+-]+$');
final _lineBreak = RegExp(r'\r\n|\r|\n');
final _markdownFence = RegExp(r'^ {0,3}(`{3,}|~{3,})(.*)$');
final _legacyImage = RegExp(r'^\[image:(.+)\]$');
final _legacyFile = RegExp(r'^\[file:([^|\]]+)\|([^|\]]+)\|([^|\]]*)\]$');

typedef _Row = Map<String, Object?>;
typedef _Upload = ({
  OxAttachmentKind kind,
  String reference,
  String storageKey,
  String name,
  String mime,
});

/// 将备份条目转换为 OrionekoX 可恢复的数据。
/// 按来源应用生成稳定的实体标识，MCP 服务和技能在导入后由用户启用。
/// 附件的 archiveEntry 指向由备份读取器校验并恢复的原件。
Map<String, dynamic> oxConvertKelivoBackup(Map<String, Object?> documents) {
  final manifest = _row(documents['manifest.json']);
  final raw = _row(documents['settings.json']);
  final root = _row(documents['data.json']);
  final backup = {...raw, ...root};
  final format = manifest['format'];
  final chatbox =
      format == 'chatbox-backup' || backup['chat-sessions-list'] is List;
  final version = manifest['formatVersion'];
  if ((format == 'chatbox-backup' && version != 2) ||
      (format == 'kelivo-backup' && version != 2 && version != 3)) {
    throw const FormatException('此备份的版本尚无法读取。');
  }
  if (documents.keys.any((name) => name.endsWith('.hive')) &&
      documents['chats.json'] == null &&
      documents[_databaseEntry] == null) {
    throw const FormatException('请先在 Kelivo 恢复 Hive 迁移备份，再导出聊天备份。');
  }
  final settings = {
    ..._row(backup['settings']),
    ...backup,
    ..._row(_chatboxEntry(documents, _row(manifest['data'])['settings'])),
  };
  final legacyChats = _row(documents['chats.json']);
  if (legacyChats['version'] != null && legacyChats['version'] != 1) {
    throw const FormatException('此 Kelivo 聊天备份的版本尚无法读取。');
  }
  final source = chatbox ? 'chatbox' : 'kelivo';
  final exportedAt = _millis(
    manifest['createdAtUtc'] ??
        manifest['exportedAt'] ??
        backup['__exported_at'],
  );
  final chats = <_Row>[
    ..._archiveSessions(documents, manifest),
    ..._rows(backup['sessions']),
    for (final meta in _rows(backup['chat-sessions-list']))
      if (_id(meta['id']) case final id when id.isNotEmpty)
        if (backup['session:$id'] is Map)
          {...meta, ..._row(backup['session:$id']), 'id': id},
    ..._jsonChats(documents['chats.json'] ?? backup['chats'] ?? backup),
  ];
  if (documents[_databaseEntry] != null ||
      (format == 'kelivo-backup' && manifest['includeChats'] == true)) {
    chats.addAll(_databaseChats(documents[_databaseEntry], manifest));
  }
  final converter = _KelivoConversion(
    source,
    exportedAt,
    _ArchiveUploads(documents, manifest),
  );
  converter.addProviders(
    settings['provider_configs_v1'] ?? settings['providers'],
  );
  for (final collection in [
    settings['assistants_v1'],
    settings['assistants'],
    documents['assistants.json'],
    settings['copilots'],
    settings['myCopilots'],
    backup['copilot'],
    documents['copilots.json'],
    _chatboxEntry(documents, _row(manifest['data'])['copilots']),
    if (documents['settings.json'] is List) documents['settings.json'],
  ]) {
    final wrapper = _row(_decoded(collection));
    for (final profile in _rows(
      wrapper['assistants'] ?? wrapper['copilots'] ?? collection,
    )) {
      converter.addProfile(profile);
    }
  }
  for (final chat in chats) {
    converter.addConversation(chat);
  }
  final mcp = converter.servers(
    settings['mcp_servers_v1'] ?? settings['mcpServers'],
  );
  final skills = _skills(documents);
  final globalTheme = _themeDocument(settings['orionekoGlobalTheme']);
  final themes = [
    if (globalTheme.isNotEmpty) _themeFile(globalTheme),
    for (final theme in converter.themes.entries)
      _themeFile(theme.value, owner: theme.key),
  ];
  final result = <String, dynamic>{
    if (converter.providers.isNotEmpty)
      'providers': converter.providers.values.toList(),
    if (converter.agents.isNotEmpty) 'agents': converter.agents.values.toList(),
    if (converter.sessions.isNotEmpty)
      'chatSessions': converter.sessions.values.toList(),
    if (converter.messages.isNotEmpty) 'chatMessages': converter.messages,
    if (mcp.isNotEmpty) 'mcpServers': mcp,
    if (skills.isNotEmpty) 'skillStore': {'skills': skills},
    if (themes.isNotEmpty)
      'workspaceDocuments': {'version': 2, 'files': themes},
    if (converter.memories.isNotEmpty)
      'memoryStore': {
        'agents': {
          for (final entry in converter.memories.entries)
            entry.key: [entry.value],
        },
      },
  };
  if (result.isEmpty) throw const FormatException('此备份没有可导入的数据。');
  return result;
}

_Row _row(Object? value) => value is Map
    ? {
        for (final entry in value.entries)
          if (entry.key is String) entry.key as String: entry.value,
      }
    : const {};

Object? _decoded(Object? value) {
  if (value is! String) return value;
  try {
    return jsonDecode(value);
  } on FormatException {
    return null;
  }
}

Iterable<_Row> _rows(Object? value) sync* {
  final decoded = _decoded(value);
  if (decoded is List) {
    for (final entry in decoded.whereType<Map>()) {
      yield _row(entry);
    }
  }
}

String _text(Object? value) => value is String ? value : '';
String _id(Object? value) => _text(value).trim();
String _first(Iterable<Object?> values, [String fallback = '']) => values
    .whereType<String>()
    .firstWhere((value) => value.trim().isNotEmpty, orElse: () => fallback);

String _fingerprint(Object? value) =>
    sha256.convert(utf8.encode(jsonEncode(value))).toString();

int _millis(Object? value) {
  if (value is String) {
    return DateTime.tryParse(value)?.millisecondsSinceEpoch ?? 0;
  }
  if (value is! num ||
      !value.isFinite ||
      value < 0 ||
      value > 8640000000000000) {
    return 0;
  }
  return value.toInt();
}

int _microseconds(Object? value) => value is int ? _millis(value ~/ 1000) : 0;
String _label(int ms) => ms > 0
    ? DateTime.fromMillisecondsSinceEpoch(
        ms,
        isUtc: true,
      ).toIso8601String().substring(0, 16).replaceFirst('T', ' ')
    : '备份记录';

String _httpEndpoint(Object? value) {
  final uri = Uri.tryParse(_id(value));
  if (uri == null ||
      !const {'http', 'https'}.contains(uri.scheme) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    return '';
  }
  return uri.toString();
}

Object? _chatboxEntry(Map<String, Object?> documents, Object? ref) {
  final descriptor = _row(ref);
  final path = _id(descriptor['path']);
  if (path.isEmpty) return null;
  final data = documents[path];
  if (data == null) throw const FormatException('备份缺少清单中的文件。');
  final bytes = documents['$path#bytes'];
  final checksum = _row(descriptor['checksum']);
  if (bytes is Uint8List &&
      ((descriptor.containsKey('size') && descriptor['size'] != bytes.length) ||
          (checksum.isNotEmpty &&
              (checksum['algorithm'] != 'sha256' ||
                  checksum['value'] != sha256.convert(bytes).toString())))) {
    throw const FormatException('Chatbox 备份文件校验失败。');
  }
  return data;
}

Iterable<_Row> _archiveSessions(
  Map<String, Object?> documents,
  _Row manifest,
) sync* {
  if (manifest['sessions'] is List) {
    final ids = <String>{};
    for (final descriptor in _rows(manifest['sessions'])) {
      final path = _id(descriptor['path']);
      final id = _id(descriptor['id']);
      if (!_sessionEntry.hasMatch(path) || id.isEmpty || !ids.add(id)) {
        throw const FormatException('备份中的会话索引无效。');
      }
      final body = _row(_chatboxEntry(documents, descriptor));
      if (body.isEmpty || (body['id'] != null && body['id'] != id)) {
        throw const FormatException('备份中的会话与清单不符。');
      }
      yield {..._row(descriptor['meta']), ...body, 'id': id};
    }
    return;
  }
  for (final entry in documents.entries) {
    if (_sessionEntry.hasMatch(entry.key) && entry.value is Map) {
      final body = _row(entry.value);
      final id = _first([
        body['id'],
        entry.key.split('/')[1].replaceFirst(RegExp(r'\.json$'), ''),
      ]);
      yield {...body, 'id': id};
    }
  }
}

Iterable<_Row> _jsonChats(Object? document) sync* {
  final chats = _row(document);
  final rows = _rows(chats['conversations']);
  final bySession = <String, List<_Row>>{};
  for (final item in _rows(chats['messages'])) {
    final id = _id(item['conversationId']);
    if (id.isNotEmpty) (bySession[id] ??= []).add(item);
  }
  for (final row in rows) {
    final sessionMessages = bySession[_id(row['id'])];
    final order = row['messageIds'];
    if (sessionMessages != null && order is List && order.isNotEmpty) {
      final byId = {
        for (final message in sessionMessages) _id(message['id']): message,
      };
      yield {
        ...row,
        'messages': [for (final id in order.whereType<String>()) ?byId[id]],
      };
    } else {
      yield {...row, 'messages': ?sessionMessages};
    }
  }
}

List<_Row> _databaseChats(Object? input, _Row manifest) {
  final database = _row(manifest['database']);
  final descriptor = _row(_row(manifest['entries'])[_databaseEntry]);
  if (manifest['format'] != 'kelivo-backup' ||
      database['entry'] != _databaseEntry ||
      input is! Uint8List ||
      input.length < 100 ||
      input.length > _maximumDatabaseBytes ||
      ascii.decode(input.sublist(0, 16), allowInvalid: true) !=
          'SQLite format 3\u0000' ||
      descriptor['bytes'] != input.length ||
      descriptor['sha256'] != sha256.convert(input).toString()) {
    throw const FormatException('Kelivo 备份数据库无法通过校验。');
  }
  final directory = Directory.systemTemp.createTempSync('ox-kelivo-import-');
  Database? db;
  try {
    final file = File('${directory.path}${Platform.pathSeparator}kelivo.db')
      ..writeAsBytesSync(input);
    db = sqlite3.open(file.path, mode: OpenMode.readOnly);
    db.execute('PRAGMA trusted_schema = OFF');
    db.execute('PRAGMA query_only = ON');
    final version = db.userVersion;
    if (!const {1, 2, 3, 5}.contains(version) ||
        database['schemaVersion'] != version) {
      throw const FormatException('此 Kelivo 数据库版本尚无法读取。');
    }
    final tables = db.select(
      "SELECT name, sql FROM sqlite_schema WHERE type = 'table'",
    );
    final realTables = {
      for (final row in tables)
        if (_text(row['sql']).startsWith('CREATE TABLE ')) row['name'],
    };
    if (!realTables.containsAll(const {
      'conversation_rows',
      'message_rows',
      'message_part_rows',
    })) {
      throw const FormatException('Kelivo 数据库缺少会话或消息表。');
    }
    final conversations = db.select('''
      SELECT id, title, assistant_id, created_at, updated_at, version_selections_json
        ${version >= 2 ? ', chat_model_id' : ''}
      FROM conversation_rows ORDER BY updated_at DESC, id
    ''');
    final parts = <String, List<_Row>>{};
    for (final row in db.select('''
      SELECT p.revision_id, p.kind, p.payload FROM message_part_rows p
      JOIN message_rows m ON m.id = p.revision_id AND m.conversation_id = p.conversation_id
      WHERE p.kind IN ('text', 'reasoning', 'image', 'file')
      ORDER BY p.revision_id, p.ordinal
    ''')) {
      (parts[_id(row['revision_id'])] ??= []).add({
        'kind': row['kind'],
        'payload': row['payload'],
      });
    }
    final byConversation = <String, List<_Row>>{};
    for (final row in db.select('''
      SELECT id, conversation_id, role, timestamp, group_id, version, is_streaming,
             model_id, prompt_tokens, completion_tokens, duration_ms
        ${version >= 3 ? ', sender_id' : ''}
      FROM message_rows ORDER BY conversation_id, message_order, id
    ''')) {
      (byConversation[_id(row['conversation_id'])] ??= []).add({
        'id': row['id'],
        'role': row['role'],
        'timestamp': _microseconds(row['timestamp']),
        'modelId': row['model_id'],
        'groupId': row['group_id'],
        'version': row['version'],
        'isStreaming': row['is_streaming'] == 1,
        'promptTokens': row['prompt_tokens'],
        'completionTokens': row['completion_tokens'],
        'durationMs': row['duration_ms'],
        'senderId': row['sender_id'],
        'parts': parts.remove(_id(row['id'])) ?? const <_Row>[],
      });
    }
    return [
      for (final row in conversations)
        {
          'id': row['id'],
          'title': row['title'],
          'assistantId': row['assistant_id'],
          'createdAt': _microseconds(row['created_at']),
          'updatedAt': _microseconds(row['updated_at']),
          'chatModelId': row['chat_model_id'],
          'versionSelections': _decoded(row['version_selections_json']),
          'messages': byConversation.remove(_id(row['id'])) ?? const <_Row>[],
        },
    ];
  } on SqliteException {
    throw const FormatException('无法读取 Kelivo 备份数据库。');
  } finally {
    db?.close();
    directory.deleteSync(recursive: true);
  }
}

class _KelivoConversion {
  _KelivoConversion(this.source, this.exportedAt, this.uploads);

  final String source;
  final int exportedAt;
  final _ArchiveUploads uploads;
  final providers = <String, _Row>{};
  final agents = <String, _Row>{};
  final sessions = <String, _Row>{};
  final messages = <String, List<_Row>>{};
  final themes = <String, _Row>{};
  final memories = <String, _Row>{};
  final _profiles = <String, String>{};
  final _serverOwners = <String, Set<String>>{};

  String _key(String kind, Object value) =>
      '${source}_${kind}_${_fingerprint(value).substring(0, 24)}';

  void addProviders(Object? value) {
    final raw = _decoded(value);
    final rows = raw is List
        ? _rows(raw)
        : _row(raw).entries
              .map((entry) => {..._row(entry.value), 'id': entry.key});
    for (final row in rows) {
      final id = _id(row['id']);
      final endpoint = _httpEndpoint(
        _first([row['baseUrl'], row['apiHost'], row['endpoint']]),
      );
      if (id.isEmpty ||
          endpoint.isEmpty ||
          id == 'chatbox-ai' ||
          row['vertexAI'] == true) {
        continue;
      }
      final rawModels = row['models'];
      final models = <String>{
        if (rawModels is List)
          for (final model in rawModels) _first([_row(model)['id'], model]),
      }..remove('');
      final selected = _first([row['selectedModel'], models.firstOrNull]);
      final kind = _first([
        row['providerType'],
        row['apiStyle'],
        row['type'],
        id,
      ]).toLowerCase();
      final protocol = switch (kind) {
        'claude' || 'anthropic' => 'anthropic',
        'google' || 'gemini' => 'gemini',
        _ when row['useResponseApi'] == true => 'openai-responses',
        _ => 'openai',
      };
      providers[id] = {
        'id': _key('provider', id),
        'name': _first([row['name'], id]),
        'endpoint': endpoint,
        'protocol': protocol,
        'models': models.toList(),
        'selectedModel': selected,
        'isCustom': true,
        'userAdded': true,
      };
    }
  }

  String addProfile(_Row row) {
    final sourceId = _first([row['orionekoAgentId'], row['id']]).trim();
    final name = _first([row['name'], row['title']]);
    final prompt = _first([row['systemPrompt'], row['prompt']]);
    if (sourceId.isEmpty && name.isEmpty && prompt.isEmpty) return '';
    final id = _key('agent', sourceId.isEmpty ? [name, prompt] : sourceId);
    final preference = _row(row['orionekoAgent']);
    final provider = _first([
      row['chatModelProvider'],
      row['providerId'],
      row['provider'],
    ]);
    final temperature = row['temperature'];
    final topP = row['topP'];
    final maxTokens = row['maxTokens'];
    final topK = preference['top_k'];
    final avatar = _first([preference['emoji'], row['emoji']]);
    final toolPolicy = _row(preference['tools_policy']);
    agents.putIfAbsent(
      id,
      () => {
        'id': id,
        'name': name.isEmpty ? '导入的 Agent' : name,
        'providerId': providers[provider]?['id'] ?? '',
        'model': _first([row['chatModelId'], row['modelId'], row['model']]),
        'systemPrompt': prompt,
        'pinned': preference['pinned'] == true || row['pinned'] == true,
        if (avatar.isNotEmpty &&
            avatar.runes.length <= 16 &&
            !RegExp(r'[\x00-\x20/:\\]').hasMatch(avatar))
          'avatar': 'emoji:$avatar',
        if (temperature is num &&
            temperature.isFinite &&
            temperature >= 0 &&
            temperature <= 2)
          'temperature': temperature,
        if (topP is num && topP >= 0 && topP <= 1) 'topPOverride': topP,
        if (maxTokens is int && maxTokens > 0 && maxTokens <= 200000)
          'maxTokens': maxTokens,
        if (topK is int && topK > 0 && topK <= 1000) 'topKOverride': topK,
        if (preference['tool_choice'] == 'none') 'toolPolicy': 'never',
        if (toolPolicy.values.contains('deny'))
          'disabledTools': [
            for (final entry in toolPolicy.entries)
              if (entry.value == 'deny' && entry.key.trim().isNotEmpty)
                entry.key,
          ],
        'explicitSampling': true,
      },
    );
    for (final alias in [_id(row['id']), sourceId]) {
      if (alias.isNotEmpty) _profiles[alias] = id;
    }
    _retainAgentAssets(id, row);
    if (row['mcpServerIds'] case final List serverIds) {
      for (final server in serverIds.whereType<String>()) {
        if (server.isNotEmpty) (_serverOwners[server] ??= {}).add(id);
      }
    }
    return id;
  }

  void _retainAgentAssets(String owner, _Row row) {
    final theme = _themeDocument(row['orionekoTheme']);
    if (theme.isNotEmpty) themes.putIfAbsent(owner, () => theme);
    final memory = _text(row['orionekoMemory']);
    if (memory.trim().isEmpty) return;
    memories.putIfAbsent(
      owner,
      () => OxMemoryRecord(
        id: _key('memory', owner),
        layer: OxMemoryLayer.l2,
        agentId: owner,
        content: memory,
        updatedAt: exportedAt > 0
            ? DateTime.fromMillisecondsSinceEpoch(
                exportedAt,
                isUtc: true,
              ).toIso8601String()
            : '',
        recallPaused: true,
      ).toJson(),
    );
  }

  void addConversation(_Row row) {
    final current = _rows(row['messages']).toList();
    final threads = _rows(row['threads']).toList();
    final chatbox = source == 'chatbox';
    bool hasContent(Iterable<_Row> messages) => messages.any((message) {
      if (!const {'user', 'assistant', 'system'}.contains(message['role'])) {
        return false;
      }
      final content = _messageContent(message, chatbox: chatbox);
      return content.text.trim().isNotEmpty || content.uploads.isNotEmpty;
    });
    if (!hasContent(current) &&
        !threads.any((thread) => hasContent(_rows(thread['messages'])))) {
      return;
    }
    final name = _first([
      row['title'],
      row['name'],
      row['threadName'],
    ], '导入的对话');
    final sourceId = _first([
      row['id'],
    ], _fingerprint([name, row['createdAt'], current.firstOrNull]));
    final assistant = _first([
      row['orionekoAgentId'],
      row['assistantId'],
      row['copilotId'],
    ]).trim();
    final settings = _row(row['settings']);
    final model = _first([row['chatModelId'], settings['modelId']]);
    final prompt = current
        .where((message) => message['role'] == 'system')
        .map((message) => _messageContent(message, chatbox: chatbox).text)
        .firstWhere((value) => value.trim().isNotEmpty, orElse: () => '');
    // 没有助手标识的旧会话可用完全一致的人设和模型核对归属。
    final matching = assistant.isEmpty && prompt.isNotEmpty
        ? agents.values
              .where(
                (agent) =>
                    agent['systemPrompt'] == prompt &&
                    (model.isEmpty || agent['model'] == model),
              )
              .toList()
        : const <_Row>[];
    final owner =
        _profiles[assistant] ??
        (matching.length == 1 ? matching.single['id'] as String : null) ??
        addProfile({
          ...row,
          ...settings,
          'id': assistant.isEmpty ? 'session:$sourceId' : assistant,
          'name': name,
          'systemPrompt': prompt,
          'modelId': model,
        });
    _retainAgentAssets(owner, row);
    final sets = <String>{};
    for (final thread in [...threads, row]) {
      final raw = _rows(thread['messages']).toList();
      if (raw.isEmpty) continue;
      final ids = raw.map((message) => _id(message['id'])).toList();
      if (ids.every((key) => key.isNotEmpty) && !sets.add(_fingerprint(ids))) {
        continue;
      }
      final threadId = identical(row, thread)
          ? ''
          : _first([thread['id']], _fingerprint(ids));
      final session = _key('session', [sourceId, threadId]);
      if (sessions.containsKey(session)) continue;
      final selected = _selectedRevisions(
        raw,
        _row(thread['versionSelections']),
      );
      final saved = <_Row>[];
      final seen = <String>{};
      var latest = 0;
      final threadStart = _millis(thread['createdAt'] ?? thread['updatedAt']);
      for (final message in selected) {
        final role = message['role'];
        if (role != 'user' && role != 'assistant') continue;
        final content = _messageContent(message, chatbox: chatbox);
        final text = content.text;
        final hasText = text.trim().isNotEmpty;
        if (!hasText && content.uploads.isEmpty) continue;
        final timestamp = _millis(message['timestamp'] ?? message['createdAt']);
        if (timestamp > latest) latest = timestamp;
        final displayTimestamp = timestamp > 0
            ? timestamp
            : threadStart > 0
            ? threadStart
            : exportedAt;
        final key = _key('message', [
          session,
          _first([
            message['id'],
          ], _fingerprint([role, timestamp, text, saved.length])),
        ]);
        if (!seen.add(key)) continue;
        final author = agents[_profiles[_id(message['senderId'])]]?['name'];
        final attachments = [
          for (final (index, upload) in content.uploads.indexed)
            uploads.attachment(
              upload,
              _key('attachment', [key, index]),
              sourceId,
              chatbox: chatbox,
            ),
        ];
        saved.add({
          'id': key,
          'isUser': role == 'user',
          'text': text,
          'rawMarkdown': text,
          'fromTranscript': true,
          if (attachments.isNotEmpty) 'attachments': attachments,
          if (!hasText || message['isStreaming'] == true)
            'historicalOnly': true,
          if (role == 'assistant' && author is String)
            'transcriptAuthor': author,
          'createdAtMs': displayTimestamp,
          'timestampLabel': _label(displayTimestamp),
          'deliveryState': 'sent',
          if (message['modelId'] is String) 'model': message['modelId'],
          if (message['promptTokens'] case final int value when value >= 0)
            'inputTokens': value,
          if (message['completionTokens'] case final int value when value >= 0)
            'outputTokens': value,
          if (message['durationMs'] case final int value when value >= 0)
            'latencyMs': value,
        });
      }
      if (saved.isEmpty) continue;
      final updated = _millis(thread['updatedAt'] ?? thread['createdAt']);
      sessions[session] = {
        'id': session,
        'agentId': owner,
        'title': _first([
          thread['threadName'],
          thread['title'],
          thread['name'],
        ], name),
        'updatedAt': _label(
          updated > 0
              ? updated
              : latest > 0
              ? latest
              : exportedAt,
        ),
        if (model.isNotEmpty) 'modelOverride': model,
      };
      messages[session] = saved;
    }
  }

  List<_Row> servers(Object? value) {
    final decoded = _decoded(value);
    final named = _row(decoded);
    final source = named['mcpServers'] ?? decoded;
    final rows = source is List
        ? _rows(source)
        : named.keys.any(
            (key) => const {'url', 'baseUrl', 'endpoint'}.contains(key),
          )
        ? [named]
        : named.entries.map((entry) => {'id': entry.key, ..._row(entry.value)});
    final records = <String, _Row>{};
    for (final row in rows) {
      final mode = _first([row['transport'], row['type']]).toLowerCase();
      final endpoint = _httpEndpoint(
        _first([row['baseUrl'], row['url'], row['endpoint']]),
      );
      if (endpoint.isEmpty ||
          _id(row['command']).isNotEmpty ||
          const {'stdio', 'sse', 'inmemory'}.contains(mode)) {
        continue;
      }
      final remote = _id(row['id']);
      final id = _key('mcp', remote.isEmpty ? endpoint : remote);
      records.putIfAbsent(
        id,
        () => {
          'id': id,
          'name': _first([row['name']], '导入的 MCP 服务'),
          'endpoint': endpoint,
          'transport': 'streamableHttp',
          'enabled': false,
          if (_serverOwners[remote] case final owners?)
            'agentIds': owners.toList(),
        },
      );
    }
    return records.values.toList();
  }
}

_Row _themeDocument(Object? source) {
  final value = _row(source);
  return {
    for (final key in const {
      'backgroundArgb',
      'background2Argb',
      'backgroundAlpha',
      'backgroundDim',
      'backgroundBlur',
      'gradientIndex',
      'inBubbleArgb',
      'outBubbleArgb',
      'bubbleAlpha',
      'cornerRadius',
      'borderArgb',
      'borderWidth',
      'textArgb',
      'fontScale',
      'lineHeight',
    })
      if (value[key] case final num number when number.isFinite) key: number,
    if (value['amoled'] is bool) 'amoled': value['amoled'],
    if (const {'native', 'custom'}.contains(value['mode']))
      'mode': value['mode'],
    if (const {'solid', 'gradient', 'image'}.contains(value['backgroundMode']))
      'backgroundMode': value['backgroundMode'],
    if (value['bubbleStyle'] case final String style
        when RegExp(r'^[a-zA-Z0-9_-]{1,32}$').hasMatch(style))
      'bubbleStyle': style,
  };
}

_Row _themeFile(_Row theme, {String owner = ''}) {
  final name = owner.isEmpty ? '旧版全局聊天主题.json' : '旧版 Agent 聊天主题.json';
  return {
    'name': name,
    if (owner.isNotEmpty) ...{'ownerId': owner, 'path': name},
    'content': const JsonEncoder.withIndent('  ').convert(theme),
    'utf8Bom': false,
  };
}

({String text, List<_Upload> uploads}) _messageContent(
  _Row message, {
  required bool chatbox,
}) {
  final content = message['content'] ?? message['text'];
  final parts = message['parts'] ?? message['contentParts'] ?? content;
  final text = StringBuffer();
  final uploads = <_Upload>[];
  if (parts is List) {
    for (final part in _rows(parts)) {
      final kind = part['kind'] ?? part['type'];
      if (kind == 'text') {
        text.write(_text(part['payload'] ?? part['text']));
      } else if (kind == 'image' || kind == 'file') {
        final type = kind == 'image'
            ? OxAttachmentKind.image
            : OxAttachmentKind.file;
        final metadata = _row(_decoded(part['payload']));
        uploads.add(_upload(type, metadata.isEmpty ? part : metadata));
      }
    }
  } else if (chatbox) {
    text.write(_text(content));
  } else {
    text.write(_readLegacyUploads(_text(content), uploads));
  }
  if (chatbox) {
    // 旧 Chatbox 的 files 和 pictures 可以与 contentParts 同时出现。
    final seen = {
      for (final upload in uploads)
        (upload.kind, _first([upload.storageKey, upload.reference])),
    };
    for (final (key, kind) in const [
      ('files', OxAttachmentKind.file),
      ('pictures', OxAttachmentKind.image),
    ]) {
      for (final part in _rows(message[key])) {
        final upload = _upload(kind, part);
        final reference = _first([upload.storageKey, upload.reference]);
        if (reference.isEmpty || seen.add((kind, reference))) {
          uploads.add(upload);
        }
      }
    }
  }
  return (text: text.toString(), uploads: uploads);
}

_Upload _upload(OxAttachmentKind kind, _Row metadata) => (
  kind: kind,
  reference: _first([metadata['uri'], metadata['url']]).trim(),
  storageKey: _first([metadata['rawStorageKey'], metadata['storageKey']])
      .trim(),
  name: _first([metadata['name'], metadata['fileName']]).trim(),
  mime: _first([metadata['mime'], metadata['fileType'], metadata['mimeType']])
      .trim(),
);

String _readLegacyUploads(String text, List<_Upload> uploads) {
  final body = StringBuffer();
  var previousBreak = '';
  var openFence = '';
  void readLine(String line, String lineBreak) {
    final fence = _markdownFence.firstMatch(line);
    if (openFence.isNotEmpty) {
      if (fence != null &&
          fence[1]!.startsWith(openFence) &&
          fence[2]!.trim().isEmpty) {
        openFence = '';
      }
    } else if (fence != null &&
        (!fence[1]!.startsWith('`') || !fence[2]!.contains('`'))) {
      openFence = fence[1]!;
    } else if (_legacyImage.firstMatch(line) case final marker?
        when marker[1]!.trim().isNotEmpty) {
      uploads.add(_upload(OxAttachmentKind.image, {'uri': marker[1]}));
      return;
    } else if (_legacyFile.firstMatch(line) case final marker?
        when marker[1]!.trim().isNotEmpty && marker[2]!.trim().isNotEmpty) {
      uploads.add(
        _upload(OxAttachmentKind.file, {
          'uri': marker[1],
          'name': marker[2],
          'mime': marker[3],
        }),
      );
      return;
    }
    body.write(previousBreak);
    body.write(line);
    previousBreak = lineBreak;
  }

  var start = 0;
  for (final lineBreak in _lineBreak.allMatches(text)) {
    readLine(text.substring(start, lineBreak.start), lineBreak[0]!);
    start = lineBreak.end;
  }
  readLine(text.substring(start), '');
  return body.toString();
}

class _ArchiveUploads {
  _ArchiveUploads(this._documents, _Row manifest)
    : _entries = _row(manifest['entries']),
      _kelivoManifest = manifest['format'] == 'kelivo-backup' {
    if (manifest['format'] != 'chatbox-backup') return;
    for (final session in _rows(manifest['sessions'])) {
      _sessionResources[_id(session['id'])] = _strings(session['resourceIds']);
    }
    final ids = <String>{};
    final paths = <String>{};
    for (final row in _rows(manifest['resources'])) {
      final id = _id(row['id']);
      final path = _text(row['path']);
      if (!ids.add(id)) _duplicateIds.add(id);
      if (!paths.add(path)) _duplicatePaths.add(path);
      final sessions = _strings(row['sessionIds']);
      for (final key in _strings(row['originalStorageKeys'])) {
        _byStorageKey[key] = _byStorageKey.containsKey(key)
            ? null
            : (row: row, sessions: sessions);
      }
    }
  }

  final Map<String, Object?> _documents;
  final _Row _entries;
  final bool _kelivoManifest;
  final _sessionResources = <String, Set<String>>{};
  final _byStorageKey = <String, ({_Row row, Set<String> sessions})?>{};
  final _duplicateIds = <String>{};
  final _duplicatePaths = <String>{};

  _Row attachment(
    _Upload upload,
    String id,
    String sessionId, {
    required bool chatbox,
  }) {
    final resource = chatbox ? _chatboxResource(upload, sessionId) : const {};
    final path = chatbox
        ? _assetPath(_text(resource['path']).split('/'), const {'resources'})
        : _kelivoUploadPath(upload.reference);
    final descriptor = chatbox ? resource : _row(_entries[path]);
    final checksum = chatbox
        ? _row(descriptor['checksum'])['value']
        : descriptor['sha256'];
    final size = descriptor[chatbox ? 'size' : 'bytes'];
    final digestValid =
        checksum is String &&
        _sha256Hex.hasMatch(checksum) &&
        size is int &&
        size >= 0;
    final hasEntry =
        path != null &&
        _documents.containsKey(path) &&
        (digestValid || (!chatbox && !_kelivoManifest));
    final mime = [upload.mime, _text(resource['mimeType'])].firstWhere(
      (value) => value.length <= 128 && _mediaType.hasMatch(value),
      orElse: () => '',
    );
    return {
      ...OxChatAttachment(
        id: id,
        name: _attachmentName(upload, path),
        kind: upload.kind,
        mime: mime,
        sizeLabel: '原文件未导入',
      ).toJson(),
      if (hasEntry) 'archiveEntry': path,
      if (hasEntry && digestValid) ...{
        'archiveBytes': size,
        'archiveSha256': checksum,
        if (chatbox) 'archiveEncoding': 'data-url-base64',
      },
    };
  }

  _Row _chatboxResource(_Upload upload, String sessionId) {
    final resource = _byStorageKey[upload.storageKey];
    if (resource == null || !resource.sessions.contains(sessionId)) return {};
    final row = resource.row;
    final id = _id(row['id']);
    final scope = row['scope'];
    final kind = upload.kind == OxAttachmentKind.image
        ? 'image'
        : 'raw-attachment';
    if (id.isEmpty ||
        _duplicateIds.contains(id) ||
        _duplicatePaths.contains(row['path']) ||
        !(_sessionResources[sessionId]?.contains(id) ?? false) ||
        !(scope == 'shared' ||
            (scope == 'session' && resource.sessions.length == 1)) ||
        row['kind'] != kind ||
        row['encoding'] != 'data-url-base64' ||
        _row(row['checksum'])['algorithm'] != 'sha256') {
      return {};
    }
    return row;
  }
}

Set<String> _strings(Object? value) => value is List
    ? value.whereType<String>().where((item) => item.isNotEmpty).toSet()
    : const {};

final _pathSeparator = RegExp(r'[/\\]');

String _attachmentName(_Upload item, String? path) {
  final name = _first([
    item.name,
    path?.split('/').last,
    _referenceName(item.reference),
  ]).split(_pathSeparator).last.trim();
  return _validFileName(name) && name.length <= 255
      ? name
      : item.kind == OxAttachmentKind.image
      ? '导入的图片'
      : '导入的文件';
}

String _referenceName(String reference) {
  if (reference.length > 4096 || reference.toLowerCase().startsWith('data:')) {
    return '';
  }
  try {
    return Uri.parse(reference).pathSegments.lastOrNull ?? '';
  } on FormatException {
    return '';
  } on ArgumentError {
    return '';
  }
}

bool _validFileName(String value) =>
    value.isNotEmpty &&
    value != '.' &&
    value != '..' &&
    !_unsafeFileName.hasMatch(value);

String? _assetPath(List<String> parts, Set<String> roots) =>
    parts.length >= 2 &&
        roots.contains(parts.first) &&
        parts.every(_validFileName)
    ? parts.join('/')
    : null;

List<String>? _uriPathParts(String encoded) {
  if (encoded.contains('?') || encoded.contains('#')) return null;
  try {
    final parts = encoded.split('/').map(Uri.decodeComponent).toList();
    return parts.every(_validFileName) ? parts : null;
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
}

final _fileUri = RegExp(r'^file://(?:localhost)?/', caseSensitive: false);
final _windowsDrive = RegExp(r'^[a-zA-Z]:[/\\]');
const _bundle = r'(?:com\.psyche\.kelivo|psyche\.kelivo)';
const _containerId = r'[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}';
const _iosDocuments = r'(?:Documents|Library/Application Support/kelivo-data)/';
final _legacyKelivoRoots = [
  for (final pattern in [
    r'^/(?:data/user/\d+|data/data)/'
        '$_bundle'
        r'/(?:app_flutter|files)/',
    r'^/storage/emulated/\d+/Android/data/'
        '$_bundle'
        r'/files/',
    r'^/var/mobile/Containers/Data/Application/'
        '$_containerId/$_iosDocuments',
    r'^/Users/[^/]+/Library/Developer/CoreSimulator/Devices/'
        '$_containerId/data/Containers/Data/Application/$_containerId/$_iosDocuments',
    r'^/Users/[^/]+/Library/Containers/'
        '$_bundle'
        r'/Data/Documents/',
    r'^/(?:Users/[^/]+/Library/Application Support|home/[^/]+/\.local/share)/'
        '$_bundle/',
    r'^[a-z]:/Users/[^/]+/AppData/(?:Local|Roaming)/(?:com\.psyche/)?kelivo/',
  ])
    RegExp(pattern, caseSensitive: false),
];

String? _kelivoUploadPath(String reference) {
  if (reference.isEmpty || reference.length > 4096) return null;
  if (reference.startsWith(_kelivoFilePrefix)) {
    final parts = _uriPathParts(reference.substring(_kelivoFilePrefix.length));
    return parts == null ? null : _assetPath(parts, _uploadRoots);
  }
  final relative = _assetPath(reference.split('/'), _uploadRoots);
  if (relative != null) return relative;

  // 旧绝对路径只识别 Kelivo 自身的应用目录，且保留根目录后的完整层级。
  var value = reference;
  if (_fileUri.firstMatch(value) case final prefix?) {
    final parts = _uriPathParts(value.substring(prefix.end));
    if (parts == null) return null;
    final decoded = parts.join('/');
    value = _windowsDrive.hasMatch(decoded) ? decoded : '/$decoded';
  }
  if (_windowsDrive.hasMatch(value)) value = value.replaceAll('\\', '/');
  final parts = (value.startsWith('/') ? value.substring(1) : value).split('/');
  if (!parts.every(_validFileName)) return null;
  for (final root in _legacyKelivoRoots) {
    if (root.firstMatch(value) case final prefix?) {
      final tail = value.substring(prefix.end).split('/');
      tail[0] = tail[0].toLowerCase();
      return _assetPath(tail, _uploadRoots);
    }
  }
  return null;
}

Iterable<_Row> _selectedRevisions(List<_Row> rows, _Row choices) {
  if (rows.every((row) => _id(row['groupId']).isEmpty)) return rows;
  final groups = <Object, _Row>{};
  int version(_Row row) => row['version'] is int ? row['version'] as int : 0;
  for (final (index, row) in rows.indexed) {
    final group = _first([row['groupId'], row['id']]);
    final key = group.isEmpty ? index : group;
    final old = groups[key];
    final chosen = choices[group];
    if (old == null ||
        version(row) == chosen ||
        (version(old) != chosen && version(row) >= version(old))) {
      groups[key] = row;
    }
  }
  return groups.values;
}

List<_Row> _skills(Map<String, Object?> documents) {
  final skills = <String, _Row>{};
  for (final entry in documents.entries) {
    if (!_skillEntry.hasMatch(entry.key) || entry.value is! String) continue;
    var body = entry.value as String;
    final bom = body.startsWith('\ufeff');
    if (bom) body = body.substring(1);
    try {
      final parsed = OxSkillDocument.parse(
        OxWorkspaceFile(path: 'SKILL.md', content: body, utf8Bom: bom),
      );
      skills.putIfAbsent(
        parsed.name,
        () => parsed.copyWith(enabled: false).toJson(),
      );
    } on FormatException {
      // 跳过缺少有效技能文档的条目。
    }
  }
  return skills.values.toList();
}
