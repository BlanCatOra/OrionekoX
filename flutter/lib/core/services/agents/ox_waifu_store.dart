import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:orionekox/core/services/chat_features/ox_reply_split.dart';

/// 每个 Agent 拥有一个独立的宿主文件；没有持久化目录时仅供内存会话使用。
class OxWaifuStore {
  OxWaifuStore(String? statePath)
    : _base = statePath == null ? null : File(statePath).parent;
  final Directory? _base;
  final _memory = <String, String>{};

  void _checkId(String id) {
    if (id.isEmpty ||
        id == '.' ||
        id == '..' ||
        id.contains(RegExp(r'[/\\\x00]'))) {
      throw const FormatException('无效的 Agent 标识');
    }
  }

  File _file(String id) {
    _checkId(id);
    final root = '${_base!.path}/oxworkspace';
    final path = '$root/$id/waifu.md';
    for (final item in [root, '$root/$id']) {
      final type = FileSystemEntity.typeSync(item, followLinks: false);
      if (type != FileSystemEntityType.notFound &&
          type != FileSystemEntityType.directory) {
        throw const FormatException('Agent 工作区路径无效');
      }
    }
    for (final item in [path, '$path.bak', '$path.new']) {
      final type = FileSystemEntity.typeSync(item, followLinks: false);
      if (type != FileSystemEntityType.notFound &&
          type != FileSystemEntityType.file) {
        throw const FormatException('waifu.md 需要是工作区内的普通文件');
      }
    }
    // Android AtomicFile 的旧备份可能是中断写入前最后一份完整原文。
    final backup = File('$path.bak');
    return backup.existsSync() ? backup.renameSync(path) : File(path);
  }

  String? read(String id) {
    _checkId(id);
    if (_base == null) return _memory[id];
    final file = _file(id);
    if (!file.existsSync()) return null;
    final handle = file.openSync();
    try {
      final bytes = handle.readSync(OxReplyRules.maxBytes + 1);
      if (bytes.length > OxReplyRules.maxBytes) {
        throw const FormatException('waifu.md 不能超过 32 KB');
      }
      return utf8.decode(bytes);
    } finally {
      handle.closeSync();
    }
  }

  OxReplyRules resolve(String id, OxReplyMode global) {
    final raw = read(id);
    return (raw == null ? OxReplyRules.legacy : OxReplyRules.parse(raw))
        .resolve(global);
  }

  void save(String id, String raw, {required String? previous}) {
    OxReplyRules.parse(raw);
    final current = read(id);
    if (current == raw) return;
    if (current != previous) throw const FormatException('文件已在其他地方更改，当前草稿已保留。');
    if (_base == null) {
      _memory[id] = raw;
      return;
    }
    final file = _file(id);
    file.parent.createSync(recursive: true);
    final temp = File('${file.path}.new');
    try {
      temp.writeAsStringSync(raw, flush: true);
      temp.renameSync(file.path);
    } finally {
      if (temp.existsSync()) temp.deleteSync();
    }
  }

  void inherit(String id, {required String? previous}) {
    final current = read(id);
    if (current == null) return;
    if (current != previous) throw const FormatException('文件已更改，请重新打开后确认。');
    if (_base == null) {
      _memory.remove(id);
      return;
    }
    final file = _file(id);
    // 支持旧格式文本的恢复。保留无有效围栏的手写备注。
    try {
      OxReplyRules.parse(current);
    } on FormatException {
      preserveInvalid(id);
      return;
    }
    file.deleteSync();
  }

  /// 保留不能读取或解析的原始字节，再让该 Agent 继承全局设置。
  void preserveInvalid(String id) {
    try {
      final current = read(id);
      if (current == null) return;
      OxReplyRules.parse(current);
    } on FormatException {
      if (_base == null) {
        _memory.remove(id);
        return;
      }
      final file = _file(id);
      final nonce = Random.secure().nextInt(0x7fffffff).toRadixString(16);
      file.renameSync(
        '${file.path}.invalid-${DateTime.now().microsecondsSinceEpoch}-$nonce',
      );
      return;
    }
    throw const FormatException('文件已恢复有效，请重新打开后确认。');
  }
}
