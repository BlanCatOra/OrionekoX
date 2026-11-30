import 'dart:convert';
import 'dart:io';

import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/harness/harness_digest.dart';
import 'package:orionekox/core/services/providers/ox_provider_registry.dart';
import 'package:orionekox/core/services/tools/ox_mcp_server_config.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart'
    show OxAttachmentKind, OxChatAttachment, OxChatSessionMeta;
import 'package:sqlite3/sqlite3.dart';

/// 转换已解包的 RikkaHub 设置及可选 SQLite 快照，返回备份的 data 段。
///
/// 调用方负责限制设置文件大小、暂存独立数据库快照和经凭据库提交结果。
/// 附件的 archiveEntry 是待处理的备份条目名，提交前需移除或绑定受管文件。
/// 图像头像需要调用方另行校验和导入。
Map<String, dynamic> oxConvertRikkaBackup(
  Map<String, dynamic> settings, {
  File? database,
}) {
  if (!settings.keys.any(
    const {'assistants', 'providers', 'mcpServers'}.contains,
  )) {
    throw const FormatException('找不到 RikkaHub 备份设置。');
  }
  final profiles = _RikkaProfiles(settings);
  final sessions = <Map<String, dynamic>>[];
  final messages = <String, List<Map<String, dynamic>>>{};
  if (database != null) {
    final history = _readHistory(database, profiles.modelNames);
    for (final conversation in history) {
      final agent = profiles.agentFor(conversation.assistant);
      final rows = conversation.orderedMessages();
      final model = profiles.modelFor(conversation.model);
      final override = model?.provider.id == agent.providerId
          ? model?.name
          : null;
      final latest = rows.fold(conversation.updated, (time, row) {
        final created = row['createdAtMs'] as int;
        return created > time ? created : time;
      });
      sessions.add(
        OxChatSessionMeta(
          id: conversation.id,
          agentId: agent.id,
          title: conversation.title.isEmpty
              ? 'RikkaHub 对话'
              : conversation.title,
          updatedAt: _timeLabel(latest),
          modelOverride: override ?? '',
        ).toJson(),
      );
      messages[conversation.id] = rows;
    }
  }
  return {
    'agents': profiles.agents.values.map((row) => row.toJson()).toList(),
    'providers': profiles.providers.values.map((row) => row.toJson()).toList(),
    if (database != null) 'chatSessions': sessions,
    if (database != null) 'chatMessages': messages,
    if (profiles.mcp.isNotEmpty) 'mcpServers': profiles.mcp,
  };
}

const _maxDatabaseBytes = 160 * 1024 * 1024;
const _maxConversations = 2500;
const _maxNodes = 50000;
const _maxNodeBytes = 4 * 1024 * 1024;
const _maxSerializedNodes = 48 * 1024 * 1024;
const _invalidDatabase = FormatException('无法读取 RikkaHub 聊天数据库，请选择完整的备份。');
const _invalidRow = FormatException('RikkaHub 聊天数据库中的会话或消息记录无效。');
const _tooLarge = FormatException('RikkaHub 备份中的记录超过导入上限，请分批导出。');

String _text(Object? value) => value is String ? value : '';
String _trim(Object? value) => _text(value).trim();
Map<String, dynamic> _map(Object? value) =>
    value is Map<String, dynamic> ? value : const {};

Iterable<Map<String, dynamic>> _profiles(Object? value, int limit) {
  if (value == null) return const [];
  if (value is! List) throw const FormatException('RikkaHub 备份设置中的列表无效。');
  if (value.length > limit) throw _tooLarge;
  return value.whereType<Map<String, dynamic>>();
}

int? _number(Object? value) => switch (value) {
  int number => number,
  String number when number.length <= 20 => int.tryParse(number),
  _ => null,
};

double? _sampling(Object? value, double max) =>
    value is num && value >= 0 && value <= max ? value.toDouble() : null;

