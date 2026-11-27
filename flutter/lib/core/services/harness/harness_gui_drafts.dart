import 'dart:convert';
import 'dart:io';

import '../attachments/ox_attachment_bytes.dart';
import '../ox_file_picker_service.dart';
import 'harness_attachment.dart';
import 'harness_digest.dart';

typedef OxGuiHandoffSubmission = ({String id, String text, int after});

typedef OxGuiHandoffDraft = ({
  String text,
  OxGuiHandoffSubmission? submission,
  OxGuiDraftAttachment? attachment,
});
typedef _StoredDraft = ({OxGuiHandoffDraft draft, int expiresAt});

class OxGuiDraftAttachment {
  const OxGuiDraftAttachment._(
    this._scope,
    this._reference,
    this.name,
    this.bytes,
    this.sha256,
  );

  final String _scope;
  final String _reference;
  final String name;
  final int bytes;
  final String sha256;

  static final _imageExtension = RegExp(
    r'\.(png|jpe?g|webp|gif)$',
    caseSensitive: false,
  );
  bool get isImage => _imageExtension.hasMatch(name);
  String get _fileName => '$_scope.$_reference.file';

  Map<String, Object> _toJson() => {
    'file': _reference,
    'name': name,
    'bytes': bytes,
    'sha256': sha256,
  };
}

/// 本机临时草稿按 Agent、连接和分享分别保存。
class OxGuiHandoffDrafts {
  OxGuiHandoffDrafts(String? statePath)
    : _directory = statePath == null ? null : Directory('$statePath.handoff');

  final Directory? _directory;
  Directory? _temporaryAttachmentDirectory;
  final _memory = <String, _StoredDraft>{};
  static const maxTextBytes = 512 * 1024;
  static const _maxRecordBytes = maxTextBytes + 2048;
  static const _referencePattern = r'[0-9]{1,12}-[0-9]{1,20}-[0-9]{1,16}';
  static final _digest = RegExp(r'^[a-f0-9]{64}$');
  static final _id = RegExp(r'^[a-f0-9]{32}$');
  static final _reference = RegExp('^$_referencePattern\$');
  static final _attachmentName = RegExp(
    r'^[a-f0-9]{64}\.'
    '$_referencePattern'
    r'\.file$',
  );
  static int _fileSequence = 0;

  static String scope(String agent, String binding, String share) =>
      OxHarnessDigest.sha256Hex(jsonEncode([agent, binding, share]));

  static bool fits(String text) =>
      text.length <= maxTextBytes &&
      utf8.encode(jsonEncode(text)).length <= maxTextBytes;

  static void _checkDirectory(Directory directory) {
    final type = FileSystemEntity.typeSync(directory.path, followLinks: false);
    if (type != FileSystemEntityType.notFound &&
        type != FileSystemEntityType.directory) {
      throw const FileSystemException('接续草稿目录不可用');
    }
  }

  File _file(String scope) {
    if (!_digest.hasMatch(scope)) throw const FormatException('草稿归属无效');
    final directory = _directory!;
    _checkDirectory(directory);
    return File('${directory.path}${Platform.pathSeparator}$scope.json');
  }

  Directory _attachmentDirectory() {
    final drafts = _directory;
    if (drafts == null) {
      return _temporaryAttachmentDirectory ??= Directory.systemTemp
          .createTempSync('ox-handoff-files-');
    }
    _checkDirectory(drafts);
    final directory = Directory(
      '${drafts.path}${Platform.pathSeparator}attachments',
    );
    _checkDirectory(directory);
    return directory;
  }

  File _attachmentFile(String name) =>
      File('${_attachmentDirectory().path}${Platform.pathSeparator}$name');

