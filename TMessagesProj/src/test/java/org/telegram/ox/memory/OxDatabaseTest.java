package org.telegram.ox.memory;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * P1-1：建表与迁移。
 *
 * <p>验收：{@code .schema} 能看到 13 张表。
 *
 * <p>纯 JVM 单测跑不了真 SQLite（需要 Android），这里做**源码级校验**：
 * <ul>
 *   <li>13 张表名都在 {@code TABLES} 数组里</li>
 *   <li>每张表都有 {@code CREATE TABLE IF NOT EXISTS}</li>
 *   <li>每张表都有索引</li>
 *   <li>WAL 模式已开</li>
 *   <li>迁移只建新表，不删旧表</li>
 * </ul>
 */
public class OxDatabaseTest {

    private String src() {
        return read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxDatabase.java");
    }

    // ── 1. 13 张表 ──

    @Test
    public void hasThirteenTables() {
        assertEquals("应有 13 张表", 13, OxDatabase.TABLES.length);
    }

    @Test
    public void tableNamesMatchSpec() {
        // 清单点名的 7 个表名必须精确匹配。
        String[] required = {
                "ox_turns", "ox_memory_notes", "ox_promoted",
                "ox_output_rules", "ox_output_events", "ox_plugins",
                "ox_voice_sessions",
        };
        java.util.Set<String> have = new java.util.HashSet<>();
        for (String t : OxDatabase.TABLES) have.add(t);
        for (String r : required) {
            assertTrue("应有表 " + r, have.contains(r));
        }
    }

    @Test
    public void everyTableHasCreateStatement() {
        String s = src();
        for (String t : OxDatabase.TABLES) {
            assertTrue("应有 CREATE TABLE IF NOT EXISTS " + t,
                    s.contains("CREATE TABLE IF NOT EXISTS " + t));
        }
    }

    @Test
    public void everyTableHasAgentIdExceptDeviceProfile() {
        // 多 agent 隔离：除设备档位外每张表都带 agent_id。
        String s = src();
        for (String t : OxDatabase.TABLES) {
            if ("ox_device_profile".equals(t)) continue;
            int at = s.indexOf("CREATE TABLE IF NOT EXISTS " + t);
            assertTrue("应有表 " + t, at > 0);
            String body = s.substring(at, Math.min(at + 800, s.length()));
            assertTrue(t + " 应带 agent_id", body.contains("agent_id TEXT NOT NULL"));
        }
    }

    @Test
    public void deviceProfileIsGlobal() {
        // 设备档位不带 agent_id——它是全局的。
        String s = src();
        int at = s.indexOf("CREATE TABLE IF NOT EXISTS ox_device_profile");
        String body = s.substring(at, Math.min(at + 500, s.length()));
        assertFalse("设备档位不该带 agent_id", body.contains("agent_id"));
    }

    // ── 2. 索引 ──

    @Test
    public void everyTableHasIndex() {
        String s = src();
        // 13 张表，每张至少 1 个索引（含 UNIQUE）。
        int idx = 0, i = 0;
        while ((i = s.indexOf("CREATE INDEX IF NOT EXISTS", i)) >= 0) { idx++; i++; }
        i = 0;
        while ((i = s.indexOf("CREATE UNIQUE INDEX IF NOT EXISTS", i)) >= 0) { idx++; i++; }
        assertTrue("索引数应 ≥13，实际 " + idx, idx >= 13);
    }

    @Test
    public void keyIndexesExist() {
        // 清单要求：session_id / turn_id / created_at / kind 都要有索引。
        String s = src();
        assertTrue("应有 session_id 索引", s.contains("ox_turns(agent_id, session_id)"));
        assertTrue("应有 turn_id 索引", s.contains("ox_output_events(agent_id, turn_id)"));
        assertTrue("应有 created_at 索引", s.contains("created_at)"));
        assertTrue("应有 kind 索引", s.contains("kind, enabled)"));
    }

    @Test
    public void uniqueIndexesProtectIdentity() {
        // 每张有稳定 id 的表都该有 UNIQUE 索引。
        String s = src();
        assertTrue("notes 应有 public_id UNIQUE",
                s.contains("uq_notes_public"));
        assertTrue("vectors 应有 owner UNIQUE",
                s.contains("uq_vectors_owner"));
        assertTrue("rules 应有 rule_id UNIQUE",
                s.contains("uq_rules_id"));
        assertTrue("plugins 应有 plugin_id UNIQUE",
                s.contains("uq_plugins_id"));
        assertTrue("profiles 应有 profile_id UNIQUE",
                s.contains("uq_profiles_id"));
        assertTrue("voice 应有 session_id UNIQUE",
                s.contains("uq_voice_session"));
    }

    // ── 3. WAL 模式 ──

