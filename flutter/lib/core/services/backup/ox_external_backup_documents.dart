import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart' as zip;
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';

import '../attachments/ox_workspace_store.dart';
import '../migration/ox_legacy_profiles.dart';
import '../ox_persistence_service.dart';
import '../settings/ox_data_usage.dart' show formatBytes;
import 'ox_backup_chat_assets.dart';
import 'ox_backup_workspace_originals.dart';
import 'ox_kelivo_backup.dart';
import 'ox_legacy_agent_backup.dart';
import 'ox_legacy_local_backup.dart';
import 'ox_rikkahub_backup.dart';

enum OxExternalBackupSource {
  kelivo('Kelivo / Chatbox'),
  rikkaHub('RikkaHub'),
  legacyAgent('旧版 OrionekoX Agent'),
  legacyLocalBackup('旧版 OrionekoX 本机备份');

  const OxExternalBackupSource(this.label);

  final String label;
}

typedef OxExternalBackupDocument = ({
  String json,
  int agents,
  int providers,
  int conversations,
  int mcpServers,
  int attachments,
  int skills,
  String? agentName,
  bool hasLegacyMemory,
  OxStagedLegacyLocalBackup? stagedFiles,
  int groups,
  int memoryRecords,
  int missingAttachments,
  int unavailableCredentials,
  int appearancePresets,
  int unavailableAppearanceAssets,
  bool hasHomeLayout,
  List<String> unreadableSections,
});
typedef OxLocalBackupEntry = ({String path, String name, int bytes});

/// 读取用户选中的归档，以现有备份预检格式交接给保存流程。
abstract final class OxExternalBackupDocuments {
  static const _channel = MethodChannel('orionekox/file_picker');
  static const _maxBytes = 64 * 1024 * 1024;
  static const _maxJsonBytes = 16 * 1024 * 1024;
  static const _legacyAvatar = '_legacyAvatar';
  static final _kelivoSession = RegExp(r'^sessions/(?:[^/]+/)?[^/]+\.json$');
  static final _skill = RegExp(r'^skills/[^/]+/SKILL\.md$');
  static final _legacyLocalName = RegExp(r'^\d{8}-\d{6}\.zip$');

  static Future<List<OxLocalBackupEntry>> listLegacyLocalBackups() async {
    if (!Platform.isAndroid) return const [];
    final files = await OxPersistenceService.queryNativeFilesDir();
    if (files == null) return const [];
    final directory = Directory('$files/backups');
    if (await FileSystemEntity.type(directory.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      return const [];
    }

    final entries = <OxLocalBackupEntry>[];
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      if (!_legacyLocalName.hasMatch(name)) continue;
      final stat = await entity.stat();
      if (stat.type == FileSystemEntityType.file && stat.size > 0) {
        entries.add((path: entity.path, name: name, bytes: stat.size));
      }
    }
    return entries..sort((a, b) => b.name.compareTo(a.name));
  }

  static Future<OxExternalBackupDocument?> open(
    OxExternalBackupSource source,
  ) async {
    final android = Platform.isAndroid;
    final String? path;
    if (android) {
      path = await _channel.invokeMethod<String>(
        source == OxExternalBackupSource.legacyLocalBackup
            ? 'openLegacyLocalBackup'
            : 'openTranscript',
      );
    } else if (Platform.isLinux || Platform.isWindows) {
      final paths = await _channel.invokeListMethod<String>('pickFiles', {
        'extensions': [
          if (source == OxExternalBackupSource.legacyAgent) 'oxagent',
          'zip',
          if (source != OxExternalBackupSource.legacyLocalBackup) 'json',
        ],
        'allowMultiple': false,
      });
      path = paths?.singleOrNull;
    } else {
      throw const FormatException('当前平台无法打开备份文件选择器。');
    }
    if (path == null || path.isEmpty) return null;
    try {
      return await read(path, source);
    } finally {
      if (android) {
        try {
          await File(path).delete();
        } on FileSystemException {
          // Android 缓存目录中的临时文件由系统回收。
        }
      }
    }
  }

  static Future<OxExternalBackupDocument> read(
    String path,
    OxExternalBackupSource source,
  ) async {
    if (source == OxExternalBackupSource.legacyLocalBackup) {
      final backup = await oxReadLegacyLocalBackup(path);
      try {
        return await Isolate.run(
          () => _document(backup.data, source, local: backup),
        );
      } catch (_) {
        await backup.stagedFiles?.close();
        rethrow;
      }
    }
    final data = await Isolate.run(() => _read(path, source));
    if (data.remove(_legacyAvatar) case final Uint8List bytes) {
      final avatar = await oxNormalizeLegacyArchiveAvatar(bytes);
      (data['agents'] as List).single['avatar'] = avatar;
    }
    return Isolate.run(() => _document(data, source));
  }

