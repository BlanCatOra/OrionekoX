import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart' as zip;
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:xml/xml.dart';

import '../attachments/ox_attachment_bytes.dart';
import '../migration/ox_legacy_conversations.dart';
import '../migration/ox_legacy_groups.dart';
import '../migration/ox_legacy_memory.dart';
import '../migration/ox_legacy_profiles.dart';
import '../settings/ox_legacy_skin_presets.dart';
import 'ox_backup_avatars.dart';
import 'ox_backup_chat_assets.dart';
import 'ox_backup_workspace.dart';

const oxLegacyLocalBackupSource = 'legacyLocalBackup';
const oxLegacyLocalBackupReceipts = 'legacyLocalBackupImports';

typedef OxLegacyLocalBackup = ({
  String fingerprint,
  Map<String, dynamic> data,
  OxStagedLegacyLocalBackup? stagedFiles,
  int missingAttachments,
  int unavailableCredentials,
  int unavailableAppearanceAssets,
  Map<String, Object?> homePreferences,
  List<String> unreadableSections,
});

/// 文件选择期间保留解包原件，确认保存队列用完后回收。
final class OxStagedLegacyLocalBackup {
  OxStagedLegacyLocalBackup._(
    this._directory,
    OxBackupChatFiles files,
    this.appearance,
    this.fingerprint,
  ) : files = Map.unmodifiable(files);

  final Directory _directory;
  final OxBackupChatFiles files;
  final OxLegacySkinPresets appearance;
  final String fingerprint;
  int _leases = 0;
  bool _closed = false;