    @Test
    public void walModeEnabled() {
        String s = src();
        assertTrue("应开 WAL", s.contains("enableWriteAheadLogging()"));
        assertTrue("应在 onConfigure 里开", s.contains("public void onConfigure"));
    }

    @Test
    public void walFailureIsGraceful() {
        // 某些 ROM 不支持 WAL，不该崩。
        String s = src();
        int at = s.indexOf("enableWriteAheadLogging()");
        String body = s.substring(Math.max(0, at - 200), Math.min(at + 200, s.length()));
        assertTrue("WAL 失败应被 catch", body.contains("catch (Throwable ignored)"));
    }

    // ── 4. 迁移 ──

    @Test
    public void dbVersionIsEight() {
        // P6-3：v7 → v8，语音表加分段延迟字段。
        assertEquals("P6-3 后应是 v8", 8, OxDatabase.DB_VERSION);
    }

    @Test
    public void v8AddsVoiceLatencyColumns() {
        // P6-3：分段延迟字段。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxDatabase.java");
        assertTrue("应有 stt_ms", src.contains("stt_ms INTEGER NOT NULL DEFAULT 0"));
        assertTrue("应有 llm_first_token_ms",
                src.contains("llm_first_token_ms INTEGER NOT NULL DEFAULT 0"));
        assertTrue("应有 tts_first_chunk_ms",
                src.contains("tts_first_chunk_ms INTEGER NOT NULL DEFAULT 0"));
        assertTrue("应有 playback_ms", src.contains("playback_ms INTEGER NOT NULL DEFAULT 0"));
        assertTrue("应有 e2e_ms", src.contains("e2e_ms INTEGER NOT NULL DEFAULT 0"));
        assertTrue("应有 path", src.contains("path TEXT NOT NULL DEFAULT 'A'"));
        assertTrue("应有 interrupt_count",
                src.contains("interrupt_count INTEGER NOT NULL DEFAULT 0"));
        assertTrue("应有 addV8Columns", src.contains("addV8Columns"));
    }

    @Test
    public void v7AddsWikiTable() {
        // P5-2 步骤 5：wiki 数据结构。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxDatabase.java");
        assertTrue("应有 ox_wiki 表", src.contains("CREATE TABLE IF NOT EXISTS ox_wiki"));
        assertTrue("应有 page_id 列", src.contains("page_id TEXT NOT NULL"));
        assertTrue("应有 links 列", src.contains("links TEXT"));
        assertTrue("应有 source_note_ids 列", src.contains("source_note_ids TEXT"));
        assertTrue("应有 createWikiTable", src.contains("createWikiTable"));
    }

    @Test
    public void v6AddsRuleColumns() {
        // P4-2：规则表应有 weight / hit_count / vec / builtin。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxDatabase.java");
        assertTrue("应有 weight 列", src.contains("weight REAL NOT NULL DEFAULT 1.0"));
        assertTrue("应有 hit_count 列", src.contains("hit_count INTEGER NOT NULL DEFAULT 0"));
        assertTrue("应有 false_positive_count 列",
                src.contains("false_positive_count INTEGER NOT NULL DEFAULT 0"));
        assertTrue("应有 vec 列", src.contains("vec BLOB"));
        assertTrue("应有 builtin 列", src.contains("builtin INTEGER NOT NULL DEFAULT 0"));
    }

    @Test
    public void v6AddsEventColumns() {
        // P4-1：事件表应有 tier / score / elapsed_ms / degraded / feedback。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxDatabase.java");
        assertTrue("应有 tier 列", src.contains("tier TEXT NOT NULL DEFAULT 'fast'"));
        assertTrue("应有 score 列", src.contains("score REAL NOT NULL DEFAULT 0"));
        assertTrue("应有 elapsed_ms 列", src.contains("elapsed_ms INTEGER NOT NULL DEFAULT 0"));
        assertTrue("应有 degraded 列", src.contains("degraded INTEGER NOT NULL DEFAULT 0"));
        assertTrue("应有 feedback 列", src.contains("feedback INTEGER NOT NULL DEFAULT 0"));
    }

    @Test
    public void createAllTablesForAlsoAddsV6Columns() {
        // 真机抓到的 bug：OxMemoryStore.Helper.onCreate 直接调 createAllTablesFor，
        // 绕过了 onUpgrade，导致新列没加上、DB 版本没升。
        // 这条测试锁住它——createAllTablesFor 必须也补 v6 列。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxDatabase.java");
        int at = src.indexOf("public static void createAllTablesFor(");
        assertTrue("应有 createAllTablesFor", at > 0);
        String body = src.substring(at, Math.min(at + 600, src.length()));
        assertTrue("createAllTablesFor 应调 addV6Columns",
                body.contains("addV6Columns(d)"));
    }

    @Test
    public void memoryStoreHelperUpgradesToV6() {
        // OxMemoryStore.Helper.onUpgrade 必须接 v5 → v6。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxMemoryStore.java");
        assertTrue("应调 migrateToV6", src.contains("migrateToV6(d)"));
        assertTrue("应有 v6 分支", src.contains("oldVersion < 6"));
    }

