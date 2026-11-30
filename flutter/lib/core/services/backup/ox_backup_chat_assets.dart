import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../attachments/ox_attachment_bytes.dart';

typedef OxBackupChatFile = ({String path, int bytes});
typedef OxBackupChatFiles = Map<String, OxBackupChatFile>;

/// 聊天备份中的附件字节。在状态提交前，由导入队列负责暂存和回滚。
final class OxBackupChatAssets {
  OxBackupChatAssets._(this._files, this._stagedFiles);

  static const key = 'chatAttachmentFiles';
  static const _maxFile = 16 * 1024 * 1024;
  static const _maxTotal = 64 * 1024 * 1024;
  static const legacyFileLimit = 64 * 1024 * 1024;
  static final _digest = RegExp(r'^[0-9a-f]{64}$');
  static const _invalid = FormatException('备份中的聊天附件数据无效。');
  static const _badReference = FormatException('备份中的聊天附件引用与原件不符。');
  static const _tooLarge = FormatException('聊天附件单个最多 16 MiB，合计最多 64 MiB。');

  final Map<String, Uint8List> _files;
  final OxBackupChatFiles _stagedFiles;
  int get count => _files.length + _stagedFiles.length;

  Directory? _staged;
  bool _writing = false;

  /// 校验内容并从备份数据段取出原件，避免原件编码进入应用状态。
  static OxBackupChatAssets inspect(
    Map data, {
    OxBackupChatFiles stagedFiles = const {},
  }) {
    for (final entry in stagedFiles.entries) {
      if (!_digest.hasMatch(entry.key) ||
          entry.value.bytes < 0 ||
          entry.value.bytes > legacyFileLimit) {
        throw _invalid;
      }
    }
    if (!data.containsKey(key)) {
      return OxBackupChatAssets._(const {}, stagedFiles);
    }
    final raw = data[key];
    if (raw is! Map) throw _invalid;
    final files = <String, Uint8List>{};
    var remaining = _maxTotal;
    for (final entry in raw.entries) {
      final digest = entry.key;
      final encoded = entry.value;
      if (digest is! String ||
          !_digest.hasMatch(digest) ||
          stagedFiles.containsKey(digest) ||
          encoded is! String) {
        throw _invalid;
      }
      final available = remaining < _maxFile ? remaining : _maxFile;
      if (encoded.length > ((available + 2) ~/ 3) * 4) throw _tooLarge;
      final Uint8List bytes;
      try {
        bytes = base64Decode(encoded);
      } on FormatException {
        throw _invalid;
      }
      if (bytes.length > available) throw _tooLarge;
      if (sha256.convert(bytes).toString() != digest) throw _invalid;
      files[digest] = bytes;
      remaining -= bytes.length;
    }
    data.remove(key);
    return OxBackupChatAssets._(files, stagedFiles);
  }

  /// 仅为合并结果引用的原件分配本机文件。队列应在落盘失败时调用 rollback。
  Future<void> write(String? statePath, Map merged) async {
    if (_writing || _staged != null) throw StateError('聊天附件已开始暂存。');
    final threads = merged['chatMessages'];
    if (threads is! Map) return;
    final plan = _prepare(threads);
    if (plan.references.isEmpty) return;
    if (statePath == null || statePath.isEmpty) {
      throw const FileSystemException('请打开本机资料目录后恢复聊天附件。');
    }

    _writing = true;
    try {
      final root = Directory('$statePath.chat-attachments').absolute;
      final type = await FileSystemEntity.type(root.path, followLinks: false);
      if (type == FileSystemEntityType.notFound) {
        await root.create(recursive: true);
      }
      if (await FileSystemEntity.type(root.path, followLinks: false) !=
          FileSystemEntityType.directory) {
        throw const FileSystemException('本机聊天附件目录不可用。');
      }
      final staging = await root.createTemp('import-');
      _staged = staging;
      for (final entry in plan.references.entries) {
        final file = File(
          '${staging.path}${Platform.pathSeparator}${entry.key}',
        );
        if (_stagedFiles[entry.key] case final source?) {
          if (await FileSystemEntity.type(source.path, followLinks: false) !=
              FileSystemEntityType.file) {
            throw _badReference;
          }
          await File(source.path).copy(file.path);
          final actual = await readAttachmentDigest(
            path: file.path,
            expectedBytes: source.bytes,
            checkSize: (_) {},
          );
          if (actual != entry.key) throw _badReference;
        } else {
          await file.writeAsBytes(_files[entry.key]!, flush: true);
        }
        for (final row in entry.value) {
          row['path'] = file.path;
        }
      }
      merged['chatMessages'] = plan.threads;
    } on FileSystemException {
      await _clearStaging();
      throw const FileSystemException('无法暂存聊天附件，请检查本机存储。');
    } catch (_) {
      await _clearStaging();
      rethrow;
    } finally {
      _writing = false;
    }
  }

  ({Map threads, Map<String, List<Map>> references}) _prepare(Map threads) {
    final prepared = Map.of(threads);
    final references = <String, List<Map>>{};
    for (final entry in threads.entries) {
      final rows = entry.value;
      if (rows is! List) continue;
      List? updatedMessages;
      for (final (messageIndex, message) in rows.indexed) {
        if (message is! Map || message['attachments'] is! List) continue;
        final attachments = message['attachments'] as List;
        List? updatedAttachments;
        for (final (index, row) in attachments.indexed) {
          if (row is! Map || !row.containsKey('backupFile')) continue;
          final digest = row['backupFile'];
          final bytes = digest is String
              ? _files[digest]?.length ?? _stagedFiles[digest]?.bytes
              : null;
          if (digest is! String ||
              bytes == null ||
              row['sha256'] != digest ||
              row['bytes'] is! int ||
              row['bytes'] != bytes) {
            throw _badReference;
          }
          final local = Map.of(row)
            ..remove('backupFile')
            ..remove('path');
          (references[digest] ??= []).add(local);
          (updatedAttachments ??= List.of(attachments))[index] = local;
        }
        if (updatedAttachments != null) {
          (updatedMessages ??= List.of(rows))[messageIndex] = {
            ...message,
            'attachments': updatedAttachments,
          };
        }
      }
      if (updatedMessages != null) prepared[entry.key] = updatedMessages;
    }
    return (threads: prepared, references: references);
  }

  /// 释放本次导入的暂存目录。仅在状态尚未提交时调用。
  Future<void> rollback() async {
    if (_writing) throw StateError('请等待聊天附件暂存结束。');
    await _clearStaging();
  }

  Future<void> _clearStaging() async {
    final directory = _staged;
    if (directory == null) return;
    try {
      final rootType = await FileSystemEntity.type(
        directory.parent.path,
        followLinks: false,
      );
      if (rootType == FileSystemEntityType.directory) {
        final type = await FileSystemEntity.type(
          directory.path,
          followLinks: false,
        );
        if (type == FileSystemEntityType.directory) {
          await directory.delete(recursive: true);
        } else if (type != FileSystemEntityType.notFound) {
          throw const FileSystemException('聊天附件暂存目录已变更。');
        }
      } else if (rootType != FileSystemEntityType.notFound) {
        throw const FileSystemException('聊天附件目录已变更。');
      }
      _staged = null;
    } on PathNotFoundException {
      _staged = null;
    } on FileSystemException {
      throw const FileSystemException('无法清理未提交的聊天附件。');
    }
  }
}
