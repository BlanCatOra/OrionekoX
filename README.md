# OrionekoX

[English](README.en.md) · [下载安装](https://github.com/BlanCatOra/OrionekoX/releases/latest) · [版本记录](CHANGELOG.md)

OrionekoX 是一款本地优先的 AI Agent 客户端，提供 Android 安装包，也可从源码构建 Linux 桌面应用。在同一个聊天界面，你可以连接自己的模型服务，或使用手机 Ubuntu、电脑上已安装的 CLI 助手。对话、文件与记忆在设备上管理。

## 开始使用

下列入口对应当前源码。已发布 APK 的功能见[版本记录](CHANGELOG.md)。

首次启动可按引导配置。之后可从「设置 → 使用教程」查阅图文说明。 [入门教程](docs/getting-started.md)

1. 打开 [Releases](https://github.com/BlanCatOra/OrionekoX/releases/latest)，为大多数 Android 手机选择文件名以 `arm64-v8a.apk` 结尾的正式包。x86_64 模拟器使用双架构包。
2. 选择 Agent 的连接方式。使用 API 时，在「Provider」填写地址和 API Key，选择模型。支持 OpenAI Chat Completions、OpenAI Responses、Anthropic Messages 和 Gemini。使用 CLI 时，在「Harness 连接」选择运行位置：Linux 桌面选「本机 Linux」，Android 容器选「本机 Ubuntu」，连接另一台电脑选「远端主机」。选择工作目录，读取已安装的 CLI，测试并保存。[连接 CLI 助手](docs/HARNESS.md)
3. 新建对话，发送第一条消息。回复中的工具卡可以展开查看输入和结果。

## 你可以用它做什么

- **和 Agent 协作。** 为不同用途建立 Agent，分别设置模型、[提示词配置](docs/prompt-profiles.md)和工作区，也可以[导入或导出角色卡](docs/character-cards.md)。在对话中查看工具的执行过程、引用消息或将整段对话、选中的消息保存为 Markdown 或 JSON。从会话列表导入 Ox、SillyTavern、Operit、OpenCode、Claude Code、Codex 或 Pi 对话，选择 Agent 后继续聊天。[导入 SillyTavern 对话](docs/sillytavern-chat-import.md) · [导入 Operit 聊天](docs/operit-import.md#导入聊天记录) · [导入 OpenCode 会话](docs/opencode-import.md) · [导入 Codex 会话](docs/codex-import.md) · [导入 Pi 会话](docs/pi-import.md) · [导入 Claude Code 会话](docs/claude-code-import.md)
- **整理本地资料。** 对话、设置与记忆保存在设备上。记忆以 Markdown 存储，可在应用里搜索。在全局搜索中输入文件名或正文片段，可直接打开工作区里的匹配段落。工作区支持编辑 UTF-8 文本，以及查看、导出当前或上一版。向模型发送的内容会交给你配置的服务，工具也可能访问你连接的服务。
- **使用终端和工具。** 在 Linux 桌面端可打开多个独立的本机终端，切回聊天后 shell 会继续运行。在手机的 Ubuntu 中运行命令、安装软件，通过文件选择器传入文件，或把 Ubuntu 生成的文件加入指定聊天的草稿。在聊天输入区点加号可查看会话附件和原消息。对话可以调用当前 Agent 的 MCP 工具，把提示词模板或选中的资源原文加入草稿。[配置 MCP 服务器](docs/MCP.md)
- **布置自己的界面。** 更换主题、壁纸和字号，把日历、倒数日、待办或便笺放到应用桌面。桌宠可以绑定使用 API 的 Agent，开启互动同步后，从「查看回复」进入它的专属对话。

在使用 API 的聊天里，打开「更多操作 → 上下文压缩」可将早期消息收拢成摘要。「查看压缩前原文」可逐条查看并恢复，压缩后新增的消息和草稿会保留。会话导出使用当前可见的摘要与正文，选择「全部数据」备份时也会保存可恢复的原文。

### 在手机和电脑之间接续对话

| 对话从哪里开始 | 在 Ox 中怎样继续 |
| --- | --- |
| Ox Linux 桌面聊天 | 在桌面点「在手机上继续」，手机从「设备 → 远程会话」选择共享对话，可随正文发送附件。[桌面聊天接续](docs/HARNESS.md#从手机继续桌面聊天) |
| 手机里的远端聊天 | 在「更多操作 → 在电脑上继续」复制终端命令。回到手机后刷新，接收电脑上的新问答。 |
| 电脑上的 Codex、AGY、Claude Code 或 OpenCode | 打开「设备 → 远程会话 → 从电脑终端接入」，选中已配对的 Agent、工作目录里的原对话，再点「接入并打开」。Claude Code 需要运行 Host 的 Python 环境安装 `claude-agent-sdk`。 |
| 电脑上的 Pi 或 Grok Build | 在同一入口浏览原对话，点「导入聊天副本」选定 Agent。要从电脑开始一段两端共用的对话，可用 Ox Host 的 `--sync`。 |

用观看码可以在连接同一台 Host 的另一台设备上实时查看回复和工具进度。[终端续聊](docs/HARNESS.md#把桌面回复接回手机) · [接续原生会话](docs/HARNESS.md#接续在电脑终端直接创建的原生会话) · [使用观看码](docs/HARNESS.md#在另一台设备观看当前回复)

## 文档

[连接 CLI 助手](docs/HARNESS.md) · [语音对话](docs/VOICE.md) · [会话工作流](docs/workflows.md) · [整理与核对记忆](docs/memory.md) · [从源码构建](docs/DEVELOPMENT.md) · [调试包](docs/debug-build.md) · [发布流程](docs/RELEASING.md)

## 第三方技能

「设置 → Skills 管理 → 技能目录」可查看第三方项目的来源和使用要求。技能文件由各项目提供，可在 Ox 预览并导入。原作者可通过 [GitHub Issues](https://github.com/BlanCatOra/OrionekoX/issues/new) 联系维护者，请求更正来源或撤下目录条目。

OrionekoX 采用 [AGPL-3.0-or-later](LICENSE)。第三方组件见 [NOTICE](NOTICE) 和[许可说明](docs/LICENSING.md)。