final _safeId = RegExp(r'^[A-Za-z0-9_-]{1,128}$');
String _sourceId(Object? value, {bool chat = false}) {
  final id = _trim(value);
  if (id.isEmpty || id.length > 256 || id.contains('\u0000')) {
    throw chat ? _invalidRow : const FormatException('RikkaHub 备份中的配置标识无效。');
  }
  return id;
}

String _digest(List<String> scope) =>
    OxHarnessDigest.sha256Hex(jsonEncode(scope));

String _agentId(String source) => _safeId.hasMatch(source)
    ? 'rikka_$source'
    : 'rikka-agent-${_digest([source])}';

String _type(Object? raw) =>
    _trim(raw).split(RegExp(r'[.$]')).last.toLowerCase();

class _RikkaProfiles {
  _RikkaProfiles(Map<String, dynamic> settings) {
    final defaultModel = _trim(settings['chatModelId']);
    for (final row in _profiles(settings['providers'], 256)) {
      _addProvider(row, defaultModel);
    }
    final mcpAgents = <String, Set<String>>{};
    for (final row in _profiles(settings['assistants'], 1024)) {
      final source = _sourceId(row['id']);
      if (agents.containsKey(source)) {
        throw const FormatException('RikkaHub 备份包含重复的助手标识。');
      }
      final requested = _trim(row['chatModelId']);
      final selected = modelFor(requested.isEmpty ? defaultModel : requested);
      final binding = selected == null
          ? null
          : _assistantProvider(row, source, selected);
      final name = _trim(row['name']);
      final avatar = _map(row['avatar']);
      final emoji = _type(avatar['type']) == 'emoji'
          ? _trim(avatar['content'])
          : _trim(avatar['emoji']);
      final displayName = name.isEmpty ? 'RikkaHub 助手' : name;
      final opener = _opener(row['presetMessages']);
      final tokens = _number(row['maxTokens']);
      agents[source] = OxAgentSummary(
        id: _agentId(source),
        name: displayName,
        avatar: emoji.isNotEmpty && emoji.runes.length <= 16
            ? 'emoji:$emoji'
            : '',
        providerId: binding?.id ?? oxLegacyOfflineProviderId,
        model:
            selected?.name ??
            modelNames[requested.isEmpty ? defaultModel : requested] ??
            '',
        systemPrompt: _text(row['systemPrompt']),
        temperature: _sampling(row['temperature'], 2),
        topPOverride: _sampling(row['topP'], 1),
        maxTokens: tokens != null && tokens > 0 ? tokens : null,
        characterCardJson: opener.isEmpty
            ? ''
            : jsonEncode({
                'version': 2,
                'data': {'name': displayName, 'first_mes': opener},
              }),
      );
      if (row['mcpServers'] case final List ids when ids.length <= 256) {
        for (final id in ids.whereType<String>()) {
          (mcpAgents[id] ??= {}).add(_agentId(source));
        }
      }
    }
    final mcpIds = <String>{};
    for (final row in _profiles(settings['mcpServers'], 256)) {
      if (_type(row['type']) != 'streamable_http') continue;
      final endpoint = OxMcpServerConfig.parseRemoteEndpoint(_trim(row['url']));
      if (endpoint == null) continue;
      final common = _map(row['commonOptions']);
      final oauth = _map(common['oauth']);
      if (oauth['enabled'] == true || _trim(oauth['accessToken']).isNotEmpty) {
        continue;
      }
      final headers = _headers(common['headers'] ?? row['headers']);
      if (!OxMcpServerConfig.canConnectRemote(endpoint, headers)) continue;
      final source = _trim(row['id']);
      final id = 'rikka-mcp-${_digest([source, endpoint.toString()])}';
      if (!mcpIds.add(id)) continue;
      final name = _trim(common['name'] ?? row['name']);
      mcp.add(
        OxMcpServerConfig(
          id: id,
          name: name.isEmpty ? 'RikkaHub MCP' : name,
          command: '',
          transport: OxMcpTransport.streamableHttp,
          endpoint: endpoint.toString(),
          headers: headers,
          enabled: false,
          agentIds: mcpAgents[source] ?? const {},
        ).toJson(),
      );
    }
  }

