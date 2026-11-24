# 导入测试样本

该目录的 ZIP 使用合成数据，供 Kelivo 和 RikkaHub 导入器测试。

## kelivo-backup.zip

Kelivo 备份格式（`OxKelivoImporter` 读取）：

| 文件 | 内容 |
|---|---|
| `assistants.json` | 2 个角色（回声 / 小宇），带 systemPrompt / chatModelId / maxTokens |
| `sessions/s1.json` | 回声的对话，5 条消息（含 1 条 system） |
| `sessions/s2.json` | 小宇的对话，7 条消息（含 1 条 system） |
| `manifest.json` | 会话索引 |
| `settings.json` | 全局设置 |

**期望导入结果**：Agent 2 / 对话 2 / 消息 10

## rikka-backup.zip

RikkaHub 备份格式（`OxRikkaImporter` 读取）：

| 文件 | 内容 |
|---|---|
| `settings.json` | `assistants` 数组（凛 / 阿岚）+ `mcpServers` |
| `rikka_hub.db` | SQLite，两张表 |

**`rikka_hub.db` 的真实 schema**（从 `OxRikkaImporter` 的 SQL 反推）：

```sql
CREATE TABLE conversationentity (
  id TEXT PRIMARY KEY,
  assistant_id TEXT,
  create_at INTEGER
);
CREATE TABLE message_node (
  id TEXT PRIMARY KEY,
  conversation_id TEXT,
  node_index INTEGER,
  messages TEXT,       -- JSON 数组：[{"role":"user","parts":[{"type":"text","text":"..."}]}]
  select_index INTEGER
);
```

**关键点**：`message_node.messages` 是 **JSON 字符串**，不是扁平列。
`select_index` 指向 `messages` 数组里当前选中的那个变体。

**期望导入结果**：Agent 2 / 对话 2 / 消息节点 6

## 造 fixture 时踩的两个坑

**坑 1：文件名**

Rikka 的数据库文件必须叫 `rikka_hub.db`，不是 `database`。
`OxRikkaImporter:358` 只认 `rikka_hub.db`。

**坑 2：表结构**

## 运行测试

在仓库根目录执行：

```sh
./gradlew :TMessagesProj:testDebugUnitTest --tests org.telegram.ox.OxImportFixtureTest
```
