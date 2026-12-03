# OrionekoX 桌面版

桌面版把对话、终端和资料放在同一个应用窗口。可以连接模型 API，也可以从电脑上已登录的 CLI 接续对话。 [桌面版下载](https://github.com/BlanCatOra/OrionekoX/releases/tag/desktop-v0.9.1)

## 安装

| 系统 | 发行文件 | 打开应用 |
| --- | --- | --- |
| Windows 11 x64 | `windows-x64.zip` | 完整解压后打开 `orionekox.exe` |
| Windows 11 ARM64 | `windows-arm64.zip` | 完整解压后打开 `orionekox.exe` |
| Linux x86_64 | `linux-x86_64.tar.gz` | 解压后运行 `./orionekox`，或运行 `./install-desktop.sh` 添加到应用菜单 |
| Linux ARM64 | `linux-arm64.tar.gz` | 解压后运行 `./orionekox`，或运行 `./install-desktop.sh` 添加到应用菜单 |

Windows 上的终端使用 PowerShell 7。安装后重新打开 OrionekoX，再从左上角字标进入「终端」。在 Windows 11 上可使用 `winget install --id Microsoft.PowerShell --source winget` 安装，ARM64 也可选择对应的官方安装包。 [Microsoft PowerShell 7 安装说明](https://learn.microsoft.com/en-us/powershell/scripting/install/install-powershell-on-windows)

使用本机 CLI 或从手机连接 Windows 项目时，请安装 Python 3.10 或更新版本和 Python Launcher。在 PowerShell 运行 `py -3 --version` 确认安装，再打开 Agent 的 Harness 设置并选择「本机 Windows」。 [Python Windows 安装说明](https://docs.python.org/3/using/windows.html)

Linux 发行包需要 glibc 2.38 或更新版本，并使用 GTK 3、OpenSSL、zlib 与 Secret Service。在 Arch Linux 上可用 `gtk3`、`openssl`、`zlib`、`libsecret` 安装运行库，在可解锁的系统钥匙环中保存凭据。使用窗口共享时需要桌面会话能够提供 AT-SPI，例如安装 `at-spi2-core`。从 niri 的应用菜单或当前桌面终端启动 Ox，可以连接同一会话内的应用。 [构建环境](DEVELOPMENT.md#环境)

Windows 和 Linux 可分别在 Agent 的「人设与资料」中编辑运行环境模块。Windows 模块使用 `pwsh` 和 PowerShell 语法，Linux 模块沿用所连接环境的 shell。配置远端 Harness 时，模块以目标主机提供的环境为准。 [提示词模块](prompt-profiles.md)

在聊天右上角打开「更多操作 → 语音对话」即可录音和听取回复。Windows 使用系统默认通信设备，Linux 使用 PulseAudio 兼容设备。 [语音配置](VOICE.md)

对话输入框中使用 `Ctrl+Enter` 发送消息，`Enter` 换行。按 `Esc` 返回上一级，悬停左上角 OrionekoX 字标可查看导航入口。

工作区用 FFmpeg 提取录音、字幕和视频画面。Windows 可将 `ffmpeg.exe` 与 `ffprobe.exe` 所在目录加入 `PATH`，然后重新打开应用。图片和扫描件的本机识别使用 Tesseract。PDF 页图另需 Poppler 的 `pdfinfo` 与 `pdftoppm`。 [FFmpeg 下载](https://ffmpeg.org/download.html) · [Tesseract 安装说明](https://tesseract-ocr.github.io/tessdoc/Installation.html)

## 从项目目录运行 ox

Linux 执行 `./install-desktop.sh` 后，重新打开终端即可使用 `ox`。安装器为当前用户的 shell 注册 `~/.local/bin/ox`。使用 `./install-desktop.sh --uninstall` 移除安装的桌面应用和命令。Zsh 使用自定义目录且 `ZDOTDIR` 未导出时，在安装或卸载命令前加 `ZDOTDIR="$ZDOTDIR"`。

Windows 在保留解压包的目录打开 PowerShell 7，执行 `.\ox.exe register` 并重新打开终端。移动或更新桌面包后，在新目录重新注册。使用 `.\ox.exe register --remove` 移除注册项。

```text
ox doctor
ox
ox chat --backend codex --model MODEL_ID
ox chat --resume oxs_SESSION_ID
```

`ox` 打开当前目录的项目 Host，从已安装的 CLI 选择后端与模型。输入 `:multi` 增加多行，`:history` 查看本项目的输入历史，`:history 2` 查看更早的一页，`:history 关键词` 搜索已保存的输入，`:edit` 用编辑器修改草稿。生成时按 `Ctrl+C` 停止本轮，交互提示仍可继续输入。

Ox Host 0.61.58 起，终端界面在输入前显示当前工作区、后端、模型和 Provider。输入 `:help` 查看快捷键。有 Readline 的终端可用 `Tab` 补全命令，或用方向键找回历史。输入 `:edit 编号` 可把历史提示词带到编辑器，返回后检查草稿再发送。

Ox Host 0.61.59 起，支持括号粘贴的 GNU Readline 会把粘贴的多行保留在同一条输入，按 `Enter` 发送。工具运行时显示进度，回复正文结束后集中呈现期间收到的工具结果。停止本轮时，终端会等到 Host 确认停止再恢复输入。设置 `NO_COLOR` 可关闭颜色与字重，继续使用终端布局、补全和历史浏览。

在空间充足的 UTF-8 交互终端中，新项目对话的首屏会显示静态扣尾点阵。输入 `:cat` 查看扣尾，播放时可按 `Ctrl+C` 停止。设置 `OX_REDUCE_MOTION=1` 只显示一帧，设置 `OX_NO_MASCOT=1` 使用文字提示。

## 后端安装与登录

后端管理和下节的项目路由适用于包含 Ox Host 0.61.56 或更新版本的桌面构建。

```text
ox backend list
ox backend install codex
ox backend login codex
ox backend upgrade codex
ox backend repair codex
ox backend rollback codex
```

`ox backend list` 显示当前终端发现的 CLI、版本、安装来源和登录状态。已在 `PATH` 找到的原生 CLI 优先使用。Ox 安装的版本单独保存在当前用户目录，下载校验和启动检查通过后启用。升级保留上一份托管安装，`repair` 重新安装当前托管版本，`rollback` 切回此前的版本。用 `ox doctor` 比较当前终端与正在运行的项目 Host。

从 Ox Host 0.61.57 起，`ox backend install` 会先检查 `PATH` 中的现有命令，发现可用版本即显示结果。指定 `--managed` 或 `--version` 可安装单独的托管版本。启动聊天、打开项目 Host 和查询后端清单只检查安装状态。

从 Ox Host 0.61.58 起，`ox chat --backend hermes` 和 `ox chat --backend dsh` 也可以启动已安装的原生 ACP。模型与凭据沿用各自的主机配置，能否接续原生会话由后端报告的 ACP 能力决定。 [Hermes ACP](https://hermes-agent.nousresearch.com/docs/user-guide/features/acp) · [DeepSeek Harness ACP](https://github.com/deepseek-ai/deepseek-harness/tree/master/packages/acp/acp)

Ox Host 0.61.61 可在桌面和终端发现 `PATH` 中已安装的 Kiro CLI。运行 `ox backend list` 查看版本和原生登录状态。需要登录时，运行 `ox backend login kiro`，再用 `ox chat --backend kiro` 开始对话，或者从桌面项目的后端列表选 Kiro CLI。Ox 调用 Kiro 的 V2 ACP，沿用 Kiro CLI 的登录，并按该会话报告的能力接续。V2 ACP 的引擎选择自 Kiro CLI 2.36 起提供。 [Kiro ACP](https://kiro.dev/docs/cli/acp/)

Ox Host 0.61.62 起，连接页的「读取已安装 CLI」和项目路由的后端选择会显示发现的启动问题。版本过旧时会显示实际版本和最低要求，需要登录时会显示对应命令。安装或更新 CLI 后，可以在路由编辑器里重新检测，继续编辑当前路由。

Ox Host 0.61.63 会在探测确认后显示启动退出码、超时或文件执行权限问题。选择暂未就绪的后端时，可以先保存配置，处理提示的问题后再检测。

Ox Host 0.61.65 起，Windows 会识别 Codex、Claude Code 和 OpenCode 的官方独立安装、WinGet 默认链接和标准 npm 包入口。Ox 优先选择 PATH 中的原生程序，并沿用所选 CLI 的配置和登录。若连接页显示「缺少启动入口」，请先修复已有安装。也可通过 `ox backend install <后端> --managed` 安装独立的托管版本。 [Codex Windows 安装](https://learn.chatgpt.com/docs/enterprise/windows-deployment#set-the-installation-context) · [Claude Code 安装](https://code.claude.com/docs/en/setup#install-with-npm) · [OpenCode 安装](https://opencode.ai/docs/)

`ox backend login` 打开对应 CLI 的登录流程。使用 OpenCode 时，可在原生选择器连接 Provider。OpenCode 项目中已配置的自定义 Provider 可用 `provider/model` 格式指定模型。Codex 和 Claude Code 沿用各自的配置与登录状态。 [Codex 登录](https://learn.chatgpt.com/docs/auth) · [Claude Code 设置](https://code.claude.com/docs/en/settings) · [OpenCode Provider](https://opencode.ai/docs/providers/)

## 项目路由

在项目目录保存常用后端和模型。可在桌面 Harness 的「项目路由」中编辑同一份设置，也可从聊天菜单新建一条按路由运行的会话。

```text
ox route set review --backend claude --model MODEL_ID --default
ox route set code --backend codex
ox route list
ox chat --route code
ox route remove review
```

`--default` 设为当前项目的新会话默认项，`--no-default` 清除该标记。新会话可用 `--route` 指定一项，或用 `--backend` 和 `--model` 临时选择。保存路由时留空模型即可沿用原生 CLI 的默认配置。接续已有会话仍使用创建时的后端和模型。

### 为路由选择 Provider 配置

Ox Host 0.61.57 起支持在桌面项目路由或终端选择命名配置。配置名来自文件名，`official` 沿用该 CLI 的原生默认设置。Ox 保存所选名称并检查续聊时的配置文件。编辑文件后可用新配置开启对话，恢复原文件即可接回旧对话。

| CLI | 配置文件 |
| --- | --- |
| Codex | `$CODEX_HOME/名称.config.toml`，默认目录为 `~/.codex`。Ox 通过 App Server 应用文件中的模型、Provider 和模型参数。 |
| Claude Code | Ox 配置目录中的 `harness-profiles/claude/名称.json`，用 Claude Code 的 `--settings` 加载。 |
| OpenCode 2 | Ox 配置目录中的 `harness-profiles/opencode/名称.json` 或 `名称.jsonc`，用独立服务应用所选 Provider。 |

Ox 配置目录在 Linux 为 `$XDG_CONFIG_HOME/orionekox`，默认是 `~/.config/orionekox`。Windows 使用 `%APPDATA%\orionekox`。Provider 凭据通过各 CLI 支持的原生登录、环境变量或文件引用提供。 [Codex 配置](https://learn.chatgpt.com/docs/config-file/config-reference) · [Claude Code 设置](https://code.claude.com/docs/en/settings) · [OpenCode 配置](https://opencode.ai/docs/config/)

OpenCode 的命名配置使用独立的 Provider ID。项目、全局或系统配置若已经用同一 ID 设置连接参数，Ox 会提示在选定配置中换一个 ID，并更新路由的模型 ID。

```text
ox route profiles --backend codex
ox route set review --backend codex --profile review --default
ox chat --route review
ox chat --backend claude --profile work
```

在 OpenCode 项目中配置工具审批后，用 `ox chat --backend opencode --approve-tools` 从终端处理 ACP 审批。

GUI 与 `ox` 使用同一个项目 Host。在 Agent 的 Harness 设置选择「本机 Windows」或「本机 Linux」，工作目录选择终端所在项目。在「设备 → 远程会话」输入 `ox` 显示的观看码查看当前工具进度，或凭会话 ID 接入已完成的记录。接入时选用相同的 CLI 与模型。 [终端接续](HARNESS.md#从电脑开始在手机继续)

关闭 GUI 后，打开的 `ox` 仍持有项目 Host。来自同一会话的并发发送会收到占用提示。观看端可以离开，发送端负责停止该轮和处理工具审批。退出所有项目客户端后，Host 等正在运行的轮次结束再退出。

## 本机模型网关

包含 Ox Host 0.61.58 的桌面构建可以用本机网关把一个模型别名指向自己的 Provider。支持原生 Responses、Chat Completions 和 Anthropic Messages。仅提供 Chat Completions 的上游也可单独开启 Responses 转换。

在 Ox 配置目录建立 `gateway.json`。把地址和模型 ID 改成 Provider 提供的值，再把本机令牌和上游令牌分别设在下方两个环境变量。使用原生协议时将 `protocol` 改为 `responses` 或 `messages`，并移除 `responsesAdapter`。

```json
{
  "port": 9079,
  "tokenEnv": "OX_GATEWAY_TOKEN",
  "providers": {
    "work": {
      "protocol": "chat-completions",
      "baseUrl": "https://provider.example/v1",
      "models": { "project-model": "provider/model-id" },
      "keyEnv": "WORK_PROVIDER_KEY",
      "responsesAdapter": true
    }
  }
}
```

```text
ox gateway check
ox gateway serve
```

在 CLI 的 Provider 配置里填模型别名 `project-model`、本机令牌和网关地址 `http://127.0.0.1:9079/providers/work/v1`。Claude Code 的 `ANTHROPIC_BASE_URL` 使用路由根地址 `http://127.0.0.1:9079/providers/work`，客户端会附上 `/v1/messages`。需用不同配置文件时给网关命令追加 `--config 文件`。 [Codex 配置](https://learn.chatgpt.com/docs/config-file/config-reference) · [Claude Code 网关](https://code.claude.com/docs/en/llm-gateway)

Responses 转换支持消息、函数调用、函数回执和用量。使用转换路由的 Codex 配置可设置 `web_search = "disabled"`，托管网页搜索请使用原生 Responses。请求带有相同的 `Idempotency-Key` 时，网关在当前进程内重放完整回执。已经提交但回执不完整的请求在 15 分钟内会返回原请求状态。停止当前轮次时，网关会关闭该轮上游连接。

Ox Host 0.61.59 起，带 Codex 对话与轮次标识的 Responses 请求可按同一步的原始请求正文恢复。同轮新增的工具回执会继续转发。客户端收到明确的 429 限流时可按原有节奏重试。

### 给桌面和终端共用 Codex 网关配置

Ox Host 0.61.60 起，在 `gateway.json` 中可选用 `"tokenSource": "managed"`。使用此配置时省略 `tokenEnv`，并为网关设置固定端口。上游 Provider 的 `keyEnv` 由运行 `ox gateway serve` 的进程读取。首次启动时，Ox 在当前用户目录生成本机网关令牌。

```text
ox gateway serve
```

从另一个终端为 `work` 路由生成命名配置。若路由有多个模型，用 `--model` 选一个别名。

```text
ox gateway profile review --provider work
ox route set review --backend codex --profile review --default
ox chat --route review
```

桌面在「项目路由」里也可以选 `review`。支持命令式认证的 Codex 会向 Ox 读取当前端口、当前路由专用的令牌。项目 Host 可以从桌面或终端先启动，两边继续使用同一份命名配置。 [Codex Provider 认证](https://learn.chatgpt.com/docs/config-file/config-reference)

## 对话旁的浏览器

1. 点击对话里的网页链接，或打开「更多操作 → 浏览器」输入网址。Windows 使用已安装的 Edge 或 Chrome，Linux 使用 Chromium 或 Chrome。
2. 在支持工具调用的 API 对话中，打开待处理的网页，再点「交给 Agent」。Agent 可以读取页面、点选控件、填写文字，并把结果带回当前对话。
3. 点「我来接管」即可继续手动操作。关闭侧栏或切换会话会结束本次交接。浏览器使用独立会话，访问需要登录的网站时可以在侧栏里登录。

宽窗口左右分栏，较窄且足够高时上下分栏。拖动中间的分隔线可调整空间，双击恢复原比例。在浏览器内使用 `Ctrl+L` 选中地址、`Ctrl+T` 新建标签、`Ctrl+W` 关闭标签或 `Ctrl+R` 刷新。

## 把一个应用窗口交给 Agent

使用允许工具调用的 API Agent，在「更多操作 → 共享窗口」选中一个已打开的窗口。Agent 可以查询该窗口的可访问控件，按控件执行点选、编辑和滚动。共享期间，对话旁会显示目标窗口，可随时停止共享。

Windows 使用 UI Automation，Linux 使用 AT-SPI。窗口列表及可执行操作随目标应用提供的控件变化。对话中的工具回执会记录本次操作。Android 使用独立的手机副屏入口。 [手机副屏](phone-display.md)

## 在手机上继续

在桌面 Agent 的「Harness 连接」选定已登录的 CLI 和项目目录。在「设备 → 从手机连接」生成配对邀请。使用该 Agent 对话时，可以从聊天的「更多操作 → 在手机上继续」开启共享，手机在「设备 → 远程会话」接回问答和工具进度。 [配对和续聊](HARNESS.md#从手机连接桌面项目)
