import 'dart:convert';
import 'dart:io';

import 'harness_digest.dart';

typedef OxGuiHandoffSubmission = ({String id, String text, int after});

typedef OxGuiHandoffDraft = ({String text, OxGuiHandoffSubmission? submission});

/// 本机临时草稿按 Agent、连接和分享分别保存。
class OxGuiHandoffDrafts {
  OxGuiHandoffDrafts(String? statePath)
    : _directory = statePath == null ? null : Directory('$statePath.handoff');

  final Directory? _directory;
  final _memory = <String, ({OxGuiHandoffDraft draft, DateTime until})>{};
  static const maxTextBytes = 512 * 1024;
  static final _digest = RegExp(r'^[a-f0-9]{64}$');
  static final _id = RegExp(r'^[a-f0-9]{32}$');
  static int _fileSequence = 0;

  static String scope(String agent, String binding, String share) =>
      OxHarnessDigest.sha256Hex(jsonEncode([agent, binding, share]));

  static bool fits(String text) =>
      text.length <= maxTextBytes &&
      utf8.encode(jsonEncode(text)).length <= maxTextBytes;

  File _file(String scope) {
    if (!_digest.hasMatch(scope)) throw const FormatException('草稿归属无效');
    final directory = _directory!;
    final type = FileSystemEntity.typeSync(directory.path, followLinks: false);
    if (type != FileSystemEntityType.notFound &&
        type != FileSystemEntityType.directory) {
      throw const FileSystemException('接续草稿目录不可用');
    }
    return File('${directory.path}${Platform.pathSeparator}$scope.json');
  }

  OxGuiHandoffDraft? read(String scope) {
    final now = DateTime.now();
    if (_directory == null) {
      _memory.removeWhere((_, record) => !record.until.isAfter(now));
      return _memory[scope]?.draft;
    }
    final file = _file(scope);
    if (FileSystemEntity.typeSync(file.path, followLinks: false) !=
        FileSystemEntityType.file) {
      return null;
    }
    return _readFile(file, now);
  }

  OxGuiHandoffDraft? _readFile(File file, DateTime now) {
    try {
      final handle = file.openSync();
      late final List<int> bytes;
      try {
        bytes = handle.readSync(maxTextBytes + 1024);
      } finally {
        handle.closeSync();
      }
      if (bytes.length >= maxTextBytes + 1024) return null;
      final raw = jsonDecode(utf8.decode(bytes));
      if (raw case {'until': final int expiry, 'text': final String text}
          when fits(text)) {
        if (expiry <= now.millisecondsSinceEpoch) {
          file.deleteSync();
          return null;
        }
        if (raw case {'turn': final String id, 'after': final int after}
            when _id.hasMatch(id) && after >= 0 && after < 1000000000000) {
          return (text: text, submission: (id: id, text: text, after: after));
        }
        return (text: text, submission: null);
      }
    } on FormatException {
      return null;
    } on PathNotFoundException {
      return null;
    }
    return null;
  }

  void pruneExpired() {
    final directory = _directory;
    if (directory == null || !directory.existsSync()) return;
    if (FileSystemEntity.typeSync(directory.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      return;
    }
    final now = DateTime.now();
    final names = RegExp(r'^[a-f0-9]{64}\.json$');
    for (final file
        in directory.listSync(followLinks: false).whereType<File>()) {
      if (names.hasMatch(file.uri.pathSegments.last)) _readFile(file, now);
    }
  }

  void write(String scope, OxGuiHandoffDraft draft, DateTime until) {
    final remove = !until.isAfter(DateTime.now()) || draft.text.isEmpty;
    if (!remove && !fits(draft.text)) {
      throw const FormatException('接续草稿超出长度上限');
    }
    if (_directory == null) {
      if (remove) {
        _memory.remove(scope);
      } else {
        _memory[scope] = (draft: draft, until: until);
      }
      return;
    }
    final file = _file(scope);
    if (remove) {
      try {
        file.deleteSync();
      } on PathNotFoundException {
        // 空草稿尚未保存。
      }
      return;
    }
    _directory.createSync(recursive: true);
    final temporary = File('${file.path}.$pid.${_fileSequence++}.new');
    try {
      temporary.writeAsStringSync(
        jsonEncode({
          'until': until.millisecondsSinceEpoch,
          'text': draft.text,
          if (draft.submission case final submission?) ...{
            'turn': submission.id,
            'after': submission.after,
          },
        }),
        flush: true,
      );
      temporary.renameSync(file.path);
    } finally {
      if (temporary.existsSync()) temporary.deleteSync();
    }
  }
}
