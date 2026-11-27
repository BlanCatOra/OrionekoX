# 导入与导出角色卡

在「设置 → Agent → 新建 → 从角色卡导入」选择一张 JSON 或 PNG 角色卡。预览页可以修改名称、角色描述和开场白，在「其他角色设定」中调整人设与示例对话。确认「导入为新 Agent」后，角色会出现在 Agent 列表中。重复导入同一张卡会保留已保存的本地编辑。

与导入的 Agent 新建对话时，卡片的开场白会作为第一条消息显示。它保留原作者，首次发送给模型的是你输入的问题。卡片带有候选开场白时，在第一次发送前可点「更换开场白」为这条对话单独选一句。

要分享角色，进入该 Agent 的对话，打开「更多操作 → Agent 资料 → 导出角色卡」。选择「JSON 文本」导出设定，或选「带头像的 PNG」把封面与设定放在同一个文件中。

支持传统扁平 JSON、Character Card V2 和 V3。导入带封面的 PNG 后，列表使用方形头像，导出 PNG 时保留原封面比例。候选开场白、作者、角色书及可迁移的扩展资料随卡保存。

## 在对话中使用角色书

角色卡预览和「Agent 资料」中的「角色书」可查看原卡条目、关键词和正文。打开「用于此 Agent 的聊天」后，该 Agent 在普通对话中会引用命中的设定。导入时默认关闭，发送后可以在助手回复的「消息详情 → 角色书来源」查看本轮人设编排选中的原卡条目，以及命中的词或常驻标记。

每条可用词条旁有独立开关。关闭后，仅此 Agent 暂停使用该条；重新打开后，从下一轮起按原规则匹配。关闭再开启整本角色书会保留这些选择。在「结构化人设编辑器 → 高级提示词配置 → 预览匹配与请求」填入本轮输入，可查看预计命中的条目和正文。导出 JSON 或 PNG 时，仍保留卡片作者设定的词条状态。

匹配以包含本轮输入的最近几条公开对话正文为准。卡片可指定扫描条数，缺省为 2 条。关键词按字面查找，并遵守原卡的大小写与辅助关键词要求。常驻条目无需关键词，原卡已停用的条目始终跳过。条目按卡片顺序设置放在角色设定前后，角色书另有预算时优先保留高优先级的完整条目，缺省预算约 2048 token。

正则条目、V3 装饰指令和自定义插入位置在条目列表标为「仅随卡保存」。检索只扫描对话正文。重新导出角色卡会携带原角色书及可迁移的扩展资料。通过 Harness 聊天时，命中设定发生变化会沿用宿主已有的系统提示词更新和历史重放流程。[Character Card V2](https://github.com/malfoyslastname/character-card-spec-v2/blob/main/spec_v2.md) · [Character Card V3](https://github.com/kwaroran/character-card-spec-v3/blob/main/SPEC_V3.md#lorebook-fields)

## 为已有 Agent 导入独立角色书

在「Agent 资料 → 角色书」选择 JSON。如果已有角色书，打开后点「导入独立角色书」或「管理独立角色书 → 更换独立角色书」。确认页显示文件名、书名和可用于聊天的条数。点「导入并启用」后，普通聊天与提示词预览使用新书。每个 Agent 同时使用一本。移除独立书后，卡内角色书恢复原有的整本和单条开关。

支持标准 Character Book 对象、CCv3 的 `lorebook_v3` 封装，以及 SillyTavern 的原生 World Info JSON。文件上限为 4 MiB。World Info 的普通关键词、常驻条目、辅助词 AND ANY 和角色设定前后的位置使用 Ox 的角色书匹配规则。使用正则、低于 100% 的启用概率、分组、计时或未支持位置的词条仅供查阅。SillyTavern 单独配置在应用中的全局搜索偏好不会随 JSON 导入。[CCv3 Lorebook](https://github.com/kwaroran/character-card-spec-v3/blob/main/SPEC_V3.md#lorebook-fields) · [SillyTavern World Info](https://docs.sillytavern.app/usage/core-concepts/worldinfo/)

「管理独立角色书 → 导出独立角色书」可另存导入的原文件，保留原始字段、换行和 UTF-8 BOM。导出角色卡时仍使用角色卡自带的角色书。

从 Operit 或 Operit2 迁移一组角色、标签或角色库时，可使用备份页的专用入口。[Operit 数据导入](operit-import.md)