  final agents = <String, OxAgentSummary>{};
  final providers = <String, OxProviderConfig>{};
  final mcp = <Map<String, dynamic>>[];
  final modelNames = <String, String>{};
  final _models = <String, _RikkaModel>{};
  final _aliases = <String, _RikkaModel?>{};
  var _modelCount = 0;

  _RikkaModel? modelFor(String value) => _models[value] ?? _aliases[value];

  OxAgentSummary agentFor(String source) => agents.putIfAbsent(
    source,
    () => OxAgentSummary(
      id: _agentId(source),
      name: 'RikkaHub 旧会话助手',
      providerId: oxLegacyOfflineProviderId,
    ),
  );

  void _addProvider(Map<String, dynamic> row, String defaultModel) {
    final route = _route(row);
    final source = _trim(row['id']);
    final usable = route == null ? null : _providerId(source, route);
    if (usable != null && providers.containsKey(usable)) {
      throw const FormatException('RikkaHub 备份包含重复的服务商配置。');
    }
    final ordinary = <String, OxModelCapabilities>{};
    final ordinaryIds = <String, String>{};
    for (final model in _profiles(row['models'], 2048)) {
      if (++_modelCount > 8192) throw _tooLarge;
      final name = _trim(model['modelId']);
      if (name.isEmpty) continue;
      final modelId = _sourceId(model['id']);
      if (modelNames.containsKey(modelId)) {
        throw const FormatException('RikkaHub 备份包含重复的模型标识。');
      }
      modelNames[modelId] = name;
      if (_type(model['type']) == 'embedding') continue;
      final overwrite = _map(model['providerOverwrite']);
      final effective = overwrite.isEmpty ? route : _route(overwrite);
      if (effective == null || row['enabled'] == false) continue;
      final supplemental = _headers(model['customHeaders']);
      final capabilities = _capabilities(model, name);
      if (overwrite.isEmpty && supplemental.isEmpty) {
        ordinary[name] = capabilities;
        ordinaryIds[modelId] = name;
      } else {
        final headers = {...effective.headers, ...supplemental};
        final profile = _makeProvider(
          _providerId(source, effective, ['model', modelId]),
          effective,
          headers,
          {name: capabilities},
          name,
        );
        providers[profile.id] = profile;
        _bind(modelId, name, profile);
      }
    }
    if (route != null && usable != null) {
      final profile = _makeProvider(
        usable,
        route,
        route.headers,
        ordinary,
        ordinaryIds[defaultModel] ?? ordinary.keys.firstOrNull ?? '',
      );
      providers[usable] = profile;
      for (final item in ordinaryIds.entries) {
        _bind(item.key, item.value, profile);
      }
    }
  }

  void _bind(String id, String name, OxProviderConfig provider) {
    final binding = (name: name, provider: provider);
    _models[id] = binding;
    if (!_aliases.containsKey(name)) {
      _aliases[name] = binding;
    } else {
      _aliases[name] = null;
    }
  }

  OxProviderConfig _assistantProvider(
    Map<String, dynamic> row,
    String assistant,
    _RikkaModel model,
  ) {
    final supplemental = _headers(row['customHeaders']);
    final effort = switch (_type(row['reasoningLevel'])) {
      'off' || 'none' => 'none',
      'minimal' => 'minimal',
      'low' => 'low',
      'medium' => 'medium',
      'high' => 'high',
      'max' => 'max',
      _ => 'auto',
    };
    final provider = model.provider;
    if (supplemental.isEmpty && effort == 'auto') return provider;
    final id =
        'rikka-provider-${_digest([provider.id, 'assistant', assistant])}';
    final headers = {...provider.customHeaders, ...supplemental};
    final result = _makeProvider(
      id,
      (
        endpoint: provider.endpoint,
        protocol: provider.protocol,
        name: provider.name,
        key: provider.apiKey,
        headers: provider.customHeaders,
      ),
      headers,
      provider.modelCapabilities,
      model.name,
      effort: effort,
    );
    providers[id] = result;
    return result;
  }
}

