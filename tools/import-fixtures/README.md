# 导入器测试 fixture

这两个 zip 是**按导入器实际读取的格式造的**，用于验证 Kelivo / RikkaHub 导入链路。

## 为什么需要

真机上没有装 Kelivo / RikkaHub，也没有它们的备份数据。为了验证导入器，
按源码里的 SQL 和 JSON 字段造了最小可用的 fixture。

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

第一版按「扁平列」造（`message_node(role, content)`），导入报
「读取 RikkaHub 聊天数据库失败」。真实 schema 是 `messages` JSON 数组 +
`select_index`——RikkaHub 支持一条消息多个变体，所以用 JSON 存。

## 怎么用

```bash
adb push tools/import-fixtures/kelivo-backup.zip /sdcard/Download/
adb push tools/import-fixtures/rikka-backup.zip /sdcard/Download/
# App → 设置 → 账户 → 数据与备份 → 导入 → Kelivo 备份 / RikkaHub 备份
```

## 验证记录

2026-11-12 模拟器实测：

```
Kelivo：Agent 2 / 对话 2 / 消息 10  ✓
RikkaHub：Agent 2 / 对话 2 / 消息节点 6，已导入历史消息 6 条  ✓
```
