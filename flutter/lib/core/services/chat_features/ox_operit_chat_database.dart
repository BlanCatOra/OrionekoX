part of 'ox_chat_transcript_import.dart';

typedef _StoredChat = ({
  String id,
  String title,
  List<Map<String, Object?>> messages,
});

class _StoredMessage {
  _StoredMessage(this.base);
  final Map<String, Object?> base;
  final variants = <Map<String, Object?>>[];
  int get selected => base['selectedVariantIndex'] as int;
  Map<String, Object?>? get displayed =>
      selected == 0 ? base : variants.firstOrNull;
}

List<OxImportedTranscript> _readOperitDatabase(File file) {
  final db = sqlite3.open(file.path, mode: OpenMode.readOnly);
  try {
    db.execute('PRAGMA trusted_schema=OFF');
    db.execute('PRAGMA query_only=ON');
    db.execute('PRAGMA temp_store=MEMORY');
    final version = db.userVersion;
    final parts = version >= 27 && version <= 30;
    if (!parts && version != 21) {
      throw const FormatException(
        '请选择 Operit Room 第 21 版或 Operit2 第 27 至 30 版聊天数据库。',
      );
    }
    _requireTable(db, 'chats', const {
      'id',
      'title',
      'updatedAt',
      'pinned',
      'displayOrder',
      'createdAt',
    });
    _requireTable(db, 'messages', {
      'messageId',
      'chatId',
      'sender',
      'timestamp',
      'orderIndex',
      'roleName',
      'selectedVariantIndex',
      'displayMode',
      if (!parts) 'content',
    });
    _requireTable(db, 'message_variants', {
      'chatId',
      'messageTimestamp',
      'variantIndex',
      'roleName',
      if (!parts) 'content',
    });
    if (parts) {
      _requireTable(db, 'message_parts', const {
        'chatId',
        'messageTimestamp',
        'variantIndex',
        'sequence',
        'kind',
        'content',
      });
      _requireTable(db, 'sync_sql_deletions', const {'tableName', 'chatId'});
    }
    return _readChatTables(db, parts: parts);
  } finally {
    db.close();
  }
}

// 不执行来源数据库的视图、虚表或生成列表达式。查询只使用固定表名和列名。
void _requireTable(Database db, String table, Set<String> needed) {
  final ordinary = db
      .select('PRAGMA main.table_list("$table")')
      .any(
        (r) =>
            r['schema'] == 'main' && r['name'] == table && r['type'] == 'table',
      );
  if (ordinary) {
    final columns = db
        .select('PRAGMA main.table_xinfo("$table")')
        .where((r) => r['hidden'] == 0)
        .map((r) => r['name'])
        .toSet();
    if (columns.containsAll(needed)) return;
  }
  throw const FormatException('无法识别 Operit 聊天表，请选择完整的数据库备份。');
}

Iterable<Row> _scanChatRows(Database db, String sql, int limit) sync* {
  final statement = db.prepare('$sql LIMIT ${limit + 1}');
  try {
    final cursor = statement.selectCursor();
    var count = 0;
    while (cursor.moveNext()) {
      if (++count > limit) {
        throw const FormatException('聊天备份的条目超过上限，请从来源应用分批导出。');
      }
      yield cursor.current;
    }
  } finally {
    statement.close();
  }
}

