import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data' show BytesBuilder;

import 'package:archive/archive_io.dart' as zip;
import 'package:crypto/crypto.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';

part 'ox_codex_transcript_import.dart';
part 'ox_claude_transcript_import.dart';
part 'ox_pi_transcript_import.dart';
part 'ox_opencode_transcript_import.dart';
part 'ox_operit_transcript_import.dart';
part 'ox_sillytavern_transcript_import.dart';
part 'ox_operit_chat_backup.dart';
part 'ox_operit_chat_markdown.dart';
part 'ox_operit_chat_database.dart';

typedef OxImportedTranscriptRow = ({
  bool user,
  bool summary,
  String text,
  String? author,
  int timestampMs,
  ({String agentId, String name})? greeting,
});

/// 文件中的署名与时间随文字迁移。来源标识只用于辨认重复导入。
class OxImportedTranscript {
  const OxImportedTranscript._(
    this.title,
    this.rows,
    this.digest, {
    this.revision = '',
    this.legacyDigests = const [],
    this.operit = false,
    this.previewNote = '',
    this.unavailable = '',
    this.alternatives = 0,
    this.emptyMessages = 0,
  });

  factory OxImportedTranscript.fromPreview({
    required String title,
    required String source,
    String? revision,
    required List<({bool isUser, String text})> messages,
  }) {
    final rows = [
      for (final m in messages)
        (
          user: m.isUser,
          summary: false,
          text: m.text,
          greeting: null,
          author: null,
          timestampMs: 0,
        ),
    ];
    final digest = sha256
        .convert(
          utf8.encode(
            jsonEncode([
              revision == null ? 'host-visible-history' : 'host-preview',
              source,
              if (revision != null) ...[revision, title],
              for (final m in messages) [m.isUser, m.text],
            ]),
          ),
        )
        .toString();
    return OxImportedTranscript._(title, List.unmodifiable(rows), digest);
  }

  final String title;
  final List<OxImportedTranscriptRow> rows;
  final String digest;
  final String revision;
  final List<String> legacyDigests;
  final bool operit;
  final String previewNote;
  final String unavailable;
  final int alternatives;
  final int emptyMessages;

  static const maxBytes = 16 * 1024 * 1024;
  static const maxRows = 10000;
  static const maxBackupBytes = 64 * 1024 * 1024;
  static const _channel = MethodChannel('orionekox/file_picker');

  static Future<List<OxImportedTranscript>?> open() async {
    final android = defaultTargetPlatform == TargetPlatform.android;
    final String? path;
    if (android) {
      path = await _channel.invokeMethod<String>('openTranscript');
    } else {
      final paths = await _channel.invokeListMethod<String>('pickFiles', {
        'allowMultiple': false,
        if (defaultTargetPlatform != TargetPlatform.linux)
          'extensions': ['json', 'jsonl', 'zip', 'sqlite', 'md'],
      });
      path = paths?.firstOrNull;
    }
    if (path == null || path.isEmpty) return null;
    try {
      return await readCollection(path);
    } finally {
      if (android) await File(path).delete();
    }
  }

  static Future<OxImportedTranscript> readFile(String path) async {
    final documents = await readCollection(path);
    if (documents.length != 1) throw const FormatException('文件含多段对话，请先选择会话。');
    final doc = documents.single;
    if (doc.unavailable.isNotEmpty) throw FormatException(doc.unavailable);
    return doc;
  }

  static Future<List<OxImportedTranscript>> readCollection(String path) =>
      Isolate.run(() => _read(path));

