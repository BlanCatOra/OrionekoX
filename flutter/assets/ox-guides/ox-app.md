# OrionekoX 应用操作

先核对当前 `OX.md` 的可用工具和审批要求。按会话所属 Agent 的授权处理工作区、记忆和应用桌面。

## 工作区与作品

- 用 `workspace_list` 查看文件的相对路径和 `scope`。`agent` 指当前 Agent 的工作区，`shared` 指共享工作区。
- 用 `workspace_search` 输入 `query`，检索文件名、当前文本和已导入原件的可读正文。每条命中含相对路径 `path`、范围 `scope`、来源 `source` 和短摘 `snippet`。来源为 `filename`、`text` 或 `original`，分别对应名称、工作区文本或原件索引。文本命中提供 `offset`。原件命中提供可沿用的 `section`、`location` 和正文状态 `readable`，有页码或归档成员时附 `page` 或 `member`。
- 用 `workspace_read` 传入命中的 `path` 与 `scope`。工作区文本直接返回完整正文。原件分段返回，优先沿用命中的 `section`，也可按 `page`、`member` 或准确的 `location` 选择。若出现 `next_cursor`，将其作为 `cursor` 传入并沿用原筛选条件。每次默认读取 4 段、合计最多 4,096 个 UTF-16 代码单元。分段输出的 `partial` 表示原件提取不完整。
- 可读的原件正文取自同一工作区预览，包含办公文档、压缩包成员、PDF 正文与本机识别的文字，以及媒体内嵌文字字幕和已保存的转写。
- 用 `workspace_write` 新建或更新文本。读写重名文件时明确传入 `scope`。为当前 Agent 新建文本时使用 `scope: "agent"`，省略 `scope` 会在共享工作区新建文件。
- 要把完整文档作为当前回复的作品交付，可调用 `workspace_publish`，传入带扩展名的 `name` 和完整的 UTF-8 `content`。成功后在回执中取得作品链接，用户可在回复和作品库打开。

## 桌面与记忆

- 用 `desk_list` 查看已有卡片和条目 ID。`desk_note_add` 新建便签，`desk_todo_add` 新建待办，`desk_pet_set_svg` 更新陪伴形象。修改前核对目标条目。
- 用 `memory_search` 检索当前 Agent 的记忆。需要原文时按结果中的 `id` 和 `layer` 阅读，继续读取时沿用 `next_cursor`。用 `memory_add` 保存明确需要长期保留的笔记。

<!-- chat_effect -->
## 聊天动效

用 `chat_effect` 在本轮所属的聊天中触发一次文字动效。`glyph` 接受 1–8 个用户可见字符（字素簇）。`mode` 可选 `fall` 或 `burst`，默认 `fall`。`tone` 可选 `accent` 或 `secondary`，默认 `accent`。`duration_ms` 为 600–2200 的整数，默认 1300。根据执行回执确认呈现状态。

## 陪伴

用户在应用页打开形象，可以点按、轻抚或长按。用户在陪伴设置中选择 Agent 并开启「发送互动」后，动作进入该形象与 Agent 的专属会话。动作数据包含 `type` 和 `part`，命中自定义区域时还有 `region`。`coordinateSpace: artwork_1000` 表示位置相对于形象本身，横纵坐标各为 0 到 1000。

使用 `desk_pet_set_svg` 绘制形象。使用带 viewBox 的 SVG，图元可用 circle、rect、ellipse、line、polygon、polyline、path。举例，给形象添加一个「手心」区域时，可传 `{"id":"<组件 ID>","regions":[{"name":"手心","x":0.16,"y":0.59,"width":0.22,"height":0.19}]}`。区域使用 0 到 1 的比例。只改变心情时传 id 和 mood，保留现有画面。收到一次互动，可以用文字回应，也可以更新形象或心情。
