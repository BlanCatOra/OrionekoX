# `.debug` 调试包说明

正式包与调试包使用不同的 `applicationId`，可在同一台 Android 设备上同时安装、互不影响本地数据。

| 项目 | 正式包 | 调试包 |
| --- | --- | --- |
| `applicationId` | `io.github.blancatora.orionekox` | `io.github.blancatora.orionekox.debug` |
| 桌面名称 | OrionekoX | OrionekoX Debug |
| 版本后缀 | `<version>` | `<version>-debug` |
| 构建模式 | Release（代码压缩与正式签名） | Debug（完整日志与调试符号） |
| 数据目录 | `/data/data/io.github.blancatora.orionekox` | `/data/data/io.github.blancatora.orionekox.debug` |

## 构建

```sh
export JAVA_HOME=/path/to/jdk17
export ANDROID_HOME=/path/to/android-sdk
cd flutter
flutter build apk --debug --target-platform android-arm64
```

双架构（`arm64-v8a` 与 `x86_64`）调试包：

```sh
cd flutter
flutter build apk --debug --target-platform android-arm64,android-x64
```

产物位于 `flutter/build/app/outputs/flutter-apk/app-debug.apk`。

## 安装与清理数据

```sh
adb -s <serial> install -r flutter/build/app/outputs/flutter-apk/app-debug.apk
adb -s <serial> shell pm list packages | grep orionekox
```

需要重置调试包状态时，仅清理 `.debug` 包数据，不影响正式包：

```sh
adb -s <serial> shell pm clear io.github.blancatora.orionekox.debug
```

## 注意事项

- 调试包保留完整调试符号与日志，体积大于正式包，仅用于本地开发与验证，不用于生产分发。
- 通过 `adb` 安装或清理前，请使用 `-s <serial>` 显式指定目标设备。
