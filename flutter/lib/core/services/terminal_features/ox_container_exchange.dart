import 'package:flutter/services.dart';
import 'package:orionekox/core/services/terminal_features/ox_terminal_history_store.dart';

class OxExchangeFile {
  const OxExchangeFile(this.name, this.bytes);
  final String name;
  final int bytes;

  static OxExchangeFile read(Object? entry) {
    if (entry case {'name': String name, 'bytes': int bytes}
        when name.isNotEmpty && bytes >= 0) {
      return OxExchangeFile(name, bytes);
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
