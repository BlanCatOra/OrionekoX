# OrionekoX Flutter 前端

OrionekoX 的 Flutter 前端工程，承载应用界面、设计令牌、动效与材质组件库、状态持久化及原生桥接服务。

## 环境

- Flutter 3.50.0 stable / Dart 3.14.0（建议使用 `fvm` 固定版本）。
- Flutter 3.50 移除了 `package:flutter/material.dart` 与 `package:flutter/cupertino.dart`，统一使用 `material_ui` 与 `cupertino_ui`。
- Android SDK 36、JDK 17、NDK 27.2.12479018。

```sh
fvm install
fvm flutter --version
```

## 构建

```sh
export JAVA_HOME=/path/to/jdk17
export ANDROID_HOME=/path/to/android-sdk

flutter build apk --release -PrequireReleaseSigning=true --target-platform android-arm64
flutter build apk --release -PrequireReleaseSigning=true --target-platform android-arm64,android-x64
flutter build apk --debug --target-platform android-arm64
flutter build apk --debug --target-platform android-arm64,android-x64
```

产物位于 `build/app/outputs/flutter-apk/`。调试包使用 `io.github.blancatora.orionekox.debug` 包名，可与正式包共存。

### 正式签名

正式包读取本地 `android/orioneko.keystore` 与 `android/signing.local.properties`（或环境变量），两者均由 `.gitignore` 排除，不纳入版本控制。

`signing.local.properties` 格式：

```properties
storePassword=...
keyAlias=...
keyPassword=...
```

## 验证

```sh
flutter analyze packages/ox_motion packages/ox_glass packages/ox_chat lib test
(cd packages/ox_motion && flutter test)
(cd packages/ox_glass && flutter test)
(cd packages/ox_chat && flutter test)
flutter test
```

## 目录

```text
lib/
  app/              壳层导航、双栏抽屉、全局 Provider 状态与生命周期协调
  core/
    design_tokens/  语义颜色、排版、间距、圆角、材质、日夜与天文日出日落引擎
    services/       持久化、流式响应、FTS5 检索、MCP 进程、文件/相册选择与凭据加密
    widgets/        共用控件、弹簧弹层、状态视图与全局壁纸容器
  features/         对话、终端、应用桌面、Provider、Agent/人设、记忆、工具、工作区、外观、设备与数据安全
packages/
  ox_motion/        统一物理弹簧动效、步进器与微交互原语
  ox_glass/         毛玻璃材质、倒角容器与滑轨组件
  ox_chat/          Markdown 排版、语法高亮、Diff 视图与对话辅助组件
```

架构与令牌消费约定见 [docs/FRONTEND.md](docs/FRONTEND.md)。

## 许可

AGPL-3.0-or-later。第三方字体许可见 [assets/fonts/IBM-Plex-LICENSE.txt](assets/fonts/IBM-Plex-LICENSE.txt)。
