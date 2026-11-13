# 构建与开发

## 工具链

JDK 17、Gradle wrapper 8.13、Android SDK 36、build-tools 36.0.0、NDK 27.2.12479018、CMake 3.22.1。

```sh
export JAVA_HOME=/path/to/jdk17
export ANDROID_HOME=/path/to/android-sdk
```

## 模块

| 模块 | 内容 |
| --- | --- |
| `TMessagesProj` | Java 业务代码、OxUI、资源和字符串 |
| `TMessagesProj_Terminal` | PTY、libvterm 与终端 native 桥 |
| `TMessagesProj_AppStandalone` | 应用入口、签名与 ABI 构建变体 |

## 构建安装包

```sh
./gradlew :TMessagesProj_AppStandalone:assembleAfatDebug
./gradlew :TMessagesProj_AppStandalone:assembleAfatArm64Debug
./gradlew :TMessagesProj_AppStandalone:assembleAfatStandalone
./gradlew :TMessagesProj_AppStandalone:assembleAfatArm64Standalone
```

`afat` 包含 arm64-v8a 与 x86_64；`afatArm64` 包含 arm64-v8a。Debug 与 Standalone 为调试、正式构建类型。
安装包位于 `TMessagesProj_AppStandalone/build/outputs/apk/`。

## 签名

将 `signing.local.properties.example` 复制为本地 `signing.local.properties`，配置签名别名与口令；也可使用对应环境变量或用户 Gradle 属性。
正式签名文件放在本地 `TMessagesProj/config/orioneko.keystore`，签名材料与本地配置由 `.gitignore` 排除。

## 测试

```sh
./gradlew :TMessagesProj:testDebugUnitTest
```

JUnit 结果位于 `TMessagesProj/build/test-results/testDebugUnitTest/`。

## 架构

UI 回调通过 `OxRuntime.runOnUi` 回到主线程，应用弹窗使用共用 `OxDialog`。
记忆原文保存在 Markdown，SQLite 提供可重建索引。工作区工具按 Agent 目录解析路径。
Harness 适配保留原生会话、事件与工具调用标识；终端通过 PTY 与 native 组件接入。

许可与第三方归因见 [LICENSE](../LICENSE)、[NOTICE](../NOTICE) 和 [许可说明](LICENSING.md)。

