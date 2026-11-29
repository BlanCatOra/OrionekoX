# Operit 数据导入

## Flutter 界面

1. 打开「设置 → 数据、备份与隐私 → 备份与导入导出」。
2. 在「Operit 角色卡」中选择文件，核对可导入的角色数量后确认。
3. 到 Agent 列表查看新增角色。新 Agent 使用 OrionekoX 中配置的服务商。

支持 Operit 和 Operit2 批量角色卡 JSON、带 Operit 扩展的 Tavern v2 单张角色卡 JSON，以及包含这些文件的 ZIP。Operit2 ZIP 快照可读取新版的 `com.operit.character_cards/cards.preferences.json` 与 `tags.preferences.json`，以及旧版的 `character_cards.preferences.json`。

Operit2 中间开发版的 `characters-relational-v2.sqlite` 可从完整数据库文件或 ZIP 快照读取角色与绑定标签。ZIP 中同目录的 `cards.preferences.json` 优先读取。SQLite 角色库与同名 WAL 合计上限为 64 MB。

导入保存名称、角色设定、对话和语音风格及补充提示词，开场白保存在提示词的示例段落。备份中可解析的绑定标签显示在人设页的 Agent 专用模块，保留名称、类别、说明和正文。角色备注保存为停用模块。

重复导入同一角色时保留本地编辑。该流程仅处理角色设定。ZIP 上限为 64 MB，角色卡 JSON 合计上限为 4 MB。

## 将提示词标签用于已有 Agent

在人设与资料页，点目标 Agent 的「添加模块 → 从 Operit 标签导入」。选择 Operit 角色卡 JSON 或 Operit2 的 `tags.preferences.json`，按名称或类别选出一条标签。文件上限为 4 MiB。可以微调名称、类别、说明、正文和 token 预算，设置「保存后启用」，再点「保存模块」。正文中的 `{{char}}` 与 `{{user}}` 会在发送时展开为角色名和用户名。

需要多个标签时，点「多选」。点标签名勾选，或点右侧的设置按钮预览正文，调整该标签的 token 预算和启用状态。点「导入所选」后，所选标签会按角色包的绑定顺序追加到当前 Agent。独立标签库使用文件顺序。原有模块和正在编辑的模块草稿会保留。

已添加的标签会在列表中标出。要调整本地版本，点该 Agent 的模块卡片。模块开关控制后续对话的系统提示词。

## 导入聊天记录

在 Operit 的「Data Backup & Restore → Chat History → Export」选择 JSON。在 OrionekoX 的「会话历史」点「导入对话」，选择文件和本机归属 Agent。文件中有多段对话时，可以逐一选择、调整标题并打开。同一 Agent 再次导入同一来源会话会打开已有记录，保留本地修订。

可选文件包括：

- Operit 和 Operit2 的原生聊天 JSON，第 2 版、第 5 版及 Operit 旧版列表。
- Operit 的 Markdown 导出 ZIP，也可选择解出的单份 `.md`。包内每个根目录 Markdown 文件对应一段会话。此格式记录用户或助手以及毫秒时间。角色姓名和摘要类别请从聊天 JSON 导入。若正文与完整消息标记重叠，预览会提示改用 JSON。
- Operit 的 Room 第 21 版备份 ZIP，以及 Operit2 的每日 `operit-chats-….sqlite` 和原生全量快照 ZIP。支持 Operit2 聊天数据库第 27 至 30 版。ZIP 中与聊天库配套的 WAL 会随库读取；全量快照按清单核验聊天库和 WAL 的 SHA-256。

单份 JSON、Markdown 或从备份读取的会话文字上限为 16 MiB，每份导入最多 10000 条消息。ZIP 或 SQLite 文件以及 ZIP 中展开的数据库与 WAL 合计各限 64 MiB。Markdown ZIP 最多包含 100 份会话文件。

原文、可用署名和来源消息时间随会话保存。多版回复取来源当时选中的版本。Operit2 的分段回复按原次序保留可见正文与状态文字。来源摘要可在历史中阅读，继续聊天时只向模型提供对话正文。附件引用保留为文字，原有文件、工具执行、服务配置和用量不会写入本机聊天。导入后可从 OrionekoX 再次导出 JSON 保存署名与时间。