typedef _RikkaModel = ({String name, OxProviderConfig provider});
typedef _Route = ({
  String endpoint,
  String protocol,
  String name,
  String key,
  Map<String, String> headers,
});

String _providerId(
  String source,
  _Route route, [
  List<String> variant = const [],
]) =>
    'rikka-provider-${_digest([source, route.endpoint, route.protocol, ...variant])}';

_Route? _route(Map<String, dynamic> row) {
  final kind = _type(row['type']);
  final openAi = kind.isEmpty || kind == 'openai';
  final responses = row['useResponseApi'] == true;
  final (protocol, fallback, suffix) = switch (kind) {
    '' || 'openai' => (
      responses ? 'openai-responses' : 'openai',
      'https://api.openai.com/v1',
      responses ? '/responses' : '/chat/completions',
    ),
    'claude' ||
    'anthropic' => ('anthropic', 'https://api.anthropic.com/v1', ''),
    'google' || 'gemini'
        when row['vertexAI'] != true &&
            row['useServiceAccount'] != true &&
            row['useInteractionsApi'] != true =>
      ('gemini', 'https://generativelanguage.googleapis.com/v1beta', ''),
    _ => ('', '', ''),
  };
  if (protocol.isEmpty || row['enabled'] == false) return null;
  var endpoint = (_trim(row['baseUrl'] ?? fallback))
      .replaceFirst(RegExp(r'/+$'), '');
  final uri = Uri.tryParse(endpoint);
  if (uri == null ||
      !{'http', 'https'}.contains(uri.scheme) ||
      uri.host.isEmpty ||
      uri.authority.contains('@') ||
      uri.hasQuery ||
      uri.hasFragment ||
      endpoint.contains(RegExp(r'[\s\x00-\x1f\x7f]'))) {
    return null;
  }
  if (openAi) {
    final configured = _trim(
      row[responses ? 'responsesPath' : 'chatCompletionsPath'],
    );
    final actual = '$endpoint${configured.isEmpty ? suffix : configured}';
    if (actual != OxProviderRegistry.resolve(protocol).chatUrl(endpoint)) {
      if (!configured.startsWith('/') ||
          configured.contains(RegExp(r'[\s?#\\]')) ||
          actual != OxProviderRegistry.resolve(protocol).chatUrl(actual)) {
        return null;
      }
      endpoint = actual;
    }
  }
  final name = _trim(row['name']);
  return (
    endpoint: endpoint,
    protocol: protocol,
    name: name.isEmpty ? 'RikkaHub 服务商' : name,
    key: _text(row['apiKey']),
    headers: _headers(row['customHeaders']),
  );
}

OxProviderConfig _makeProvider(
  String id,
  _Route route,
  Map<String, String> headers,
  Map<String, OxModelCapabilities> models,
  String selected, {
  String effort = 'auto',
}) => OxProviderConfig(
  id: id,
  name: route.name,
  endpoint: route.endpoint,
  protocol: route.protocol,
  apiKey: route.key,
  authType: headers.containsKey('authorization') ? 'custom' : '',
  customHeaders: headers,
  models: models.keys.toList(),
  modelCapabilities: models,
  selectedModel: selected,
  reasoningEffort: effort,
  isCustom: true,
  userAdded: true,
);

OxModelCapabilities _capabilities(Map<String, dynamic> model, String name) {
  final abilities = model['abilities'];
  final input = model['inputModalities'];
  return OxModelCapabilities.inferForModel(name).copyWith(
    supportsTools: abilities is List
        ? abilities.map(_type).contains('tool')
        : null,
    supportsThinking: abilities is List
        ? abilities.map(_type).contains('reasoning')
        : null,
    supportsVision: input is List ? input.map(_type).contains('image') : null,
  );
}

