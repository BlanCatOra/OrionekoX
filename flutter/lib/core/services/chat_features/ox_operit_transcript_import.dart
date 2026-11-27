part of 'ox_chat_transcript_import.dart';

List<OxImportedTranscript> _readOperit(Object? data, Uint8List bytes) {
  final List chats;
  var version = 0;
  if (data is Map &&
      (data.containsKey('archiveType') || data.containsKey('formatVersion'))) {
    if (data['archiveType'] != 'operit_chat_archive') {
      throw const FormatException('文件不是 Operit 聊天归档。');
    }
    if (data['formatVersion'] is! int ||
        (data['formatVersion'] != 2 && data['formatVersion'] != 5) ||
        data['chats'] is! List) {
      throw const FormatException('无法读取此版本的 Operit 聊天归档。支持第 2 版和第 5 版。');
    }
    version = data['formatVersion'] as int;
    chats = data['chats'] as List;
  } else if (data is List || data is Map && data['chats'] is List) {
    chats = data is List ? data : (data as Map)['chats'] as List;
    if (chats.isNotEmpty && !chats.any(_looksLikeLegacyOperit)) {
      throw const FormatException('请选择 OrionekoX 或 Operit 导出的聊天 JSON 文件。');
    }
  } else {
    throw const FormatException('请选择 OrionekoX 或 Operit 导出的聊天 JSON 文件。');
  }
  if (chats.isEmpty) throw const FormatException('文件中没有可导入的会话。');
  if (chats.length > OxImportedTranscript.maxRows) {
    throw const FormatException('文件中的会话过多。');
  }
  var total = 0;
  final counts = <String, int>{};
  for (final chat in chats.whereType<Map>()) {
    if (chat['messages'] case final List messages) total += messages.length;
    if (chat['id'] case final String id when id.isNotEmpty) {
      counts[id] = (counts[id] ?? 0) + 1;
    }
  }
  if (total > OxImportedTranscript.maxRows) {
    throw const FormatException('单个文件最多导入 10000 条消息，请分批从 Operit 导出。');
  }
  String? fileDigest;
  return [
    for (final (index, chat) in chats.indexed)
      _readOperitChat(chat, index, version, (String id) {
        // 同源再次导出时，导出时刻与会话次序都可能改变。
        if (id.isNotEmpty && counts[id] == 1) return _operitChatDigest(id);
        final key =
            'file:${fileDigest ??= sha256.convert(bytes).toString()}:$index';
        return sha256.convert(utf8.encode('operit-chat\u0000$key')).toString();
      }),
  ];
}

String _operitChatDigest(String id) =>
    sha256.convert(utf8.encode('operit-chat\u0000id:$id')).toString();

bool _looksLikeLegacyOperit(Object? value) {
  if (value case {'messages': List messages}) {
    if (value['characterCardName'] is! String &&
        (value['id'] is! String || value['title'] is! String)) {
      return false;
    }
    if (messages.isEmpty) return true;
    return messages.any((entry) {
      final base = entry is Map && entry.containsKey('baseMessage')
          ? entry['baseMessage']
          : entry;
      if (base case {'sender': String _, 'content': String _}) return true;
      return false;
    });
  }
  return false;
}

OxImportedTranscript _readOperitChat(
  Object? chat,
  int index,
  int version,
  String Function(String) digestFor, {
  int omittedAlternatives = 0,
  String previewNote = '从 Operit 导入可见正文、署名与消息时间。附件引用以文字保留。',
}) {
  final title =
      chat is Map &&
          chat['title'] is String &&
          (chat['title'] as String).trim().isNotEmpty
      ? chat['title'] as String
      : '会话 ${index + 1}';
  final digest = digestFor(
    chat is Map && chat['id'] is String ? chat['id'] as String : '',
  );
  try {
    if (chat is! Map || chat['messages'] is! List) {
      throw const FormatException('此会话缺少消息列表。');
    }
    final rows = <OxImportedTranscriptRow>[];
    var alternatives = omittedAlternatives;
    var empty = 0;
    for (final (offset, message) in (chat['messages'] as List).indexed) {
      FormatException invalid(String reason) =>
          FormatException('第 ${offset + 1} 条消息$reason。');
      if (message is! Map) throw invalid('结构无效');
      final wrapped = message.containsKey('baseMessage');
      if (version != 0 && !wrapped) throw invalid('缺少 baseMessage');
      final base = wrapped ? message['baseMessage'] : message;
      if (base is! Map || base['sender'] is! String) throw invalid('缺少作者角色');
      final sender = (base['sender'] as String).toLowerCase();
      if (sender != 'ai' &&
          sender != 'assistant' &&
          sender != 'model' &&
          sender != 'user' &&
          sender != 'summary') {
        final role = String.fromCharCodes(sender.runes.take(32));
        throw invalid('的作者角色「$role」暂不支持');
      }
      // 隐藏占位符属于来源应用内部消息。
      if (sender == 'user' && base['displayMode'] == 'HIDDEN_PLACEHOLDER') {
        empty++;
        continue;
      }
      Map selectedMessage = base;
      Object? author = base['roleName'];
      if (wrapped) {
        final variants = message['variants'] ?? const [];
        final selected = base['selectedVariantIndex'] ?? 0;
        if (variants is! List || selected is! int || selected < 0) {
          throw invalid('的候选回复数据无效');
        }
        alternatives += variants.length;
        if (selected != 0) {
          final matches = variants.whereType<Map>().where(
            (v) => v['variantIndex'] == selected,
          );
          if (matches.length != 1) throw invalid('缺少唯一的已选回复版本');
          final variant = matches.first;
          selectedMessage = variant;
          if (variant['roleName'] case final String name
              when name.trim().isNotEmpty) {
            author = name;
          }
        }
      }
      final content = version == 5
          ? _visibleOperitParts(selectedMessage['parts'], invalid)
          : (selectedMessage.containsKey('content')
                ? selectedMessage['content']
                : '');
      if (content is! String || (author != null && author is! String)) {
        throw invalid('的正文或署名无效');
      }
      if (content.isEmpty) {
        empty++;
        continue;
      }
      rows.add((
        user: sender == 'user',
        summary: sender == 'summary',
        text: content,
        author: (author as String?) ?? '',
        timestampMs: OxImportedTranscript._timestamp(base['timestamp']),
        greeting: null,
      ));
    }
    if (rows.isEmpty) throw const FormatException('此会话没有可导入的文字消息。');
    return OxImportedTranscript._(
      title,
      List.unmodifiable(rows),
      digest,
      operit: true,
      previewNote: previewNote,
      alternatives: alternatives,
      emptyMessages: empty,
    );
  } on FormatException catch (error) {
    return OxImportedTranscript._(
      title,
      const [],
      digest,
      operit: true,
      unavailable: error.message,
    );
  }
}

String _visibleOperitParts(
  Object? raw,
  FormatException Function(String) invalid,
) {
  if (raw is! List) throw invalid('缺少可识别的消息分段');
  final ordered = <int, String>{};
  for (final part in raw) {
    if (part case {'sequence': int sequence, 'kind': String kind}) {
      if (kind == 'thinking' || kind == 'tool_call' || kind == 'tool_result') {
        continue;
      }
      if (kind != 'markdown' && kind != 'status') throw invalid('含未支持的消息分段');
      if (part['content'] is! String || ordered.containsKey(sequence)) {
        throw invalid('的可见分段或次序无效');
      }
      ordered[sequence] = part['content'] as String;
    } else {
      throw invalid('的分段无效');
    }
  }
  final keys = ordered.keys.toList()..sort();
  return keys.map((k) => ordered[k]!).join();
}
