import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show Uint8List;

import 'package:crypto/crypto.dart' show sha256;

import '../attachments/ox_attachment_bytes.dart';
import '../attachments/ox_workspace_documents.dart';
import '../attachments/ox_workspace_store.dart';

final class OxLegacyWorkspaces {
  const OxLegacyWorkspaces({
    required this.state,
    required this.completedPaths,
    required this.hasPending,
  });

  final Map<String, dynamic> state;
  final Map<String, List<String>> completedPaths;
  final bool hasPending;
}

const _maxInlineFileBytes = 512 * 1024;
const _maxInlineBytes = 4 * 1024 * 1024;
const _maxNewFiles = 512;
const _workspaceKey = 'workspaceStore';

/// 规划旧版角色工作区。调用方将文件清单和逐路径收据一并保存。
/// 迁移只读取旧目录。超过内联预算的文件保留原件索引，未完成批次在后续启动继续。
Future<OxLegacyWorkspaces> oxPlanLegacyWorkspaces({
  required Directory files,
  required Map<String, dynamic> current,
  required Map<String, String> agentIds,
  required Map<String, List<String>> completedPaths,
}) async {
  final agents = {
    if (current['agents'] case final List rows)
      for (final agent in rows.whereType<Map>())
        if (agent['id'] case final String id
            when id.isNotEmpty && OxWorkspaceFile.validOwnerId(id))
          id,
  };
  final owners =
      agentIds.entries
          .where(
            (entry) =>
                _sourceIdIsValid(entry.key) && agents.contains(entry.value),
          )
          .toList()
        ..sort((left, right) => left.key.compareTo(right.key));
  if (owners.isEmpty) {
    return OxLegacyWorkspaces(
      state: current,
      completedPaths: completedPaths,
      hasPending: false,
    );
  }

  final stored = current[_workspaceKey];
  if (stored != null && stored is! Map<String, dynamic>) {
    return OxLegacyWorkspaces(
      state: current,
      completedPaths: completedPaths,
      hasPending: true,
    );
  }
  final workspace = stored as Map<String, dynamic>? ?? const {};
  final rows = workspace['files'];
  if (rows != null && rows is! List) {
    return OxLegacyWorkspaces(
      state: current,
      completedPaths: completedPaths,
      hasPending: true,
    );
  }
  final existing = rows as List? ?? const [];
  final completed = <String, Set<String>>{
    for (final entry in completedPaths.entries) entry.key: entry.value.toSet(),
  };
  final occupied = <String, Set<String>>{};
  var inlineRoom = _maxInlineBytes;
  var readRoom = _maxInlineBytes;
  for (final row in existing.whereType<Map>()) {
    final owner = row['ownerId'];
    final path = row['path'];
    if (owner is! String || !agents.contains(owner) || path is! String) {
      continue;
    }
    (occupied[owner] ??= {}).add(path);
    if (row['content'] case final String content
        when inlineRoom > 0 && !row.containsKey('original')) {
      inlineRoom = content.length >= inlineRoom
          ? 0
          : (inlineRoom -
                    utf8.encode(content).length -
                    (row['utf8Bom'] == true ? 3 : 0))
                .clamp(0, _maxInlineBytes);
    }
  }

  final additions = <Map<String, dynamic>>[];
  var pending = false;
  try {
    final root = await _workspaceRoot(files);
    workspaces:
    for (final owner in owners) {
      if (root == null) break;
      final source = _append(root, owner.key);
      final receipt = completed[owner.key] ??= {};
      final paths = occupied[owner.value] ??= {};
      await for (final relative in _sourceFiles(source, () => pending = true)) {
        if (receipt.contains(relative)) continue;
        try {
          final file = File(_append(source, relative));
          final stat = await _regularFile(file);
          if (stat == null) continue;
          if (additions.length == _maxNewFiles) {
            pending = true;
            break workspaces;
          }

          final name = relative.split('/').last;
          final kind = OxWorkspaceFileKind.fromPath(name);
          Uint8List? inspected;
          OxWorkspaceFile? decoded;
          if (kind.isText &&
              stat.size <= _maxInlineFileBytes &&
              stat.size <= inlineRoom &&
              stat.size <= readRoom) {
            readRoom -= stat.size;
            inspected = await _readStable(file, stat);
            try {
              decoded = OxWorkspaceDocuments.decode(name, inspected);
              inlineRoom -= stat.size;
            } on FormatException {
              // 二进制文件和非 UTF-8 文件从原件导出。
            }
          }

          final path = OxWorkspaceStore.availableKey(
            relative,
            (candidate) =>
                paths.contains(candidate) ||
                (candidate != relative &&
                    FileSystemEntity.typeSync(
                          _append(source, candidate),
                          followLinks: false,
                        ) !=
                        FileSystemEntityType.notFound),
          );
          final document = OxWorkspaceFile(
            path: path,
            ownerId: owner.value,
            kind: kind,
            sourceName: name,
            content: decoded?.content ?? '',
            utf8Bom: decoded?.utf8Bom ?? false,
            original: decoded != null
                ? null
                : OxWorkspaceOriginal(
                    sourceAgentId: owner.key,
                    relativePath: relative,
                    byteCount: stat.size,
                    modifiedAt: stat.modified.millisecondsSinceEpoch,
                    sha256: inspected == null
                        ? null
                        : sha256.convert(inspected).toString(),
                  ),
          );
          additions.add(document.toJson());
          paths.add(path);
          receipt.add(relative);
        } on FileSystemException {
          pending = true;
        }
      }
    }
  } on FileSystemException {
    pending = true;
  }

  return OxLegacyWorkspaces(
    state: additions.isEmpty
        ? current
        : {
            ...current,
            _workspaceKey: {
              ...workspace,
              'files': [...existing, ...additions],
            },
          },
    completedPaths: {
      for (final entry in completed.entries)
        if (entry.value.isNotEmpty) entry.key: entry.value.toList()..sort(),
    },
    hasPending: pending,
  );
}