## 旧版 Android 界面

请保留原始备份。

### Operit (v1)

在 Operit 中导出以下内容：

1. 角色卡：`Character Card Editor → 卡片菜单 → Export` 或 `Settings → Data Backup & Restore → Character Cards → Export`。
2. 聊天记录：`Data Backup & Restore → Chat History → Export`（选择 JSON 格式）。
3. MCP：MCP 管理页面会将配置写入公共目录。

对应文件路径：

```text
Download/Operit/backup/character_cards/*.json
Download/Operit/backup/chat/*.json
Download/Operit/mcp_plugins/mcp_config.json
```

### Operit2

从 Operit2 导出 ZIP 快照，其中可能含模型服务配置和凭据。

将快照文件放入：

```text
Download/Operit2/backup/*.zip
```

### 在 OrionekoX 中执行导入

进入「数据与安全 → 数据迁移与导入」，选择从 Operit / Operit2 导入：

- 首次读取公共目录需要授予系统文件访问权限。
- 导入流程会扫描上述目录，解析角色卡、历史对话、MCP 服务与本地记忆。
- 若 Operit2 快照包含可用的服务地址与密钥配置，会为对应 Agent 建立 OpenAI 兼容 Provider 并同步上下文长度配置。
- 重复执行导入会自动对已有会话与同 URL 的 MCP 服务去重。

## Operit 工具包

在「设置 → 工具与 MCP → MCP 与技能」选择「预览 Operit 工具包」。打开 `.js`、`.ts` 或 `.toolpkg` 文件，核对工具清单后保存。

Ox 从脚本开头的 METADATA 或 ToolPkg 的根清单读取 JSON 或 HJSON 声明。Android 和 Linux 可在导入预览时离线转译独立 `.ts` 及 ToolPkg 的 TypeScript 主入口、子入口和包内依赖。转译错误会在预览中显示源文件和编译诊断。确认后保留原始文件与本机执行产物，可在「MCP 与技能」重新打开。

在 Linux 上打开已保存的独立脚本或 ToolPkg 子工具，点「试运行」，展开「参数说明」可查看参数名、类型、必填项和工具作者的说明。填入参数 JSON 后点「运行」。填写有误时，输入框会标出问题，可在原处修改再运行。支持 JavaScript 计算、日期、包内 CommonJS 模块、Promise、`complete` 和 `Tools.System.sleep`。运行中可点「取消试运行」，或关闭工具包详情。工具通过隔离进程读取本次调用声明的包配置和归档模块。

在工具包详情点「在对话中启用」，使用 API 服务商的 Agent 即可在普通聊天中调用该包的工具。首次启用默认逐次询问。聊天工具卡显示请求参数，批准后会把实际结果回传给模型。停用整个包可点「停用对话工具」，单个 Agent 可在自身工具设置中停用对应工具。有配置项时，进入「工具包配置」填写并保存。试运行可通过 `getEnv(key)` 读取当前工具已保存的配置。在需要用于聊天的字段旁开启「允许聊天工具读取」，工具生成的结果将随对话发给模型。本机工具日志仅记录这次调用的状态。缺少必填值或其读取授权时，受影响的工具不会出现在模型清单中。停止回复会终止该轮正在运行的脚本，替换包需重新启用。

