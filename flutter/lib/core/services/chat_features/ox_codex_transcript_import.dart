part of 'ox_chat_transcript_import.dart';

// Android 的文件选择器会将文档复制到临时文件，使用首行记录识别会话格式。
String? _sessionLogType(RandomAccessFile file, int length) {
  final probe = file.readSync(length.clamp(0, 4096));
  file.setPositionSync(0);
  final newline = probe.indexOf(10);
  final prefix = utf8.decode(
    newline < 0 ? probe : probe.sublist(0, newline),
    allowMalformed: true,
  );
  if (prefix.trimLeft().startsWith('{') &&
      (newline >= 0 || length <= probe.length)) {
    try {
      OxImportedTranscript._checkStructure(
        newline < 0 ? probe : Uint8List.sublistView(probe, 0, newline),
      );
      final record = jsonDecode(prefix);
      if (record is Map && record['type'] is String) {
        return record['type'] as String;
      }
    } on FormatException {
      // 普通 JSON 导出可能分行缩进。
    }
  }
  // 较长的首条 Claude 消息可能把 type 挤到探测窗口之外。
  if (RegExp(r'^\s*\{\s*"parentUuid"\s*:').hasMatch(prefix)) return 'user';
  return RegExp(
    r'^\s*\{\s*(?:"timestamp"\s*:\s*"[^"]+"\s*,\s*)?"type"\s*:\s*"(session_meta|session)"',
  ).firstMatch(prefix)?.group(1);
}

Iterable<Uint8List> _sessionLogLines(RandomAccessFile file, int length) sync* {
  var remaining = length;
  final line = BytesBuilder(copy: false);
  while (remaining > 0) {
    final bytes = file.readSync(remaining.clamp(1, 65536));
    if (bytes.isEmpty) throw const FormatException('文件在读取时发生变化，请重新选择。');
    remaining -= bytes.length;
    var start = 0;
    while (start < bytes.length) {
      final newline = bytes.indexOf(10, start);
      final end = newline < 0 ? bytes.length : newline;
      if (line.length + end - start > OxImportedTranscript.maxBytes) {
        throw const FormatException('会话中的单条事件超过 16 MiB。');
      }
      line.add(Uint8List.sublistView(bytes, start, end));
      if (newline < 0) break;
      if (line.length > 0) yield line.takeBytes();
      start = newline + 1;
    }
  }
  if (line.length > 0) yield line.takeBytes();
  if (file.lengthSync() != length) {
    throw const FormatException('文件在读取时发生变化，请重新选择。');
  }
}

class _CodexImportTurn {
  final rows = <OxImportedTranscriptRow>[];
  final canonicalRoles = <bool>{};
  final itemIds = <String>{};
  bool hasUser = false;
}

