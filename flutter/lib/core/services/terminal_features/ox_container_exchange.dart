import 'package:flutter/services.dart';
import 'package:orionekox/core/services/terminal_features/ox_terminal_history_store.dart';

class OxExchangeFile {
  const OxExchangeFile(this.name, this.bytes, [this.revision = '']);
  final String name;
  final int bytes;
  final String revision;

  static OxExchangeFile read(Object? entry) {
    if (entry case {'name': String name, 'bytes': int bytes}
        when name.isNotEmpty && bytes >= 0) {
      return OxExchangeFile(name, bytes, entry['revision'] as String? ?? '');
    }
    throw const FormatException('容器返回的文件记录无效');
  }
}

abstract final class OxContainerExchange {
  static const channel = MethodChannel('orionekox/file_picker');
  static const directory = '/mnt/ox';

  static Future<List<OxExchangeFile>> listFiles() async {
    final values = await channel.invokeListMethod<Object?>(
      'listUbuntuExchange',
    );
    if (values == null) throw const FormatException('无法读取交换目录');
    return values.map(OxExchangeFile.read).toList();
  }

  static Future<({String id, String path, String mime, String sha256})> stage(
    OxExchangeFile file,
  ) async {
    final result = await channel.invokeMethod<Object?>(
      'stageUbuntuAttachment',
      {'name': file.name, 'revision': file.revision},
    );
    if (result
        case {
          'name': String name,
          'bytes': int size,
          'path': String path,
          'id': String id,
          'mime': String mime,
          'sha256': String sha256,
        }
        when name == file.name &&
            size == file.bytes &&
            path.isNotEmpty &&
            id.isNotEmpty) {
      return (id: id, path: path, mime: mime, sha256: sha256);
    }
    throw const FormatException('无法暂存这个文件。');
  }

  static Future<void> discard(String path) =>
      channel.invokeMethod<void>('discardUbuntuAttachment', {'path': path});

  static Future<OxTransferRecord?> transfer(String? sourceName) async {
    final receive = sourceName == null;
    final result = await channel.invokeMethod<Object?>(
      receive ? 'importUbuntuFile' : 'exportUbuntuFile',
      receive ? null : {'name': sourceName},
    );
    if (result == null) return null;
    final file = OxExchangeFile.read(result);
    return OxTransferRecord(
      id: 'transfer_${DateTime.now().microsecondsSinceEpoch}',
      direction: receive
          ? OxTransferDirection.upload
          : OxTransferDirection.download,
      name: file.name,
      bytes: file.bytes,
      done: true,
      progress: 1,
    );
  }
}
