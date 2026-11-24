# 构建与开发

## 工具链

- Flutter 3.50.0（Dart 3.14.0），推荐使用 `fvm` 固定版本。
- JDK 17、Gradle Wrapper 8.13、Android SDK 36、Build-Tools 36.0.0、NDK 27.2.12479018、CMake 3.22.1。

```sh
export JAVA_HOME=/path/to/jdk17
export ANDROID_HOME=/path/to/android-sdk
```

## 模块

| 目录 | 内容 |
| --- | --- |
| `flutter` | Flutter 应用主体与内部组件包（`ox_motion`、`ox_glass`、`ox_chat`） |
| `TMessagesProj_Terminal` | PTY、libvterm 与终端 native 桥接 |
| `TMessagesProj` | Android 系统服务、容器运行时、导入工具与后端单元测试 |
| `TMessagesProj_AppStandalone` | 历史独立 Android 壳模块 |

## 构建安装包

从 `flutter/` 目录构建调试包与正式包：

```sh
cd flutter
flutter build apk --debug --target-platform android-arm64
flutter build apk --debug --target-platform android-arm64,android-x64
flutter build apk --release -PrequireReleaseSigning=true --target-platform android-arm64
flutter build apk --release -PrequireReleaseSigning=true --target-platform android-arm64,android-x64
```

产物位于 `flutter/build/app/outputs/flutter-apk/`。调试包使用 `io.github.blancatora.orionekox.debug` 包名，可与正式包共存，详见 [调试构建](docs/debug-build.md)。

## 签名

将 `signing.local.properties.example` 复制为本地 `signing.local.properties`（并在 `flutter/android/` 下配置对应签名文件），正式签名文件与口令由 `.gitignore` 排除，不纳入版本控制。

## 测试与检查

Flutter 前端静态分析与测试：

```sh
cd flutter
flutter analyze packages/ox_motion packages/ox_glass packages/ox_chat lib test
(cd packages/ox_motion && flutter test)
(cd packages/ox_glass && flutter test)
(cd packages/ox_chat && flutter test)
flutter test
```

Java 后端单元测试、C++ 终端测试与脱敏扫描：

```sh
./gradlew :TMessagesProj:testDebugUnitTest
./tools/run-terminal-tests.sh
bash tools/sanitize-scan.sh
```

## 架构说明

- Flutter 3.50 移除了 `package:flutter/material.dart` 与 `package:flutter/cupertino.dart`，应用统一使用 `material_ui` 与 `cupertino_ui`。
- 页面统一从 `OxThemeScope` 与 `OxMotionScope` 读取语义颜色、排版、间距、圆角与动效配置。
- 记忆源文件保存在本地 Markdown（`L0–L3` 分层），SQLite FTS5 索引支持重建；工作区按 Agent 目录隔离路径。
- 原生 Android 通道提供 PTY 终端、系统文件与相册选择器、粗略位置读取、屏幕刷新率控制与凭据加密存储。

许可与第三方归因见 [LICENSE](../LICENSE)、[NOTICE](../NOTICE) 和 [许可说明](LICENSING.md)。
