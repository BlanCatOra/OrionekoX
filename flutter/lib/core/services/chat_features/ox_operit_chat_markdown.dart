part of 'ox_chat_transcript_import.dart';

bool _hasMarkdownHeader(Uint8List bytes) {
  const marker = '<!-- chat-info: ';
  final offset =
      bytes.length >= 3 &&
          bytes[0] == 0xef &&
          bytes[1] == 0xbb &&
          bytes[2] == 0xbf
      ? 3
      : 0;
  if (bytes.length < marker.length + offset) return false;
  for (var i = 0; i < marker.length; i++) {
    if (bytes[offset + i] != marker.codeUnitAt(i)) return false;
  }
  return true;
}

typedef _MarkdownChat = ({
  String id,
  String title,
  List<Map<String, Object?>> messages,
  String issue,
  int count,
});

final _chatHeader = RegExp(
  r'^<!-- chat-info: id=([^,\r\n]+), title=[^\r\n]* -->\r?\n---\r?\ntitle: ([^\r\n]*)\r?\ncreated: [^\r\n]*\r?\nupdated: [^\r\n]*\r?\n(?:group: [^\r\n]*\r?\n)?messages: (\d+)\r?\n---\r?\n',
);
final _messageHeader = RegExp(
  r'^<!-- msg: (user|ai)(?:, model=([^\r\n]*))?, timestamp=(-?\d+) -->\r?\n## (👤 User|🤖 Assistant)\r?\n\r?\n',
  multiLine: true,
);

_MarkdownChat _readOperitMarkdown(Uint8List bytes) {
  if (!_hasMarkdownHeader(bytes)) {
    throw const FormatException('请选择含 Operit 聊天标记的 Markdown 导出。');
  }
  final source = utf8.decode(bytes);
  final header = _chatHeader.firstMatch(source);
  if (header == null) {
    throw const FormatException('Operit Markdown 缺少会话标识、标题或消息条数。');
  }
  final id = header.group(1)!;
  final title = header.group(2)!;
  final count = int.tryParse(header.group(3)!);
  if (count == null || count > OxImportedTranscript.maxRows) {
    throw const FormatException('会话超过 10000 条消息。');
  }
  final rows = <Map<String, Object?>>[];
  try {
    final marks = <RegExpMatch>[];
    for (final marker in _messageHeader.allMatches(source, header.end)) {
      if (marks.length >= count) {
        throw const FormatException('正文与消息标记重叠，请改用 Operit 聊天 JSON。');
      }
      marks.add(marker);
    }
    if (marks.length != count) {
      throw const FormatException('消息条数与导出标记不符，请改用聊天 JSON。');
    }
    for (final (i, marker) in marks.indexed) {
      final end = i + 1 == marks.length ? source.length : marks[i + 1].start;
      final role = marker.group(1)!;
      if ((role == 'user') != (marker.group(4) == '👤 User')) {
        throw const FormatException('消息标记与角色标题不一致。');
      }
      final stamp = int.tryParse(marker.group(3)!);
      if (stamp == null) throw const FormatException('消息时间无效。');
      var body = source.substring(marker.end, end);
      final model = marker.group(2);
      if (model != null && model != 'unknown') {
        final label = '*Model: $model*';
        if (body.startsWith('$label\r\n\r\n')) {
          body = body.substring(label.length + 4);
        } else if (body.startsWith('$label\n\n')) {
          body = body.substring(label.length + 2);
        } else {
          throw const FormatException('消息的来源标记不完整，请改用聊天 JSON。');
        }
      }
      if (body.endsWith('\r\n\r\n')) {
        body = body.substring(0, body.length - 4);
      } else if (body.endsWith('\n\n')) {
        body = body.substring(0, body.length - 2);
      } else {
        throw const FormatException('消息边界不完整，请改用聊天 JSON。');
      }
      rows.add({'sender': role, 'content': body, 'timestamp': stamp});
    }
    return (id: id, title: title, messages: rows, issue: '', count: count);
  } on FormatException catch (e) {
    return (
      id: id,
      title: title,
      messages: <Map<String, Object?>>[],
      issue: e.message,
      count: count,
    );
  }
}

List<OxImportedTranscript> _markdownConversations(
  List<_MarkdownChat> chats,
  String fingerprint,
) {
  final ids = <String, int>{};
  var total = 0;
  for (final chat in chats) {
    total += chat.count;
    ids[chat.id] = (ids[chat.id] ?? 0) + 1;
  }
  if (total > OxImportedTranscript.maxRows) {
    throw const FormatException('聊天备份合计超过 10000 条消息。');
  }
  String digest(String id, int index) => ids[id] == 1
      ? _operitChatDigest(id)
      : sha256.convert(utf8.encode('operit-md:$fingerprint:$index')).toString();
  return [
    for (final (i, chat) in chats.indexed)
      if (chat.issue.isNotEmpty)
        OxImportedTranscript._(
          chat.title,
          const [],
          digest(chat.id, i),
          operit: true,
          unavailable: chat.issue,
        )
      else
        _readOperitChat(
          {'id': chat.id, 'title': chat.title, 'messages': chat.messages},
          i,
          0,
          (id) => digest(id, i),
          previewNote: 'Markdown 保留用户和助手的正文、时间与附件引用。原角色姓名和摘要类别请从聊天 JSON 导入。',
        ),
  ];
}

List<OxImportedTranscript> _unpackMarkdown(
  List<zip.ZipFileHeader> entries,
  File archive,
  Directory stage,
) {
  if (entries.length > 100) {
    throw const FormatException('单个 Markdown ZIP 最多读取 100 份会话文件。');
  }
  final size = entries.fold<int>(0, (size, e) => size + e.uncompressedSize);
  if (size > OxImportedTranscript.maxBytes) {
    throw const FormatException('ZIP 中的 Markdown 展开合计超过 16 MiB。');
  }
  final temp = File('${stage.path}/chat.md');
  final chats = <_MarkdownChat>[];
  var count = 0;
  for (final entry in entries) {
    _unpackFile(entry, temp, OxImportedTranscript.maxBytes);
    final chat = _readOperitMarkdown(temp.readAsBytesSync());
    count += chat.count;
    if (count > OxImportedTranscript.maxRows) {
      throw const FormatException('聊天备份合计超过 10000 条消息。');
    }
    chats.add(chat);
  }
  return _markdownConversations(chats, _fileDigest(archive));
}