final _headerName = RegExp(r"^[!#$%&'*+.^_`|~0-9A-Za-z-]+$");
final _headerControl = RegExp(r'[\x00-\x1f\x7f]');
Map<String, String> _headers(Object? raw) {
  final values = <String, String>{};
  void add(Object? key, Object? value) {
    final name = _trim(key).toLowerCase();
    if (name.length > 128 ||
        !_headerName.hasMatch(name) ||
        value is! String ||
        value.length > 16384 ||
        _headerControl.hasMatch(value)) {
      return;
    }
    values[name] = value;
  }

  if (raw is Map) {
    if (raw.length > 128) throw _tooLarge;
    raw.forEach(add);
  } else if (raw is List) {
    if (raw.length > 128) throw _tooLarge;
    for (final item in raw) {
      switch (item) {
        case [final key, final value]:
          add(key, value);
        case final Map entry:
          add(
            entry['key'] ?? entry['name'] ?? entry['first'],
            entry['value'] ?? entry['second'],
          );
      }
    }
  }
  return values;
}

String _opener(Object? raw) {
  if (raw is! List) return '';
  for (final item in raw.take(128).whereType<Map<String, dynamic>>()) {
    if (_type(item['role']) != 'assistant') continue;
    if (item['parts'] case final List parts) {
      for (final part in parts.take(128).whereType<Map<String, dynamic>>()) {
        if (_type(part['type']) case '' || 'text') {
          final text = _trim(part['text'] ?? part['content']);
          if (text.isNotEmpty) {
            return String.fromCharCodes(text.runes.take(4000));
          }
        }
      }
    }
  }
  return '';
}

class _RikkaConversation {
  _RikkaConversation({
    required String sourceId,
    required this.assistant,
    required this.title,
    required this.created,
    required this.updated,
    required this.model,
  }) : id = 'rikka-chat-${_digest([sourceId])}';

  final String id, assistant, title, model;
  final int created, updated;
  final nodes = <String, ({int order, Map<String, dynamic>? message})>{};

  void add(String sourceId, int index, Map<String, dynamic>? message) {
    if (nodes.containsKey(sourceId)) throw _invalidRow;
    nodes[sourceId] = (order: index, message: message);
  }

  List<Map<String, dynamic>> orderedMessages() {
    final items = nodes.entries.toList()
      ..sort((left, right) {
        final order = left.value.order.compareTo(right.value.order);
        return order == 0 ? left.key.compareTo(right.key) : order;
      });
    return [for (final entry in items) ?entry.value.message];
  }
}

List<_RikkaConversation> _readHistory(
  File file,
  Map<String, String> modelNames,
) {
  try {
    if (FileSystemEntity.typeSync(file.path, followLinks: false) !=
        FileSystemEntityType.file) {
      throw _invalidDatabase;
    }
    final size = file.lengthSync();
    if (size > _maxDatabaseBytes) throw _tooLarge;
    if (size < 100) throw _invalidDatabase;
    final wal = File('${file.path}-wal');
    final walType = FileSystemEntity.typeSync(wal.path, followLinks: false);
    if (walType != FileSystemEntityType.notFound &&
        (walType != FileSystemEntityType.file || wal.lengthSync() > 0)) {
      throw const FormatException('RikkaHub 聊天数据库包含未合并的日志，请重新导出备份。');
    }
    final db = sqlite3.open(
      file.absolute.uri.replace(queryParameters: {'immutable': '1'}).toString(),
      mode: OpenMode.readOnly,
      uri: true,
    );
    try {
      db.execute('PRAGMA trusted_schema=OFF');
      db.execute('PRAGMA query_only=ON');
      db.execute('PRAGMA temp_store=MEMORY');
      return _readTables(db, modelNames);
    } finally {
      db.close();
    }
  } on FileSystemException {
    throw _invalidDatabase;
  } on SqliteException {
    throw _invalidDatabase;
  }
}

