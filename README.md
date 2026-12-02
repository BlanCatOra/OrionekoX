<p align="center"><img src="flutter/assets/orionekox.png" width="76" height="76" alt="OrionekoX"></p>
<h1 align="center">OrionekoX</h1>
<p align="center">把对话、终端和工作区放在一起的本地优先 Agent 应用。</p>
<p align="center"><a href="https://github.com/BlanCatOra/OrionekoX/releases/tag/v5.1.0">Android 5.1.0</a> · <a href="https://github.com/BlanCatOra/OrionekoX/releases/tag/desktop-v0.9.0">桌面 0.9.0</a> · <a href="docs/getting-started.md">使用教程</a> · <a href="README.en.md">English</a></p>

![OrionekoX 桌面版并排显示对话与浏览器](docs/media/orionekox-desktop.webp)

## 下载

| 平台 | 发行文件 |
| --- | --- |
| Android | [ARM64 正式包](https://github.com/BlanCatOra/OrionekoX/releases/download/v5.1.0/OrionekoX-5.1.0-arm64-v8a.apk) · [ARM64 + x86_64 正式包](https://github.com/BlanCatOra/OrionekoX/releases/download/v5.1.0/OrionekoX-5.1.0-arm64-v8a_x86_64.apk) |
| Windows 11 | [x64](https://github.com/BlanCatOra/OrionekoX/releases/download/desktop-v0.9.0/OrionekoX-Desktop-0.9.0-windows-x64.zip) · [ARM64](https://github.com/BlanCatOra/OrionekoX/releases/download/desktop-v0.9.0/OrionekoX-Desktop-0.9.0-windows-arm64.zip) |
| Linux | [x86_64](https://github.com/BlanCatOra/OrionekoX/releases/download/desktop-v0.9.0/OrionekoX-Desktop-0.9.0-linux-x86_64.tar.gz) · [ARM64](https://github.com/BlanCatOra/OrionekoX/releases/download/desktop-v0.9.0/OrionekoX-Desktop-0.9.0-linux-arm64.tar.gz) |

**建议使用 Android 5.1.0 或更新版本，5.1.0 以前的任何版本均不建议安装。**

Windows 解压后打开 `orionekox.exe`，使用终端前安装 PowerShell 7。Linux 解压后运行 `./orionekox`，或用 `./install-desktop.sh` 添加到应用菜单。 [桌面安装](docs/desktop.md) · [版本记录](CHANGELOG.md)

在终端输入 `ox` 可以在当前项目开始 CLI 对话，或接回已保存的会话。 [注册 ox 命令](docs/desktop.md#从项目目录运行-ox)

## 用你已有的模型和工具

- **模型 API。** 在「Provider」填入地址和密钥，测试连接并从上游选择模型。支持 OpenAI Responses、Chat Completions、Anthropic Messages 和 Gemini 接口。各模型的输入能力、Thinking Effort 和输出限制可分别调整。 [首次配置](docs/getting-started.md#3-连接模型)
- **电脑或手机上的 CLI。** 选择本机 Windows、Linux、Android 上的 Ubuntu 或已配对的主机。Ox 将 Codex、Claude Code、OpenCode 等 CLI 的回复和工具事件接到对话里。已配对的手机可以继续电脑上的 CLI 对话。 [连接 CLI 与接续对话](docs/HARNESS.md)
- **Agent 与个人资料。** 自定义人设、提示词模块、技能和 MCP 授权。可以在聊天里回应工具调用、完成问卷、查看作品，也可以在 Agent 的「今天」追踪进行中的事项。 [提示词](docs/prompt-profiles.md) · [MCP](docs/MCP.md) · [测评](docs/assessments.md)

## 在一处读、写和整理

桌面聊天旁边可以打开浏览器。把网页或选定的应用窗口交给 Agent，随时接管。终端保留原会话和滚动历史。 [桌面浏览器与窗口共享](docs/desktop.md)

工作区可预览和编辑文档，在全局搜索中查找正文、图片文字、音视频字幕及归档内容。记忆使用本地 Markdown，可检索、校订并追溯来源。对话可保存为 Markdown 或 JSON。 [文档检索](docs/getting-started.md#找工作区文件) · [记忆](docs/memory.md) · [迁移与备份](docs/getting-started.md#从备份迁入)

在 Android 上，可将 Ox 设为系统助手，并为绑定的 Agent 预设系统操作的审批方式。应用页提供日历、倒数日、待办和「陪伴」。也可以更换壁纸、字号和明暗配色。 [Android 语音助手](docs/VOICE.md) · [手机副屏](docs/phone-display.md)

<p align="center"><img src="docs/media/orionekox-android.webp" width="265" alt="Android 对话与输入区">&nbsp;&nbsp;&nbsp;<img src="docs/media/orionekox-companion.webp" width="265" alt="应用页中的全屏陪伴"></p>

## 项目信息

[从源码构建](docs/DEVELOPMENT.md) · [发行与校验](docs/RELEASING.md) · [报告问题](https://github.com/BlanCatOra/OrionekoX/issues)

OrionekoX 采用 AGPL-3.0-or-later。对话、设置和记忆保存在设备上，发送请求时由你配置的模型服务或 Host 处理所选输入和上下文。 [许可](LICENSE) · [第三方声明](NOTICE)
