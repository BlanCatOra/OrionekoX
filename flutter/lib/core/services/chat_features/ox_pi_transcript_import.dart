part of 'ox_chat_transcript_import.dart';

class _PiEntry {
  _PiEntry(this.parent);
  final String? parent;
  OxImportedTranscriptRow? row;
  String? editTarget;
  String? replacement;
}

String _piText(Object? content) {
  if (content is String) return content;
  if (content is! List) throw const FormatException('Pi 消息的正文格式无效。');
  final text = <String>[];
  for (final part in content) {
    if (part is! Map) throw const FormatException('Pi 消息的内容块无效。');
    if (part['type'] == 'text') {
      final value = part['text'];
      if (value is! String) throw const FormatException('Pi 消息的文字块无效。');
      text.add(value);
    }
  }
  return text.join();
}

OxImportedTranscript _readPiSession(RandomAccessFile file, int length) {
  if (length > OxImportedTranscript.maxBackupBytes) {
    throw const FormatException('Pi 会话文件超过 64 MiB。');
  }
  int lineNumber = 0;
  int version = 0;
  String? session, leaf, name;
  final entries = <String, _PiEntry>{};
  FormatException invalid() => FormatException('Pi 会话第 $lineNumber 行的记录无效。');
  bool validId(Object? value) =>
      value is String && value.trim().isNotEmpty && value.length <= 256;

  for (final line in _sessionLogLines(file, length)) {
    if (++lineNumber > 200000) throw const FormatException('Pi 会话中的事件过多。');
    OxImportedTranscript._checkStructure(line);
    final Object? entry;
    try {
      entry = utf8.decoder.fuse(json.decoder).convert(line);
    } on FormatException {
      throw invalid();
    }
    if (entry is! Map) throw invalid();
    final type = entry['type'];
    if (session == null) {
      if (type != 'session' || !validId(entry['id'])) throw invalid();
      final format = entry.containsKey('version') ? entry['version'] : 1;
      if (format is! int || format < 1 || format > 3) {
        throw const FormatException('Pi 会话版本不受支持。');
      }
      version = format;
      session = entry['id'] as String;
      continue;
    }
    if (type is! String || type == 'session') throw invalid();
    final id = version == 1 ? lineNumber.toString() : entry['id'];
    final parent = version == 1 ? leaf : entry['parentId'];
    if (!validId(id) ||
        entries.containsKey(id) ||
        (version > 1 && !entry.containsKey('parentId')) ||
        (parent != null && !entries.containsKey(parent))) {
      throw invalid();
    }
    final item = _PiEntry(parent as String?);
    if (type == 'message') {
      final msg = entry['message'];
      if (msg is! Map || msg['role'] is! String) throw invalid();
      final role = msg['role'];
      if (role == 'user' || role == 'assistant') {
        final at = msg['timestamp'];
        final timestamp = at is int
            ? OxImportedTranscript._timestamp(at)
            : DateTime.tryParse(
                    entry['timestamp'] is String
                        ? entry['timestamp'] as String
                        : '',
                  )?.millisecondsSinceEpoch ??
                  0;
        item.row = (
          user: role == 'user',
          summary: false,
          text: _piText(msg['content']),
          author: role == 'user' ? '' : 'Pi',
          timestampMs: timestamp,
          greeting: null,
        );
      }
    } else if (type == 'context_edit') {
      final target = entry['targetId'];
      if (!validId(target) ||
          !entries.containsKey(target) ||
          !entry.containsKey('replacement')) {
        throw invalid();
      }
      item.editTarget = target as String;
      final replacement = entry['replacement'];
      if (replacement != null) {
        if (replacement is! Map) throw invalid();
        item.replacement = _piText(replacement['content']);
      }
    } else if (type == 'session_info' && entry['name'] is String) {
      name = (entry['name'] as String).trim();
    }
    leaf = id as String;
    entries[leaf] = item;
  }
  if (session == null) throw invalid();

  // Pi 重开文件时以最后写入的节点作为叶子。沿父链读取，保留这条分支的编辑。
  final branch = <String>[];
  for (var cursor = leaf; cursor != null; cursor = entries[cursor]!.parent) {
    branch.add(cursor);
  }
  final edits = <String, String?>{};
  for (final id in branch) {
    final entry = entries[id]!;
    if (entry.editTarget case final key?) {
      edits.putIfAbsent(key, () => entry.replacement);
    }
  }
  final rows = <OxImportedTranscriptRow>[];
  final identity = <String>[session];
  for (final id in branch.reversed) {
    final row = entries[id]!.row;
    if (row == null) continue;
    final text = edits.containsKey(id) ? edits[id] : row.text;
    if (text == null || text.trim().isEmpty) continue;
    if (rows.length >= OxImportedTranscript.maxRows) {
      throw const FormatException('单次最多导入 10000 条消息。');
    }
    rows.add((
      user: row.user,
      summary: false,
      text: text,
      author: row.author,
      timestampMs: row.timestampMs,
      greeting: null,
    ));
    identity.add(
      jsonEncode([id, row.user, sha256.convert(utf8.encode(text)).toString()]),
    );
  }
  final first = rows.where((row) => row.user).firstOrNull;
  final label = name != null && name.isNotEmpty ? name : first?.text.trimLeft();
  final title = label == null || label.isEmpty
      ? 'Pi 会话'
      : String.fromCharCodes(label.runes.take(80)).split('\n').first.trim();
  return OxImportedTranscript._(
    title,
    UnmodifiableListView(rows),
    sha256
        .convert(utf8.encode(jsonEncode(['pi-session', ...identity])))
        .toString(),
    previewNote: '导入 Pi 当前分支的用户文字和助手答复。',
    unavailable: rows.isEmpty ? '此 Pi 会话没有可导入的文字消息。' : '',
  );
}