/// 返回同一 Agent 下与记录相符的旧版工作区原件。
Future<File?> oxResolveLegacyWorkspaceOriginal({
  required Directory files,
  required OxWorkspaceFile document,
  required Map<String, String> agentIds,
}) async {
  final original = document.original;
  if (original == null ||
      !original.isValid ||
      document.ownerId.isEmpty ||
      !OxWorkspaceFile.validOwnerId(document.ownerId) ||
      (original.fromArchive
          ? original.sourceAgentId != document.ownerId
          : agentIds[original.sourceAgentId] != document.ownerId ||
                _internalPath(original.relativePath))) {
    return null;
  }
  try {
    final root = await _workspaceRoot(
      files,
      directory: original.fromArchive
          ? OxWorkspaceOriginal.archiveDirectory
          : 'oxworkspace',
    );
    if (root == null) return null;
    var path = root;
    final components = [
      original.sourceAgentId,
      if (original.fromArchive)
        original.sha256!
      else
        ...original.relativePath.split('/'),
    ];
    for (final component in components.take(components.length - 1)) {
      path = _append(path, component);
      if (await FileSystemEntity.type(path, followLinks: false) !=
          FileSystemEntityType.directory) {
        return null;
      }
    }
    final file = File(_append(path, components.last));
    final stat = await _regularFile(file);
    if (stat == null || stat.size != original.byteCount) return null;
    if (original.modifiedAt case final modified?
        when stat.modified.millisecondsSinceEpoch != modified) {
      return null;
    }
    if (original.sha256 case final expected?) {
      final actual = await readAttachmentDigest(
        path: file.path,
        expectedBytes: original.byteCount,
        checkSize: (_) {},
      );
      if (actual != expected || !_sameStat(stat, await _regularFile(file))) {
        return null;
      }
    }
    return file;
  } on FileSystemException {
    return null;
  } on FormatException {
    return null;
  }
}

String _append(String base, String relative) {
  final separator = Platform.pathSeparator;
  return '$base$separator${relative.replaceAll('/', separator)}';
}

bool _sourceIdIsValid(String id) =>
    id.isNotEmpty && OxWorkspaceFile.validOwnerId(id);

final _attachmentPartial = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}_.+\.part$',
);
final _quarantinedWaifu = RegExp(
  r'^waifu\.md\.invalid--?[0-9]+-[0-9a-f]{6}(?:\.(?:new|bak))?$',
);

bool _internalPath(String path) {
  final parts = path.split('/');
  final first = parts.first;
  if (first == '.oxcache' ||
      const {'waifu.md', 'waifu.md.new', 'waifu.md.bak'}.contains(first) ||
      _quarantinedWaifu.hasMatch(first)) {
    return true;
  }
  return parts.length == 2 &&
      first == 'attachments' &&
      _attachmentPartial.hasMatch(parts.last);
}

Future<String?> _workspaceRoot(
  Directory files, {
  String directory = 'oxworkspace',
}) async {
  var path = files.absolute.path;
  final separator = Platform.pathSeparator;
  while (path.length > 1 && path.endsWith(separator)) {
    path = path.substring(0, path.length - 1);
  }
  if (await FileSystemEntity.type(path, followLinks: false) !=
      FileSystemEntityType.directory) {
    return null;
  }
  final root = _append(await Directory(path).resolveSymbolicLinks(), directory);
  return await _directDirectory(root) ? root : null;
}

Future<bool> _directDirectory(String path) async =>
    await FileSystemEntity.type(path, followLinks: false) ==
        FileSystemEntityType.directory &&
    await Directory(path).resolveSymbolicLinks() == path;

Stream<String> _sourceFiles(String source, void Function() markPending) async* {
  final pendingDirectories = [''];
  while (pendingDirectories.isNotEmpty) {
    final relative = pendingDirectories.removeLast();
    final directory = relative.isEmpty ? source : _append(source, relative);
    try {
      if (!await _directDirectory(directory)) continue;
      await for (final child in Directory(directory).list(followLinks: false)) {
        final name = child.path.split(Platform.pathSeparator).last;
        final path = relative.isEmpty ? name : '$relative/$name';
        if (!OxWorkspaceOriginal.validRelativePath(path) ||
            _internalPath(path)) {
          continue;
        }
        if (child is Directory) pendingDirectories.add(path);
        if (child is File) yield path;
      }
    } on FileSystemException {
      markPending();
    }
  }
}

Future<FileStat?> _regularFile(File file) async {
  if (await FileSystemEntity.type(file.path, followLinks: false) !=
      FileSystemEntityType.file) {
    return null;
  }
  final stat = await file.stat();
  const posixTypeMask = 0xf000, posixRegularFile = 0x8000;
  if (stat.type != FileSystemEntityType.file ||
      (!Platform.isWindows &&
          (stat.mode & posixTypeMask) != posixRegularFile) ||
      await file.resolveSymbolicLinks() != file.path) {
    return null;
  }
  return stat;
}

bool _sameStat(FileStat before, FileStat? after) =>
    after != null &&
    before.size == after.size &&
    before.modified == after.modified &&
    before.changed == after.changed;

Future<Uint8List> _readStable(File file, FileStat stat) async {
  final input = await file.open();
  try {
    final bytes = await input.read(stat.size + 1);
    if (bytes.length == stat.size &&
        _sameStat(stat, await _regularFile(file))) {
      return bytes;
    }
    throw FileSystemException('旧版工作区文件在读取时发生变化。', file.path);
  } finally {
    await input.close();
  }
}