  Future<T> use<T>(Future<T> Function() action) async {
    if (_closed) throw const FormatException('请重新选择备份文件。');
    _leases++;
    try {
      return await action();
    } finally {
      _leases--;
      if (_closed && _leases == 0) await _discard();
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    if (_leases == 0) await _discard();
  }

  Future<void> _discard() async {
    try {
      await _directory.delete(recursive: true);
    } on FileSystemException {
      // 系统临时目录中的文件可由系统回收。
    }
  }
}

const _manifest = 'backup-manifest.txt';
const _maxArchiveBytes = 512 * 1024 * 1024;
const _maxExpandedBytes = 1024 * 1024 * 1024;
const _invalid = FormatException('请选择旧版 OrionekoX「立即备份」生成的 ZIP。');
const _preferences = <String>{
  'orioneko_config.xml',
  'ox_groups.xml',
  'ox_home_cards.xml',
  'ox_together.xml',
  'ox_chat_theme.xml',
};

/// 读出旧本机备份的可恢复资料，附件保留在临时目录供确认时复制。
Future<OxLegacyLocalBackup> oxReadLegacyLocalBackup(String path) async {
  final directory = await Directory.systemTemp.createTemp('ox-local-backup-');
  var retain = false;
  try {
    final root = await directory.resolveSymbolicLinks();
    final fingerprint = await Isolate.run(() => _extract(path, root));
    final files = Directory('$root/files');
    final configuration = await Isolate.run(
      () => _readPreferences(root, 'orioneko_config.xml'),
    );
    final groupPreferences = await Isolate.run(
      () => _readPreferences(root, 'ox_groups.xml'),
    );
    final homePreferences = await Isolate.run(
      () => {
        ..._readPreferences(root, 'ox_home_cards.xml'),
        ..._readPreferences(root, 'ox_together.xml'),
      },
    );
    final appearance = await OxLegacySkinPresets.read(
      files: files,
      globalPreferences: await Isolate.run(
        () => _readPreferences(root, 'ox_chat_theme.xml'),
      ),
    );

    final temporaryState = '$root/state.json';
    final profiles = await oxPlanLegacyProfiles(
      files: files,
      current: const {},
      preferences: configuration,
      statePath: temporaryState,
      priorAgentIds: const {},
      unwrapCredentials: _unwrap,
      archiveFingerprint: fingerprint,
    );
    final conversations = await oxPlanLegacyConversations(
      files: files,
      current: profiles.state,
      agentIds: profiles.agentIds,
      completedSourceIds: const {},
      archiveFingerprint: fingerprint,
    );
    final groups = await oxPlanLegacyGroups(
      files: files,
      current: conversations.state,
      preferences: groupPreferences,
      agentIds: profiles.agentIds,
      completedSourceIds: const {},
    );
    final memory = await oxPlanLegacyMemory(
      files: files,
      current: groups.state,
      agentIds: profiles.agentIds,
      completedSourceIds: const {},
    );

    final data = Map<String, dynamic>.of(groups.state)
      ..remove('agentId')
      ..remove('activeProviderId')
      ..remove('sessionId')
      ..remove('activeChatSessionId');
    OxBackupAvatars(temporaryState).embed(data);

    var missing = 0;
    if (data[oxLegacyGroupHistoryKey] case final List rows) {
      for (final group in rows.whereType<Map>()) {
        final sourceId = group['id'];
        if (sourceId is! String) continue;
        final digest = sha256.convert(
          utf8.encode('$fingerprint\u0000$sourceId'),
        );
        group['id'] =
            (1 + int.parse(digest.toString().substring(0, 15), radix: 16))
                .toString();
        if (group['messages'] case final List messages) {
          missing += messages.whereType<Map>().where((message) {
            final attachment = message['attachment'];
            return attachment is Map && attachment['fileName'] == null;
          }).length;
        }
      }
    }
    if (memory.records.isNotEmpty) {
      final byAgent = <String, List<Map<String, dynamic>>>{};
      for (final record in memory.records) {
        (byAgent[record.agentId] ??= []).add(
          record.copyWith(recallPaused: true).toJson(),
        );
      }
      data['memoryStore'] = {'agents': byAgent};
    }
    if (profiles.alternatePrompts.isNotEmpty) {
      const name = 'AGENTS（旧配置）.md';
      data[OxBackupWorkspace.key] = {
        'version': 2,
        'files': [
          for (final prompt in profiles.alternatePrompts.entries)
            {
              'name': name,
              'path': name,
              'ownerId': prompt.key,
              'content': prompt.value,
              'utf8Bom': false,
            },
        ],
      };
    }
    _copyPreferences(configuration, data);
    final stagedFiles = <String, OxBackupChatFile>{};
    if (data['chatMessages'] case final Map threads) {
      for (final messages in threads.values.whereType<List>()) {
        for (final row in messages.whereType<Map>()) {
          if (row['attachments'] case final List attachments) {
            for (final attachment in attachments.whereType<Map>()) {
              final path = attachment.remove('path');
              final digest = attachment['sha256'];
              final bytes = attachment['bytes'];
              if (path is String &&
                  path.startsWith('$root/files/') &&
                  digest is String &&
                  digest.isNotEmpty &&
                  bytes is int &&
                  bytes >= 0 &&
                  bytes <= OxBackupChatAssets.legacyFileLimit) {
                stagedFiles.putIfAbsent(
                  digest,
                  () => (path: path, bytes: bytes),
                );
                attachment['backupFile'] = digest;
              } else {
                attachment['path'] = '';
                missing++;
              }
            }
          }
        }
      }
    }
    retain = stagedFiles.isNotEmpty || appearance.count > 0;
    return (
      fingerprint: fingerprint,
      data: data,
      stagedFiles: retain
          ? OxStagedLegacyLocalBackup._(
              directory,
              stagedFiles,
              appearance,
              fingerprint,
            )
          : null,
      missingAttachments: missing,
      unavailableCredentials: profiles.unavailableCredentials,
      unavailableAppearanceAssets: appearance.unavailableAssets,
      homePreferences: homePreferences,
      unreadableSections: [
        if (profiles.hasPending) '部分 Agent 资料',
        if (conversations.hasPending) '部分私聊',
        if (groups.hasPending) '部分群聊',
        if (memory.completed.length < profiles.agentIds.length) '部分记忆',
      ],
    );
  } finally {
    if (!retain) await directory.delete(recursive: true);
  }
}

Future<Map<String, String?>> _unwrap(Map<String, String> slots) async {
  if (!Platform.isAndroid) return const {};
  const channel = MethodChannel('orionekox/legacy_user_data');
  return await channel.invokeMapMethod<String, String?>('unwrapCredentials', {
        'values': slots,
      }) ??
      const {};
}

void _copyPreferences(Map<String, Object?> source, Map<String, dynamic> data) {
  final scale = source['body_scale'];
  if (scale is num && scale >= 0.85 && scale <= 1.35) {
    data['fontScale'] = scale.toDouble();
  }
  final motion = source['material_reduce_motion'];
  if (motion is bool) data['motion'] = {'reduceMotion': motion};
  final split = source['chat_split_mode'];
  if (const {'off', 'short', 'longform', 'auto'}.contains(split)) {
    data['chatSplitMode'] = split;
  }
}

Future<String> _extract(String path, String stage) async {
  final file = File(path);
  final before = file.statSync();
  if (before.type != FileSystemEntityType.file ||
      before.size <= 0 ||
      before.size > _maxArchiveBytes) {
    throw const FormatException('旧版备份为空或超过 512 MiB。');
  }
  final fingerprint = await readAttachmentDigest(
    path: path,
    expectedBytes: before.size,
    checkSize: (_) {},
  );
  final input = zip.InputFileStream(path);
  try {
    final zipDirectory = zip.ZipDirectory();
    final entries = <String, zip.ZipFileHeader>{};
    for (final header in zipDirectory.headers(input, verify: true)) {
      final name = header.filename;
      final normalized = name.endsWith('/')
          ? name.substring(0, name.length - 1)
          : name;
      final mode = (header.externalFileAttributes >> 16) & 0xf000;
      if (entries.length >= 100000 ||
          name.length > 4096 ||
          name.contains(RegExp(r'[\x00-\x1f\x7f:\\]')) ||
          !normalized.split('/').every(oxLegacySafePathComponent) ||
          entries.containsKey(normalized) ||
          (mode != 0 && mode != 0x8000 && mode != 0x4000)) {
        throw const FormatException('旧版备份包含无效或重复的 ZIP 条目。');
      }
      entries[normalized] = header;
    }
    final manifest = entries[_manifest];
    if (zipDirectory.filePosition < 0 || manifest == null) throw _invalid;
    final output = zip.OutputMemoryStream(size: 4096);
    _decode(manifest, output, 4096);
    final title = const LineSplitter().convert(utf8.decode(output.getBytes()));
    if (title.isEmpty || title.first != 'OrionekoX backup') throw _invalid;

    Directory('$stage/files').createSync(recursive: true);
    var remaining = _maxExpandedBytes;
    for (final entry in entries.entries) {
      final name = entry.key;
      final header = entry.value;
      final limit = _entryLimit(name);
      if (limit == null || header.filename.endsWith('/')) continue;
      remaining -= header.uncompressedSize;
      if (remaining < 0) {
        throw const FormatException('旧版备份可恢复内容展开后超过 1 GiB。');
      }
      final target = File('$stage/$name');
      target.parent.createSync(recursive: true);
      final output = zip.OutputFileStream(target.path, bufferSize: 64 * 1024);
      try {
        _decode(header, output, limit);
      } finally {
        output.closeSync();
      }
    }
    final after = file.statSync();
    if (before.size != after.size ||
        before.modified != after.modified ||
        before.changed != after.changed) {
      throw const FormatException('备份文件在读取时已变更，请重新选择。');
    }
    return fingerprint;
  } on zip.ArchiveException {
    throw const FormatException('无法校验备份 ZIP，请重新选择完整文件。');
  } finally {
    input.closeSync();
  }
}

int? _entryLimit(String name) {
  final parts = name.split('/');
  if (parts.length == 2 && parts.first == 'shared_prefs') {
    final file = parts.last.replaceFirst(RegExp(r'\.bak$'), '');
    return _preferences.contains(file) ? 32 * 1024 * 1024 : null;
  }
  if (parts.length == 3 &&
      parts[0] == 'files' &&
      parts[1] == 'ox_chat_dialogs' &&
      RegExp(r'^dialog_-?[0-9]{1,19}\.json$').hasMatch(parts.last)) {
    return 512 * 1024;
  }
  if (parts.length < 4 || parts[0] != 'files' || parts[1] != 'oxagents') {
    return null;
  }
  if (parts.length > 4 && parts[3] == 'media') {
    return OxBackupChatAssets.legacyFileLimit;
  }
  if (parts.length != 4) return null;
  return switch (parts.last) {
    'chat.json' || 'chat.json.bak' => 64 * 1024 * 1024,
    'agent.json' || 'AGENTS.md' => 1024 * 1024,
    'memory.md' || 'core.md' || 'memory.txt' => 8 * 1024 * 1024,
    final name
        when RegExp(r'^(?:avatar|background)\.[a-z0-9]{1,5}$').hasMatch(name) =>
      8 * 1024 * 1024,
    _ => null,
  };
}

void _decode(zip.ZipFileHeader header, zip.OutputStream output, int limit) {
  final size = header.uncompressedSize;
  final file = header.file;
  final kind = (header.externalFileAttributes >> 16) & 0xf000;
  if (file == null ||
      file.filename != header.filename ||
      header.filename.endsWith('/') ||
      (kind != 0 && kind != 0x8000) ||
      (header.generalPurposeBitFlag & 1) != 0 ||
      (file.flags & 1) != 0 ||
      !const {0, 8}.contains(header.compressionMethod) ||
      size < 0 ||
      size != file.uncompressedSize) {
    throw const FormatException('旧版备份包含无效的文件条目。');
  }
  if (size > limit) {
    throw const FormatException('旧版备份中的单份资料超过读取上限。');
  }
  file.throwOnError = true;
  file.decompress(output);
  if (output.length != size) {
    throw const FormatException('旧版备份条目不完整。');
  }
}

Map<String, Object?> _readPreferences(String stage, String name) {
  final path = '$stage/shared_prefs/$name';
  final backup = File('$path.bak');
  final file = backup.existsSync() ? backup : File(path);
  if (!file.existsSync()) return const {};
  final input = file.readAsStringSync();
  if (input.contains(RegExp(r'<!DOCTYPE', caseSensitive: false))) {
    throw const FormatException('旧版备份中的设置文件格式无效。');
  }
  try {
    final root = XmlDocument.parse(input).rootElement;
    if (root.localName != 'map') {
      throw const FormatException('旧版备份中的设置文件格式无效。');
    }
    final values = <String, Object?>{};
    for (final element in root.childElements) {
      final name = element.getAttribute('name');
      if (name == null || name.isEmpty) continue;
      final value = element.getAttribute('value');
      switch (element.localName) {
        case 'string' when element.childElements.isEmpty:
          values[name] = element.innerText;
        case 'int' || 'long':
          values[name] = int.tryParse(value ?? '');
        case 'float':
          values[name] = double.tryParse(value ?? '');
        case 'boolean':
          values[name] = bool.tryParse(value ?? '');
      }
    }
    return values;
  } on XmlException {
    throw const FormatException('旧版备份中的设置文件格式无效。');
  }
}
