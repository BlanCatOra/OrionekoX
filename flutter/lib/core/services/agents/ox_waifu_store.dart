import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:orionekox/core/services/chat_features/ox_reply_split.dart';

class OxWaifuSizeException extends FormatException {
  const OxWaifuSizeException() : super('waifu.md 不能超过 32 KB');
}

/// 每个 Agent 拥有一个独立的宿主文件；没有持久化目录时仅供内存会话使用。
class OxWaifuStore {
  OxWaifuStore(String? statePath, {this.beforeEdit})
    : _base = statePath == null ? null : File(statePath).parent;
  final Directory? _base;
  final void Function(String id)? beforeEdit;
  final _memory = <String, String>{};

  static bool validId(String id) =>
      id.isNotEmpty &&
      id != '.' &&
      id != '..' &&
      !id.contains(RegExp(r'[/\\\x00]'));

  static void _checkId(String id) {
    if (!validId(id)) throw const FormatException('无效的 Agent 标识');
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
    for (final item in [path, '$path.bak', '$path.new', '$path.lock']) {
      final type = FileSystemEntity.typeSync(item, followLinks: false);
      if (type != FileSystemEntityType.notFound &&
          type != FileSystemEntityType.file) {
        throw const FormatException('waifu.md 需要是工作区内的普通文件');
      }
    }
    return File(path);
  }

  // Android AtomicFile 的 .bak 是中断写入前最后一份完整原文。只读操作直接读取它。
  static String withoutBom(String raw) =>
      raw.startsWith('\uFEFF') ? raw.substring(1) : raw;

  String? read(String id) {
    final raw = readDocument(id);
    return raw == null ? null : withoutBom(raw);
  }

  String? readDocument(String id) {
    _checkId(id);
    if (_base == null) return _memory[id];
    final file = _file(id);
    final backup = File('${file.path}.bak');
    final source = backup.existsSync() ? backup : file;
    final RandomAccessFile handle;
    try {
      handle = source.openSync();
    } on PathNotFoundException {
      return null;
    }
    try {
      final bytes = handle.readSync(OxReplyRules.maxBytes + 1);
      if (bytes.length > OxReplyRules.maxBytes) {
        throw const OxWaifuSizeException();
      }
      final text = utf8.decode(bytes);
      return bytes.length >= 3 &&
              bytes[0] == 0xef &&
              bytes[1] == 0xbb &&
              bytes[2] == 0xbf
          ? '\uFEFF$text'
          : text;
    } finally {
      handle.closeSync();
    }
  }

  OxReplyRules resolve(String id, OxReplyMode global) {
    final raw = read(id);
    return (raw == null ? OxReplyRules.defaults : OxReplyRules.parse(raw))
        .resolve(global);
  }

  T _locked<T>(String id, T Function(File?) change) {
    _checkId(id);
    if (_base == null) return change(null);
    final file = _file(id);
    file.parent.createSync(recursive: true);
    final guard = File('${file.path}.lock').openSync(mode: FileMode.append);
    try {
      try {
        guard.lockSync(FileLock.exclusive);
      } on FileSystemException {
        throw const FileSystemException('另一处正在保存切句规则，请稍后重试。');
      }
      final backup = File('${file.path}.bak');
      if (backup.existsSync()) backup.renameSync(file.path);
      return change(file);
    } finally {
      guard.closeSync();
    }
  }

  void _write(String id, File? file, String raw) {
    if (file == null) {
      _memory[id] = raw;
      return;
    }
    final temp = File('${file.path}.new');
    try {
      temp.writeAsStringSync(raw, flush: true);
      temp.renameSync(file.path);
    } finally {
      if (temp.existsSync()) temp.deleteSync();
    }
  }

  static void checkSize(String raw) {
    if (raw.length > OxReplyRules.maxBytes ||
        utf8.encode(raw).length > OxReplyRules.maxBytes) {
      throw const OxWaifuSizeException();
    }
  }

  void save(
    String id,
    String raw, {
    required String? previous,
    bool compareDocument = false,
  }) {
    beforeEdit?.call(id);
    checkSize(raw);
    OxReplyRules.parse(withoutBom(raw));
    _locked(id, (file) {
      final current = compareDocument ? readDocument(id) : read(id);
      if (current == raw) return;
      if (current != previous) {
        throw const FormatException('文件已在其他地方更改，当前草稿已保留。');
      }
      _write(id, file, raw);
    });
  }

  /// 相同原文可重试；存在其他内容（包括无法解码的旧文件）时保留原件。
  bool installIfMissing(String id, String raw) {
    OxReplyRules.parse(withoutBom(raw));
    try {
      final existing = readDocument(id);
      if (existing != null) return existing == raw;
      return _locked(id, (file) {
        final current = readDocument(id);
        if (current != null) return current == raw;
        _write(id, file, raw);
        return true;
      });
    } on FormatException {
      return false;
    }
  }

  void inherit(
    String id, {
    required String? previous,
    bool compareDocument = false,
  }) {
    beforeEdit?.call(id);
    if (readDocument(id) == null) return;
    _locked(id, (file) {
      final document = readDocument(id);
      if (document == null) return;
      final text = withoutBom(document);
      if ((compareDocument ? document : text) != previous) {
        throw const FormatException('文件已更改，请重新打开后确认。');
      }
      try {
        OxReplyRules.parse(text);
      } on FormatException {
        _preserve(id, file);
        return;
      }
      if (file == null) {
        _memory.remove(id);
      } else {
        file.deleteSync();
      }
    });
  }

  void _preserve(String id, File? file) {
    if (file == null) {
      _memory.remove(id);
      return;
    }
    final nonce = Random.secure().nextInt(0x7fffffff).toRadixString(16);
    file.renameSync(
      '${file.path}.invalid-${DateTime.now().microsecondsSinceEpoch}-$nonce',
    );
  }

  /// 保留不能读取或解析的原始字节，再让该 Agent 继承全局设置。
  void preserveInvalid(String id) {
    beforeEdit?.call(id);
    _locked(id, (file) {
      try {
        final current = read(id);
        if (current == null) return;
        OxReplyRules.parse(current);
      } on FormatException {
        _preserve(id, file);
        return;
      }
      throw const FormatException('文件已恢复有效，请重新打开后确认。');
    });
  }
}
