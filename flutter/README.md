# OrionekoX Flutter 前端

OrionekoX 的 Flutter 前端工程，承载共用 Dart 客户端、设计令牌与组件库。

## 环境

- Flutter 3.50.0 stable / Dart 3.14.0，用 fvm 钉死
- 3.50 已废弃 `package:flutter/material.dart` 与 `package:flutter/cupertino.dart`，
  统一使用 `material_ui` / `cupertino_ui`
- Android SDK 36，JDK 17

```bash
fvm install
fvm flutter --version
```

## 构建

```bash
export ANDROID_HOME=/path/to/android-sdk
export ANDROID_SDK_ROOT=$ANDROID_HOME

fvm flutter build apk --release --split-per-abi
fvm flutter build apk --debug --split-per-abi
```

产物在 `build/app/outputs/flutter-apk/`：

| 文件 | 包名 | ABI |
|---|---|---|
| `app-arm64-v8a-release.apk` | `io.github.blancatora.orionekox` | arm64-v8a |
| `app-x86_64-release.apk` | `io.github.blancatora.orionekox` | x86_64 |
| `app-arm64-v8a-debug.apk` | `io.github.blancatora.orionekox.debug` | arm64-v8a |
| `app-x86_64-debug.apk` | `io.github.blancatora.orionekox.debug` | x86_64 |

调试包使用 `.debug` 包名后缀，可与正式包同时安装。

### 正式签名

正式包读取 `android/orioneko.keystore` 与 `android/signing.local.properties`。
缺少配置时回退调试签名，仅供本机验证。两者均不入版本控制。

`signing.local.properties` 格式：

```properties
storePassword=...
keyAlias=...
keyPassword=...
```

## 验证

```bash
fvm flutter analyze lib
fvm flutter test
```

两条都必须零告警、全过。

## 目录

```text
lib/
  app/            路由、全局状态、生命周期、响应式外壳
  core/
    design_tokens/  语义颜色、排版、间距、圆角、组件几何、材质与动效令牌
    services/       持久化、流式聊天、FTS 索引、MCP 进程、文件选择、通知同步
    widgets/        共用组件、浮层、状态视图与动效原语
  features/       对话、记忆、上下文治理、工具链、Agent、生活、资料、外观、安全、跨端
packages/
  ox_glass/       玻璃材质
  ox_chat/        聊天组件
```

架构与令牌消费约定见 [docs/FRONTEND.md](docs/FRONTEND.md)。

## 许可

AGPL-3.0-or-later。第三方字体许可见
[assets/fonts/IBM-Plex-LICENSE.txt](assets/fonts/IBM-Plex-LICENSE.txt)。