在「时间」工具包中试运行 `format_time`，保留默认参数 `{}`，即可查看当前日期和 12 小时、24 小时两种时间格式。 [Operit 时间工具 TypeScript 源码](https://github.com/AAswordman/Operit/blob/7a39941bad80209973c535046a18195c5da9e647/examples/time.ts)

一次运行限时 1.5 秒，JavaScript 堆上限 16 MiB。入口脚本和每个模块最多 96 KiB，读取的依赖模块合计最多 512 KiB，参数与返回值各最多 24 KiB。

工具包名称、工具说明和提供给模型的参数说明均支持 Operit2 的 `values` 语言映射。Ox 优先读取中文，缺少中文时使用其他可用译文。升级后，Ox 在首次向模型提供旧工具时从已保存的原始文件补全说明。打开工具包列表也会补全已安装包的说明。

Android 上，已保存的独立脚本与 ToolPkg 子包工具支持「试运行」和「在对话中启用」。Ox 按 ToolPkg 清单加载子包脚本。工具支持 `async/await`，可通过 `return`、`complete` 或 Promise 返回结果，延迟操作可用 `Tools.System.sleep(seconds)`。通过 API Provider 对话时，模型可以选择已启用的工具，工具按当前授权策略执行，结果随对话发回。替换工具包后可重新启用新版本。

Android 工具声明了 `env` 时，打开已保存的工具包，进入「工具包配置」。必填项需要先保存值，选填项可使用包声明的默认值。配置随包的当前安装加密保存，替换版本或卸载后可重新填写。模型收到工具名称、说明和参数。工具执行时可通过 `getEnv(key)` 读取自身声明的配置，通过 `Tools.SoftwareSettings.writeEnvironmentVariable(key, value)` 更新，传入空值可清除该项。

在 Linux 对话中，获准调用的工具也可写回自身声明、已保存且开启「允许聊天工具读取」的字段。应用在工具运行成功并检查当前授权和配置版本后保存改动，后续对话预处理读取新值。

例如，Operit 的「楼层限制器」子包提供 `get_floor_limit` 和 `set_floor_limit`。可以先在配置中填写保留楼层数，通过「试运行」读取，再在对话中批准工具修改和核对该数字。Ox 聊天的上下文预算由「上下文压缩」管理。[上游楼层限制器示例](https://github.com/AAswordman/Operit/tree/7a39941bad80209973c535046a18195c5da9e647/examples/context_limiter_c)

ToolPkg 通过包内相对路径加载 JavaScript、TypeScript 和 JSON 模块。TypeScript 在导入时转成 ES2020 CommonJS。已构建的包可直接沿用清单中声明的 JavaScript 入口。同一轮运行中，同一模块只初始化一次。

### 对话预处理

在 Android 或附带 Operit 运行程序的 Linux 版本上，打开已安装的 ToolPkg，选择「对话预处理」和目标 Agent，开启所需的回调。回调在 API 请求发出前处理系统提示词或当轮对话。普通 CLI 对话也支持系统提示词组合。聊天页保留完整记录。下一次发送使用当前开关。每个 Agent 分别配置，替换工具包后需要重新选择。

「输入处理」识别 `registerPromptInputHook`，在历史准备前依次执行 `before_process` 和 `after_process`。回调可返回新的正文，或返回包含 `processedInput` 和 `metadata` 等字段的对象。后续输入回调可读取更新后的上下文。Ox 将最终正文与原附件一起交给后续排版，同一轮的工具结果沿用这份输入。授权后可试跑输入处理，并在消息详情查看已发送请求的回执。

「系统提示词组合」识别归档入口注册的 `registerSystemPromptComposeHook`。它依次收到 `before_compose_system_prompt`、`compose_system_prompt_sections` 和 `after_compose_system_prompt`。首个阶段可返回基础提示词，后两个阶段可读到已组合的正文。返回字符串或 `systemPrompt` 字段可更新系统提示词，`metadata` 可传给同一次组合中的后续回调。组合使用包内模块与当前授权的配置。

使用 CLI 的 Agent 将组合后的正文随宿主系统上下文交给所选 CLI。完成后，在消息详情展开「本轮提示词配置」，可核对工具包、版本、回调及正文变更。关闭开关、撤回授权或替换包后，下一轮按当时的设置重新组合。回调超时或执行失败时，可在处理工具包后重新发送本轮输入。CLI 自己管理历史、工具、发送与压缩。计划模式需要控制工具声明，适用于 API 对话。从电脑接入的原有会话沿用接入时的 CLI 设置。

「历史处理」识别 `registerPromptHistoryHook`。每次对话发起 API 请求时，`before_prepare_history` 先收到当前会话的 `chatHistory`。首个请求的本轮输入通过 `processedInput` 提供，并由宿主纳入排版。返回数组可替换 `chatHistory`。系统提示词组合完成后，`after_prepare_history` 收到可供发送的 `preparedHistory`，此时返回数组可替换 `preparedHistory`。对象返回可按字段提交历史和 `metadata`，同一阶段的回调按包 ID、回调 ID 依次处理。此处的历史处理覆盖正式请求和试跑。[Operit 提示词钩子](https://github.com/AAswordman/Operit/blob/7a39941bad80209973c535046a18195c5da9e647/docs/doc-src/toolpkg_developer_documentation/05_hooks/prompt_pipeline.md)

「发送前处理」识别 `registerPromptFinalizeHook`，在历史准备完成后依次触发 `before_finalize_prompt` 和 `before_send_to_model`。保留原消息的回调也会保留它的附件与工具调用关系。用楼层限制器时，可先在「工具包配置」设置保留轮数，再为需要的 Agent 开启对话预处理。各类别的同名回调需要分别授权。完成发送后，在消息详情的「首次请求提示词配置」可查看调用的包、版本、回调类别和最终消息变更数量。工作流使用自己的运行策略，外部 Harness 由所选 CLI 管理历史。

「估算历史」和「估算提示词」分别识别 `registerPromptEstimateHistoryHook` 和 `registerPromptEstimateFinalizeHook`。为当前 Agent 授权后，打开本地 API 会话的「上下文压缩」，选择「更新估算」。估算历史回调依次收到 `before_prepare_history` 和 `after_prepare_history`，估算提示词回调依次收到 `before_finalize_prompt` 和 `before_send_to_model`。回调使用当前会话已保存正文的副本，估算结果以 `~` 标记。实际输入用量仍来自服务商。切换会话、关闭面板或撤销授权会结束本次估算。[Operit 估算钩子](https://github.com/AAswordman/Operit/blob/7a39941bad80209973c535046a18195c5da9e647/docs/doc-src/toolpkg_developer_documentation/05_hooks/prompt_pipeline.md#prompt-finalize-与估算-finalize)

「工具提示词组合」识别 `registerToolPromptComposeHook`。普通 API 对话准备好历史后，通过 `filter_tool_call_tools` 传入本轮可用的工具。回调返回的 `availableTools` 可以筛选和重排工具，也可以修改工具和参数的说明。调用使用原工具名称、参数定义和审批策略。消息详情的「首次请求提示词配置」可查看实际发送和移除的工具名称、变更数量与执行失败数。Ox 的 API 对话使用原生工具声明。[Operit 原生工具声明调用点](https://github.com/AAswordman/Operit/blob/7a39941bad80209973c535046a18195c5da9e647/app/src/main/java/com/ai/assistance/operit/api/chat/EnhancedAIService.kt#L2719-L2737)

「摘要生成」识别 `registerSummaryGenerateHook`。为 Agent 授权后，在本地 API 会话中选择「压缩上下文」。也可在输入框键入 `/compact` 后，从命令菜单选择「压缩上下文」。当前服务商和模型会根据待收拢的对话正文生成摘要。仅收拢范围内的对话正文与已有摘要参与请求。`before_prepare_summary_prompt` 收到原始摘要输入，`before_send_to_model` 收到准备好的历史，`after_generate_summary` 可修改模型返回的摘要。前两个阶段的字符串返回替换 `summaryPrompt`，最后一个阶段的字符串返回替换 `summaryResult`。对象返回还可修改 `chatHistory`、`preparedHistory`、`systemPrompt` 和同阶段后续回调收到的 `metadata`。摘要保存后，从摘要行可查看和恢复完整原文。撤销授权后，手动压缩改用本机摘录。Harness 会话继续由所选 CLI 执行原生压缩。[Operit 摘要钩子](https://github.com/AAswordman/Operit/blob/7a39941bad80209973c535046a18195c5da9e647/docs/doc-src/toolpkg_developer_documentation/05_hooks/prompt_pipeline.md#摘要生成)

授权输入、历史、系统提示词、工具提示词或发送前处理后，可在同一面板选择「试跑预处理」。文本每行一条，按用户、助手交替填写，末行为用户消息。也可粘贴带 `role` 和 `content` 的消息数组或包含 `messages` 的请求 JSON。请求可附带样本 `model` 和 `tools`。试跑显示处理后的消息及保留、改写、移除和新增。运行在本机，样本留在当前面板。

试跑与正式发送都使用「设置 → 通知与语言」中的界面语言。选择「跟随系统」时使用系统语言。预处理脚本通过 `getLang()` 读取语言标签。对于提供中英两套提示词的工具包，`eventPayload.useEnglish` 在中文时为 `false`，其他语言时为 `true`。

试跑工具提示词组合时，在「消息 JSON」中提供含 `messages` 和 `tools` 的请求。试跑结果会显示处理后的工具顺序、说明和移除项。

Linux 在独立的 QuickJS 进程中发现并执行回调。回调可加载包内模块，并读取主入口声明、已保存且勾选「允许聊天工具读取」的配置项。脚本执行限时 1.5 秒，解释器内存上限为 16 MiB，预处理的请求和结果各以 4 MiB 为上限。

### 工具调用生命周期

打开已安装的 ToolPkg，选择「工具调用生命周期」和目标 Agent，开启包中通过 `registerToolLifecycleHook` 注册的回调。授权绑定当前安装。回调可以读取该 Agent 在普通 API 对话中已声明工具的名称、参数和文字结果。展开聊天工具卡，点「查看执行链详情」，再点目标调用的「工具调用回执」。

`tool_call_intercept` 在工具审批前执行。回调可返回 `{ action: 'block', reason: '阻止原因' }` 阻止该次调用。拦截超时或执行失败时，工具调用结束。通过拦截后，工具继续按当前策略审批和执行。通知按 `tool_call_requested`、`tool_permission_checked`、`tool_execution_started`、`tool_execution_result` 或 `tool_execution_error`、`tool_execution_finished` 的实际发生情况依次投递。通知在后台执行，返回值不参与决策。[Operit 工具生命周期](https://github.com/AAswordman/Operit/blob/7a39941bad80209973c535046a18195c5da9e647/docs/doc-src/toolpkg_developer_documentation/05_hooks/tool_lifecycle.md)

### 聊天插件菜单

在 Android 或附带 Operit 运行程序的 Linux 版本上，打开聊天页右上角的「更多操作 → 聊天插件」。安装多个 ToolPkg 时，先选择要使用的包。菜单显示插件为当前会话提供的操作及其状态。例如，在「楼层限制器」中可以开关限制器，也可以点「调节楼层数」切换保留轮数。要让它处理某个 Agent 的发送历史，还需为该 Agent 开启「对话预处理」。

Ox 从包的入口加载 `registerInputMenuTogglePlugin`。打开菜单时发送 `create`，点击时向对应回调发送 `toggle` 及选项 ID。两种事件均包含当前会话 ID 和 `runtime: main`，菜单脚本可用 `getLang()` 读取应用语言。配置改动保存在该工具包的安装记录中，菜单随后从插件重新读取。[Operit 输入菜单协议](https://github.com/AAswordman/Operit/blob/7a39941bad80209973c535046a18195c5da9e647/docs/doc-src/toolpkg_developer_documentation/05_hooks/render_and_toggle.md)

在 Linux 上，先在「工具包配置」保存所需值，并勾选「允许聊天工具读取」。菜单加载时读取这些配置，点击仍可用的菜单项时可更新相应字段。例如，先为「楼层限制器」保存保留楼层数和开关状态，即可在聊天插件菜单中调整它们。

### 在对话中使用思考引导

导入 Operit 的「思考引导」工具包（`com.operit.thinking_guidance` 1.0.0）。在「对话预处理」为目标 Agent 开启「系统提示词组合」中的 `thinking_guidance_prompt`。在该 Agent 的聊天中，打开「更多操作 → 聊天插件 → 思考引导」，点菜单项开启。

开启后，原版脚本按应用语言向 API 请求的系统提示词或普通 CLI 对话的宿主系统上下文加入引导。开关按 Agent、会话和安装保存。关闭开关后，下一次请求使用原有提示词。撤回授权后，重新授权需要再次开启开关。 [Operit 思考引导示例](https://github.com/AAswordman/Operit/tree/7a39941bad80209973c535046a18195c5da9e647/examples/thinking_guidance)

### 在 API 对话使用计划提示

导入 Operit 的「计划模式」工具包（`com.operit.plan_mode_bundle` 0.1.0）。在「对话预处理」为目标 Agent 开启 `plan_mode_prompt` 和 `plan_mode_tool_prompt`。进入该 Agent 的对话，从「更多操作 → 聊天插件 → 计划模式」打开「本会话使用计划提示」。

打开后，每次发送时执行包内的系统提示词和工具目录回调。模型收到计划提示，当前请求暂停工作区写入和 Shell 工具。关闭开关或撤回任一回调授权后，后续请求恢复原工具声明和提示词。开关按 Agent、会话及安装保存。[Operit 计划模式示例](https://github.com/AAswordman/Operit/tree/7a39941bad80209973c535046a18195c5da9e647/examples/plan_mode)

还可以为此 Agent 授权「估算提示词」中的 `plan_mode_prompt_estimate_finalize`。在「上下文压缩」更新估算时，会计入当前会话已启用的计划提示。计划开关或相关授权变化后，可以重新计算。

模型回复中的 `<plantodo>…</plantodo>` 独立块闭合后，聊天正文和「Markdown 预览」会显示「实施计划」卡片。卡片按 Markdown 展示标题、步骤和缩进的子步骤。标签尚未闭合、内容为空或含 XML 子标签时，继续按普通 Markdown 展示。用「复制全文」或预览中的「复制 Markdown 原文」可取得包含标签的消息文本。[Operit 计划正文格式](https://github.com/AAswordman/Operit/blob/7a39941bad80209973c535046a18195c5da9e647/examples/plan_mode/src/shared/plan_mode_i18n.ts#L95-L98)

当前 API 会话的最新回复在计划提示开启期间生成并结束后，对话正文的计划卡片显示「开始实施」。点击后选择「发送实施指令」，Ox 会关闭本会话的计划提示，并把卡片的完整 Markdown 正文作为实施指令发送。工具调用沿用会话审批设置，输入框的草稿、引用和待发送附件保留。服务商请求失败时，可在回复下方选择「重新发送」。

模型需要确认问题时，可以在 `<planask>…</planask>` 独立块里提出 1 到 3 道单选题，每题至少两项。当前 API 会话的最新回复在计划提示开启期间生成并结束后，可在卡片中逐题选择或自填答复。点击「提交答复」核对内容，再点「发送答复」。Ox 在原会话发送答复并继续计划，保留输入区的草稿、引用和待发送附件。确认期间切换会话、修改原回复或撤回计划提示授权后，原确认失效。[Operit 澄清格式与答复](https://github.com/AAswordman/Operit/blob/7a39941bad80209973c535046a18195c5da9e647/examples/plan_mode/src/shared/plan_mode_ask.ts)

生成中的问答和「Markdown 预览」里的卡片可供阅读。未闭合或格式无效的问答显示标签原文，可在消息详情中点「复制源码」，或在「Markdown 预览」中点「复制 Markdown 原文」。

Ox 通过 API 消息正文交接计划。Operit 原版通过工作区的 `.operit/planmode.md` 交接。[Operit 实施入口](https://github.com/AAswordman/Operit/blob/7a39941bad80209973c535046a18195c5da9e647/examples/plan_mode/src/plugin/plan_mode_plugin.ts#L105-L156) · [原版计划文件路径](https://github.com/AAswordman/Operit/blob/7a39941bad80209973c535046a18195c5da9e647/examples/plan_mode/src/shared/plan_mode_constants.ts#L16-L17)

回调中的 `ToolPkg.ipc.on`、`off`、`call` 可调用同一次运行中注册的通道。`Icons.Name` 返回同名字符串。工具声明和执行按当前 Agent 的授权检查。 [Operit IPC 文档](https://github.com/AAswordman/Operit/blob/7a39941bad80209973c535046a18195c5da9e647/docs/doc-src/toolpkg_developer_documentation/03_runtime/registry.md#ipc)
