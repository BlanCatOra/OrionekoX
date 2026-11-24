# OrionekoX

[English](README.en.md)

OrionekoX 是本地优先的 Android AI Agent 客户端，使用 Flutter 构建跨端界面，结合原生 C++ PTY 终端与 Java 系统服务模块，提供对话、工具调用、分层记忆、工作区与本地终端能力。

## 功能

- **多 Provider 与多协议接入**：支持 OpenAI Chat Completions、OpenAI Responses、Anthropic Messages、Google Gemini 及兼容服务；按需管理多个 Provider，支持实时拉取 `/models` 列表与协议参数守卫。
- **Agent 与插件化人设**：配置多个 Agent、模块化系统提示词、`OX.md` 应用操控协议、头像与默认参数。
- **对话与上下文治理**：支持流式输出、深度思考展示、工具调用链路、多模态图片/文件附件、斜杠指令、引用回复、分支对比、全局检索、Markdown 导出及结构化上下文压缩。
- **分层记忆与工作区**：基于 Markdown 源文件与可重建 SQLite FTS5 索引管理 `L0–L3` 记忆与 Agent 工作区文件。
- **工具、MCP 与本地终端**：内置桌面、记忆、工作区与终端工具，支持 MCP 与技能扩展；内置多会话本地 PTY 终端、双向软换行重排、自定义快捷键栏与凭据安全填充。
- **应用桌面与跨端配对**：提供日历、倒数日/纪念日、待办、便笺、天气与自定义桌宠组件；支持局域网 6 位配对码连接、无线调试与 Shizuku 系统通道。
- **外观与日夜主题**：内置纸墨（日/夜双变体）、深色玻璃、终端单色、星仪素纸四套主题，支持跟随系统与离线天文日出日落切换、全局壁纸、字体缩放、圆角与动效调节。

## 下载

安装包与版本说明见 [Releases](https://github.com/BlanCatOra/OrionekoX/releases)。调试包与正式包使用不同包名，可同时安装，详见 [调试构建](docs/debug-build.md)。

## 构建

需要 Flutter 3.50.0（Dart 3.14.0）、JDK 17、Android SDK 36、NDK 27.2.12479018 和 CMake 3.22.1。

```sh
export JAVA_HOME=/path/to/jdk17
export ANDROID_HOME=/path/to/android-sdk
cd flutter
flutter build apk --debug --target-platform android-arm64
```

完整构建、签名、测试与发布说明见 [开发文档](docs/DEVELOPMENT.md) 与 [发布说明](docs/RELEASING.md)。

## 项目结构

| 目录 | 内容 |
| --- | --- |
| `flutter` | Flutter 应用主体与内部组件包（`ox_motion`、`ox_glass`、`ox_chat`） |
| `TMessagesProj_Terminal` | PTY、libvterm 与终端 native 组件 |
| `TMessagesProj` | Android 系统服务、容器运行时、数据导入与后端单元测试 |
| `docs` | 构建、调试、导入、发布与许可说明 |
| `tools` | 构建、发布校验与脱敏扫描脚本 |

[开发文档](docs/DEVELOPMENT.md) · [发布说明](docs/RELEASING.md) · [Operit 数据导入](docs/operit-import.md) · [版本记录](CHANGELOG.md) · [开发入口](AGENTS.md)

## 许可

项目采用 [AGPL-3.0-or-later](LICENSE)。第三方许可与归因见 [NOTICE](NOTICE) 和 [许可说明](docs/LICENSING.md)。
