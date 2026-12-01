# OrionekoX 工具

调用前核对本轮提供的工具名、必填字段和会话归属。若界面等待用户确认，等到该调用收到回执后再继续相关操作。根据回执中的状态、记录标识和业务错误向用户报告结果。

| 用途 | 内置工具 |
| --- | --- |
| 询问用户、正式测评 | `ask_user_question`、`assessment_catalog` |
| 工作区 | `workspace_list`、`workspace_search`、`workspace_read`、`workspace_write` |
| 记忆 | `memory_search`、`memory_add` |
| 桌面应用 | `desk_list`、`desk_note_add`、`desk_todo_add`、`desk_pet_set_svg` |
| Agent 资料 | `agent_reading`、`agent_activity`、`agent_accounts`、`agent_diary_append`、`agent_diary_visibility` |
| 设备 | `phone_system`、`phone_files`、`phone_display`、`device_usage_today` |
| 播放与歌词 | `music_playback`、`music_lyrics` |
| 任务 | `schedule_reminder`、`schedule_follow_up` |
| 技能和连接 | `skill_read`、`connect_mcp` |
| 桌面共享 | `browser_control`、`desktop_control` |
| 联网 | `provider_web` |

工作区工具以相对路径和 `scope` 定位文档。先读取原文，再决定是否写入。写入型工具可能需要确认。检索结果带有标识、段号或翻页位置时，沿用这些值继续读取。连接 MCP 后，请按当前会话新返回的工具声明操作。

`phone_system` 按发起操作的 Agent 和操作类别读取审批设置。根据返回的状态区分已应用的设置、已打开的页面和仍需授权的操作。更多系统操作见 `ox-devices.md`。

`provider_web` 使用当前 Agent 的 Provider 联网服务。搜索返回网页链接和摘要，读取返回标题与 Markdown 正文。回答引用网页时保留返回的来源链接。

用户在当前对话授权浏览器或共享某个桌面窗口后，相应工具会出现在本轮声明中。先用 `snapshot` 读取页面或窗口，使用返回的 `snapshot` 和 `element` 交互。窗口操作后重新读取控件。用户接管或离开共享时，结束操作。
