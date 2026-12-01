import 'dart:io';

/// Windows 的桌面解码器从 PATH 的绝对目录启动。
Future<String> workspaceDesktopTool(String name) async {
  if (!Platform.isWindows) return name;
  final path = Platform.environment['PATH'] ?? '';
  final drivePath = RegExp(r'^[A-Za-z]:[\\/]');
  for (final item in path.split(';')) {
    final directory = item.trim().replaceAll('"', '');
    if (!drivePath.hasMatch(directory)) continue;
    final candidate = File('$directory\\$name.exe');
    if (await candidate.exists()) return candidate.path;
  }
  throw ProcessException(name, const [], 'Executable not found in PATH.');
}