  Future<OxGuiDraftAttachment> copyAttachment(
    String scope,
    OxPickedFile picked, {
    required bool Function() active,
  }) async {
    if (!_digest.hasMatch(scope)) throw const FormatException('草稿归属无效');
    final name = OxHarnessAttachment.safeDisplayName(picked.name);
    final size = picked.sizeBytes;
    _checkAttachmentSize(size);
    if (!_validName(name)) {
      throw const FormatException('附件名称过长，请重新选择。');
    }
    final reference =
        '$pid-${DateTime.now().microsecondsSinceEpoch}-${_fileSequence++}';
    final copy = _attachmentFile('$scope.$reference.file');
    await copy.parent.create(recursive: true);
    await copy.create(exclusive: true);
    var saved = false;
    try {
      final target = await copy.open(mode: FileMode.write);
      late final String sha256;
      try {
        sha256 = await readAttachmentDigest(
          path: picked.path,
          expectedBytes: size,
          checkSize: _checkAttachmentSize,
          onChunk: target.writeFromSync,
          active: active,
        );
        await target.flush();
      } finally {
        await target.close();
      }
      saved = true;
      return OxGuiDraftAttachment._(scope, reference, name, size, sha256);
    } finally {
      if (!saved) _discardFile(copy);
    }
  }

