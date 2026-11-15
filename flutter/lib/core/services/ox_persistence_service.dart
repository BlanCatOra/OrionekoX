import 'dart:convert';
import 'dart:io';

/// 基于本地 JSON 文件的轻量持久化服务，用于跨重启保留主题、字号、
/// 背景强度、当前 Agent/会话与草稿状态。
class OxPersistenceService {
  OxPersistenceService({String? filePath})
      : _filePath = filePath ??
            '${Directory.systemTemp.path}${Platform.pathSeparator}orionekox_state.json';

  final String _filePath;

  Future<Map<String, dynamic>> load() async {
    try {
      final file = File(_filePath);
      if (!await file.exists()) return <String, dynamic>{};
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return <String, dynamic>{};
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
      return <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Map<String, dynamic> loadSync() {
    try {
      final file = File(_filePath);
      if (!file.existsSync()) return <String, dynamic>{};
      final raw = file.readAsStringSync();
      if (raw.trim().isEmpty) return <String, dynamic>{};
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
      return <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<void> save(Map<String, dynamic> state) async {
    final file = File(_filePath);
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode(state));
  }

  void saveSync(Map<String, dynamic> state) {
    final file = File(_filePath);
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(jsonEncode(state));
  }
}
