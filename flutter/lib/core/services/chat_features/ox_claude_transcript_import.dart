part of 'ox_chat_transcript_import.dart';

// Claude Code 的 JSONL 可从消息、队列或快照开始。最终归属由消息节点验证。
const _claudeLogHeaders = {
  'user',
  'assistant',
  'attachment',
  'system',
  'queue-operation',
  'file-history-snapshot',
  'summary',
  'custom-title',
  'last-prompt',
};

final _claudeUuid = RegExp(
  r'^[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$',
);
typedef _ClaudeNode = ({String? parent, OxImportedTranscriptRow? row});

String _claudeMessageText(Map record, Map msg) {
  if (record['isMeta'] == true ||
      record['isCompactSummary'] == true ||
      record['isApiErrorMessage'] == true ||
      msg['model'] == '<synthetic>') {
    return '';
  }
  final content = msg['content'];
  if (content is String) return content;
  if (content is! List) throw const FormatException('Claude Code 消息缺少有效正文。');
  final text = <String>[];
  for (final block in content) {
    if (block is! Map) throw const FormatException('Claude Code 消息的内容块无效。');
    if (block['type'] == 'tool_result') return '';
    if (block['type'] == 'text') {
      final value = block['text'];
      if (value is! String) {
        throw const FormatException('Claude Code 消息的文字块无效。');
      }
      text.add(value);
    }
  }
  return text.join();
}

OxImportedTranscript _readClaudeSession(RandomAccessFile file, int length) {
  if (length > OxImportedTranscript.maxBackupBytes) {
    throw const FormatException('Claude Code 会话文件超过 64 MiB。');
  }
  final nodes = <String, _ClaudeNode>{};
  String? session, leaf;
  var lineNumber = 0;
  final titles = <String, String>{};
  FormatException invalid() =>
      FormatException('Claude Code 会话第 $lineNumber 行的消息链无效。');
  for (final bytes in _sessionLogLines(file, length)) {
    if (++lineNumber > 200000) {
      throw const FormatException('Claude Code 会话中的事件过多。');
    }
    OxImportedTranscript._checkStructure(bytes);
    final Object? record;
    try {
      record = utf8.decoder.fuse(json.decoder).convert(bytes);
    } on FormatException {
      throw invalid();
    }
    if (record is! Map || record['type'] is! String) throw invalid();
    final type = record['type'];
    if (record.containsKey('isSidechain') && record['isSidechain'] is! bool) {
      throw invalid();
    }
    final sid = record['sessionId'];
    final customTitle = record['customTitle'];
    if (type == 'custom-title' && sid is String && customTitle is String) {
      titles[sid] = customTitle;
    }
    if (!record.containsKey('parentUuid') || record['isSidechain'] == true) {
      continue;
    }
    final id = record['uuid'], parent = record['parentUuid'];
    if (sid is! String ||
        !_claudeUuid.hasMatch(sid) ||
        id is! String ||
        !_claudeUuid.hasMatch(id) ||
        (session != null && session != sid) ||
        (parent != null &&
            (parent is! String || !_claudeUuid.hasMatch(parent))) ||
        nodes.containsKey(id)) {
      throw invalid();
    }
    session = sid;
    OxImportedTranscriptRow? row;
    if (type == 'user' || type == 'assistant') {
      final msg = record['message'];
      if (msg is! Map || msg['role'] != type) throw invalid();
      final text = _claudeMessageText(record, msg);
      if (text.trim().isNotEmpty) {
        final at = record['timestamp'];
        final time = at is String ? DateTime.tryParse(at) : null;
        row = (
          user: type == 'user',
          summary: false,
          text: text,
          author: type == 'user' ? '' : 'Claude Code',
          timestampMs: time?.millisecondsSinceEpoch ?? 0,
          greeting: null,
        );
      }
      leaf = id;
    }
    nodes[id] = (parent: parent as String?, row: row);
  }
  if (session == null || leaf == null) {
    throw const FormatException('文件中没有 Claude Code 主对话消息。');
  }
  final branch = <String>{};
  final rows = <OxImportedTranscriptRow>[];
  final identity = <String>[];
  for (String? cursor = leaf; cursor != null;) {
    final node = nodes[cursor];
    if (node == null || !branch.add(cursor)) {
      throw const FormatException('Claude Code 当前分支的父消息缺失或循环。');
    }
    if (node.row case final row?) {
      if (rows.length == OxImportedTranscript.maxRows) {
        throw const FormatException('单次最多导入 10000 条消息。');
      }
      rows.add(row);
      identity.add(
        jsonEncode([
          cursor,
          row.user,
          sha256.convert(utf8.encode(row.text)).toString(),
        ]),
      );
    }
    cursor = node.parent;
  }
  final ordered = rows.reversed.toList(growable: false);
  final custom = titles[session]?.trim();
  final first = ordered.where((r) => r.user).firstOrNull?.text.trimLeft();
  final title = custom != null && custom.isNotEmpty ? custom : first;
  return OxImportedTranscript._(
    title == null || title.isEmpty
        ? 'Claude Code 会话'
        : String.fromCharCodes(title.runes.take(80)).split('\n').first.trim(),
    UnmodifiableListView(ordered),
    sha256
        .convert(
          utf8.encode(
            jsonEncode(['claude-code', session, ...identity.reversed]),
          ),
        )
        .toString(),
    previewNote: '导入 Claude Code 当前分支的用户文字和助手答复。',
    unavailable: rows.isEmpty ? '此 Claude Code 会话没有可导入的文字消息。' : '',
  );
}
