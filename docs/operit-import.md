# 从 Operit / Operit2 导入数据

OrionekoX 仅读取应用主动导出至公共存储目录的备份文件，不访问其他应用的私有数据目录。

## Operit (v1)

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

## Operit2

Operit2 快照包含角色卡、聊天记录、MCP 配置、模型配置与 `USER.md` 记忆。可通过界面导出或使用命令行：

```sh
operit2 cli export snapshot /path/to/snapshot.zip
```

将快照文件放入：

```text
Download/Operit2/backup/*.zip
```

## 在 OrionekoX 中执行导入

进入「数据与安全 → 数据迁移与导入」，选择从 Operit / Operit2 导入：

- 首次读取公共目录需要授予系统文件访问权限。
- 导入流程会扫描上述目录，解析角色卡、历史对话、MCP 服务与本地记忆。
- 若 Operit2 快照包含可用的服务地址与密钥配置，会为对应 Agent 建立 OpenAI 兼容 Provider 并同步上下文长度配置。
- 重复执行导入会自动对已有会话与同 URL 的 MCP 服务去重。
