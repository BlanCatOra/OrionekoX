<p align="center"><img src="flutter/assets/orionekox.png" width="72" height="72" alt="OrionekoX 标志"></p>
<h1 align="center">OrionekoX</h1>
<p align="center"><strong>本地优先的跨设备 Agent 工作区</strong></p>
<p align="center">连接自己的模型 API 或已安装的 CLI，在 Android、Windows 和 Linux 上开始对话、运行终端任务、整理资料。</p>
<p align="center"><strong><a href="#下载">下载安装</a></strong> · <a href="docs/getting-started.md">使用教程</a> · <a href="README.en.md">English</a></p>

![OrionekoX 桌面版在左侧整理周末阅读计划，在右侧浏览器打开阅读清单](docs/media/orionekox-desktop.webp)

## 下载

[Android 5.1.2](https://github.com/BlanCatOra/OrionekoX/releases/tag/v5.1.2) · [桌面 1.3.0](https://github.com/BlanCatOra/OrionekoX/releases/tag/desktop-v1.3.0) · [版本记录](CHANGELOG.md)

| 平台 | 安装包 |
| --- | --- |
| Android | [ARM64 APK](https://github.com/BlanCatOra/OrionekoX/releases/download/v5.1.2/OrionekoX-5.1.2-arm64-v8a.apk) · [ARM64 + x86_64 APK](https://github.com/BlanCatOra/OrionekoX/releases/download/v5.1.2/OrionekoX-5.1.2-arm64-v8a_x86_64.apk) |
| Windows 11 | [x64 ZIP](https://github.com/BlanCatOra/OrionekoX/releases/download/desktop-v1.3.0/OrionekoX-Desktop-1.3.0-windows-x64.zip) · [ARM64 ZIP](https://github.com/BlanCatOra/OrionekoX/releases/download/desktop-v1.3.0/OrionekoX-Desktop-1.3.0-windows-arm64.zip) |
| Linux | [x86_64 tar.gz](https://github.com/BlanCatOra/OrionekoX/releases/download/desktop-v1.3.0/OrionekoX-Desktop-1.3.0-linux-x86_64.tar.gz) · [ARM64 tar.gz](https://github.com/BlanCatOra/OrionekoX/releases/download/desktop-v1.3.0/OrionekoX-Desktop-1.3.0-linux-arm64.tar.gz) |

**不建议安装 Android 5.1.0 以前的任何版本。**

Windows 完整解压后打开 `orionekox.exe`。使用终端前需要安装 PowerShell 7。Linux 解压后运行 `./orionekox`，或执行 `./install-desktop.sh` 添加到应用菜单。 [桌面安装](docs/desktop.md)

## 连接模型与 CLI

- **模型 API**。在「Provider」填写地址和密钥，测试连接并选择模型。支持 OpenAI Responses、Chat Completions、Anthropic Messages 和 Gemini 接口，可逐模型设置输入能力、Thinking Effort 和输出限制。 [首次配置](docs/getting-started.md#3-连接模型)
- **CLI Agent**。连接电脑、Android 上的 Ubuntu 或已配对主机上的 Codex、Claude Code、OpenCode 等 CLI，在对话里跟进回复与工具事件。 [CLI 与设备配置](docs/HARNESS.md)
- **Agent 配置**。统一管理提示词插件并选择适用的 Agent，单独设置人设、技能和 MCP 授权，在聊天里处理工具请求、问卷和作品。打开 Agent 的「今天」可查看它正在处理的事项。 [提示词模块](docs/prompt-profiles.md) · [MCP](docs/MCP.md) · [测评](docs/assessments.md)

### 在终端开始，在手机接续

在项目目录运行 `ox`，选择已安装的 CLI 和模型。终端与桌面界面使用同一个项目 Host。 [注册 ox 命令](docs/desktop.md#从项目目录运行-ox)

用 `ox route set reading --backend codex --default` 保存名为 `reading` 的 Codex 路由，并设为当前项目默认选项。 [管理项目路由](docs/desktop.md#项目路由)

![项目终端显示新增的 reading 路由及其默认状态](docs/media/orionekox-cli-route.gif)

电脑开启共享并完成配对后，可从手机的「设备 → 远程会话」接续电脑上的对话。 [接入步骤](docs/HARNESS.md#从电脑开始在手机继续)

## 对话、浏览器与资料

- **浏览和执行**。在桌面对话旁打开浏览器，将网页或选定的应用窗口交给 Agent，随时接管。内置终端保留会话及滚动历史。 [桌面浏览器与窗口共享](docs/desktop.md)
- **查找和编辑文件**。在工作区预览、编辑文档或打开搜索命中的段落。搜索范围涵盖文档正文、图片文字、音视频字幕和归档内容。 [文件检索](docs/getting-started.md#找工作区文件)
- **记忆和迁移**。检索、校订本地 Markdown 记忆与来源，或把对话保存为 Markdown 或 JSON。 [记忆](docs/memory.md) · [迁移与备份](docs/getting-started.md#从备份迁入)

## Android 上的对话与陪伴

在手机上阅读回复、引用和发送附件，也可以把 Ox 设为系统助手，为绑定 Agent 预设系统操作的审批方式。「应用」中提供日历、倒数日、待办和「陪伴」。主题、壁纸和字号可在「外观与主题」调整。 [Android 语音助手](docs/VOICE.md) · [手机副屏](docs/phone-display.md)

<p align="center">
  <img src="docs/media/orionekox-android.webp" width="264" alt="Android 上带有分项阅读计划的对话和输入区">
  <img src="docs/media/orionekox-companion.webp" width="264" alt="Android 的全屏陪伴显示橙色小猫形象">
</p>

## 项目信息

[从源码构建](docs/DEVELOPMENT.md) · [发行与校验](docs/RELEASING.md) · [报告问题](https://github.com/BlanCatOra/OrionekoX/issues)

OrionekoX 采用 AGPL-3.0-or-later。对话、设置和记忆保存在设备上，发送请求时由你配置的模型服务或 Host 处理所选输入和上下文。 [许可](LICENSE) · [第三方声明](NOTICE)
