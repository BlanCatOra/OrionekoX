# 连接 CLI 助手

在手机上提问，CLI 在你选定的电脑或手机 Ubuntu 里工作，回复和工具调用显示在 Ox 聊天里。先在运行 CLI 的终端用自己的账号登录，并发送一句话确认所选模型可用。

- **使用电脑上已安装的 CLI**。在项目目录启动 Ox Host，再从手机配对。两台设备可以使用同一局域网或已有的 Tailscale 网络。[启动主机](#远端主机) · [使用配对码](#使用一次性配对码)
- **在 Linux 桌面使用本机 CLI**。首次配置选择「本机 Linux」，或在设置中打开目标 Agent 的 Harness 设置。[选择本机项目目录](#本机-linux)
- **在手机上运行 CLI**。安装本机 Ubuntu，在容器终端安装并登录 CLI，再从 Agent 设置选择「本机 Ubuntu」。[设置 Ubuntu](#本机-ubuntu)
- **打开电脑上已有的对话**。配对后，在「设备 → 远程会话 → 从电脑终端接入」选择 Agent 和原工作目录。Codex、AGY、Claude Code 和 OpenCode 可接续原会话。Pi、Claude Code 和 Grok Build 也可将已保存的问答导入独立聊天。[浏览电脑对话](#接续在电脑终端直接创建的原生会话)

Android 上的 API Agent 也可在你授权后操作本机应用的独立副屏。[打开手机副屏与接管](phone-display.md)

在 Agent 的「Harness 连接」里选择运行 CLI 的位置。远端可以填写地址和令牌，或粘贴连接码。点「读取已安装 CLI」，选择后端，再点「测试连接」和「保存」。OrionekoX 会将聊天消息发给保存的后端，并显示回复和工具事件。

Ox Host 0.61.12 起支持读取 CLI 清单。主机根据 `PATH` 查找受支持的 CLI，读取清单时只检查安装文件。旧主机可用「手动选择 CLI」配置后端。

使用 Ox Host 0.61.30 或更新版本时，在「运行参数」点工作目录右侧的文件夹，可搜索并选用主机通过 `--workdir` 和 `--allow-root` 指定的目录。列表省略完整的用户主目录。也可以直接填写项目子目录的完整路径，或留空使用主机默认目录。再点「从主机选择模型」，按名称或 ID 搜索后保存。选择「跟随默认」会清空指定模型。也可以手动填写 ID。

| 后端 | 模型清单 |
| --- | --- |
| Antigravity | `agy models`，同一模型的不同思考等级可分别选择 |
| Claude Code | SDK 初始化响应，保留 CLI 提供的推荐默认项 |
| Codex | App Server 的 `model/list` |
| Grok Build | `grok models`，实际对话使用主机上登录的账号或配置的 API Key |
| OpenCode | 项目目录中的 `opencode models` |
| Pi | RPC 的 `get_available_models`，模型 ID 包含 Provider |

主机会在所选项目目录读取 CLI 的模型清单。[Codex App Server](https://learn.chatgpt.com/docs/app-server)

## 本机 Linux

先在终端用自己的账号登录所需 CLI。Ox 通过启动它的桌面会话的 `PATH` 查找 `python3` 和 CLI。如果 CLI 仅在特定 shell 环境中可用，可从该终端启动 `./orionekox`。

1. 首次配置选择「本机 Linux → 配置 Harness」。已有 Agent 可从「设置 → Agent」打开对应卡片的「Harness」，选择「本机 Linux」。
2. 在「工作目录」旁点文件夹，选择已存在的项目目录。留空时，Ox 使用应用数据中的独立工作目录。
3. 点「读取已安装 CLI」，选择后端。点「测试连接」，看到「就绪」后保存，回到聊天发消息。

Ox 按所选目录启动本机 Host。聊天页的「更多操作 → 在项目中打开终端」可在同一目录新开一个 shell，登录 CLI 或查看项目文件。返回聊天可继续编辑原草稿。更换项目时，在 Agent 设置中重新选择目录并保存。要在聊天中确认 OpenCode 的工具调用，打开「运行参数 → 在 Ox 中审批工具」。[配置项目审批](#从对话中审批-opencode-工具)

### 从手机连接桌面项目

在桌面的「设备 → 从手机连接」选择使用「本机 Linux」或「本机 Windows」的 Agent，核对项目目录，再选择共享方式。使用 Ox Host 0.61.44 或更新版本时，同一项目可以同时开启局域网和 Tailscale HTTPS。两条连接共用同一个项目 Host。要切换地址时，可先把两条连接都开好。

- **局域网**。选一个两台设备可互访的私有 IPv4 或 IPv6 地址，再点「开始共享」。列表也包含本机的 Tailscale 地址。手机可以粘贴电脑生成的配对邀请，邀请会带上完整地址和端口。[Tailscale 设备地址](https://tailscale.com/docs/reference/reserved-ip-addresses)
- **Tailscale HTTPS**。两台设备先登录 Tailscale，并确认手机可以访问电脑。开启 tailnet 的 HTTPS 证书后，在 Ox 点「开始共享」。Ox 使用电脑上已安装的 Tailscale CLI 建立本项目的私有 Serve 映射。停止共享或项目 Host 退出时结束该映射。手机使用带账号身份的 Tailscale 连接来配对。[Tailscale Serve](https://tailscale.com/docs/features/tailscale-serve) · [启用 HTTPS 证书](https://tailscale.com/docs/how-to/set-up-https-certificates)

点「生成配对码」。在手机的 Agent Harness 设置中选择「远端主机」，填写桌面显示的完整地址，点「使用配对码」并输入六位数字。选用这台电脑安装的 CLI，再测试连接并保存。

也可以点「复制配对邀请」，将同一段文字传到手机。在手机的远端 Host 配置中点「粘贴连接码」，核对地址和设备名称，再确认配对。六位码只适用于生成时选中的地址，有效期为五分钟，成功配对一次即失效。为同一项目重新生成时，以最新的码为准。

设备已登记后，点「刷新」可查看或移除它。先选中「局域网」或「Tailscale HTTPS」，再点「停止共享」关闭该地址。另一条已开启的连接和桌面项目可以继续使用。稍后在同一地址重新开始共享，会优先复用此前的端口和配对记录。关闭桌面后，仍在使用该项目的 `ox` 可继续共享。所有本机客户端退出且当前轮结束后，项目 Host 关闭共享。

#### 从手机继续桌面聊天

桌面聊天完成一轮回复后，打开「更多操作 → 在手机上继续」，点「开启 15 分钟共享」。手机打开「设备 → 远程会话 → 从电脑聊天继续」，选择已配对的 Agent 和对话标题。

手机和桌面升级到 4.6.8 后，手机可在共享对话中选择「在今天显示」。同一个 Agent 的「今天」会更新这条对话里共享期间发起的电脑任务，点任务可回到原问答。共享结束后，手机自动停止同步。此功能使用 Ox Host 0.61.47 或更新版本。

如需在手机回看上下文，请在开启前打开「随分享附上最近消息」。它默认关闭。桌面确认后显示本次附带的条数，最多 12 条，按完整问答和长度上限选取。手机打开分享后可展开「电脑最近消息」读取正文，快照随本次共享到期。

从手机发送的消息进入原 CLI 会话，沿用该会话的项目目录、模型和 Agent 设置。手机可以流式阅读回复，并刷新查看本次接续的问答。回到桌面的同一面板，点「接收手机问答」将完成的轮次加入原对话。共享到期后，可从桌面重新开启。提前结束时，点「停止共享」。

Codex、Antigravity、Grok Build 和使用 ACP 的 OpenCode 发出工具审批时，发起本轮的手机可在回复中核对操作详情，再点「允许一次」或「拒绝」。短暂断线或重新打开应用后，从同一台配对手机进入仍有效的分享，可以接回本轮审批。撤回分享或移除发起设备后，待确认的操作会失效。

手机点「添加附件」可随正文发送一个不超过 16 MiB 的文件。选取后，文件先保存在本机草稿里，点「发送」才交给原项目的 CLI。点手机历史里的附件可预览图片或文本，也可以通过系统文件选择器保存一份原文件。从桌面接收问答后，点用户消息里的附件可打开项目中的文件。旧版已接收的问答也可通过「接收手机问答」补齐主机保留的附件。

发送时显示已写入连接的附件大小，写完后等待主机确认。点「停止等待」可断开本次连接，保留问题和附件。重试沿用同一提交编号，主机已接收时返回现有回执。

使用 Ox Host 0.61.49 或更新版本时，共享对话连接中断后，手机会核对原轮是否已被电脑接收，并接回正在生成的回复或加载已完成的问答。回到前台也会检查原轮。从其他配对手机查看时，审批提示指向电脑或发起本轮的手机。共享回复支持 Markdown 和文字选择。

重新打开仍有效的同一条共享对话时，手机会恢复本机草稿。需要手动点「重试发送」时，沿用原来的提交。

使用 Ox Host 0.61.50 或更新版本时，可在共享聊天的标题栏打开「备用连接」。在同一电脑项目中开启另一条局域网或 Tailscale HTTPS 地址，生成新的配对邀请或六位码，回到手机完成配对。手机核对两条地址的 Host 身份，并在系统凭据存储保存备用地址的设备凭据。

主地址中断后，手机会用备用地址继续读取分享与「今天」中的任务。电脑已经接收的轮次沿用原提交编号。原手机在备用地址也可处理自己的待审批请求。任一路线中断后会重新核对可达的地址，再接收原轮进度。移除备用连接时，Host 撤销与本机主设备关联的备用凭据。

移除时如果手机未收到确认，面板会保存「备用连接移除待确认」并暂停使用该地址。主连接恢复后点「重试移除」，手机核对并完成原配对的撤销。

在同一面板打开「自动接收手机问答」后，桌面对话在前台时会显示手机回复的实时正文，点展开可查看已发出的思考和工具状态。轮次完成后，问答自动进入原对话。

## 查看 Agent 的实时任务

聊天顶栏显示当前 Agent 的活动、正在执行的事项或需要你处理的请求。任务用会话名或计划名标识，图标随已收到的执行阶段变化。需要选择或连接服务时，顶栏显示对应的动作。点状态打开「今天」，可查看正在阅读的资料、执行阶段、最近同步时间和下一项安排。切换同一 Agent 的聊天时，这些活动仍可打开。点待处理项、API 对话、本机 Ubuntu 或电脑任务可回到发起它的对话。

收到思考、工具执行和回复事件时，状态随当前阶段更新。正在执行的事项和进行中的个人活动会在状态文字上间歇扫过一束流光。等待用户处理、等待下次运行和连接状态使用静态文字。减弱动效模式以静态文字和图标显示当前状态。

电脑连接中断时显示连接状态和最近同步时间。共享对话使用 Ox Host 0.61.48 或更新版本可查看细分阶段。早期主机显示执行、待审批和结束状态。

## 本机 Ubuntu

在「终端设置 → Ubuntu 容器」安装 Ubuntu，也可以从 Agent 的 Harness 设置选择「本机 Ubuntu」后进入。桥接从 Ubuntu 的 PATH 查找 `python3` 和所选 CLI，包括 `/root/.local/bin` 与 `/usr/local/bin`。留空工作目录时使用 `/root/workspace`。

在 ARM64 或 x86_64 设备上安装容器后，点「安装 CLI」选择发行包。安装在独立终端标签中显示 Ubuntu 依赖、下载和 SHA-256 校验进度。Python 3 缺失时一并安装。应用沿用 PATH 中已有的 CLI，新安装的命令位于 `/root/.local/bin`。

| CLI | 首次下载 | 发行文件 |
| --- | --- | --- |
| Codex 0.172.0 | 约 200 MB | [Codex 官方发行页](https://github.com/openai/codex/releases/tag/rust-v0.172.0) |
| OpenCode 2.4.1 | 约 130 MB | [OpenCode 官方发行页](https://github.com/anomalyco/opencode/releases/tag/v2.4.1) |
| Claude Code 2.1.325 | CLI 约 365–366 MB，另下载会话组件与 Python 依赖 | [Claude Code 官方发行清单](https://downloads.claude.ai/claude-code-releases/2.1.325/manifest.json) · [Claude Agent SDK](https://pypi.org/project/claude-agent-sdk/0.2.189/#files) |
| Grok Build 1.0.89 | 约 82 MB | [Grok Build 官方发行记录](https://x.ai/changelog/build) |
| Pi 1.6.1 | 约 57 MB 的 Node.js，加上锁定的 Pi 依赖 | [Pi 官方发行文件](https://github.com/earendil-works/pi/releases/tag/v1.6.1) |
| Antigravity 1.5.18 | 约 104 MB | [Antigravity CLI 官方发行文件](https://github.com/google-antigravity/antigravity-cli/releases/tag/1.5.18) |

安装中返回后，可点「打开 Ubuntu 终端」或再次进入「安装 CLI」接回正在运行的安装标签。终端显示「已就绪」后，回到「Ubuntu 容器」查看 CLI 清单。在后台完成安装时也可点「检测 CLI」刷新。

「安装 Claude Code」同时安装原生会话所需的 Claude Agent SDK。已有 Claude Code 时，点「检测 CLI」。如果显示「终端会话组件待安装」，点「安装 CLI → 补装 Claude Code 会话组件」。补装沿用已安装的 CLI、账号设置和项目历史。补装完成后可以重新浏览原会话。如果桥接曾加载更早的 SDK，退出并重新打开 OrionekoX 后再浏览。

从 Agent 的「Harness 连接配置 → 本机 Ubuntu」打开「Ubuntu 容器」时，「打开 CLI」和「登录」使用此连接草稿中的工作目录。对发现的 CLI 点「选用」可返回连接草稿，再测试连接和保存。CLI 的账号配置由该 CLI 保存。

在本机 Ubuntu 的对话中停止生成后，可以继续发消息。原轮仍在收尾时，Ox 会等待会话释放，在同一 CLI 会话中发送新消息。

Antigravity 的「登录」会运行 `agy acp --login`。在浏览器打开终端给出的链接，按提示粘贴授权码。Linux 下复用 Google OAuth 凭据需要可用的 D-Bus 会话和已解锁的 Secret Service。 [Antigravity ACP 登录](https://antigravity.google/docs/ide/extensions/acp/) · [Linux 密钥环](https://antigravity.google/docs/cli/troubleshooting#authorize-keyring-permissions)

安装中可用 `Ctrl+C` 或「结束会话」中断，再选择该 CLI 重试。若中断发生在 `dpkg` 写入期间，按终端中的 `dpkg` 提示检查包状态后再重试。

离线安装时，先将官方 Ubuntu Base 22.04.5 压缩包保存到设备。ARM64 设备选 `ubuntu-base-22.04.5-base-arm64.tar.gz`，x86_64 设备选 `ubuntu-base-22.04.5-base-amd64.tar.gz`。在「Ubuntu 容器」点「从文件安装」，通过系统文件选择器选包。应用校验本机架构对应的 SHA-256，确认文件后点「安装」。校验失败可直接重选。[Ubuntu Base 发行文件](https://cdimage.ubuntu.com/ubuntu-base/releases/22.04/release/)

安装软件或运行命令时，可以按返回去聊天或管理容器。再次打开「Ubuntu 终端」会回到原来的标签。Shell 自行退出后，标签会显示退出码。最近退出的四个 Ubuntu 会话还会保留最后一屏。「结束会话」会终止当前 shell 和它启动的任务，「关闭标签」可移除已退出的标签。终端通知里的「停止全部」会结束所有运行中的终端。Android 停止应用进程后，这些会话也会结束。

App 退出后本机桥接会停止。重新打开 App 发消息或测试连接时，Ox 会启动内置桥接，并继续使用容器里已有的会话。

在 Ubuntu 终端运行 `dpkg -i ./工具包.deb` 可以安装或升级本地包。需要从已配置的软件源补齐依赖时，使用 `apt-get install ./工具包.deb`。运行 `dpkg-query -W 包名` 查看安装版本。

如果旧版应用在 x86_64 设备上写入包状态时报告 `Function not implemented`，更新 OrionekoX 后重新打开 Ubuntu 终端。运行 `dpkg --audit` 查看未完成的安装，再重试原安装命令。原有 Ubuntu 和工作目录可以继续使用。

「终端设置」中的滚动缓冲区行数应用于新建的终端和 Ubuntu 会话。Android 原生终端还会根据列宽限制保留的单元格数量。

打开「终端历史」可查看正在运行及已结束的会话。会话记录自动保存在本机，包含滚动缓冲区末尾最多 24 KB 的普通终端文字。可按会话名、命令或输出搜索，打开匹配片段定位原文。终端的「更多操作 → 保存当前画面」也可以单独保存当前视口。打开记录后，可复制全文、选择一段文字或加入聊天草稿。

### 在 Ox 聊天中接入 Ubuntu 终端对话

在 Ubuntu 终端完成一轮后，打开使用「本机 Ubuntu」的 Agent 聊天。从「更多操作 → 浏览 Ubuntu OpenCode 会话」进入列表，再选中对话预览问答。使用其他 CLI 时，菜单显示对应名称。列表读取 Agent 所选的工作目录。留空时读取 `/root/workspace`。请将 Agent 的工作目录设为终端启动 CLI 时的目录。

Codex、Antigravity、Claude Code、OpenCode 和 Pi 可点「接入并打开」，在同一条 CLI 会话中继续提问。Claude Code 接续需要 2.1.169 或更新版本，Pi 接续需要 1.6.1 或更新版本。发送前请在终端退出该会话。使用 OpenCode 时，CLI 请求的工具审批会显示在聊天中。Pi、Claude Code 和 Grok Build 也支持阅读及导入聊天副本。主机会先核对已安装 CLI 的能力和工作目录。

如果又在 Ubuntu 终端完成了新的问答，回到接入后的聊天，从「更多操作 → 同步 Ubuntu 终端消息」读取。Ox 核对已有消息后追加新问答。若已有正文出现差异，可对照原文，也可另存终端对话副本。

### Ubuntu 共享目录

Ubuntu 的 `/mnt/ox` 挂载 Ox 的本机容器共享目录。可在终端用 `ls /mnt/ox` 查看已有文件，新会话沿用同一目录。

### 在 Ubuntu 终端手动安装 Codex

在容器内安装下载工具和 Python，并查看 Ubuntu 的架构。

```sh
apt-get update
apt-get install -y --no-install-recommends python3 curl ca-certificates
dpkg --print-architecture
```

以下以 Codex CLI 0.172.0 为例。Ubuntu 显示 `arm64` 时填 `arch=aarch64`，显示 `amd64` 时填 `arch=x86_64`。下载后将 SHA-256 与同名发行附件的摘要核对。也可以把在电脑上核对过的归档放入当前目录。[Codex 官方发行页](https://github.com/openai/codex/releases/tag/rust-v0.172.0)

```sh
arch=aarch64
name=codex-$arch-unknown-linux-musl
curl -fL "https://github.com/openai/codex/releases/download/rust-v0.172.0/$name.tar.gz" -o "$name.tar.gz"
sha256sum "$name.tar.gz"
```

确认摘要一致、`command -v codex` 未找到命令且 `/usr/local/bin/codex` 空闲后，安装到桥接能找到的位置。

```sh
tar -xzf "$name.tar.gz" "$name"
install -m 0755 "$name" /usr/local/bin/codex
codex --version
```

使用 ChatGPT 账号时，在容器终端执行 `codex login --device-auth`，按提示完成设备授权。使用自建模型服务时，在 `/root/.codex/config.toml` 配置该服务的地址、模型标识及其要求的鉴权。下面的示例连接设备回环地址上的 Responses 流式服务，可用固定回复的测试服务验证聊天通路。接入云模型还需要相应账号或 API 凭据。[Codex 登录说明](https://learn.chatgpt.com/docs/auth) [自定义模型服务](https://learn.chatgpt.com/docs/config-file/config-advanced)

```toml
model = "your-model"
model_provider = "local_responses"

[model_providers.local_responses]
name = "Local Responses"
base_url = "http://127.0.0.1:8080/v1"
wire_api = "responses"
supports_websockets = false
```

回到「Harness 连接配置」点「测试连接」并保存。显示「Codex：就绪」后，打开聊天发送一条消息，核对实际回复。Codex 通过 App Server 接收消息，工具卡可展开查看输入、输出和错误。[Codex App Server](https://learn.chatgpt.com/docs/app-server)

在 Android 7.1 x86_64 模拟器的 Ubuntu 22.04 中，Codex 0.172.0 可以返回正文并调用已配置的只读 MCP 工具。默认 shell 沙箱在此环境可能无法建立。若 `terminal` 卡片显示「失败」和 `error building bubblewrap command`，该命令未执行。需要运行 shell 命令时，可在支持该沙箱的 Linux 主机上连接 Codex。

### 在 Ubuntu 终端使用 Pi

「安装 CLI → 安装 Pi」使用独立目录中的 Node.js 22.23.5 和锁定的 Pi 依赖。点击「打开 CLI」后可用 `/login` 配置模型账号。 [Pi 登录与配置](https://github.com/earendil-works/pi/blob/v1.6.1/packages/coding-agent/README.md)

Pi 的 npm 发行包需要 Node.js 22.19 或更高版本。先在 Ubuntu 终端运行 `python3 --version` 和 `node --version`。下面的命令把 Pi 安装到当前 Ubuntu 用户的目录。已有 Pi 时可直接运行 `pi --version`。[Pi 安装说明](https://github.com/earendil-works/pi/blob/v1.6.1/packages/coding-agent/README.md) · [Node.js 下载](https://nodejs.org/en/download)

```sh
mkdir -p "$HOME/.local/bin"
npm install --prefix "$HOME/.local/opt/pi" --ignore-scripts @earendil-works/pi-coding-agent@1.6.1
ln -s "$HOME/.local/opt/pi/node_modules/.bin/pi" "$HOME/.local/bin/pi"
pi --version
```

在 Pi 中配置模型并确认可以回复。在 Ox 的「Harness 连接配置」选「Pi」和「本机 Ubuntu」，点「测试连接」后保存。普通聊天会显示 Pi 的正文、可展开的思考文本和工具卡。后续消息继续使用当前对话的 Pi 原生会话。[Pi 模型配置](https://github.com/earendil-works/pi/blob/v1.6.1/packages/coding-agent/docs/models.md)

部分 Android x86_64 环境运行 Pi 的 Linux 独立二进制会在 Bun 启动时退出。这个环境可以运行上面的 Node.js 发行包。如需在用户目录单独安装 Python，可使用可迁移的 CPython。下例适用于 `dpkg --print-architecture` 显示 `amd64` 的 Ubuntu，使用随 Ubuntu Base 提供的下载工具校验已发布的文件。[CPython 发行文件与校验和](https://github.com/astral-sh/python-build-standalone/releases/tag/20261026)

```sh
name=cpython-3.12.16+20261026-x86_64-unknown-linux-gnu-install_only_stripped.tar.gz
url=https://releases.astral.sh/github/python-build-standalone/releases/download/20261026
digest=ce4f6d0a6cfdb3bed6e44c2f9affd85943c76a42e25ad3a259002f31d6fb8a20
/usr/lib/apt/apt-helper download-file "$url/$name" "/tmp/$name" "SHA256:$digest"
prefix="$HOME/.local/opt/cpython-3.12.16"
mkdir -p "$prefix" "$HOME/.local/bin"
tar xzf "/tmp/$name" -C "$prefix" --strip-components=1
ln -s "$prefix/bin/python3" "$HOME/.local/bin/python3"
python3 --version
```

同一环境缺少 Node.js 时，可以用以上 Python 解开官方 Linux x64 归档。下面安装的是已在 Ubuntu 22.04 amd64 中运行过的版本。[Node.js 22.22.0 发行文件与 SHA-256](https://nodejs.org/dist/v22.22.0/SHASUMS256.txt)

```sh
name=node-v22.22.0-linux-x64.tar.xz
digest=9aa8e9d2298ab68c600bd6fb86a6c13bce11a4eca1ba9b39d79fa021755d7c37
/usr/lib/apt/apt-helper download-file "https://nodejs.org/dist/v22.22.0/$name" "/tmp/$name" "SHA256:$digest"
mkdir -p "$HOME/.local/opt" "$HOME/.local/bin"
python3 -m tarfile -e "/tmp/$name" "$HOME/.local/opt" --filter data
prefix="$HOME/.local/opt/node-v22.22.0-linux-x64"
ln -s "$prefix/bin/node" "$HOME/.local/bin/node"
ln -s "$prefix/bin/npm" "$HOME/.local/bin/npm"
node --version
```

手机无法访问 npm 仓库时，可在同架构、同系统类型的联网 Linux 电脑准备锁文件和缓存。下列命令会生成可以校验的离线包。

```sh
mkdir -p pi-offline
npm install --prefix "$PWD/pi-offline" --cache "$PWD/pi-offline/cache" --ignore-scripts @earendil-works/pi-coding-agent@1.6.1
tar czf pi-offline.tar.gz -C pi-offline package.json package-lock.json cache/_cacache
sha256sum pi-offline.tar.gz
```

把归档传入 Ubuntu，核对 SHA-256 后执行以下命令。如果电脑临时提供 HTTP 下载，可以用上面的 `apt-helper download-file` 并指定电脑计算的 SHA-256。

```sh
prefix="$HOME/.local/opt/pi"
mkdir -p "$prefix" "$HOME/.local/bin"
tar xzf pi-offline.tar.gz -C "$prefix"
npm ci --prefix "$prefix" --cache "$prefix/cache" --offline --ignore-scripts --no-audit --no-fund
ln -s "$prefix/node_modules/.bin/pi" "$HOME/.local/bin/pi"
pi --version
```

## 远端主机

### Linux 桌面包的 Host 命令

解压完整的 Linux 桌面包，在目录中执行 `./orionekox-host --help` 查看命令。需要 Python 3。运行过 `./install-desktop.sh` 的用户可从任意项目目录调用已安装的入口。

```sh
ox_host="${XDG_DATA_HOME:-$HOME/.local/share}/orionekox-desktop/bundle/orionekox-host"
"$ox_host" --workdir "$PWD" --allow-root "$PWD"
```

Host 默认在本机 `127.0.0.1:8765` 等待连接。配对手机时，按下方的局域网或 Tailscale 步骤让手机能够访问主机。在另一个终端打开解压目录，可以生成配对码、查询模型或接续原会话。

```sh
./orionekox-host --pair-device
./orionekox-host --list-models http://127.0.0.1:8765 --harness opencode
./orionekox-host --chat http://127.0.0.1:8765 --resume oxs_SESSION_ID --sync
```

将 `oxs_SESSION_ID` 换成聊天菜单中复制的会话 ID。应用和本文中的源码命令以 `python3 tools/ox-harness-bridge.py` 开头。使用 Linux 桌面包时，将这一段换成 `./orionekox-host` 或已安装入口的完整路径，后面的地址和参数照用。

### 使用源码启动

在装有 CLI 的 Linux 或 macOS 电脑上，从 OrionekoX 源码目录运行以下命令。将路径换成需要开放给该 Agent 的工作区。

```bash
python3 tools/ox-harness-bridge.py \
  --workdir "$HOME/agent-workspace" \
  --allow-root "$HOME/agent-workspace"
```

在 Windows 11 上安装 Python 3。使用原生 CLI 时，将 `.exe` 所在目录加入 `PATH`。在 PowerShell 中使用 `Get-Command codex.exe` 检查 Codex 的位置。

使用 npm 全局安装的 Pi 时，需要 Node.js 22.19 或更新版本。将 `node.exe` 和 `pi.cmd` 各自所在目录加入启动 Host 的终端的 `PATH`。Host 优先使用 `pi.exe`，也可从 `pi.cmd` 所在的 npm 全局目录定位 Pi 的官方包，由 `node.exe` 启动包内入口。[Pi 安装说明](https://github.com/earendil-works/pi/blob/v1.6.1/packages/coding-agent/README.md) · [Node.js 下载](https://nodejs.org/en/download)

```powershell
npm.cmd install -g --ignore-scripts @earendil-works/pi-coding-agent@1.6.1
Get-Command pi.cmd, node.exe
```

从 OrionekoX 源码目录运行以下 PowerShell 命令。将 `$workspace` 换成需要开放给该 Agent 的工作区。后文的 `python3 tools/ox-harness-bridge.py` 在 PowerShell 中使用 `py -3 -X utf8 tools/ox-harness-bridge.py`，其余参数照用。

```powershell
$workspace = Join-Path $env:USERPROFILE 'agent workspace'
py -3 -X utf8 tools/ox-harness-bridge.py --workdir "$workspace" --allow-root "$workspace"
```

桥接默认监听 `127.0.0.1:8765`。在启动 Host 的终端按 `Ctrl+C` 停止。Windows 上，Host 停止时会结束由它启动的 CLI 及其进程树。重新启动时沿用原 `--state-dir` 和 `--token-file`，即可读取已有 Host 会话。

使用同样的运行用户读取桥接令牌。

```bash
python3 tools/ox-harness-bridge.py --print-token
```

- **Tailscale**。手机和电脑需连接同一个 tailnet。先在电脑上将 Tailscale Serve 的私有 HTTPS 地址指向桥接，例如用 `tailscale serve 8765` 发布默认端口。已有映射时，在另一终端运行以下命令查看地址。桥接使用其他端口时，请加上对应的 `--port`。在 Ox 选择「远端主机」，填入地址和桥接令牌。[Tailscale Serve 文档](https://tailscale.com/docs/features/tailscale-serve)

  ```bash
  python3 tools/ox-harness-bridge.py --tailscale-address
  ```

  如需把地址和现有令牌一起粘贴到手机，使用 `python3 tools/ox-harness-bridge.py --connection-code tailscale`。两条命令均只读取本机 Tailscale 状态，核对回环端口上的 Ox Host。已开启 Funnel 的地址或被其他处理程序接管的 Ox API 路径无法生成私有配对地址。
- **局域网**。启动桥接时用 `--host` 指定电脑在可信局域网里的 IP。在 Ox 选择「远端主机」，填写电脑的地址、端口和桥接令牌。

也可以在电脑生成连接码。将命令中的 URL 换成手机访问的桥接地址。

```bash
python3 tools/ox-harness-bridge.py --connection-code https://host.example.com
```

复制输出，在「Harness 连接配置 → 远端主机」点「粘贴连接码」，核对地址后测试并保存。连接码含桥接令牌，请像令牌一样保管。如果桥接使用了自定义令牌文件，生成连接码时也使用同一个 `--token-file`。

「测试连接」检查当前地址和所选 CLI 的启动状态。超时、退出码或终止信号会显示在连接结果中。更换地址后可以测试另一台主机，切回原地址可查看各自的结果。Host 通过 `codex login status` 或 `claude auth status --json` 查询本机认证方式。账号未登录时，页面会显示登录命令。API key、访问令牌和外部认证分别标注。其他 CLI、旧版 Host 或无法确认的结果显示「主机 CLI 登录状态未知」。「读取已安装 CLI」只列出命令。

在「设备 → 远程会话」可查看这台设备发起的远端对话。点选会话会打开对应的回复。每轮保留当时使用的主机和 CLI，更换 Agent 的主机后仍可查看先前记录。

在 Android 上，回复生成中从主页面按返回，可将应用退到后台继续接收回复。主机重启后，Ox 会用已保存的会话继续发送。

在聊天中停止回复时，主机会结束该轮的 Codex、ACP 或流式 CLI 进程。若 CLI 已建立原生会话，下一条消息可继续使用该会话。

### 使用一次性配对码

启动 Ox Host 0.61.23 或更新版本。在电脑的另一个终端，用启动 Host 的系统账户执行下列命令。自定义过 `--state-dir` 或 `--token-file` 时，沿用启动时的选项。

```bash
python3 tools/ox-harness-bridge.py --pair-device
```

在手机的「Harness 连接配置 → 远端主机」选择发现的 Host 或填写电脑地址。点「使用配对码」，输入电脑显示的六位数字和设备名称，再点「配对」。读取主机上的 CLI、测试连接并点「保存」后，此 Agent 就会使用新的设备凭据。配对码有效五分钟，重新生成会替换上一枚。每枚配对码最多允许五次输错，成功使用一次便失效。手机随后用独立设备令牌连接同一 Host。若手机未收到成功回执，可在电脑的设备列表核对登记结果并重新发码。使用可信局域网或已有的 Tailscale HTTPS 地址传输配对信息和设备令牌。

在电脑上列出设备，然后用列表中的设备 ID 撤销指定设备。列表记录设备名称、ID 和首次配对的 Unix 时间。撤销后，该设备的新请求会收到 `401`。已经开始的轮次按原会话处理，其他设备和主令牌继续可用。

```bash
python3 tools/ox-harness-bridge.py --list-devices
python3 tools/ox-harness-bridge.py --revoke-device oxd_0123456789abcdef
```

设备管理使用电脑上该 Host 的私有状态目录和主令牌。Host 的 HTTP 接口只提供兑换和原有会话操作。原连接码可继续配对使用同一主令牌的客户端。

#### 客户端兑换协议

向所选 Host 的 `/v1/pairing/redeem` 发起匿名 `POST`，使用 `Content-Type: application/json`。正文仅含 `code` 和 `name`。码使用六个 ASCII 数字组成的字符串，包括前导零。名称去除首尾空白后接受 1 至 64 个可显示的 Unicode 字符。以下字段值为格式示例。

```json
{"code":"012345","name":"阅读室手机"}
```

成功时返回 `201` 和 `{"ok":true,"device":{"id":"oxd_…","name":"阅读室手机"},"token":"oxdt_…"}`。设备 ID 以 `oxd_` 开头，随后是 16 位小写十六进制字符。令牌以 `oxdt_` 开头，随后是 43 位无填充 base64url 字符。将令牌与该 Host 地址一起保存在客户端凭据库，之后通过 `Authorization: Bearer` 发送到同一 Host。配对码放在请求正文，兑换请求保持原目标地址。

失败返回 `{"ok":false,"code":"…","error":"…"}`。按 `code` 判断下一步。

| HTTP | code | 操作 |
| --- | --- | --- |
| 400 | `invalid_pairing_request` | 检查六位数字、设备名称和 JSON 格式。 |
| 403 | `pairing_unavailable` | 回到电脑重新生成配对码。未发码、输错、过期、已经消费和次数用尽均返回此码。 |
| 503 | `pairing_storage_unavailable` | 检查电脑上 Host 私有状态目录和 Python 的 SQLite 支持，再重试。 |

### 每轮耗时与 token 用量

成功完成一轮后，Host 在 `done.turn_metrics` 返回本轮数据。以下示例来自含一次工具调用的会话。

```json
{"type":"done","turn_metrics":{"elapsed_ms":268,"input_tokens":73,"output_tokens":43}}
```

`elapsed_ms` 是主机从启动本轮 CLI 到收到完成结果的单调时钟耗时，包含工具执行与等待审批。断线后重读同一完成事件会得到相同数值。`input_tokens` 和 `output_tokens` 分别表示这一轮全部模型步骤的输入和输出。Host 只返回能覆盖该原生会话本轮的计数。缺少用量，或 Claude Code、OpenCode、Codex 将工作交给另一个代理且无法核对整轮用量时，只返回耗时。`done.context` 继续报告会话上下文。

Claude Code 使用该轮最终结果的输入、缓存读取、缓存写入与输出计数。OpenCode 按完成步骤的标识去重，把缓存读写计入输入、推理计入输出。[Claude Code 用量说明](https://code.claude.com/docs/en/agent-sdk/cost-tracking) · [OpenCode 步骤用量定义](https://github.com/anomalyco/opencode/blob/v2.4.1/packages/core/src/session/usage.ts)

Codex 核对原生轮次和线程计数的增量，恢复会话时使用 App Server 返回的先前快照。CommandCode 和 OpenClaw 使用本次运行的汇总回执。fake 仅返回耗时，并以 `prompt_chars`、`context_budget_chars` 展示测试上下文的字符数。

Ox Host 0.61.11 起支持 Pi 的 JSON 事件模式。选择 Pi 时，Host 会在当前工作目录继续原生会话。输入包含本轮各模型步骤的输入及缓存读写，输出已包含推理 token。Pi 会把缺失计数填为零。遇到无法区分的零值时，该方向留空。遇到无法核对的自动重试或上下文压缩时，只显示耗时。[Pi 1.6.1 事件定义](https://github.com/earendil-works/pi/blob/v1.6.1/packages/coding-agent/docs/json.md) · [Pi 用量字段](https://github.com/earendil-works/pi/blob/v1.6.1/packages/coding-agent/docs/message-types.md)

同一个桥接会话一次执行一项操作。生成回复期间，其他客户端会收到会话占用提示。生成结束后可再次发送或压缩上下文。

编辑 Agent 系统提示词或启停 Prompt 模块后，下次发送会创建新的原生会话，使用当前提示词和 Ox 保留的聊天记录继续。日期等变量变化会在原会话中更新。

### 发现局域网主机

将运行 Ox 的设备和运行 Host 的电脑连接到同一个可信局域网。在电脑上为桥接创建 Python 虚拟环境，安装可选的 `zeroconf`。将示例中的 `192.0.2.41` 换成电脑连接该网络的 Wi-Fi 或以太网 IPv4 地址。

```bash
python3 -m venv .venv
.venv/bin/python -m pip install zeroconf
.venv/bin/python tools/ox-harness-bridge.py --host 192.0.2.41 --advertise-lan \
  --workdir "$HOME/agent-workspace" --allow-root "$HOME/agent-workspace"
```

Ox Host 0.61.10 起支持 `--advertise-lan`。桥接在所选网卡发布 `_ox-harness._tcp.local.`，使用监听地址和实际端口为实例命名。同一台电脑上的多个桥接可以分别发现。默认端口是 `8765`，使用 `--port 0` 时由系统分配。按 Ctrl+C 停止桥接会撤销公告。[python-zeroconf](https://github.com/python-zeroconf/python-zeroconf)

在 Android 或 Linux 桌面 Ox 的「设备 → 局域网发现」点「扫描局域网」，选中主机后点「配置连接」。核对地址，填入电脑用 `--print-token` 显示的桥接令牌，读取并选择已安装的 CLI，再测试连接和保存。

Linux 桌面通过系统的 Avahi 服务扫描。若服务未运行，可启动 `avahi-daemon` 后重新扫描，或点「输入地址」手动配置。若扫描结果为空，请检查 Wi-Fi 是否允许设备互访、电脑防火墙是否允许该网卡的 mDNS 流量（UDP 5353）。连接测试还需要放行所选的 TCP 端口。

## 从电脑终端发起对话

桌面 0.9.0 可以在项目目录运行 `ox`。Linux 与 Windows 注册方法见 [桌面安装](desktop.md#从项目目录运行-ox)。`ox doctor` 检查系统 Python、已安装的 CLI 与可探测的登录方式。`ox chat --resume` 接回已保存的项目会话。

在已经运行 Host 的电脑上打开另一个终端，用已登录的 CLI 开始对话。以下命令选择 Claude Code，并为每轮回复生成一个可在手机上输入的观看码。

```bash
python3 tools/ox-harness-bridge.py --chat http://127.0.0.1:8765 --harness claude --share
```

在交互终端中省略 `--harness`，即可从主机已安装的 CLI 中按编号或名称选择。直接回车退出选择。脚本可以用 `--list-harnesses http://127.0.0.1:8765` 读取主机清单，每行一个标识。

用 `--list-models http://127.0.0.1:8765 --harness pi` 可以列出模型 ID。也可以将 `pi` 换成 `agy`、`claude`、`codex`、`grok` 或 `opencode`，并用 `--workdir` 指定主机项目。将选中的 ID 传给新对话的 `--model`。

逐行输入消息即可在同一会话中继续。Ctrl+D 退出输入，Ctrl+C 在生成期间请求停止本轮。需要审批的工具会在终端显示请求详情，输入 `y` 允许本次调用。使用管道输入时，标准输入的全部内容作为一条消息发送，交互审批会被拒绝。终端正文写到标准输出，会话 ID、观看码和工具状态写到标准错误。

用 `--attach` 选择本机文件，每个文件写一次参数。例如发送一份说明和一张截图：

```bash
printf '%s\n' '请对照说明和截图检查结果。' | python3 tools/ox-harness-bridge.py \
  --chat http://127.0.0.1:8765 --harness claude --attach './说明.txt' --attach './结果截图.png'
```

交互输入时，附件只随第一条非空消息发送。终端逐项核对 Host 回执中的文件名、大小和 SHA-256，再提交消息。每条消息最多可附 8 个文件，单张图片上限为 16 MiB，单个普通文件为 64 MiB，合计为 128 MiB。

重新打开终端时，用 `--resume` 加上之前显示的会话 ID 继续。新建会话也可以用 `--model` 指定模型，用 `--workdir` 指定 Host 上的工作目录。需要从另一台电脑连接时，填写主机地址并使用其令牌文件（`--token-file`）。手机通过「设备 → 远程会话 → 输入观看码」查看当前回复。

## 远端轮次恢复

聊天顶栏会显示当前 Agent 的活动和待处理事项。有电脑任务时，从顶栏可打开个人空间。任务进度列出原会话、最近同步时间和当前阶段，待确认事项放在页面顶部。点任务可回到原回复，继续接收或处理仍有效的确认请求。

远端主机支持事件重放时，App 进程重启后会尝试读回原会话正在进行的回复和工具结果。手机断开后，主机通常为仍在运行的轮次保留 30 秒的续接时间。常规内存回放在轮次结束后最长保留 60 秒。若早期事件已移出缓存，聊天会保留已有内容并显示恢复失败。手动停止的轮次会保留中断状态。

连接中断或网关暂时不可用时，App 和电脑终端的 `--chat` 会在检测到断流后尝试重连原地址，重试窗口最长 30 秒。连回后从已确认轮次的最后一条完整事件继续接收正文和工具结果。终端使用 `--sync` 时，收件确认丢失可沿用原提交编号重试。

使用 Ox Host 0.61.43 或更新版本时，若发送后尚未收到完整响应头就断开，或网关返回临时错误，App 和普通 `--chat` 会向原 Host 查询该轮。Host 已受理时，客户端从第一条事件开始接收回复，同一次输入只提交一次。等待响应时点停止，Host 可按提交标识结束已受理的轮次。

Ox Host 0.61.45 起，将带提交编号的普通轮次回执和结束时保留的事件写入私有状态目录下的 `continuations.sqlite3`。用同一状态目录重启 Host 后，可按原提交编号或轮次编号接着读取原事件。每轮最多保存最近 8192 条事件和 4 MiB，整台主机最多保存 32 MiB 事件，单轮事件最长保留 15 分钟。主机保留最近 2048 条提交回执，单条回执最长保留 7 天。在回执保留期内，同一会话的重复提交编号会被拒绝。删除会话会一并删除其中的回执和事件。

主机尚未写入完成事件便中断时，查询或停止原轮次会返回 HTTP 410 `turn_interrupted`。聊天会结束续收，显示回复已中断，并保留原消息、已收到的内容和草稿。可以在原会话发送下一条消息。仍在等待的工具审批随原 Host 进程结束。

远端聊天在发送正文前，将提交编号和它所属的会话及连接一并保存。App 在收到首个响应头前退出时，重启后先用提交编号向同一 Host 查询，取得 Host 的轮次标识后接续原事件。恢复过程只用 GET 读取原轮次。主机查无该提交、轮次过期或会话归属改变时，聊天会保留原消息和已保存的编辑草稿，回复显示为中断。已接入的电脑会话可以按下文核验新地址，继续接收 Host 仍保留的原轮次。

### 把桌面回复接回手机

在电脑上将示例 ID 换为手机原对话的 Host 会话 ID。

```bash
python3 tools/ox-harness-bridge.py --chat http://127.0.0.1:8765 --resume oxs_0123456789abcdef --sync
```

这次命令中实际发送的问题会连同最终回复保存到该 Host 会话。回到手机原对话后，手动接收桌面轮次。可以同时使用 `--share` 生成当轮观看码。仅使用 `--resume` 或 `--share` 时，终端输入和回复不会加入接续记录。

Host 在状态目录的 `continuations.sqlite3` 中保存明确交回的问题与正文。每个会话最多保留最近 32 轮，已结束的记录保留 7 天，整台 Host 最多保留 512 轮和 32 MiB 接续记录。超过上限时依次清理最早已结束的记录，删除会话也会清除其接续记录。

从 Ox Host 0.61.64 起，已完成的终端同步轮次还可保留工具名称、执行状态和审批结果，每轮最多 32 项。手机接收后可在原回复的工具卡片里查看。附件内容、工具参数和思考过程沿用原来的会话与回放机制。

支持失败回执的 Host 会保留失败轮次中已确认的工具名称及执行结果。在接入预览或已配对的原对话中可以查看这些结果。接续游标已推进时，在「在电脑上继续」选择「查看保留的失败轮次」。

要在电脑发起并交给手机继续，创建时加上 `--sync`，例如 `python3 tools/ox-harness-bridge.py --chat http://127.0.0.1:8765 --harness opencode --sync`。在手机「设备 → 远程会话」选择已配对同一 Host 的 Agent，输入终端显示的 `oxs_` 会话 ID。预览可接收的轮次、工作目录、模型和工具权限后，点「接入并打开」。可展开「连接详情」查看完整主机地址和会话 ID。旧版 Host 创建的会话仍可在原已绑定对话接收电脑消息。

接入的新对话沿用电脑会话的人设和 CLI 工具权限。发送时只提交当前输入和本轮选择的附件。要使用手机 Agent 的人设、记忆或不同配置，请新建普通对话。

在已经收到远端 Host 回复的聊天中，打开右上角「更多操作 → 在电脑上继续」，复制命令并在电脑终端执行。回到面板点「刷新」可接收电脑上的问答。启用「打开此对话时自动接收」后，Ox 会在这段聊天处于前台时接收新回复。部分旧记录已过期时，点输入栏上方的提示可查看仍在主机上保留的轮次。

使用支持实时观看的 Host 时，「在电脑上继续」可勾选「在命令中启用实时观看」，再复制命令。电脑用 `--live-sync` 发问后，手机可以在原对话点「观看电脑回复」，看到正在生成的正文、CLI 提供的思考摘要和工具动态。开启自动接收时，观看入口也会出现在聊天输入区上方。关闭观看面板后电脑继续运行，完整问答按原方式接入聊天。工具审批留在发起轮次的电脑终端。

单条问题和单条最终回复各支持 512 KiB 的 JSON 编码文本。超长问题在提交前提示，超长回复仍可在终端查看，手机会收到超限状态。Host 重启后可接收已保存的正文。重启前没有最终回执的轮次会显示为中断。

### 从电脑开始，在手机继续

在桌面项目目录运行 `ox`，发送第一条消息。需要从手机接入时，从桌面「设备 → 从手机连接」打开该项目的共享并完成配对。

使用已运行的独立 Host 时，在电脑终端以 `--sync` 新建会话。

```bash
python3 tools/ox-harness-bridge.py --chat http://127.0.0.1:8765 --harness pi --sync
```

1. 等待 CLI 回复，复制终端显示的 `oxs_` 会话 ID。
2. 在 Ox 打开「设备 → 远程会话 → 从电脑终端接入」，按项目目录、CLI 和模型选择连接同一台 Host 的 Agent，粘贴 ID，点「预览会话」。这些设置应与电脑上的会话一致。
3. 核对问答和工具权限后，点「接入并打开」。Ox 会新建一条本地聊天，保留其他对话和草稿。已经接入的会话可以直接打开。

在这条聊天中发送消息会继续电脑上的原生 CLI 会话，沿用它的模型、上下文和工具权限。「远程会话」会保留原项目目录和 CLI 信息。标为「待续收」时，打开该回复并点「继续接收」。回到原项目可以运行 `ox chat --resume oxs_SESSION_ID`。独立 Host 的终端脚本用同一 ID 加 `--resume` 和 `--sync`。

### 在原聊天中更换电脑地址

已接入的终端或原生 CLI 聊天断开接收后，可以在这条回复下点「继续接收」。当前地址已恢复时，点「核验并继续」。电脑更换地址时，从同一面板点「更换电脑连接」。也可以在「设备 → 远程会话」找到这条聊天，点「更换电脑连接 → 打开连接设置」。

电脑两条共享都开启时，在「设备 → 从手机连接」选中手机现在能访问的地址并生成配对邀请。在手机打开「更换电脑连接」后，点「粘贴连接码」，或填写同一项目的地址及对应的配对码。配对并保存后，回到面板核对地址，再点「核验并继续」。

Ox 使用新配对的设备凭据核验原 Host 的签名、项目目录、原生会话与 CLI 设置。核验通过后保留原聊天、草稿和接收进度。其他已接入的聊天可以逐条确认新连接。

Ox 按原提交编号或 Host 轮次标识通过 GET 读取原事件。已收到的正文和工具记录会保留，新事件从原接收进度继续显示。仍待处理的工具审批会在接回实时事件后显示，沿用会话的原审批设置。Host 查无该轮次或已清理早期事件时，回复说明续收失败并解除发送限制。

点「停止生成」会立即停止本机接收。电脑接受请求后，回复显示「电脑已收到停止请求」。如果电脑上的原回复已结束，或电脑未确认停止，手机会保留原轮次的接收记录和草稿。点「继续接收」可接回原回复。

等候期间可以继续编辑草稿。点「结束本机等待」并确认后，这条回复保留已收到的正文和工具记录，输入框保留草稿。若需停止电脑上仍在运行的任务，请在电脑上操作。

换地址需要新版 Host 和电脑上的 `openssl` 命令。接入时 Ox 会记录 Host 公钥。新版 Host 运行后，旧聊天可在原地址可用时先点「打开连接设置」记录公钥。Host 的私钥保存在对应项目的 Host 状态目录。原地址已失效且聊天尚未记录公钥时，需恢复原地址后再换连接。

#### 保存备用连接

桌面项目使用 Ox Host 0.61.44 或更新版本，同时开启局域网和 Tailscale HTTPS。手机更新至提供「添加备用连接」的 Ox 版本，并用主地址接入原终端或原生 CLI 会话。

在手机的「设备 → 远程会话」找到这条会话，点「更换电脑连接 → 添加备用连接」。在电脑上为另一条共享地址生成一次性配对码或配对邀请。在手机填写备用地址或粘贴邀请，核对地址和设备名称，再点「配对并保存」。Ox 核对原 Host 的签名、项目目录和原生会话，并使用系统凭据存储保存这条路线的设备凭据。

发送新消息时，Ox 优先使用 Agent 设置中的主地址。主地址无法连接或服务暂不可用时，Ox 会在提交前核验已保存的备用地址，再把这条消息发到原 CLI 会话。后续发送仍会先检查主地址。

消息开始提交后，Ox 按原提交编号或轮次标识查询同一轮回复。主连接中断时，可通过重新核验的备用地址继续接收。备用地址发起的轮次也可按原编号续收。草稿和已收到的事件会保留，仍待处理的工具审批可在原回复中操作。

两条连接暂不可用且原回复仍在等待时，Ox 在前台间隔查询原轮次。任一连接恢复并通过核验后，回复接着显示在原会话中。返回应用时会立即查询一次。手动停止后，可在原回复下点「继续接收」。

在「更换电脑连接」中可重新配对或移除备用地址。电脑上已撤销该设备时，请在原项目为备用地址生成新码后重新配对。主地址拒绝授权时，请检查主连接的设备授权。

### 接续在电脑终端直接创建的原生会话

在 Ox 打开「设备 → 远程会话 → 从电脑终端接入」，选择连接这台电脑的 Agent，点「浏览」对应 CLI 的会话。输入标题或会话 ID 即可筛选已载入的记录。点「继续查找后续页面」会读取到下一批匹配项或目录末尾，途中可以停止。打开会话可核对原问原答，返回后保留搜索词和阅读位置。根据 CLI 选择「接入并打开」继续原会话，或「导入聊天副本」在 Ox 独立续聊。

Ox Host 0.61.24 支持接续 `agy` 在指定工作目录创建的原生对话。Host 应与终端使用同一系统用户和 AGY 登录配置，并允许访问该工作目录。AGY 1.5.18 会通过 ACP 提供会话目录、标题和可见问答。接入时 Host 将原生会话绑定到一个 `oxs_` ID，后续提问会继续使用该原生会话及 CLI 的当前设置。[ACP 会话列表](https://agentclientprotocol.com/protocol/v1/session-list) · [ACP 会话加载](https://agentclientprotocol.com/protocol/v1/session-setup)

Ox Host 0.61.25 增加 Codex CLI。让 Host 使用电脑终端的 `CODEX_HOME`，在接入页选择 Codex 和原工作目录。Host 根据已安装 App Server 的协议查询当前账号、该目录下由 `codex` 或 `codex exec` 创建的持久会话。标题优先显示已命名的 thread，未命名时采用 Codex 提供的首段文字。预览保留可见用户文字与助手回复。确认后继续原 thread，沿用 Codex 恢复的模型、provider、工具审批和沙箱设置。若安装的 CLI 缺少目录或账号筛选能力，Host 会报告 `unverified_scope`。[OpenAI Docs · Codex App Server](https://learn.chatgpt.com/docs/app-server)

Ox Host 0.61.26 增加 OpenCode。在 Agent 中选择 OpenCode 和原工作目录，让 Host 使用电脑终端的同一份 OpenCode 配置。Host 从 OpenCode 的目录清单读取会话，核对目录与模型，再通过 ACP 接回原生 ID。工具需要审批时，在 Ox 的聊天卡片查看请求并决定。普通文件夹也可以接入。已验证的 CLI 版本为 2.4.1。[OpenCode CLI](https://opencode.ai/docs/cli/) · [OpenCode ACP](https://opencode.ai/docs/cli/acp/)

Ox Host 0.61.51 可接续 Pi 1.6.1 或更新版本创建的会话。让 Host 使用同一系统用户、`PI_CODING_AGENT_DIR` 和原工作目录。在「浏览 Pi 会话」中预览后点「接入并打开」。发送前先在终端退出这条 Pi 会话。Host 通过 Pi RPC 核对原 JSONL 路径、会话 ID 和模型，收到回复后校验已经写入原文件。工具沿用 Pi 的本机配置。已验证 CLI 1.6.1 和 1.7.0。[Pi 会话格式](https://github.com/earendil-works/pi/blob/v1.6.1/packages/coding-agent/docs/session-format.md)

点「导入聊天副本」可选择接收的 Agent 和标题，之后在 Ox 独立续聊。再次导入同一版本会打开该 Agent 已保存的副本。已有 Pi JSONL 文件也可以从聊天页「导入对话」打开。从 Host 终端使用 `--harness pi --sync` 可新建同步会话。

Ox Host 0.61.46 支持接续 Claude Code 2.1.169 或更新版本在终端创建的会话，已实测 2.1.169 和 2.1.325。在运行 Host 的 Python 环境中安装 `claude-agent-sdk`（已验证 0.2.189），让 Host 与终端使用同一系统用户、`CLAUDE_CONFIG_DIR` 和项目目录。完成终端问答后退出该会话，在 Ox 预览并点「接入并打开」。Host 核对原始记录的工作目录、UUID 和消息父链，再由 Claude Code 在原文件中继续。CLI 仍打开这条会话时，请先退出终端会话，再回到 Ox 发送。回到电脑可在原项目目录用 `claude --resume <会话 UUID>` 接回，继续前请等 Ox 当前轮次结束。[Claude Code CLI 接续](https://code.claude.com/docs/en/cli-reference) · [Claude Code 会话状态](https://code.claude.com/docs/en/agent-view#list-sessions-as-json)

Claude Code 使用 Host 上的模型、工具和权限设置。可用工具的调用和结果显示在聊天里。管理会话的终端命令可以回到 Claude Code 执行。列表与预览只显示可核对的主对话，单个源文件上限 16 MiB。在预览也可点「导入聊天副本」。较早版本仍可读取和导入副本，或者用 Host 终端的 `--harness claude --sync` 发起新的同步会话。[Claude Agent SDK 会话接口](https://platform.claude.com/cookbook/claude-agent-sdk-05-building-a-session-browser)

Ox Host 0.61.29 支持在设备页「浏览 Grok Build 会话」。让 Host 使用电脑终端的 Grok 登录和会话目录，在 Ox 选择原工作目录后可搜索已保存的提问和回复，预览后点「导入聊天副本」选择接收的 Agent。Host 通过 ACP 核对目录和本地 Build 会话类型，并用 `grok export` 校对文字与角色。读取沿用终端的 `GROK_HOME`。导出与本机消息记录有差异时，Ox 会提示核对。已验证 CLI 1.0.89。需要两端共同接续原生会话时，可从 Host 终端用 `--harness grok --sync` 新建。[Grok Build 会话](https://docs.x.ai/build/features/sessions)

接入原生会话后，如果又在电脑的原会话提了问题，可回到对应聊天点「更多操作 → 同步电脑消息」。Ox 按原工作目录和 CLI 会话核对两端的已有正文，追加新的可见问答。原来在 Ox 发送的消息、工具卡和草稿会保留。两端已有记录出现差异时，页面会提示核对。电脑仍未回复的末尾提问留到下一次同步。

客户端使用已配对的 Bearer 凭据，向 `/v1/backends/{harness}/native-sessions/` 后的操作发送 JSON POST 请求。每次传入同一个绝对 `cwd`，空字符串取 Host 默认工作目录。四项操作的成功状态码均为 200。

| 操作 | 其他请求字段 | 成功回执 |
| --- | --- | --- |
| `capabilities` | 无 | `backend`、`cwd`、`list`、`load` 和 `state`。`available` 表示当前 CLI 可列出该目录的会话。 |
| `list` | 可选 `cursor` | `sessions` 每页最多 25 条，包含 `native_session`、`title`、`updated_at`、`selection`。`next_cursor` 为空时已到末页。 |
| `preview` | `selection` | `backend`、`cwd`、`native_session`、`title`、`model`、`messages` 和 `receipt`。每条消息只包含 `role` 和 `text`。 |
| `adopt` | `selection`、该次预览的 `receipt` | `session` 采用已有 Host 会话格式，含 `native_adopted: true` 和 `terminal_sync: false`。同一原生会话重复接入返回原有 Host ID。 |

`list`、`load` 表示当前 Host 可以列出和读取会话。Claude Code 和 Pi 允许接入时，预览返回 `adopt: true`。Grok Build 的预览返回 `adopt: false`。只读会话的接入请求返回 409 `native_read_only`。Pi 支持默认会话目录中的 v1 至 v3 JSONL 文件，单个源文件最大为 16 MiB。Host 仅在可核对真实工作目录时开放接入。OpenCode 需要同时提供按目录筛选的 API 和可验证原会话的 ACP。缺少目录筛选能力时，Host 返回 `unverified_scope`。其他可用性状态为 `not_installed`、`unsupported` 和 `login_required`。旧 Host 可继续使用已有的 `--sync` 接入入口。

出现 `native_selection_expired` 或 `native_selection_changed` 时重新列表和选择。选择与分页句柄最长有效十分钟，重启 Host 后重新获取。正文或当前模型在确认前有变化时，`adopt` 会返回 409 `native_preview_changed`。Codex 无法核对原模型设置时返回 409 `native_settings_changed`。CLI 没有可见正文时返回 422 `native_history_empty`。预览最多 512 条消息，正文 UTF-8 合计最多 1 MiB，整个 JSON 回执最多 2 MiB。超限或 Codex 仅返回历史摘要时，Host 返回 422 `native_history_limit`。

在手机的会话预览点「浏览完整对话」，可以按原顺序阅读，或查找某段原文再逐处查看匹配。Codex、AGY、Claude Code、OpenCode 和 Pi 可回到预览后点「接入并打开」继续聊天。

Linux 桌面在使用「本机 Linux」的 Agent 对话中也可打开「更多操作 → 浏览本机 CLI 会话」。列表随该 Agent 的工作目录变化。Codex、AGY、Claude Code、OpenCode 和 Pi 接入后继续原会话。Pi、Claude Code 和 Grok Build 也提供阅读和聊天副本。工作目录留空时，列表读取 Ox 为该 Agent 使用的默认工作区。

客户端只接收原问与助手可见的纯文本。CLI 没有提供标题、更新时间或当前模型时，对应字符串为空。可见正文中用户或助手写下的路径随原文显示。原生历史没有 Host 的提交序号或完成回执，Host 的 `turn_count` 只计接入后的提交。预览及接入只读取会话，用户发送下一条时才使用普通 `POST /v1/sessions/{id}/turns` 接续。

### 在另一台设备观看当前回复

Ox Host 0.61.13 支持两台设备观看同一轮回复。先让两台设备连到同一台已配对的 Host，在发起端打开聊天右上角「更多操作 → 本轮观看码 → 生成观看码」。点「复制观看码」，将 12 位码交给另一台设备。回复刚刚结束时也可以生成。

从 Linux 的本机项目发起时，先在「设备 → 从手机连接」开启项目共享并配对。观看码面板会显示项目地址，接收端选择连接此地址的 Agent。

接收端打开「设备 → 远程会话 → 输入观看码」，选择连接同一主机的 Agent，填入码后点「开始观看」。电脑也可以在终端里观看。例如在运行 Host 的电脑上执行以下命令。

```bash
python3 tools/ox-harness-bridge.py --watch http://127.0.0.1:8765
```

按提示输入观看码。在另一台电脑运行时，使用已配对主机的地址和令牌文件（`--token-file`）。回复正文写入标准输出。CLI 提供的思考摘要、工具名称、执行结果状态和待审批提示写入标准错误。观看面板的「工具动态」显示审批开始与结束，审批由发起回复的设备处理。观看者按 Ctrl+C 可退出，原对话继续生成。

观看时，停在末尾会跟随新文字。向上阅读或选择原文可以保留当前位置，点「回到最新」继续跟随。手机或 Linux 桌面收到完整回复后，可以点「导出正文」，在系统文件窗口选择保存位置。Markdown 文件保留最终正文，观看码、思考和工具动态仅在观看面板显示。

观看码对应一轮回复，有效期最长 10 分钟，轮次结束后最多保留 60 秒。发起端可在原面板点「撤回观看码」。短暂断网后，观看端从上一次收到的事件继续。终端在主机或网关暂时不可用时最多重连五次。Host 重启后本轮观看码失效。通过 `--sync` 或 `--live-sync` 发送的轮次，已配对设备可在原会话接收主机保存的最终正文。每轮最多支持八个观看连接。

## 会话记忆

在「会话设置 → 记忆范围」选择「仅本会话」或「当前 Agent」，即可在这条对话里共享相关记忆。默认关闭。切换桥接地址后，可在会话设置里重新开启。修改或删除先前共享的记录后，Ox 会用新的原生会话继续发送消息。

「仅本会话」要求整理记忆的所有来源都来自本会话。「当前 Agent」可共享在该 Agent 的多个会话中整理的记忆。已共享记忆的整理来源发生变更或缺失后，下一轮也会改用新的原生会话。

在「记忆系统 → 向量模型」选用已安装的 BGE 后，关键词未命中时，Ox 会在本机对当前会话获准共享的条目做语义检索。得分和领先幅度符合要求时，最多随该轮发送一条语义匹配的摘录。 [安装 BGE 与重建索引](MEMORY-SEARCH.md)

点已完成回复下方的「详情」，打开「本轮共享记忆」。这里列出这次请求新增共享的条目、发送时版本和预算节选状态。通过 BGE 选中的条目标为「语义匹配」。重新打开应用后仍可查看发送记录。当前正文按会话现有的记忆范围显示。

## Antigravity

在运行桥接的环境里用 `agy acp --login` 登录。Ox 的后端选择「Antigravity」。模型栏留空时使用 Antigravity 的当前模型。聊天可接收正文、思考片段和工具结果，后续消息可继续同一原生会话。

## Codex

在远端主机安装 Codex CLI 并完成登录。在 Ox 选择「Codex」，填写主机桥接地址和令牌。桥接通过 Codex App Server 继续原生会话，将回复、推理摘要与工具事件显示在 Ox 聊天里。上下文页面可以查看 Codex 返回的 token 用量和预算，并触发原生压缩。[Codex App Server](https://learn.chatgpt.com/docs/app-server)

Ox 的 Agent 提示词通过 App Server 的 `developerInstructions` 传入。

## Claude Code

已在 Claude Code 终端创建的对话可以从「设备 → 远程会话 → 从电脑终端接入」选择。通过 Ox Host 终端发起的同步对话使用 `--harness claude --sync`，随后按 Host 显示的 `oxs_` ID 接入。[原生终端接续](#接续在电脑终端直接创建的原生会话) · [Host 终端同步](#从电脑开始在手机继续)

在运行桥接的环境里安装 Claude Code 并完成登录。在 Ox 选择「Claude Code」。桥接通过 `--append-system-prompt-file` 将 Agent 提示词追加到 Claude Code 的系统提示词。[Claude Code CLI 参考](https://code.claude.com/docs/en/cli-reference#system-prompt-flags)

Claude Code 与 OpenCode 提供的思考摘要会显示在思考卡内。生成中可展开查看，正文和工具结果分别保存在消息与工具卡里。Claude Code 同一条回复包含多段正文时，Ox 按段保留。

## Grok Build

在运行桥接的环境里安装 `grok`，用 `grok login` 登录。没有浏览器的主机可以使用 `grok login --device-auth`。回到 Ox 的 Harness 设置，选择「Grok Build」。桥接使用 CLI 的 ACP 接口。[Grok Build CLI 文档](https://docs.x.ai/build/cli/headless-scripting)

## 从对话中审批 OpenCode 工具

Ox Host 0.61.14 可以通过 OpenCode 的 ACP 接口将工具请求发到当前聊天。启动 Host 时加上 `--opencode-acp`，在 Ox 里照常选择「OpenCode」。也可以在电脑终端用 `--chat` 发送消息。

在 OpenCode 项目中，把需要逐次确认的工具设为 `ask`。例如以下 `opencode.json` 片段要求每次读取文件都先询问。

```json
{"permission": {"read": "ask"}}
```

在 Agent 的 Harness 设置中选择「本机 Linux」（桌面）或「本机 Ubuntu」（Android），再选择「OpenCode」，在「运行参数」打开「在 Ox 中审批工具」并保存。开关按 Agent 保存。开启后使用单独的 ACP 会话，关闭后可接回该聊天原有的 run 会话。

收到请求时，在发起端查看工具与参数，再选择允许一次或拒绝。OpenCode 结束该轮后，可以在同一原生会话继续提问。使用 ACP 时，附件通过 Host 的会话内文件路径交给 OpenCode，读取遵循项目的工具权限。按默认方式启动 Host 时，未开启审批的会话使用 OpenCode 的 `run` 接口。

## 工具审批

Codex、Antigravity 和 Grok Build 发起可审批的工具操作时，聊天会显示操作详情，可允许一次或拒绝。停止回复会撤销正在等待的审批。

提交期间锁定决定按钮。连接错误时保留审批详情和错误提示，原请求仍有效时可重试。跨端续聊在收到电脑的审批结果前显示等待确认。

切换到其他聊天时，原轮次会继续在原会话中接收结果。给正在回复的会话更换 Agent 会中断该轮并关闭原审批。已经开始的工具可能继续运行，可在原主机核对结果。