List<OxImportedTranscript> _readChatTables(Database db, {required bool parts}) {
  const limit = OxImportedTranscript.maxRows;
  var remaining = OxImportedTranscript.maxBytes;
  String text(Object? value) {
    if (value is! String) throw const FormatException('聊天数据库的文本字段无效。');
    if (value.length > remaining ||
        (remaining -= utf8.encode(value).length) < 0) {
      throw const FormatException('会话文字合计超过 16 MiB，请分批导出。');
    }
    return value;
  }

  final deleted = parts
      ? {
          for (final row in _scanChatRows(
            db,
            "SELECT DISTINCT chatId FROM main.sync_sql_deletions WHERE tableName='chats'",
            limit,
          ))
            text(row['chatId']),
        }
      : const <String>{};
  final chats = <String, _StoredChat>{};
  for (final row in _scanChatRows(
    db,
    'SELECT id,title FROM main.chats ORDER BY pinned DESC,displayOrder,id',
    limit,
  )) {
    final id = text(row['id']);
    if (deleted.contains(id)) continue;
    if (id.isEmpty || chats.containsKey(id)) {
      throw const FormatException('聊天数据库含无效或重复的会话标识。');
    }
    chats[id] = (
      id: id,
      title: text(row['title']),
      messages: <Map<String, Object?>>[],
    );
  }
  if (chats.isEmpty) throw const FormatException('备份中没有可导入的会话。');
  final messages = <(String, int), _StoredMessage>{};
  final body = parts
      ? ''
      : ", CASE WHEN selectedVariantIndex=0 AND NOT(sender='user' AND displayMode='HIDDEN_PLACEHOLDER') THEN content ELSE '' END AS body";
  for (final row in _scanChatRows(
    db,
    'SELECT chatId,sender,timestamp,roleName,displayMode,selectedVariantIndex$body FROM main.messages ORDER BY timestamp,orderIndex,messageId',
    limit,
  )) {
    final chat = chats[row['chatId']];
    if (chat == null) continue;
    final time = row['timestamp'];
    final selected = row['selectedVariantIndex'];
    if (time is! int ||
        selected is! int ||
        selected < 0 ||
        messages.containsKey((chat.id, time))) {
      throw const FormatException('聊天数据库的消息标识或选中版本无效。');
    }
    final message = _StoredMessage({
      'sender': text(row['sender']),
      'timestamp': time,
      'roleName': text(row['roleName']),
      'displayMode': text(row['displayMode']),
      'selectedVariantIndex': selected,
      if (parts)
        'parts': <Map<String, Object?>>[]
      else
        'content': text(row['body']),
    });
    messages[(chat.id, time)] = message;
    chat.messages.add({
      'baseMessage': message.base,
      'variants': message.variants,
    });
  }
  final omitted = <String, int>{};
  for (final row in _scanChatRows(
    db,
    'SELECT chatId,messageTimestamp,variantIndex,roleName${parts ? '' : ',content'} FROM main.message_variants',
    limit * 12,
  )) {
    final id = row['chatId'];
    final time = row['messageTimestamp'];
    if (id is! String || time is! int) {
      throw const FormatException('候选回复的消息标识无效。');
    }
    final message = messages[(id, time)];
    if (message == null) continue;
    final variant = row['variantIndex'];
    if (variant is! int || variant <= 0) {
      throw const FormatException('候选回复的版本序号无效。');
    }
    if (variant != message.selected) {
      omitted[id] = (omitted[id] ?? 0) + 1;
      continue;
    }
    message.variants.add({
      'variantIndex': variant,
      'roleName': text(row['roleName']),
      if (parts)
        'parts': <Map<String, Object?>>[]
      else
        'content': text(row['content']),
    });
  }
  if (parts) {
    for (final row in _scanChatRows(
      db,
      "SELECT chatId,messageTimestamp,variantIndex,sequence,kind,"
      "CASE WHEN kind IN ('markdown','status') THEN content ELSE '' END AS visible FROM main.message_parts",
      limit * 32,
    )) {
      final id = row['chatId'];
      final time = row['messageTimestamp'];
      if (id is! String || time is! int) {
        throw const FormatException('消息分段的来源无效。');
      }
      final message = messages[(id, time)];
      if (message == null ||
          row['variantIndex'] != message.selected ||
          (message.base['sender'] == 'user' &&
              message.base['displayMode'] == 'HIDDEN_PLACEHOLDER')) {
        continue;
      }
      final displayed = message.displayed;
      if (displayed == null) continue;
      final kind = row['kind'];
      if (kind == 'thinking' || kind == 'tool_call' || kind == 'tool_result') {
        continue;
      }
      (displayed['parts'] as List<Map<String, Object?>>).add({
        'sequence': row['sequence'],
        'kind': text(kind),
        'content': text(row['visible']),
      });
    }
  }
  return [
    for (final (index, chat) in chats.values.indexed)
      _readOperitChat(
        {'id': chat.id, 'title': chat.title, 'messages': chat.messages},
        index,
        parts ? 5 : 2,
        _operitChatDigest,
        omittedAlternatives: omitted[chat.id] ?? 0,
      ),
  ];
}
