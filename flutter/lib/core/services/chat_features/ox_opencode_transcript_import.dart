part of 'ox_chat_transcript_import.dart';

OxImportedTranscript _readOpenCode(Map info, List messages) {
  final sessionId = info['id'] as String;
  final title = info['title'];
  if (title != null && title is! String) {
    throw const FormatException('OpenCode 会话标题无效。');
  }
  if (messages.length > OxImportedTranscript.maxRows) {
    throw const FormatException('OpenCode 文件超过 10000 条消息和事件。');
  }
  final revert = info['revert'];
  final String? boundary;
  if (revert == null) {
    boundary = null;
  } else if (revert case {'messageID': String id} when id.startsWith('msg_')) {
    boundary = id;
  } else {
    throw const FormatException('OpenCode 会话的撤回位置无效。');
  }

  // 原生 --sanitize 也会替换无标题会话的来源目录。仅比对标记，不访问目录。
  final redactedTitle =
      title == null ||
      (title as String).trim().isEmpty ||
      title == '[redacted:session-title:$sessionId]';
  var onlyRedacted =
      redactedTitle &&
      switch (info['location']) {
        {'directory': String path} =>
          path == '/[redacted:session-directory:$sessionId]',
        _ => false,
      };
  final rows = <OxImportedTranscriptRow>[];
  for (final (index, entry) in messages.indexed) {
    FormatException invalid(String field) => FormatException(
      'OpenCode 第 ${index + 1} 项的$field无效，请选择 opencode session export 导出的 JSON。',
    );
    if (entry is! Map || entry['type'] is! String) throw invalid('消息类型');
    final user = entry['type'] == 'user';
    if (!user && entry['type'] != 'assistant') continue;
    final id = entry['id'];
    if (id is! String || !id.startsWith('msg_')) throw invalid('消息标识');
    if (boundary != null && id.compareTo(boundary) >= 0) continue;

    final texts = <String>[];
    if (user) {
      final text = entry['text'];
      if (text is! String) throw invalid('正文');
      if (text.trim().isNotEmpty) texts.add(text);
    } else {
      final content = entry['content'];
      if (content is! List) throw invalid('回复内容');
      for (final block in content) {
        if (block is! Map || block['type'] is! String) throw invalid('回复内容');
        if (block['type'] != 'text') continue;
        final text = block['text'];
        if (text is! String) throw invalid('回复正文');
        if (text.trim().isNotEmpty) texts.add(text);
      }
    }
    if (texts.isEmpty) continue;
    if (onlyRedacted) {
      final marker = '[redacted:text:$id]';
      onlyRedacted = texts.every((text) => text == marker);
    }
    final author = user ? '' : entry['agent'];
    if (author != null && author is! String) throw invalid('助手署名');
    final time = entry['time'];
    if (time != null && time is! Map) throw invalid('消息时间');
    rows.add((
      user: user,
      summary: false,
      text: texts.join('\n\n'),
      author: (author as String?) ?? '',
      timestampMs: OxImportedTranscript._timestamp(time?['created']),
      greeting: null,
    ));
  }

  final String unavailable;
  if (rows.isEmpty) {
    unavailable = '此 OpenCode 会话没有可导入的文字消息。';
  } else if (onlyRedacted) {
    unavailable =
        'OpenCode 已将正文脱敏。请使用 opencode session export 重新导出，省略 --sanitize。';
  } else {
    unavailable = '';
  }
  final displayTitle = title is String && title.trim().isNotEmpty
      ? title
      : 'OpenCode 会话';
  return OxImportedTranscript._(
    displayTitle,
    unavailable.isEmpty ? UnmodifiableListView(rows) : const [],
    sha256.convert(utf8.encode('opencode-session\u0000$sessionId')).toString(),
    revision: unavailable.isEmpty
        ? OxImportedTranscript._transcriptHash([
            displayTitle,
            for (final row in rows)
              [row.user, row.text, row.author, row.timestampMs],
          ])
        : '',
    previewNote: 'OpenCode 正文中内嵌的文件文字会原样保留。独立附件、思考过程和工具记录均略过。',
    unavailable: unavailable,
  );
}
