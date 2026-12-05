import 'dart:io' show Platform;

/// Android 版本，与 pubspec.yaml 对应。
///
/// 与 pubspec.yaml 的 version 字段保持一致；改动版本时两处同步。
/// 单独成常量是因为 Flutter 侧没有运行时读取 pubspec 的通道，
/// 而诊断与「检查更新」都需要同一个值。
const String oxAndroidVersion = '5.1.6';

/// Windows 与 Linux 共用的桌面发布版本。
const String oxDesktopVersion = '1.3.6';

String get oxAppVersion =>
    Platform.isLinux || Platform.isWindows ? oxDesktopVersion : oxAndroidVersion;

/// 可读版本标签，形如 `v4.5.1`。
String get oxAppVersionLabel => 'v$oxAppVersion';