  static Map<String, dynamic> _read(
    String path,
    OxExternalBackupSource source,
  ) {
    final file = File(path).openSync();
    final Uint8List bytes;
    try {
      final length = file.lengthSync();
      if (length == 0 || length > _maxBytes) {
        throw const FormatException('备份文件为空或超过 64 MiB。');
      }
      bytes = file.readSync(length + 1);
      if (bytes.length != length || file.lengthSync() != length) {
        throw const FormatException('文件在读取时发生变化，请重新选择。');
      }
    } finally {
      file.closeSync();
    }
    final archive =
        bytes.length >= 4 &&
        bytes[0] == 0x50 &&
        bytes[1] == 0x4b &&
        (bytes[2] == 3 && bytes[3] == 4 || bytes[2] == 5 && bytes[3] == 6);
    return archive
        ? _readArchive(bytes, source)
        : switch (source) {
            OxExternalBackupSource.kelivo => oxConvertKelivoBackup({
              'settings.json': _decodeJson(bytes),
            }),
            OxExternalBackupSource.rikkaHub => oxConvertRikkaBackup(
              _settings(_decodeJson(bytes)),
            ),
            OxExternalBackupSource.legacyAgent => oxConvertLegacyAgentBackup(
              _decodeJson(bytes),
              fingerprint: sha256.convert(bytes).toString(),
            ),
            OxExternalBackupSource.legacyLocalBackup =>
              throw const FormatException('请选择旧版 OrionekoX 的 ZIP 备份。'),
          };
  }

  static OxExternalBackupDocument _document(
    Map<String, dynamic> data,
    OxExternalBackupSource source, {
    OxLegacyLocalBackup? local,
  }) {
    int count(String key) => (data[key] as List?)?.length ?? 0;
    final agents = count('agents');
    final providers = count('providers');
    final conversations = count('chatSessions');
    final mcpServers = count('mcpServers');
    final groups = count('legacyAndroidGroups');
    final memoryStore = data['memoryStore'];
    final memories = memoryStore is Map ? memoryStore['agents'] : null;
    final memoryRecords = memories is Map
        ? memories.values.whereType<List>().fold<int>(
            0,
            (total, rows) => total + rows.length,
          )
        : 0;
    final homePreferences = {
      if (local != null)
        for (final key in ['layout', 'start_date'])
          if (local.homePreferences[key] case final String value) key: value,
    };
    final skills =
        (data['skillStore'] is Map
                ? (data['skillStore'] as Map)['skills'] as List?
                : null)
            ?.length ??
        0;
    final appearancePresets = local?.stagedFiles?.appearance.count ?? 0;
    if (agents +
                providers +
                conversations +
                mcpServers +
                groups +
                memoryRecords +
                skills +
                appearancePresets ==
            0 &&
        (local == null || (data.isEmpty && homePreferences.isEmpty))) {
      throw const FormatException('备份中没有可导入的资料。');
    }
    return (
      json: jsonEncode({
        'format': 'orionekox.backup',
        'version': 1,
        'scope': 'all',
        'source': source.name,
        if (local != null) 'archiveFingerprint': local.fingerprint,
        if (homePreferences.isNotEmpty)
          'legacyHomePreferences': homePreferences,
        'data': data,
      }),
      agents: agents,
      providers: providers,
      conversations: conversations,
      mcpServers: mcpServers,
      attachments:
          local?.stagedFiles?.files.length ??
          (data[OxBackupChatAssets.key] as Map?)?.length ??
          0,
      skills: skills,
      agentName: source == OxExternalBackupSource.legacyAgent
          ? (data['agents'] as List).single['name'] as String
          : null,
      hasLegacyMemory:
          source == OxExternalBackupSource.legacyAgent &&
          data.containsKey('memoryStore'),
      stagedFiles: local?.stagedFiles,
      groups: groups,
      memoryRecords: local == null ? 0 : memoryRecords,
      missingAttachments: local?.missingAttachments ?? 0,
      unavailableCredentials: local?.unavailableCredentials ?? 0,
      appearancePresets: appearancePresets,
      unavailableAppearanceAssets: local?.unavailableAppearanceAssets ?? 0,
      hasHomeLayout: homePreferences.containsKey('layout'),
      unreadableSections: local?.unreadableSections ?? const [],
    );
  }