// 仅从普通表读取实际列，避免执行来源数据库的视图、虚表或生成列表达式。
Set<String> _tableColumns(Database db, String table) {
  final schemas = db.select('PRAGMA main.table_list("$table")');
  if (!schemas.any(
    (row) =>
        row['schema'] == 'main' &&
        _text(row['name']).toLowerCase() == table &&
        row['type'] == 'table',
  )) {
    return const {};
  }
  return db
      .select('PRAGMA main.table_xinfo("$table")')
      .where((row) => row['hidden'] == 0)
      .map((row) => _text(row['name']).toLowerCase())
      .toSet();
}

Iterable<Row> _rows(Database db, String sql, List<Object?> params) sync* {
  final statement = db.prepare(sql);
  try {
    final cursor = statement.selectCursor(params);
    while (cursor.moveNext()) {
      yield cursor.current;
    }
  } finally {
    statement.close();
  }
}

String _boundedColumn(String column, int limit) =>
    'CASE WHEN length(CAST($column AS BLOB)) <= $limit THEN $column END AS $column';

List<_RikkaConversation> _readTables(
  Database db,
  Map<String, String> modelNames,
) {
  final metadata = _tableColumns(db, 'conversationentity');
  final split = _tableColumns(db, 'message_node');
  if (!metadata.containsAll(const {'id', 'assistant_id', 'create_at'}) ||
      (!metadata.contains('nodes') && split.isEmpty) ||
      (split.isNotEmpty &&
          !split.containsAll(const {
            'id',
            'conversation_id',
            'node_index',
            'messages',
            'select_index',
          }))) {
    throw const FormatException('无法识别 RikkaHub 备份的会话和消息表。');
  }
  final conversationColumns = [
    _boundedColumn('id', 1024),
    _boundedColumn('assistant_id', 1024),
    'create_at',
    if (metadata.contains('title')) _boundedColumn('title', 16384),
    if (metadata.contains('update_at')) 'update_at',
    if (metadata.contains('config')) _boundedColumn('config', 32768),
  ].join(',');
  final conversations = <String, _RikkaConversation>{};
  for (final row in _rows(
    db,
    'SELECT $conversationColumns FROM main.conversationentity LIMIT ?',
    [_maxConversations + 1],
  )) {
    if (conversations.length == _maxConversations) throw _tooLarge;
    final source = _sourceId(row['id'], chat: true);
    if (conversations.containsKey(source)) throw _invalidRow;
    final created = _time(row['create_at']);
    final updated = _time(row['update_at']);
    final config = _trim(row['config']);
    conversations[source] = _RikkaConversation(
      sourceId: source,
      assistant: _sourceId(row['assistant_id'], chat: true),
      title: _trim(row['title']),
      created: created,
      updated: updated >= created ? updated : created,
      model: config.isEmpty ? '' : _trim(_map(_decode(config))['chatModelId']),
    );
  }

  var remainingNodes = _maxNodes;
  var remainingJsonBytes = _maxSerializedNodes;
  List<Object?> decodeList(Object? raw, Object? bytes) {
    if (bytes is int && bytes > _maxNodeBytes) throw _tooLarge;
    if (raw is! String || bytes is! int || bytes < 0) throw _invalidRow;
    remainingJsonBytes -= bytes;
    if (remainingJsonBytes < 0) throw _tooLarge;
    final value = _decode(raw);
    if (value is! List) throw _invalidRow;
    return value;
  }

  void addNode(
    _RikkaConversation conversation,
    String source,
    int order,
    List<Object?> variants,
    int selected,
  ) {
    if (--remainingNodes < 0) throw _tooLarge;
    if (variants.isEmpty) {
      conversation.add(source, order, null);
      return;
    }
    final value =
        variants[selected >= 0 && selected < variants.length ? selected : 0];
    if (value is! Map<String, dynamic>) throw _invalidRow;
    final id = 'rikka-message-${_digest([conversation.id, source])}';
    conversation.add(
      source,
      order,
      _message(
        id,
        value,
        modelNames,
        conversation.created == 0 ? 0 : conversation.created + order,
      ),
    );
  }

  if (split.isNotEmpty) {
    final columns = [
      _boundedColumn('id', 1024),
      _boundedColumn('conversation_id', 1024),
      'node_index',
      'select_index',
      'length(CAST(messages AS BLOB)) AS bytes',
      'CASE WHEN length(CAST(messages AS BLOB)) <= ? THEN messages END AS messages',
    ].join(',');
    var read = 0;
    for (final row in _rows(
      db,
      'SELECT $columns FROM main.message_node LIMIT ?',
      [_maxNodeBytes, _maxNodes + 1],
    )) {
      if (++read > _maxNodes) throw _tooLarge;
      final conversation =
          conversations[_sourceId(row['conversation_id'], chat: true)];
      if (conversation == null) continue;
      final source = _sourceId(row['id'], chat: true);
      final order = _number(row['node_index']);
      if (order == null || order < 0 || order > 1000000000) throw _invalidRow;
      addNode(
        conversation,
        source,
        order,
        decodeList(row['messages'], row['bytes']),
        _number(row['select_index']) ?? 0,
      );
    }
  }

  if (metadata.contains('nodes')) {
    // 早期版本把 MessageNode 列表保存在会话列中。
    final inline = db.prepare(
      'SELECT length(CAST(nodes AS BLOB)) AS bytes, '
      'CASE WHEN length(CAST(nodes AS BLOB)) <= ? THEN nodes END AS nodes '
      'FROM main.conversationentity WHERE id = ? LIMIT 1',
    );
    try {
      for (final entry in conversations.entries) {
        final conversation = entry.value;
        if (conversation.nodes.isNotEmpty) continue;
        final row = inline.select([_maxNodeBytes, entry.key]).single;
        if (row['nodes'] == null && row['bytes'] == null) continue;
        final nodes = decodeList(row['nodes'], row['bytes']);
        for (final (order, item) in nodes.indexed) {
          if (item is! Map<String, dynamic> || item['messages'] is! List) {
            throw _invalidRow;
          }
          final source = _trim(item['id']);
          addNode(
            conversation,
            source.isEmpty ? 'index:$order' : _sourceId(source, chat: true),
            order,
            item['messages'] as List,
            _number(item['selectIndex']) ?? 0,
          );
        }
      }
    } finally {
      inline.close();
    }
  }
  return conversations.values.toList()..sort((left, right) {
    final date = right.updated.compareTo(left.updated);
    return date == 0 ? left.id.compareTo(right.id) : date;
  });
}

