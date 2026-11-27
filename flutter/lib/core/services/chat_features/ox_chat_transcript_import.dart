import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';

typedef OxImportedTranscriptRow = ({
  bool user,
  String text,
  ({String agentId, String name})? greeting,
});

/// 只接收对话导出的角色、正文和开场白署名。文件内的标识不参与本机消息关联。
class OxImportedTranscript {
  const OxImportedTranscript._(this.title, this.rows, this.digest);

  final String title;
  final List<OxImportedTranscriptRow> rows;
  final String digest;

  static const maxBytes = 16 * 1024 * 1024;
  static const maxRows = 10000;
  static const _channel = MethodChannel('orionekox/file_picker');

  static Future<OxImportedTranscript?> open() async {
    final String? path;
    if (Platform.isAndroid) {
      path = await _channel.invokeMethod<String>('openTranscript');
    } else {
      final paths = await _channel.invokeListMethod<String>('pickFiles', {
        'allowMultiple': false,
        'extensions': ['json'],
      });
      path = paths?.firstOrNull;
    }
    if (path == null || path.isEmpty) return null;
    try {
      return await readFile(path);
    } finally {
      if (Platform.isAndroid) await File(path).delete();
    }
  }

  static Future<OxImportedTranscript> readFile(String path) =>
      Isolate.run(() => _read(path));

  static OxImportedTranscript _read(String path) {
    final file = File(path).openSync();
    final Uint8List bytes;
    try {
      final length = file.lengthSync();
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

    _checkStructure(bytes);
    final Object? data;
    try {
      data = utf8.decoder.fuse(json.decoder).convert(bytes);
    } on FormatException {
      throw const FormatException('无法读取 JSON，请选择导出的 UTF-8 对话文件。');
    }
    if (data case {'session': String title, 'messages': List messages}) {
      if (messages.isEmpty) throw const FormatException('文件中没有可导入的消息。');
      if (messages.length > maxRows) {
        throw const FormatException('单次最多导入 10000 条消息。');
      }
      final rows = <OxImportedTranscriptRow>[];
      for (final entry in messages) {
        if (entry case {'role': String role, 'text': String text}
            when role == 'user' || role == 'assistant') {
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
          rows.add((user: role == 'user', text: text, greeting: greeting));
        } else {
          throw FormatException('第 ${rows.length + 1} 条消息缺少有效的角色或正文。');
        }
      }
      return OxImportedTranscript._(
        title,
        UnmodifiableListView(rows),
        sha256.convert(bytes).toString(),
      );
    }
    throw const FormatException('请选择 OrionekoX 导出的 JSON 对话文件。');
  }

  // 在 JSON 解码器分配容器前限定规模。文本中的标点与转义字符不计入结构。
  static void _checkStructure(Uint8List bytes) {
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
          // 每条带开场署名的导出记录最多使用六个分隔符。
          if (++separators > maxRows * 12) {
            throw const FormatException('对话文件包含过多 JSON 字段。');
          }
      }
    }
  }
}