  static Map<String, dynamic> _readArchive(
    Uint8List bytes,
    OxExternalBackupSource source,
  ) {
    final input = zip.InputMemoryStream(bytes);
    final directory = zip.ZipDirectory();
    final entries = <String, zip.ZipFileHeader>{};
    try {
      for (final header in directory.headers(input, verify: true)) {
        final name = header.filename;
        final path = name.endsWith('/')
            ? name.substring(0, name.length - 1)
            : name;
        if (entries.length >= 4096) {
          throw const FormatException('备份 ZIP 包含过多条目。');
        }
        if (entries.containsKey(path) ||
            path.contains('\u0000') ||
            path.contains('\\') ||
            RegExp(r'^[A-Za-z]:').hasMatch(path) ||
            path.split('/').any((p) => p.isEmpty || p == '.' || p == '..')) {
          throw const FormatException('备份 ZIP 包含重复或无效路径。');
        }
        entries[path] = header;
      }
      if (directory.filePosition < 0) {
        throw const FormatException('备份 ZIP 不完整。');
      }
      bool isFile(String path) {
        final header = entries[path];
        if (header == null || header.filename != path) return false;
        final kind = (header.externalFileAttributes >> 16) & 0xf000;
        return kind == 0 || kind == 0x8000;
      }

      var remaining = _maxBytes;
      Uint8List readEntry(String path, int limit) {
        final header = entries[path]!;
        final file = header.file;
        final size = header.uncompressedSize;
        if (file == null ||
            !isFile(path) ||
            size < 0 ||
            size > limit ||
            file.uncompressedSize != size ||
            (header.generalPurposeBitFlag & 1) != 0 ||
            (file.flags & 1) != 0 ||
            !const {0, 8}.contains(header.compressionMethod)) {
          throw const FormatException('备份 ZIP 含无效文件或超出条目大小上限。');
        }
        remaining -= size;
        if (remaining < 0) {
          throw const FormatException('备份 ZIP 展开后超过 64 MiB。');
        }
        file.throwOnError = true;
        final output = zip.OutputMemoryStream(size: size);
        file.decompress(output);
        final data = output.getBytes();
        if (data.length != size) {
          throw const FormatException('备份 ZIP 条目不完整。');
        }
        return data;
      }

      Map<String, dynamic> importAttachments(Map<String, dynamic> data) {
        final files = <String, String>{};
        final receipts =
            <
              (String, Object?, Object?, Object?),
              ({String digest, int bytes})
            >{};
        if (data['chatMessages'] case final Map threads) {
          for (final messages in threads.values.whereType<List>()) {
            for (final message in messages.whereType<Map>()) {
              if (message['attachments'] case final List attachments) {
                for (final attachment in attachments.whereType<Map>()) {
                  final path = attachment.remove('archiveEntry');
                  final encoding = attachment.remove('archiveEncoding');
                  final archiveSize = attachment.remove('archiveBytes');
                  final archiveHash = attachment.remove('archiveSha256');
                  if (path is! String || !isFile(path)) continue;
                  final receipt = receipts.putIfAbsent(
                    (path, encoding, archiveSize, archiveHash),
                    () {
                      var bytes = readEntry(path, _maxJsonBytes);
                      if (archiveSize != null || archiveHash != null) {
                        if (archiveSize is! int ||
                            bytes.length != archiveSize ||
                            sha256.convert(bytes).toString() != archiveHash) {
                          throw const FormatException('附件与备份清单中的长度或校验值不一致。');
                        }
                      }
                      if (encoding == 'data-url-base64') {
                        final body = UriData.parse(utf8.decode(bytes));
                        if (!body.isBase64) {
                          throw const FormatException('备份中的附件编码无效。');
                        }
                        bytes = body.contentAsBytes();
                      } else if (encoding != null) {
                        throw const FormatException('备份中的附件编码无效。');
                      }
                      final digest = sha256.convert(bytes).toString();
                      files.putIfAbsent(digest, () => base64Encode(bytes));
                      return (digest: digest, bytes: bytes.length);
                    },
                  );
                  attachment
                    ..remove('path')
                    ..['backupFile'] = receipt.digest
                    ..['sha256'] = receipt.digest
                    ..['bytes'] = receipt.bytes
                    ..['sizeLabel'] = formatBytes(receipt.bytes);
                }
              }
            }
          }
        }
        if (files.isNotEmpty) data[OxBackupChatAssets.key] = files;
        return data;
      }

      if (source == OxExternalBackupSource.kelivo) {
        final documents = <String, Object?>{};
        for (final path in entries.keys) {
          if (path == 'database/kelivo.db') {
            documents[path] = readEntry(path, _maxBytes);
          } else if (const {
                'manifest.json',
                'settings.json',
                'assistants.json',
                'copilots.json',
                'chats.json',
              }.contains(path) ||
              _kelivoSession.hasMatch(path)) {
            final content = readEntry(path, _maxJsonBytes);
            documents[path] = _decodeJson(content);
            documents['$path#bytes'] = content;
          } else if (_skill.hasMatch(path)) {
            documents[path] = _decodeText(readEntry(path, 512 * 1024));
          } else if (isFile(path) &&
              (path.endsWith('.hive') ||
                  const {
                    'upload',
                    'images',
                    'files',
                    'resources',
                  }.contains(path.split('/').first))) {
            documents[path] = null;
          }
        }
        return importAttachments(oxConvertKelivoBackup(documents));
      }

      if (source == OxExternalBackupSource.legacyAgent) {
        if (!isFile('agent.json')) {
          throw const FormatException('归档中缺少 agent.json。');
        }
        final profile = _decodeJson(readEntry('agent.json', _maxJsonBytes));
        var remaining = OxBackupWorkspaceOriginals.maxBytes;
        Uint8List readAsset(String path) {
          if (!isFile(path)) {
            throw const FormatException('归档缺少头像或工作区原件。');
          }
          final bytes = readEntry(
            path,
            remaining < OxWorkspaceOriginal.archiveFileLimit
                ? remaining
                : OxWorkspaceOriginal.archiveFileLimit,
          );
          remaining -= bytes.length;
          return bytes;
        }

        Uint8List? avatar;
        if (profile case {'avatar_name': final String name}
            when name.isNotEmpty) {
          if (!RegExp(r'^avatar\.[a-z0-9]{1,5}$').hasMatch(name)) {
            throw const FormatException('归档中的头像路径无效。');
          }
          avatar = readAsset(name);
        }
        const prefix = 'workspace/';
        final workspace = entries.values
            .map((header) => header.filename)
            .where((name) => name.startsWith(prefix) && !name.endsWith('/'))
            .toList();
        if (workspace.length > OxBackupWorkspaceOriginals.maxFiles) {
          throw const FormatException('归档包含超过 200 份工作区文件。');
        }
        final data = oxConvertLegacyAgentBackup(
          profile,
          fingerprint: sha256.convert(bytes).toString(),
          files: {
            for (final path in workspace)
              path.substring(prefix.length): readAsset(path),
          },
        );
        if (avatar != null) data[_legacyAvatar] = avatar;
        return data;
      }

      final settingsPath = _archiveEntry(entries, 'settings.json');
      if (settingsPath == null) {
        throw const FormatException('RikkaHub ZIP 中缺少 settings.json。');
      }
      final settings = _settings(
        _decodeJson(readEntry(settingsPath, _maxJsonBytes)),
      );
      final databasePath = _archiveEntry(entries, 'rikka_hub.db');
      if (entries.entries.any(
        (item) =>
            const {
              'rikka_hub-wal',
              'rikka_hub.db-wal',
            }.contains(item.key.split('/').last) &&
            item.value.uncompressedSize != 0,
      )) {
        throw const FormatException('请在 RikkaHub 重新导出包含完整数据库的备份。');
      }
      if (databasePath == null) return oxConvertRikkaBackup(settings);
      final stage = Directory.systemTemp.createTempSync('ox-rikkahub-');
      try {
        final database = File('${stage.path}/rikka_hub.db')
          ..writeAsBytesSync(readEntry(databasePath, _maxBytes));
        return importAttachments(
          oxConvertRikkaBackup(settings, database: database),
        );
      } finally {
        stage.deleteSync(recursive: true);
      }
    } on zip.ArchiveException {
      throw const FormatException('无法校验备份 ZIP，请重新选择完整文件。');
    } finally {
      input.closeSync();
    }
  }

  static String? _archiveEntry(
    Map<String, zip.ZipFileHeader> entries,
    String basename,
  ) {
    final candidates = entries.keys
        .where((path) => path == basename || path.endsWith('/$basename'))
        .toList();
    if (candidates.length > 1) {
      throw const FormatException('ZIP 中有多份备份，请选择单份原始备份。');
    }
    return candidates.singleOrNull;
  }

  static Object? _decodeJson(Uint8List bytes) {
    if (bytes.length > _maxJsonBytes) {
      throw const FormatException('备份 JSON 超过 16 MiB。');
    }
    try {
      return jsonDecode(_decodeText(bytes));
    } on FormatException {
      throw const FormatException('备份中包含无效的 JSON。');
    }
  }

  static String _decodeText(Uint8List bytes) {
    final text = utf8.decode(bytes);
    return text.startsWith('\uFEFF') ? text.substring(1) : text;
  }

  static Map<String, dynamic> _settings(Object? value) {
    if (value is! Map<String, dynamic>) {
      throw const FormatException('RikkaHub 设置文件应为 JSON 对象。');
    }
    return value;
  }
}