  static List<OxImportedTranscript> _read(String path) {
    final file = File(path).openSync();
    final Uint8List bytes;
    try {
      final length = file.lengthSync();
      final signature = file.readSync(16);
      file.setPositionSync(0);
      final sqliteFile =
          ascii.decode(signature, allowInvalid: true) == 'SQLite format 3\x00';
      final zipFile =
          signature.length >= 4 &&
          signature[0] == 0x50 &&
          signature[1] == 0x4b &&
          ((signature[2] == 3 && signature[3] == 4) ||
              (signature[2] == 5 && signature[3] == 6));
      if (sqliteFile || zipFile) {
        return _readDatabaseBackup(file, length, zipFile);
      }
      final header = _sessionLogType(file, length);
      if (header == 'session') return [_readPiSession(file, length)];
      if (_claudeLogHeaders.contains(header)) return [_readClaudeSession(file, length)];
      if (header == 'session_meta') return [_readCodexRollout(file, length)];
      final tavern = _trySillyTavern(file, length);
      if (tavern != null) return [tavern];
      if (path.toLowerCase().endsWith('.jsonl')) {
        return [_readCodexRollout(file, length, knownHeader: false)];
      }
      if (length > maxBytes) {
        throw const FormatException('对话文件超过 16 MiB。');
      }
      bytes = file.readSync(length);
      if (bytes.length != length || file.lengthSync() != length) {
        throw const FormatException('文件在读取时发生变化，请重新选择。');
      }
    } finally {
      file.closeSync();
    }

    if (_hasMarkdownHeader(bytes)) {
      return _markdownConversations([
        _readOperitMarkdown(bytes),
      ], sha256.convert(bytes).toString());
    }
    final fields = _checkStructure(bytes);
    final Object? data;
    try {
      data = utf8.decoder.fuse(json.decoder).convert(bytes);
    } on FormatException {
      throw const FormatException('无法识别对话文件，请选择聊天 JSON、JSONL、Operit Markdown 或聊天备份。');
    }
    if (data is Map && data.containsKey('archiveType')) {
      return _readOperit(data, bytes);
    }
    if (data case {'session': String title, 'messages': List messages}) {
      if (fields > maxRows * 12) {
        throw const FormatException('对话文件包含过多 JSON 字段。');
      }
      if (messages.isEmpty) throw const FormatException('文件中没有可导入的消息。');
      if (messages.length > maxRows) {
        throw const FormatException('单次最多导入 10000 条消息。');
      }
      final rows = <OxImportedTranscriptRow>[];
      for (final entry in messages) {
        if (entry case {'role': String role, 'text': String text}
            when role == 'user' || role == 'assistant' || role == 'summary') {
          final author = entry['cardGreeting'];
          ({String agentId, String name})? greeting;
          if (author != null) {
            if (author case {'agentId': String id, 'name': String name}
                when role == 'assistant' && id.isNotEmpty) {
              greeting = (agentId: id, name: name);
            } else {
              throw FormatException('第 ${rows.length + 1} 条消息的开场白署名无效。');
            }
          }
          final name = entry['sourceAuthor'];
          if (name != null && (name is! String || greeting != null)) {
            throw FormatException('第 ${rows.length + 1} 条消息的来源署名无效。');
          }
          rows.add((
            user: role == 'user',
            summary: role == 'summary',
            text: text,
            greeting: greeting,
            author: name as String?,
            timestampMs: _timestamp(entry['timestampMs']),
          ));
        } else {
          throw FormatException('第 ${rows.length + 1} 条消息缺少有效的角色或正文。');
        }
      }
      return [
        OxImportedTranscript._(
          title,
          UnmodifiableListView(rows),
          _transcriptHash(['ox-json', _orderedJson(data)]),
          legacyDigests: List.unmodifiable({
            sha256.convert(bytes).toString(),
            _legacyOxExportDigest(title, messages),
          }),
        ),
      ];
    }
    if (data case {'info': Map info, 'messages': List messages}
        when info['id'] is String && (info['id'] as String).startsWith('ses')) {
      return [_readOpenCode(info, messages)];
    }
    if (data is List ||
        data is Map &&
            (data.containsKey('formatVersion') || data.containsKey('chats'))) {
      return _readOperit(data, bytes);
    }
    throw const FormatException(
      '无法识别此对话格式。请选择来源应用导出的聊天或会话文件。',
    );
  }

  static String _transcriptHash(Object? data) =>
      sha256.convert(utf8.encode(jsonEncode(data))).toString();

  static Object? _orderedJson(Object? value) => switch (value) {
    Map<String, dynamic> map => {
      for (final key in map.keys.toList()..sort()) key: _orderedJson(map[key]),
    },
    List<dynamic> list => list.map(_orderedJson).toList(),
    _ => value,
  };

  // 旧版保存了导出文件的字节摘要。恢复原导出键序后仍可找到已有副本。
  static String _legacyOxExportDigest(String title, List<dynamic> messages) {
    const fields = [
      'id', 'role', 'cardGreeting', 'timestampMs', 'sourceAuthor', 'tokens', 'text',
    ];
    return _transcriptHash({
      'session': title,
      'messages': [
        for (final message in messages.cast<Map<String, dynamic>>())
          {
            for (final field in fields)
              if (message.containsKey(field))
                field: switch ((field, message[field])) {
                  ('cardGreeting', {'agentId': final id, 'name': final name}) =>
                    {'agentId': id, 'name': name},
                  (_, final value) => value,
                },
          },
      ],
    });
  }

  // 旧 Ox 文件没有时间戳，0 也是原有的未知时间标记。
  static int _timestamp(Object? value) {
    if (value == null || value == 0) return 0;
    if (value is int && value.abs() <= 8640000000000000) return value;
    throw const FormatException('消息时间不是有效的毫秒时间戳。');
  }

  // 在 JSON 解码器分配容器前限定规模。文本中的标点与转义字符不计入结构。
  static int _checkStructure(Uint8List bytes) {
    var quoted = false;
    var depth = 0;
    var separators = 0;
    for (var i = 0; i < bytes.length; i++) {
      final byte = bytes[i];
      if (quoted) {
        if (byte == 0x5c) {
          i++;
        } else if (byte == 0x22) {
          quoted = false;
        }
        continue;
      }
      switch (byte) {
        case 0x22: // "
          quoted = true;
        case 0x5b || 0x7b: // [ {
          if (++depth > 64) throw const FormatException('对话文件的 JSON 嵌套过深。');
        case 0x5d || 0x7d: // ] }
          depth--;
        case 0x2c: // ,
          // Operit 回复还可随附多个候选和计时字段。
          if (++separators > maxRows * 40) {
            throw const FormatException('对话文件包含过多 JSON 字段。');
          }
      }
    }
    return separators;
  }
}
