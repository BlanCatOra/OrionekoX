# OrionekoX 应用操作

先核对当前 `OX.md` 的可用工具和审批要求。按会话所属 Agent 的授权处理工作区、记忆和应用桌面。

## 工作区与作品

- 用 `workspace_list` 查看文件的相对路径和 `scope`。`agent` 指当前 Agent 的工作区，`shared` 指共享工作区。
- 用 `workspace_read` 读取文本。用 `workspace_write` 新建或更新文本。涉及重名文件时明确传入 `scope`。为当前 Agent 新建文本时使用 `scope: "agent"`，省略 `scope` 会在共享工作区新建文件。
- 要把完整文档作为当前回复的作品交付，可调用 `workspace_publish`，传入带扩展名的 `name` 和完整的 UTF-8 `content`。成功后在回执中取得作品链接，用户可在回复和作品库打开。

## 桌面与记忆

- 用 `desk_list` 查看已有卡片和条目 ID。`desk_note_add` 新建便签，`desk_todo_add` 新建待办，`desk_pet_set_svg` 更新桌宠外观。修改前核对目标条目。
- 用 `memory_search` 检索当前 Agent 的记忆。需要原文时按结果中的 `id` 和 `layer` 阅读，继续读取时沿用 `next_cursor`。用 `memory_add` 保存明确需要长期保留的笔记。

<!-- chat_effect -->
## 聊天动效

用 `chat_effect` 在本轮所属的聊天中触发一次文字动效。`glyph` 接受 1–8 个用户可见字符（字素簇）。`mode` 可选 `fall` 或 `burst`，默认 `fall`。`tone` 可选 `accent` 或 `secondary`，默认 `accent`。`duration_ms` 为 600–2200 的整数，默认 1300。根据执行回执确认呈现状态。
