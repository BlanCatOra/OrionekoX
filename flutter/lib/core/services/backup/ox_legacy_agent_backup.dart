import 'dart:convert';
import 'dart:typed_data';

import '../attachments/ox_workspace_documents.dart';
import '../attachments/ox_workspace_store.dart';
import '../memory/ox_memory_record.dart';
import '../migration/ox_legacy_profiles.dart';
import 'ox_backup_workspace.dart';
import 'ox_backup_workspace_originals.dart';

const oxLegacyAgentSource = 'legacyAgent';

/// 读取旧版 Agent 归档中的资料和工作区，转换为备份预检使用的数据。
Map<String, dynamic> oxConvertLegacyAgentBackup(
  Object? profile, {
  required String fingerprint,
  Map<String, Uint8List> files = const {},
}) {
  if (profile is! Map<String, dynamic> ||
      profile['format'] != 'oxagent' ||
      !const {'1', 1}.contains(profile['spec'])) {
    throw const FormatException('请选择旧版 OrionekoX 导出的 Agent 归档。');
  }
  final id = 'oxagent-$fingerprint';
  final projected = oxProjectLegacyAgentArchive(profile, id: id);
  final workspace = <Map<String, Object>>[];
  final originals = <String, String>{};
  var inlineRoom = 4 * 1024 * 1024;
  for (final entry in files.entries) {
    final path = entry.key;
    if (path.length > 4096 || !OxWorkspaceOriginal.validRelativePath(path)) {
      throw const FormatException('归档中的工作区文件路径无效。');
    }
    final name = path.split('/').last;
    final bytes = entry.value;
    if (bytes.length <= 512 * 1024 && bytes.length <= inlineRoom) {
      try {
        final document = OxWorkspaceDocuments.decode(name, bytes);
        workspace.add({
          'name': name,
          'path': path,
          'ownerId': id,
          'content': document.content,
          'utf8Bom': document.utf8Bom,
        });
        inlineRoom -= bytes.length;
        continue;
      } on FormatException {
        // 按原始字节保留其余格式。
      }
    }
    originals[path] = base64Encode(bytes);
  }

  final memory = profile['memory'];
  return {
    'agents': [projected.agent.toJson()],
    if (projected.provider case final provider?)
      'providers': [provider.toJson()],
    if (workspace.isNotEmpty)
      OxBackupWorkspace.key: {'version': 2, 'files': workspace},
    if (originals.isNotEmpty) OxBackupWorkspaceOriginals.key: originals,
    if (memory is String && memory.trim().isNotEmpty)
      'memoryStore': {
        'agents': {
          id: [
            OxMemoryRecord(
              id: '$id-memory',
              layer: OxMemoryLayer.l2,
              agentId: id,
              content: memory,
              recallPaused: true,
            ).toJson(),
          ],
        },
      },
  };
}