OxImportedTranscript _readCodexRollout(
  RandomAccessFile file, int length, {bool knownHeader = true}
) {
  if (length > OxImportedTranscript.maxBackupBytes) {
    throw const FormatException('Codex 会话文件超过 64 MiB。');
  }
  String? session;
  var lineNumber = 0;
  var messageCount = 0;
  String? activeId;
  final turns = <_CodexImportTurn>[];
  final uuid = RegExp(
    r'^[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$',
  );
  FormatException invalid() => FormatException(
    knownHeader ? 'Codex 会话第 $lineNumber 行的事件无效。' : '无法识别此 JSONL 会话。请从来源应用导出原始对话文件。',
  );
  for (final line in _sessionLogLines(file, length)) {
    lineNumber++;
    if (lineNumber > 200000) throw const FormatException('Codex 会话中的事件过多。');
    OxImportedTranscript._checkStructure(line);
    final Object? record;
    try {
      record = utf8.decoder.fuse(json.decoder).convert(line);
    } on FormatException {
      throw invalid();
    }
    if (record is! Map || record['type'] is! String) throw invalid();
    final kind = record['type'];
    final payload = record['payload'];
    if (kind == 'session_meta') {
      knownHeader = true;
      final id = payload is Map ? payload['id'] : null;
      if (id is! String ||
          !uuid.hasMatch(id) ||
          (session != null && id != session)) {
        throw invalid();
      }
      session = id;
      continue;
    }
    if (session == null) throw invalid();
    if (kind != 'event_msg') continue;
    if (payload is! Map) throw invalid();
    if (payload['thread_id'] != null && payload['thread_id'] != session) {
      continue;
    }
    final event = payload['type'];
    if (event == 'thread_rolled_back') {
      final removed = payload['num_turns'];
      if (removed is! int || removed < 0) throw invalid();
      var count = removed;
      while (count > 0 && turns.isNotEmpty) {
        if (turns.removeLast().hasUser) count--;
      }
      activeId = null;
      continue;
    }
    final turnId = payload['turn_id'];
    if (event == 'task_started' || event == 'turn_started') {
      if (turnId == null || turns.isEmpty || turnId != activeId) {
        turns.add(_CodexImportTurn());
      }
      activeId = turnId is String ? turnId : null;
      continue;
    }
    final canonical = event == 'item_completed';
    if (!canonical && event != 'user_message' && event != 'agent_message') {
      continue;
    }
    final item = canonical ? payload['item'] : payload;
    if (item is! Map) throw invalid();
    final user = canonical
        ? item['type'] == 'UserMessage'
        : event == 'user_message';
    if (canonical && !user && item['type'] != 'AgentMessage') continue;
    if (turns.isEmpty ||
        (turnId is String && turnId != activeId) ||
        (activeId == null && !canonical && user && turns.last.hasUser)) {
      turns.add(_CodexImportTurn());
      activeId = turnId is String ? turnId : null;
    }
    final turn = turns.last;
    if (user) turn.hasUser = true;
    // 新版事件携带稳定的消息 ID；同轮同时出现旧事件时按角色采信新版。
    if (canonical) {
      if (turn.canonicalRoles.add(user)) {
        turn.rows.removeWhere((row) => row.user == user);
      }
      final id = item['id'];
      if (id is! String || id.isEmpty) throw invalid();
      if (!turn.itemIds.add(id)) continue;
    } else if (turn.canonicalRoles.contains(user)) {
      continue;
    }
    final presentation = item['moderation'];
    if (!user &&
        presentation is Map &&
        presentation['display'] is Map &&
        presentation['display']['mode'] != 'show') {
      continue;
    }
    if (!user &&
        item['phase'] != null &&
        item['phase'] != 'final_answer' &&
        item['phase'] != 'partial_answer') {
      continue;
    }
    final String text;
    if (canonical) {
      final content = item['content'];
      if (content is! List) throw invalid();
      final blocks = <String>[];
      for (final part in content) {
        if (part is! Map || part['type'] != (user ? 'text' : 'Text')) continue;
        final value = part['text'];
        if (value is! String) throw invalid();
        if (value.isNotEmpty) blocks.add(value);
      }
      text = blocks.join('\n');
    } else {
      final value = item['message'];
      if (value is! String) throw invalid();
      text = value;
    }
    if (text.trim().isEmpty) continue;
    if (++messageCount > OxImportedTranscript.maxRows) {
      throw const FormatException('单次最多导入 10000 条消息。');
    }
    final time = record['timestamp'];
    final timestamp = time is String ? DateTime.tryParse(time) : null;
    turn.rows.add((
      user: user,
      summary: false,
      text: text,
      author: user ? '' : 'Codex',
      timestampMs: timestamp?.millisecondsSinceEpoch ?? 0,
      greeting: null,
    ));
  }
  if (session == null) throw invalid();
  final rows = [for (final turn in turns) ...turn.rows];
  final first = rows.where((row) => row.user).firstOrNull;
  final title = first == null
      ? 'Codex 会话'
      : String.fromCharCodes(first.text.trimLeft().runes.take(48))
            .split('\n')
            .first
            .trimRight();
  return OxImportedTranscript._(
    title,
    UnmodifiableListView(rows),
    sha256.convert(utf8.encode('codex-rollout\u0000$session')).toString(),
    previewNote: '从 Codex 会话读取用户文字和助手答复。系统配置、思考过程及工具记录已略过。',
    unavailable: rows.isEmpty ? '此 Codex 会话没有可导入的文字消息。' : '',
  );
}
