# 在聊天中使用 MCP 工具

## 连接远端服务

打开目标 Agent 的「MCP 授权」，点「添加远端」。选择 GitHub、Gmail、Slack，或填入自己的 Streamable HTTP 地址。预设提供「账号授权」和「手动令牌」。自定义服务器可粘贴包含 `url` 和 `headers` 的 JSON。OAuth 凭据和请求头经本机凭据库加密保存。

- **GitHub** 使用官方只读入口。准备启用 Device Flow 的 GitHub App 或 OAuth App，填写 Client ID，在浏览器登录并输入连接卡上的设备码。访问私有仓库时，先按应用类型配置相应仓库权限。也可使用适用的 PAT。 [GitHub 设备授权](https://docs.github.com/en/apps/oauth-apps/building-oauth-apps/authorizing-oauth-apps#device-flow) · [GitHub MCP 远端配置](https://github.com/github/github-mcp-server/blob/main/docs/remote-server.md)
- **Gmail** 使用 Google Workspace MCP，申请邮件只读权限。在 Google Cloud 启用 Gmail API 和 MCP，创建供 AI Agent 使用的 OAuth 客户端。Android 版按当前 APK 的包名和签名证书登记 Android 客户端，再通过系统 Google 账号选择窗口授权。桌面版填写 Desktop app 的 Client ID 和 Client Secret，浏览器回到本机完成授权。也可手动填写有邮件读取权限的 Google access token。 [Google Workspace MCP 设置](https://developers.google.com/workspace/guides/configure-mcp-servers) · [Android 账号授权](https://developer.android.com/identity/authorization) · [桌面 OAuth](https://developers.google.com/identity/protocols/oauth2/native-app)
- **Slack** 使用获准访问 MCP 的内部应用或 Marketplace 应用。登记自己管理的 HTTPS 回调地址，填写 Client ID、Client Secret 和同一个回调地址。浏览器同意授权后，将返回的完整地址粘贴到连接表单。默认请求公开频道读取和搜索。也可填写已授权的 Slack user access token。 [Slack MCP 授权](https://docs.slack.dev/ai/slack-mcp-server/)

连接表单显示本次授权的 Agent。账号授权返回后，Ox 会核对实际账号或工作区，服务器完成协议协商和工具发现后才显示「已连接」。Gmail 还会读取一次邮件标签来验证令牌。Agent 在聊天里提出连接时，可在卡片打开同一表单，原对话接着使用已发现的工具。每次工具调用沿用聊天确认。

连接需要更新凭据时，Ox 会尝试续期并核对原账号和授权范围。服务要求重新登录时，可从连接详情选择「重新授权」。更换账号时在表单内确认新的授权。移除连接会清除本机保存的凭据，撤销整个应用的授权可使用对应服务的账号设置。

## 连接本机 stdio 服务

打开「设置 → 工具与 MCP → MCP 与技能 → MCP 服务器」。点击「添加服务器」，填写本机已安装的程序，或点击「粘贴配置」填入 stdio 服务器 JSON。配置含多个服务器时，选择要添加的那一个。

- **服务器程序**填写可执行文件的程序名或路径。
- **参数**填写 JSON 字符串数组。每项作为一个独立参数传入，含空格的路径放在同一项中。
- **环境变量**填写 JSON 键值对象，值使用字符串。Ox 将这部分保存到本机凭据库。使用空对象 `{}` 可以清空环境变量。

点击「保存配置」。在目标 Agent 的「MCP 授权」选择这台服务器，点「允许使用」并确认程序和参数。点「读取工具」连接服务器并查看可配置的工具。

## 设置工具审批

在 Agent 的「MCP 授权」选择服务器，再点具体工具。可选择「自动执行」「每次询问」或「禁止」。初次连接的工具默认逐次询问。自动执行沿用此 Agent 对当前连接与工具定义保存的授权。服务器重新授权或工具定义变化时，请再次核对该工具的审批设置。

在「MCP 服务器」可停用连接，或在「查看工具」停用一项工具。已授权的 Agent 可以输入 JSON 参数试用启用的工具。在 API 对话里，逐次审批可展开工具卡确认参数，点击「批准执行」后，Ox 会将结果送回同一轮。

在「设置 → 工具与 MCP → 调用记录」可按工具名称、显示名、输入或结果查找当前会话中的调用。点开一条记录可查看它所属的回复和步骤。长输入与长结果可展开查找，返回后继续浏览原来的搜索结果。

## 按需发现工具

在「MCP 服务器 → 工具搜索」选择使用 Anthropic Messages 协议的 Provider，打开「按需加载工具」。支持 Tool Search 的模型会按需查找当前 Agent 已获准使用的工具。技能读取、记忆搜索和常用工作区工具仍可随时调用。[Anthropic Tool Search](https://platform.claude.com/docs/en/agents-and-tools/tool-use/tool-search-tool)

使用 OpenAI Responses 协议时，同一位置可单独开启「工具搜索」。支持该功能的模型（如 GPT-5.4 mini）会向本机请求所需的工具定义。Ox 在当前 Agent 本轮可用的工具中查找，并按原有工具权限执行后续调用。续轮使用服务商保存的响应。自定义请求设置 `store: false` 时，Ox 使用常规工具声明。OX.md 的按需操作说明仍可通过 `skill_read` 查看。[OpenAI Tool Search](https://developers.openai.com/api/docs/guides/tools-tool-search)

## 回答工具补问

工具需要补充信息时，原对话会显示「等你回答」，Agent 的「今天」也可以打开这条消息。点「答复」，按服务要求填写文字、数字或选择选项，再提交。可以拒绝或取消。Ox 把答复交给发起请求的服务，并在对话中保留处理状态。

需要到外部网站授权时，先点「查看授权」核对服务和完整地址，再用系统浏览器打开。完成网站上的步骤后，回到 Ox 点「继续」。原工具继续执行后会返回结果。

聊天工具支持现代 MCP 的补问续接和兼容版本的 `elicitation/create`。连接停用或会话结束时，等待中的请求会关闭。 [MCP 补问规范](https://modelcontextprotocol.io/specification/2026-07-28/client/elicitation) · [兼容版本](https://modelcontextprotocol.io/specification/2025-11-25/client/elicitation)

## 在聊天中使用提示词模板

已连接的服务器提供提示词模板，且当前对话的 Agent 已获授权时，打开聊天右上角「更多操作 → 聊天插件」，选择服务器和模板。按声明填写必填参数，点「预览模板」查看服务器返回的用户消息与助手消息。预览会把填写的参数交给所选服务器。

「将用户文本加入草稿」把用户角色的文本及内嵌文本追加到已有草稿。助手示例可供对照，图片、音频和其他资源显示类型或引用信息。回到输入框后可以继续编辑，再点发送。[MCP 提示词模板](https://modelcontextprotocol.io/specification/2026-07-28/server/prompts)

## 在聊天中浏览资源

打开「更多操作 → 聊天插件」，选择当前 Agent 已连接服务器的「MCP 资源」。选择一项会把清单里的 URI 交回同一服务器读取。预览显示服务器返回的原文，二进制文件显示 URI、类型与字节数。单次预览最多读取 64 KiB 原内容。

资源含多段文本时，先勾选需要的段落，再点「将所选文本加入草稿」。只需其中几句时，可在原文中选中它们，点「将选区加入草稿」。回到输入框后可以编辑并发送。追加后超过 8000 字符会保留原草稿。切换会话、Agent 或重新连接服务器后，需要重新选择资源。[MCP 资源规范](https://modelcontextprotocol.io/specification/2026-07-28/server/resources)

## Android 的 Ubuntu 环境

在 MCP 服务器页点「管理 Ubuntu」，按提示安装容器。服务器程序及其依赖需要安装在这套 Ubuntu 环境中，脚本和文件参数也使用容器内的路径。安装完成后返回服务器页，点击「重试连接」。Ox 可以按需启动服务，使用时可以离开管理页。

## 连接与重试

「测试连接」会重新读取服务器的工具清单。程序退出、协商失败或超时时，页面会显示服务器的状态。检查命令和依赖、确认程序使用 stdio MCP 并将普通日志写到标准错误，再点击「重试连接」。点击「停用」会关闭该服务器的进程并撤回工具。

Ox 支持 `2026-07-28` 的 stdio 发现协议，以及 `2025-11-25`、`2025-06-18`、`2025-03-26`、`2024-11-05` 的初始化握手。 [stdio 传输与兼容规则](https://modelcontextprotocol.io/specification/2026-07-28/basic/transports/stdio) · [2025-11-25 生命周期](https://modelcontextprotocol.io/specification/2025-11-25/basic/lifecycle)
