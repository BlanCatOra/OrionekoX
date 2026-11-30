import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../attachments/ox_attachment_bytes.dart';
import '../attachments/ox_workspace_store.dart';

/// 独立 Agent 归档携带的只读工作区原件。
class OxBackupWorkspaceOriginals {
  OxBackupWorkspaceOriginals._(this.owner, this.files, this._bytes);

  static const key = 'workspaceOriginalFiles';
  static const maxFiles = 200;
  static const maxBytes = 32 * 1024 * 1024;
  static const _invalid = FormatException('归档中的工作区原件格式无效。');

  final String owner;
  final List<OxWorkspaceFile> files;
  final Map<String, Uint8List> _bytes;
  Directory? _written;

  static OxBackupWorkspaceOriginals? inspect(
    Map data, {
    required String? owner,
  }) {
    if (!data.containsKey(key)) return null;
    final section = data[key];
    if (owner == null ||
        !OxWorkspaceOriginal.validArchiveOwner(owner) ||
        section is! Map ||
        section.length > maxFiles) {
      throw _invalid;
    }
    final files = <OxWorkspaceFile>[];
    final originals = <String, Uint8List>{};
    const limit = OxWorkspaceOriginal.archiveFileLimit;
    var remaining = maxBytes;
    for (final entry in section.entries) {
      final path = entry.key;
      final encoded = entry.value;
      if (path is! String ||
          path.length > 4096 ||
          !OxWorkspaceOriginal.validRelativePath(path) ||
          encoded is! String ||
          encoded.length > ((limit + 2) ~/ 3) * 4) {
        throw _invalid;
      }
      final bytes = base64Decode(encoded);
      remaining -= bytes.length;
      if (bytes.length > limit || remaining < 0) throw _invalid;
      final digest = sha256.convert(bytes).toString();
      originals.putIfAbsent(digest, () => bytes);
      final name = path.split('/').last;
      files.add(
        OxWorkspaceFile(
          path: path,
          ownerId: owner,
          sourceName: name,
          kind: OxWorkspaceFileKind.fromPath(name),
          original: OxWorkspaceOriginal(
            sourceAgentId: owner,
            relativePath: path,
            byteCount: bytes.length,
            sha256: digest,
            fromArchive: true,
          ),
        ),
      );
    }
    return files.isEmpty
        ? null
        : OxBackupWorkspaceOriginals._(owner, files, originals);
  }

  Future<void> write(String? statePath) async {
    if (statePath == null) {
      throw const FormatException('请打开本机资料目录后导入工作区原件。');
    }
    final parent = File(statePath).absolute.parent;
    await parent.create(recursive: true);
    final base = await parent.resolveSymbolicLinks();
    final root = Directory('$base/${OxWorkspaceOriginal.archiveDirectory}');
    if (await _type(root.path) == FileSystemEntityType.notFound) {
      await root.create();
    }
    if (await _type(root.path) != FileSystemEntityType.directory) {
      throw const FormatException('工作区原件目录无法写入。');
    }
    final destination = '${root.path}/$owner';
    final existing = await _type(destination);
    if (existing == FileSystemEntityType.directory) {
      for (final entry in _bytes.entries) {
        final path = '$destination/${entry.key}';
        if (await _type(path) != FileSystemEntityType.file ||
            await readAttachmentDigest(
                  path: path,
                  expectedBytes: entry.value.length,
                  checkSize: (_) {},
                ) !=
                entry.key) {
          throw const FormatException('本机同一归档的原件不完整。');
        }
      }
      return;
    }
    if (existing != FileSystemEntityType.notFound) {
      throw const FormatException('工作区原件目录无法写入。');
    }

    final staged = await root.createTemp('.archive-');
    try {
      for (final entry in _bytes.entries) {
        await File('${staged.path}/${entry.key}')
            .writeAsBytes(entry.value, flush: true);
      }
      _written = await staged.rename(destination);
    } finally {
      if (await staged.exists()) await staged.delete(recursive: true);
    }
  }

  Future<void> rollback() async {
    final written = _written;
    if (written == null) return;
    if (await _type(written.parent.path) == FileSystemEntityType.directory &&
        await _type(written.path) == FileSystemEntityType.directory) {
      await written.delete(recursive: true);
    }
    _written = null;
  }

  static Future<FileSystemEntityType> _type(String path) =>
      FileSystemEntity.type(path, followLinks: false);
}
