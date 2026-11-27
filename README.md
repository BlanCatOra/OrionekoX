# OrionekoX

[English](README.en.md) · [下载安装](https://github.com/BlanCatOra/OrionekoX/releases/latest) · [版本记录](CHANGELOG.md)

OrionekoX 是一款本地优先的 Android AI Agent 客户端。你可以连接自己的模型服务，在手机上对话、整理记忆和文件，也可以打开终端继续手头的工作。

## 开始使用

1. 打开 [Releases](https://github.com/BlanCatOra/OrionekoX/releases/latest)，为大多数 Android 手机选择文件名以 `arm64-v8a.apk` 结尾的正式包。x86_64 模拟器使用双架构包。
2. 进入「Provider」，添加服务地址和 API Key，再选一个模型。OrionekoX 支持 OpenAI Chat Completions、OpenAI Responses、Anthropic Messages 和 Gemini 协议。
3. 新建对话。你可以附上图片或文件、查看工具调用，或切到终端。

## 你可以用它做什么

- **和 Agent 协作。** 为不同用途建立 Agent，分别设置模型、[提示词配置](docs/prompt-profiles.md)和工作区，也可以[导入或导出角色卡](docs/character-cards.md)。在对话中查看工具的执行过程、引用消息或将整段对话、选中的消息保存为 Markdown 或 JSON。
- **整理本地资料。** 对话、设置与记忆保存在设备上。记忆以 Markdown 存储，可在应用里搜索。向模型发送的内容会交给你配置的服务，工具也可能访问你连接的服务。
- **使用终端和工具。** 本地 PTY 支持多会话和自定义快捷键，可以接入 MCP 服务，也可以通过局域网配对设备。[配置 MCP 服务器](docs/MCP.md)
- **布置自己的界面。** 更换主题、壁纸和字号，把日历、倒数日、待办或便笺放到应用桌面。桌宠可以绑定使用 API 的 Agent，开启互动同步后，从「查看回复」进入它的专属对话。

## 文档

[连接 CLI 助手](docs/HARNESS.md) · [语音对话](docs/VOICE.md) · [会话工作流](docs/workflows.md) · [整理与核对记忆](docs/memory.md) · [从源码构建](docs/DEVELOPMENT.md) · [调试包](docs/debug-build.md) · [发布流程](docs/RELEASING.md)

OrionekoX 采用 [AGPL-3.0-or-later](LICENSE)。第三方组件见 [NOTICE](NOTICE) 和[许可说明](docs/LICENSING.md)。