Object? _decode(String value) {
  try {
    return jsonDecode(value);
  } on FormatException {
    throw _invalidRow;
  }
}

int _time(Object? value) {
  final epoch =
      _number(value) ??
      (value is String && value.length <= 64
          ? DateTime.tryParse(value)?.millisecondsSinceEpoch
          : null);
  return epoch != null && epoch > 0 && epoch <= 8640000000000000 ? epoch : 0;
}

String _timeLabel(int milliseconds) {
  if (milliseconds == 0) return 'RikkaHub 历史记录';
  final local = DateTime.fromMillisecondsSinceEpoch(milliseconds);
  return local.toIso8601String().replaceFirst('T', ' ').split('.').first;
}

Map<String, dynamic>? _message(
  String id,
  Map<String, dynamic> value,
  Map<String, String> modelNames,
  int fallbackTime,
) {
  final role = _type(value['role']);
  if (!const {'user', 'assistant', 'system', 'tool'}.contains(role)) {
    return null;
  }
  final parts = value['parts'];
  final text = <String>[];
  final reasoning = <String>[];
  final attachments = <Map<String, dynamic>>[];
  if (parts is List) {
    if (parts.length > 4096) throw _tooLarge;
    for (final (index, raw) in parts.indexed) {
      if (raw is! Map<String, dynamic>) continue;
      final kind = _type(raw['type']);
      switch (kind) {
        case '' || 'text':
          final content = _text(raw['text'] ?? raw['content']);
          if (content.isNotEmpty) text.add(content);
        case 'reasoning':
          final content = _text(raw['reasoning'] ?? raw['text']);
          if (content.isNotEmpty) reasoning.add(content);
        case 'image' || 'audio' || 'video' || 'document':
          attachments.add(_attachment(id, index, kind, raw));
      }
    }
  } else {
    final plain = _text(value['content'] ?? value['text']);
    if (plain.isNotEmpty) text.add(plain);
  }
  final body = text.join('\n');
  if (body.trim().isEmpty && reasoning.isEmpty && attachments.isEmpty) {
    return null;
  }
  final actualTime = _time(value['createdAt'] ?? value['created_at']);
  final at = actualTime == 0 ? _time(fallbackTime) : actualTime;
  final snapshot = _map(value['modelSnapshot']);
  final model = _trim(snapshot['modelId']);
  final modelName = model.isNotEmpty
      ? model
      : modelNames[_trim(value['modelId'])];
  final usage = _map(value['usage']);
  return {
    'id': id,
    'isUser': role == 'user',
    'fromTranscript': true,
    'historicalOnly': role == 'system' || role == 'tool' || body.trim().isEmpty,
    if (role == 'system') 'transcriptAuthor': '系统',
    if (role == 'tool') 'transcriptAuthor': '工具',
    'text': body,
    'rawMarkdown': body,
    if (reasoning.isNotEmpty) 'thinkingText': reasoning.join('\n'),
    if (attachments.isNotEmpty) 'attachments': attachments,
    if (modelName != null && modelName.isNotEmpty) 'model': modelName,
    if (_number(usage['promptTokens']) case final int count when count >= 0)
      'inputTokens': count,
    if (_number(usage['completionTokens']) case final int count when count >= 0)
      'outputTokens': count,
    if (_number(value['generationTimeMs']) case final int elapsed
        when elapsed >= 0)
      'latencyMs': elapsed,
    'createdAtMs': at,
    'timestampLabel': _timeLabel(at),
    'deliveryState': 'sent',
  };
}