  Future<OxHarnessAttachment> describeAttachment(
    String scope,
    OxGuiDraftAttachment attachment, {
    required String owner,
    required String messageId,
    required bool Function() active,
  }) async {
    if (scope != attachment._scope) throw const FormatException('草稿附件归属无效');
    final file = _attachmentFile(attachment._fileName);
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
        FileSystemEntityType.file) {
      throw const FormatException('本机附件已不存在。');
    }
    final sha256 = await readAttachmentDigest(
      path: file.path,
      expectedBytes: attachment.bytes,
      checkSize: _checkAttachmentSize,
      active: active,
    );
    if (sha256 != attachment.sha256) {
      throw const FormatException('本机附件已更改。');
    }
    return OxHarnessAttachment.describe(
      owner: owner,
      messageId: messageId,
      filePath: file.path,
      displayName: attachment.name,
      kind: attachment.isImage ? 'image' : 'file',
      knownSha256: attachment.sha256,
      knownBytes: attachment.bytes,
    );
  }

  static void _checkAttachmentSize(int size) {
    if (size <= 0) throw const FormatException('所选附件为空，请重新选择。');
    if (size > OxFilePickerService.maxAttachmentBytes) {
      throw const FormatException('单个附件最大为 16 MiB。');
    }
  }

  static bool _validName(String name) =>
      OxHarnessAttachment.safeDisplayName(name) == name &&
      utf8.encode(jsonEncode(name)).length <= 1024;

  void discardAttachment(OxGuiDraftAttachment attachment) {
    try {
      _attachmentFile(attachment._fileName).deleteSync();
    } on FileSystemException {
      // 下次清理过期草稿时再检查残留副本。
    }
  }

  static void _discardFile(File file) {
    try {
      file.deleteSync();
    } on FileSystemException {
      // 下次清理过期草稿时再检查残留副本。
    }
  }

  OxGuiHandoffDraft? read(String scope) {
    final record = _record(scope);
    if (record != null &&
        record.expiresAt <= DateTime.now().millisecondsSinceEpoch) {
      _remove(scope, record.draft.attachment);
      return null;
    }
    return record?.draft;
  }

  _StoredDraft? _record(String scope) {
    if (_directory == null) return _memory[scope];
    final file = _file(scope);
    if (FileSystemEntity.typeSync(file.path, followLinks: false) !=
        FileSystemEntityType.file) {
      return null;
    }
    final Object? raw;
    try {
      final handle = file.openSync();
      late final List<int> bytes;
      try {
        bytes = handle.readSync(_maxRecordBytes);
      } finally {
        handle.closeSync();
      }
      if (bytes.length >= _maxRecordBytes) return null;
      raw = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      return null;
    } on PathNotFoundException {
      return null;
    }
    if (raw case {'until': final int expiry, 'text': final String text}
        when fits(text)) {
      final attachment = _readAttachment(scope, raw['attachment']);
      final submission = switch (raw) {
        {'turn': final String id, 'after': final int after}
            when _id.hasMatch(id) && after >= 0 && after < 1000000000000 =>
          (id: id, text: text, after: after),
        _ => null,
      };
      return (
        expiresAt: expiry,
        draft: (text: text, submission: submission, attachment: attachment),
      );
    }
    return null;
  }

  static OxGuiDraftAttachment? _readAttachment(String scope, Object? raw) {
    if (raw == null) return null;
    if (raw
        case {
          'file': final String reference,
          'name': final String name,
          'bytes': final int bytes,
          'sha256': final String sha256,
        }
        when _reference.hasMatch(reference) &&
            _validName(name) &&
            _digest.hasMatch(sha256) &&
            bytes > 0 &&
            bytes <= OxFilePickerService.maxAttachmentBytes) {
      return OxGuiDraftAttachment._(scope, reference, name, bytes, sha256);
    }
    throw const FormatException('接续草稿附件记录无效');
  }

  void pruneExpired() {
    final directory = _directory;
    if (directory == null) {
      for (final scope in _memory.keys.toList()) {
        read(scope);
      }
      return;
    }
    if (FileSystemEntity.typeSync(directory.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      return;
    }
    final names = RegExp(r'^[a-f0-9]{64}\.json$');
    final retainedAttachments = <String>{};
    for (final file
        in directory.listSync(followLinks: false).whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (!names.hasMatch(name)) continue;
      try {
        if (read(name.substring(0, 64))?.attachment case final attachment?) {
          retainedAttachments.add(attachment._fileName);
        }
      } on FormatException {
        // 单条损坏的记录不影响其他分享。
      }
    }
    final copies = _attachmentDirectory();
    if (!copies.existsSync()) return;
    final cutoff = DateTime.now().subtract(const Duration(minutes: 15));
    for (final file in copies.listSync(followLinks: false).whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (_attachmentName.hasMatch(name) &&
          !retainedAttachments.contains(name) &&
          file.lastModifiedSync().isBefore(cutoff)) {
        _discardFile(file);
      }
    }
  }

  void write(String scope, OxGuiHandoffDraft draft, DateTime until) {
    final attachment = draft.attachment;
    if (attachment != null && scope != attachment._scope) {
      throw const FormatException('草稿附件归属无效');
    }
    final remove =
        !until.isAfter(DateTime.now()) ||
        (draft.text.isEmpty && attachment == null);
    if (!remove && !fits(draft.text)) {
      throw const FormatException('接续草稿超出长度上限');
    }
    OxGuiDraftAttachment? previous;
    try {
      previous = _record(scope)?.draft.attachment;
    } on FormatException {
      // 新草稿可替换损坏的记录。
    }
    if (remove) {
      _remove(scope, previous);
      return;
    }
    if (_directory == null) {
      _memory[scope] = (draft: draft, expiresAt: until.millisecondsSinceEpoch);
    } else {
      _writeFile(_file(scope), draft, until);
    }
    if (previous != null && previous._reference != attachment?._reference) {
      discardAttachment(previous);
    }
  }

  void _remove(String scope, OxGuiDraftAttachment? attachment) {
    if (_directory == null) {
      _memory.remove(scope);
    } else {
      try {
        _file(scope).deleteSync();
      } on PathNotFoundException {
        // 空草稿尚未保存。
      }
    }
    if (attachment != null) discardAttachment(attachment);
  }

  void _writeFile(File file, OxGuiHandoffDraft draft, DateTime until) {
    file.parent.createSync(recursive: true);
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
          if (draft.attachment case final attachment?)
            'attachment': attachment._toJson(),
        }),
        flush: true,
      );
      temporary.renameSync(file.path);
    } finally {
      if (temporary.existsSync()) temporary.deleteSync();
    }
  }
}
