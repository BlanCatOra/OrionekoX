import 'dart:io';
import 'dart:isolate';

import 'ox_attachment_bytes.dart';
import 'ox_workspace_store.dart';

/// 以文件摘要保存导入原件。工作区清单记录原件归属和显示名称。
final class OxWorkspaceOriginalFiles {
  const OxWorkspaceOriginalFiles(this.statePath);

  final String statePath;

  Future<OxWorkspaceOriginal> importFile(String path, String ownerId) async {
    if (!OxWorkspaceFile.validOwnerId(ownerId)) {
      throw const FormatException('工作区归属无效。');
    }
    final root = (await _root(create: true))!;
    final staging = await root.createTemp('import-');
    try {
      final target = '${staging.path}/original';
      final captured = await Isolate.run(() => _copy(path, target));
      final source = OxWorkspaceOriginal(
        sourceAgentId: ownerId,
        relativePath: captured.digest,
        byteCount: captured.bytes,
        sha256: captured.digest,
        imported: true,
      );
      final destination = File('${root.path}/${captured.digest}');
      final type = await FileSystemEntity.type(
        destination.path,
        followLinks: false,
      );
      if (type == FileSystemEntityType.file) {
        try {
          await _verify(destination, source);
        } on FormatException {
          await File(target).rename(destination.path);
        }
      } else if (type == FileSystemEntityType.notFound) {
        await File(target).rename(destination.path);
      } else {
        throw const FormatException('原件存储位置不可用。');
      }
      return source;
    } finally {
      await staging.delete(recursive: true);
    }
  }

  Future<File?> resolve(
    OxWorkspaceOriginal original, {
    bool verify = false,
  }) async {
    if (!original.imported || !original.isValid) return null;
    final root = await _root();
    if (root == null) return null;
    final file = File('${root.path}/${original.relativePath}');
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
            FileSystemEntityType.file ||
        await file.resolveSymbolicLinks() != file.path ||
        await file.length() != original.byteCount) {
      return null;
    }
    if (verify) await _verify(file, original);
    return file;
  }

  Future<void> discard(OxWorkspaceOriginal original) async {
    if (!original.imported || !original.isValid) return;
    final root = await _root();
    if (root == null) return;
    final file = File('${root.path}/${original.relativePath}');
    if (await FileSystemEntity.type(file.path, followLinks: false) ==
        FileSystemEntityType.file) {
      await file.delete();
    }
  }

  Future<Directory?> _root({bool create = false}) async {
    final directory = File(statePath).absolute.parent;
    if (create) await directory.create(recursive: true);
    final base = await directory.resolveSymbolicLinks();
    final root = Directory('$base/${OxWorkspaceOriginal.documentDirectory}');
    final type = await FileSystemEntity.type(root.path, followLinks: false);
    if (type == FileSystemEntityType.notFound) {
      return create ? root.create() : null;
    }
    if (type != FileSystemEntityType.directory ||
        await root.resolveSymbolicLinks() != root.path) {
      throw const FormatException('原件存储目录不可用。');
    }
    return root;
  }

  static Future<({String digest, int bytes})> _copy(
    String path,
    String target,
  ) async {
    final source = File(path);
    final before = await source.stat();
    if (before.type != FileSystemEntityType.file) {
      throw const FormatException('请选择可读取的普通文件。');
    }
    _checkSize(before.size);
    final output = await File(target).open(mode: FileMode.writeOnly);
    try {
      final digest = await readAttachmentDigest(
        path: source.path,
        expectedBytes: before.size,
        checkSize: _checkSize,
        onChunk: output.writeFromSync,
      );
      final after = await source.stat();
      if (after.modified != before.modified ||
          after.changed != before.changed) {
        throw const FormatException('文件在读取时已改变，请重新选择。');
      }
      await output.flush();
      return (digest: digest, bytes: before.size);
    } finally {
      await output.close();
    }
  }

  static void _checkSize(int bytes) {
    if (bytes <= 0 || bytes > OxWorkspaceOriginal.documentFileLimit) {
      throw const FormatException('请选择非空且不超过 128 MiB 的文件。');
    }
  }

  static Future<void> _verify(File file, OxWorkspaceOriginal original) async {
    final actual = await readAttachmentDigest(
      path: file.path,
      expectedBytes: original.byteCount,
      checkSize: _checkSize,
    );
    if (actual != original.sha256) {
      throw const FormatException('原件已变更，请重新导入。');
    }
  }
}