    @Test
    public void v6MigrationIsIdempotent() {
        // ALTER TABLE 逐条 try-catch，字段已存在就跳过。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxDatabase.java");
        assertTrue("应有 addV6Columns", src.contains("addV6Columns"));
        assertTrue("应逐条 try", src.contains("ALTER TABLE ox_output_rules ADD COLUMN"));
        assertTrue("应逐条 try", src.contains("ALTER TABLE ox_output_events ADD COLUMN"));
    }

    @Test
    public void migrationOnlyAddsTables() {
        // 迁移只建新表，不删旧表。
        String s = src();
        int at = s.indexOf("public void onUpgrade");
        assertTrue("应有 onUpgrade", at > 0);
        String body = s.substring(at, Math.min(at + 800, s.length()));
        assertFalse("迁移不该 DROP TABLE", body.contains("DROP TABLE"));
        assertFalse("迁移不该 DELETE", body.contains("DELETE FROM"));
        assertTrue("迁移应建表", body.contains("createAllTables(d)"));
    }

    @Test
    public void oldTablesArePreserved() {
        // 旧表 memories / memory_state / mem_embeddings 保留。
        String s = src();
        assertTrue("应读旧 mem_embeddings 做迁移",
                s.contains("FROM mem_embeddings"));
        assertFalse("不该删旧 memories 表",
                s.contains("DROP TABLE memories"));
        assertFalse("不该删旧 mem_embeddings 表",
                s.contains("DROP TABLE mem_embeddings"));
    }

    @Test
    public void embeddingsMigrateToVectors() {
        // 旧的 mem_embeddings 迁到 ox_vectors，owner_table 标 l2。
        String s = src();
        assertTrue("应迁到 ox_vectors", s.contains("INSERT OR IGNORE INTO ox_vectors"));
        assertTrue("owner_table 应是 l2", s.contains("'l2'"));
    }

    @Test
    public void migrationIsIdempotent() {
        // 全部 IF NOT EXISTS，重复调用安全。
        String s = src();
        int createCount = 0, ifNotExists = 0, i = 0;
        while ((i = s.indexOf("CREATE TABLE ", i)) >= 0) { createCount++; i++; }
        i = 0;
        while ((i = s.indexOf("CREATE TABLE IF NOT EXISTS", i)) >= 0) { ifNotExists++; i++; }
        assertEquals("所有 CREATE TABLE 都该带 IF NOT EXISTS",
                createCount, ifNotExists);
    }

    // ── 5. 表存在性检查 ──

    @Test
    public void hasTableCheckHelper() {
        String s = src();
        assertTrue("应有 tableExists", s.contains("static boolean tableExists"));
        assertTrue("应有 hasAllTables", s.contains("static boolean hasAllTables"));
        assertTrue("应查 sqlite_master", s.contains("sqlite_master"));
    }

    // ── 6. JSON 字段用 TEXT ──

    @Test
    public void jsonFieldsAreText() {
        // 设计原则：JSON 用 TEXT 存，不依赖 JSON1 扩展。
        String s = src();
        assertTrue("people 应是 TEXT", s.contains("people TEXT"));
        assertTrue("topics 应是 TEXT", s.contains("topics TEXT"));
        assertTrue("config 应是 TEXT", s.contains("config TEXT"));
        assertTrue("dims 应是 TEXT", s.contains("dims TEXT"));
        assertTrue("capabilities 应是 TEXT", s.contains("capabilities TEXT"));
        assertTrue("pipeline_state 应是 TEXT", s.contains("pipeline_state TEXT"));
    }

    // ── 7. 时间字段用 INTEGER ──

    @Test
    public void timestampsAreInteger() {
        // 设计原则：时间统一 INTEGER（Unix 毫秒）。
        String s = src();
        assertTrue("created_at 应是 INTEGER", s.contains("created_at INTEGER NOT NULL"));
        assertTrue("started_at 应是 INTEGER", s.contains("started_at INTEGER NOT NULL"));
        assertTrue("sampled_at 应是 INTEGER", s.contains("sampled_at INTEGER NOT NULL"));
        assertTrue("promoted_at 应是 INTEGER", s.contains("promoted_at INTEGER NOT NULL"));
        assertTrue("built_at 应是 INTEGER", s.contains("built_at INTEGER NOT NULL"));
    }

    private String read(String rel) {
        for (String base : new String[]{"", "../", "../../"}) {
            try {
                return new String(java.nio.file.Files.readAllBytes(
                        java.nio.file.Paths.get(base + rel)),
                        java.nio.charset.StandardCharsets.UTF_8);
            } catch (Throwable ignored) {
                // 试下一个 base
            }
        }
        return "";
    }
}