Map<String, dynamic> _attachment(
  String id,
  int index,
  String type,
  Map<String, dynamic> source,
) {
  final kind = switch (type) {
    'image' => OxAttachmentKind.image,
    'audio' => OxAttachmentKind.audio,
    _ => OxAttachmentKind.file,
  };
  final uri = Uri.tryParse(_trim(source['url']));
  final local =
      uri != null && (uri.scheme == 'file' || uri.scheme == 'content');
  final rawName = _trim(source['fileName']);
  final candidate = rawName.isEmpty && local
      ? uri.pathSegments.lastOrNull ?? ''
      : rawName;
  final name = candidate.split(RegExp(r'[/\\]')).last;
  final mime = _trim(source['mime']);
  final attachment = OxChatAttachment(
    id: 'rikka-attachment-${_digest([id, index.toString()])}',
    name: name.isEmpty || name.length > 256 || _headerControl.hasMatch(name)
        ? 'RikkaHub 附件'
        : name,
    kind: kind,
    mime: mime.length <= 128 && !_headerControl.hasMatch(mime) ? mime : '',
    sizeLabel: '原文件未导入',
  ).toJson();
  if (_archiveUpload(uri) case final entry?) attachment['archiveEntry'] = entry;
  return attachment;
}

String? _archiveUpload(Uri? uri) {
  if (uri == null ||
      uri.scheme != 'file' ||
      uri.authority.isNotEmpty ||
      !uri.path.startsWith('/') ||
      uri.hasQuery ||
      uri.hasFragment) {
    return null;
  }
  final parts = uri.pathSegments;
  if (parts.length < 3 ||
      parts[parts.length - 3] != 'files' ||
      parts[parts.length - 2] != 'upload') {
    return null;
  }
  final basename = parts.last;
  return basename.isEmpty ||
          basename == '.' ||
          basename == '..' ||
          basename.length > 255 ||
          _headerControl.hasMatch(basename) ||
          basename.contains('/') ||
          basename.contains('\\')
      ? null
      : 'upload/$basename';
}
