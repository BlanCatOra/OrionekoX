import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:orionekox/core/services/ox_linux_document_writer.dart';

enum OxExportFormat { markdown, json }

typedef OxTranscriptRow = ({
  String id,
  bool user,
  bool summary,
  String authorId,
  String author,
  String timestamp,
  int timestampMs,
  String? sourceAuthor,
  int tokens,
  String text,
  String markdown,
});

/// 导出面板打开时固定会话与消息。切换对话或收到新分片不会替换待保存的内容。
class OxChatTranscript {
  OxChatTranscript(this.title, Iterable<OxTranscriptRow> messages)
    : messages = List.unmodifiable(messages);

  final String title;
  final List<OxTranscriptRow> messages;

  Iterable<String> chunks(OxExportFormat format) sync* {
    if (format == OxExportFormat.json) {
      yield '{"session":${jsonEncode(title)},"messages":[';
    }
    for (var i = 0; i < messages.length; i++) {
      final row = messages[i];
      if (format == OxExportFormat.markdown) {
        if (i > 0) yield '\n\n';
        final by = row.author.isNotEmpty
            ? row.author
            : (row.user ? 'User' : 'Agent');
        yield '### $by (${row.timestamp})\n';
        yield row.markdown.isEmpty ? row.text : row.markdown;
      } else {
        if (i > 0) yield ',';
        yield jsonEncode({
          'id': row.id,
          'role': row.summary ? 'summary' : (row.user ? 'user' : 'assistant'),
          if (row.authorId.isNotEmpty)
            'cardGreeting': {'agentId': row.authorId, 'name': row.author},
          if (row.timestampMs != 0) 'timestampMs': row.timestampMs,
          if (row.sourceAuthor != null) 'sourceAuthor': row.sourceAuthor,
          'tokens': row.tokens,
          'text': row.text,
        });
      }
    }
    if (format == OxExportFormat.json) yield ']}';
  }

  String preview(OxExportFormat format) {
    final buffer = StringBuffer();
    const limit = 680;
    for (final chunk in chunks(format)) {
      final left = limit - buffer.length;
      if (chunk.length <= left) {
        buffer.write(chunk);
      } else {
        var end = left;
        if (end > 0 && (chunk.codeUnitAt(end - 1) & 0xfc00) == 0xd800) end--;
        buffer.write(chunk.substring(0, end));
        buffer.write('…');
        break;
      }
    }
    return buffer.toString();
  }

  String fileName(OxExportFormat format) {
    final sanitized = title.trim().replaceAll(
      RegExp(r'[\x00-\x1f\x7f/\\:*?"<>|]'),
      '_',
    );
    final stem = String.fromCharCodes(sanitized.runes.take(54))
        .replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
    final ext = format == OxExportFormat.json ? 'json' : 'md';
    return '${stem.isEmpty ? 'OrionekoX' : stem}.$ext';
  }

  Future<bool> save(OxExportFormat format) async {
    const channel = MethodChannel('orionekox/file_picker');
    final name = fileName(format);
    if (Platform.isAndroid) {
      return await channel.invokeMethod<bool>('saveTranscript', {
            'suggestedName': name,
            'json': format == OxExportFormat.json,
            'contents': chunks(format).join(),
          }) ??
          false;
    }
    final path = await channel.invokeMethod<String>('saveFile', {
      'suggestedName': name,
      'extensions': [format == OxExportFormat.json ? 'json' : 'md'],
    });
    if (path == null || path.isEmpty) return false;
    final target = File(path);
    final staging = await target.parent.createTemp('.ox-transcript-');
    try {
      final file = File('${staging.path}/transcript');
      final sink = file.openWrite(encoding: utf8);
      await sink
          .addStream(
            utf8.encoder.bind(Stream<String>.fromIterable(chunks(format))),
          )
          .whenComplete(sink.close);
      await OxLinuxDocumentWriter.commitPrepared(target.path, file.path);
      return true;
    } finally {
      await staging.delete(recursive: true);
    }
  }
}
