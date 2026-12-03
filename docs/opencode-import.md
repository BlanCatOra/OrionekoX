# 导入 OpenCode 会话

在电脑上的 OpenCode 项目目录运行以下命令。第一条命令列出会话，把第二条命令中的 `SESSION_ID` 换成所选会话的 ID。[OpenCode CLI 文档](https://opencode.ai/docs/cli/commands/#session)

```sh
opencode session list
opencode session export SESSION_ID > session.json
```

将 JSON 文件传到使用 OrionekoX 的设备。在「会话历史」点击「导入对话」，选择文件，核对消息数、归属 Agent 和标题，然后点击「导入并打开」。同一 Agent 再次导入相同版本时，可以直接打开已有会话。来源内容更新后，预览显示两版消息数，可选择打开已有会话或另存为新会话。原会话保留本地修改与草稿。选择另一个 Agent 也可以单独保存一份。

支持 OpenCode 2.4.1 的单会话 JSON。文件上限为 16 MiB，消息和状态事件合计最多 10000 条。导入按原顺序保留用户正文、助手的文字回复、助手署名和消息创建时间。OpenCode 已嵌入用户正文的文件文字也会保留，可在传输前检查导出的 JSON。独立附件、思考过程、工具调用和输出、模型配置以及撤回部分均会略过。使用 `--sanitize` 导出后正文会变成占位符，请使用上面的普通导出命令获取可读文字。

导入只写入本地会话历史。继续发送消息时使用所选 Agent 的当前配置。
