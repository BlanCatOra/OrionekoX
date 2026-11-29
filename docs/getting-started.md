# OrionekoX 入门

在应用内打开「设置 → 使用教程」，可以离线查阅模型、权限、人物资料、对话、终端、记忆、跨端和备份。首次打开应用时，点「现在配置」进入引导。点「稍后」即可进入应用，之后在设置中补齐。

## 1. 开源与法律声明

OrionekoX 采用 AGPL-3.0-or-later。在首次配置或「设置 → 使用教程 → 开源与法律声明」中可离线阅读完整许可。软件按现状提供，担保与责任范围见许可协议第 15、16 节。使用外部模型、工具和资料时，遵守适用法律及相关服务条款。 [完整许可](../LICENSE) · [组件许可](LICENSING.md)

对话和配置保存在设备上。发送消息时，当前模型服务或 Ox Host 会接收本轮输入、选中的附件以及用于生成回复的上下文。使用工具时，连接的服务按已授予的权限处理对应操作。

## 2. 权限申请与等级

Android 可在引导里申请通知权限，用于接收后台回复完成和待审批提醒。开启语音时，系统会询问麦克风权限。可以稍后在系统设置调整。

| 工具等级 | 常用场景 |
| --- | --- |
| 只读 | 查看资料与对话 |
| 工作区内完全 | 在工作区编辑文档和使用联网工具 |
| 完全 | 增加命令执行能力 |
| 自定义 | 按任务选择具体能力 |

打开「权限与系统通道」调整 Ox 的权限等级。工具卡会显示需要确认的动作。CLI 的工作目录和权限在所用 Harness 的设置中管理。

<img src="../flutter/assets/tutorial/android-permissions.png" width="280" alt="Android 首次配置的通知与工具权限">

## 3. 连接模型

| 入口 | 操作顺序 |
| --- | --- |
| API Key | Provider → 添加服务 → 协议、Base URL 和 API Key → 测试连接 → 选择模型 → 保存 |
| Ox Linux | 本机 Linux 或 Android Ubuntu → 安装并登录 CLI → Agent 的 Harness 连接 → 选用 CLI 和模型 → 保存 |
| 设备 | 另一台设备启动 Ox Host → 生成配对码 → Harness 连接选择远端主机 → 选择工作目录和模型 → 保存 |

Android 的 Ox Linux 入口提供「现在安装」和「稍后到设置安装」。设备也可连接局域网内兼容的模型 API。选择接入方式后，根据页面的就绪状态继续。 [CLI 安装、Host 和配对说明](HARNESS.md)

<img src="../flutter/assets/tutorial/android-model-entry.png" width="280" alt="API Key、Ox Linux 与设备三种模型接入入口">

## 4. 人物资料与工作区

- 在「个人资料」保存自己的昵称和头像。
- 在「个人资料 → 心理测评」开始大五人格自测、续答或修改已保存的答案。 [心理测评](assessments.md)
- 在「Agent」选择或新建角色，然后修改名称、人设和模型。 [提示词配置](prompt-profiles.md) · [角色卡](character-cards.md)
- API Agent 可在应用工作区新建或导入资料。CLI Agent 在 Harness 连接中选择它执行命令的工作目录。
- 对话完成后，在回复的「更多 → Markdown 预览」中点「保存为作品」。之后从「文件工作区 → 作品」打开排版、编辑版本或保存到文件。
- 支持工具调用的 API Agent 可用 `workspace_publish` 保存完整文档。确认发布后，在回复中点开作品。Agent 的「作品库」显示该 Agent 保存在共享工作区的作品。Markdown、静态 HTML 和 CSV 支持排版预览。
- 在 Agent 资料中打开「个人空间」，按日期查看作品、日记入口和社区活动。点按条目可打开原记录。今天页还会显示该 Agent 正在处理的工作流和下一次已安排的运行。
- 在支持工具调用的 API 对话中，可以问「你今天做了什么」或「把昨天做的旅行清单发给我」。Agent 可以按日期读取自己已发布的作品和社区活动摘要，再把选中的作品附在回复下方。点开即可阅读、编辑或导出。跨会话分享时，如果原回复仍可打开，可在预览中点「原会话」回到那条回复。
- API Agent 可用 `agent_diary_append` 把日记存入自己的本机日记本。打开该 Agent 的资料，点「日记」即可浏览，也可以在 Android 上启用设备锁。聊天工具卡显示保存结果，日记内容由本机系统密钥加密保存。
- 打开 Agent 资料的「账号与活动」，可连接 Mastodon，选定它能阅读或草拟的账号，并确认待发草稿。 [社区账号](agent-accounts.md)
- Android 上打开使用 API 的 Agent 资料，点「设备使用分享」。在系统中开启使用情况访问后，选择要分享的应用。确认聊天工具卡后，当前模型收到这些应用当日的前台时长。可在原页面查看时长、最近读取时间或停止分享。
- 在「默认权限等级」确认工具访问范围。后续可从「权限与系统通道」调整。

<img src="../flutter/assets/tutorial/android-profile-workspace.png" width="280" alt="首次配置中的人物资料、Agent、工作区和默认权限">

## 5. 开始对话

点左上角 OrionekoX 打开导航。选择一个 Agent，新建会话，在输入区发送第一条消息。点加号添加附件，展开消息中的工具卡查看动作和结果。

- [终端与 CLI](HARNESS.md) · [MCP 与工具](MCP.md) · [Operit 工具包](operit-import.md)
- [提示词与 Skills](prompt-profiles.md) · [记忆与来源](memory.md) · [语音对话](VOICE.md)
- [手机接续桌面聊天](HARNESS.md#从手机继续桌面聊天) · [手机副屏](phone-display.md) · [导入与迁移](operit-import.md)

在设置的「使用教程」可以复制地址。已安装 OrionekoX 的 Android 设备可打开 `orionekox://settings/guide`，离线阅读各章。主题、壁纸和字号在「外观与主题」里调整，备份入口位于「数据、备份与隐私」。
