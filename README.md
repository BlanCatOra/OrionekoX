# OrionekoX

[English](README.en.md)

OrionekoX 是本地优先的 Android AI 智能体客户端，使用 Java 构建 OxUI 界面，提供对话、工具、记忆、工作区和容器终端。

## 功能

- 配置多个 Agent，管理头像、设定、模型、工具与对话。
- 连接模型服务和外部 Harness，显示正文、思考与工具事件。
- 管理本地记忆、附件、资料和 Agent 工作区。
- 配置 MCP 工具、Skills 与工作流。
- 使用多会话终端与 OxLinux/PRoot 容器。
- 调整壁纸、材质、字体与消息外观。
- 通过系统授权接入文件、通知、媒体和无障碍功能。

## 下载

安装包和版本说明见 [Releases](https://github.com/BlanCatOra/OrionekoX/releases)。调试包与正式包使用不同包名，详见 [调试构建](docs/debug-build.md)。

## 构建

需要 JDK 17、Android SDK 36、NDK 27.2.12479018 和 CMake 3.22.1。

```sh
export JAVA_HOME=/path/to/jdk17
export ANDROID_HOME=/path/to/android-sdk
./gradlew :TMessagesProj_AppStandalone:assembleAfatDebug
```

完整构建、签名与测试命令见 [开发文档](docs/DEVELOPMENT.md)。

## 项目结构

| 目录 | 内容 |
| --- | --- |
| `TMessagesProj` | 业务代码、OxUI、资源与字符串 |
| `TMessagesProj_Terminal` | 终端 native 组件 |
| `TMessagesProj_AppStandalone` | 应用入口与构建变体 |
| `docs` | 使用、构建与许可说明 |
| `tools` | 构建和测试工具 |

[Operit 数据导入](docs/operit-import.md) · [版本记录](CHANGELOG.md) · [开发入口](AGENTS.md)

## 许可

项目采用 [AGPL-3.0-or-later](LICENSE)。第三方许可与归因见 [NOTICE](NOTICE) 和 [许可说明](docs/LICENSING.md)。
