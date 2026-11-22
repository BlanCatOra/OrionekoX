/// 应用版本。
///
/// 与 pubspec.yaml 的 version 字段保持一致；改动版本时两处同步。
/// 单独成常量是因为 Flutter 侧没有运行时读取 pubspec 的通道，
/// 而诊断与「检查更新」都需要同一个值。
const String oxAppVersion = '3.10.0';

/// 可读版本标签，形如 `v3.10.0`。
String get oxAppVersionLabel => 'v$oxAppVersion';
