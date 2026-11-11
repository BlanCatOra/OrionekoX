package org.telegram.ox.memory;

import android.content.Context;
import android.database.sqlite.SQLiteDatabase;
import android.database.sqlite.SQLiteOpenHelper;

import androidx.annotation.NonNull;

public final class OxDatabase extends SQLiteOpenHelper {

    /** 数据库文件名，与现有 OxMemoryStore 一致。 */
    public static final String DB_NAME = "oxmemory.db";

    /** P6-3：v7 → v8，语音会话表加分段延迟字段。 */
    public static final int DB_VERSION = 8;

    /** 13 张表的表名，顺序固定。 */
    @NonNull
    public static final String[] TABLES = {
            "ox_turns",           // 1. L0 只追加事件
            "ox_summaries",       // 2. L1 摘要
            "ox_memory_notes",    // 3. L2 长期记忆
            "ox_promoted",        // 4. L3 归档
            "ox_vectors",         // 5. 向量索引
            "ox_output_rules",    // 6. 规则库
            "ox_plugins",         // 7. 插件注册表
            "ox_profiles",        // 8. 提示词 Profile
            "ox_endpoints",       // 9. 端点能力
            "ox_output_events",   // 10. 输出判定记录
            "ox_voice_sessions",  // 11. 语音会话
            "ox_perf_samples",    // 12. 性能采样
            "ox_device_profile",  // 13. 设备档位
    };

    public OxDatabase(@NonNull Context context) {
        super(context, DB_NAME, null, DB_VERSION);
    }

    @Override
    public void onConfigure(@NonNull SQLiteDatabase d) {
        super.onConfigure(d);
        // P1-1：WAL 模式，读写不互相阻塞。
        try {
            d.enableWriteAheadLogging();
        } catch (Throwable ignored) {
            // 某些 ROM 不支持，退回默认模式
        }
        // 外键约束（虽然本轮不用，但开着更安全）
        try {
            d.setForeignKeyConstraintsEnabled(true);
        } catch (Throwable ignored) {
            // 忽略
        }
    }

    @Override
    public void onCreate(@NonNull SQLiteDatabase d) {
        createAllTables(d);
    }

    @Override
    public void onUpgrade(@NonNull SQLiteDatabase d, int oldVersion, int newVersion) {
        // P1-1：v4 → v5，只建新表，不动旧表。
        if (oldVersion < 5) {
            createAllTables(d);
            migrateEmbeddings(d);
        }
        // P4-2：v5 → v6，给已有表补字段（ALTER TABLE，SQLite 不支持 IF NOT EXISTS）。
        if (oldVersion >= 5 && oldVersion < 6) {
            addV6Columns(d);
        }
        // P5-2：v6 → v7，加 ox_wiki 表。
        if (oldVersion >= 6 && oldVersion < 7) {
            createWikiTable(d);
        }
        // P6-3：v7 → v8，语音表加分段延迟字段。
        if (oldVersion >= 7 && oldVersion < 8) {
            addV8Columns(d);
        }
    }

    /**
     * 建全部 13 张表 + 索引。
     *
     * <p>全部用 {@code IF NOT EXISTS}——重复调用安全（迁移和新建都走这里）。
     */
    private static void createAllTables(@NonNull SQLiteDatabase d) {
        // 1. L0 只追加事件
        d.execSQL("CREATE TABLE IF NOT EXISTS ox_turns ("
                + "id INTEGER PRIMARY KEY AUTOINCREMENT,"
                + "agent_id TEXT NOT NULL,"
                + "session_id TEXT NOT NULL,"
                + "turn_id TEXT NOT NULL,"
                + "role TEXT NOT NULL,"
                + "content TEXT NOT NULL,"
                + "tokens INTEGER NOT NULL DEFAULT 0,"
                + "created_at INTEGER NOT NULL,"
                + "sealed INTEGER NOT NULL DEFAULT 0)");
        d.execSQL("CREATE INDEX IF NOT EXISTS idx_turns_agent_time "
                + "ON ox_turns(agent_id, created_at)");
        d.execSQL("CREATE INDEX IF NOT EXISTS idx_turns_session "
                + "ON ox_turns(agent_id, session_id)");
        d.execSQL("CREATE INDEX IF NOT EXISTS idx_turns_sealed "
                + "ON ox_turns(agent_id, sealed)");

        // 2. L1 摘要
        d.execSQL("CREATE TABLE IF NOT EXISTS ox_summaries ("
                + "id INTEGER PRIMARY KEY AUTOINCREMENT,"
                + "agent_id TEXT NOT NULL,"
                + "from_turn_id INTEGER NOT NULL,"
                + "to_turn_id INTEGER NOT NULL,"
                + "summary TEXT NOT NULL,"
                + "importance REAL NOT NULL DEFAULT 0.5,"
                + "created_at INTEGER NOT NULL)");
        d.execSQL("CREATE INDEX IF NOT EXISTS idx_summaries_agent_time "
                + "ON ox_summaries(agent_id, created_at)");

        // 3. L2 长期记忆
        d.execSQL("CREATE TABLE IF NOT EXISTS ox_memory_notes ("
                + "id INTEGER PRIMARY KEY AUTOINCREMENT,"
                + "agent_id TEXT NOT NULL,"
                + "public_id TEXT NOT NULL,"
                + "text TEXT NOT NULL,"
                + "people TEXT,"
                + "topics TEXT,"
                + "provenance TEXT,"
                + "importance REAL NOT NULL DEFAULT 0.5,"
                + "stability REAL NOT NULL DEFAULT 3,"
                + "difficulty REAL NOT NULL DEFAULT 5,"
                + "valid_from INTEGER NOT NULL DEFAULT 0,"
                + "invalid_at INTEGER NOT NULL DEFAULT 0,"
                + "status TEXT NOT NULL DEFAULT 'active',"
                + "supersedes TEXT,"
                + "created_at INTEGER NOT NULL)");
        d.execSQL("CREATE UNIQUE INDEX IF NOT EXISTS uq_notes_public "
                + "ON ox_memory_notes(agent_id, public_id)");
        d.execSQL("CREATE INDEX IF NOT EXISTS idx_notes_agent_status "
                + "ON ox_memory_notes(agent_id, status)");
        d.execSQL("CREATE INDEX IF NOT EXISTS idx_notes_created "
                + "ON ox_memory_notes(agent_id, created_at)");

        // 4. L3 归档 / 晋级
        d.execSQL("CREATE TABLE IF NOT EXISTS ox_promoted ("
                + "id INTEGER PRIMARY KEY AUTOINCREMENT,"
                + "agent_id TEXT NOT NULL,"
                + "note_id INTEGER NOT NULL,"
                + "public_id TEXT NOT NULL,"
                + "text TEXT NOT NULL,"
                + "importance REAL NOT NULL DEFAULT 0.5,"
                + "tokens INTEGER NOT NULL DEFAULT 0,"
                + "promoted_at INTEGER NOT NULL)");
        d.execSQL("CREATE UNIQUE INDEX IF NOT EXISTS uq_promoted_note "
                + "ON ox_promoted(agent_id, note_id)");
        d.execSQL("CREATE INDEX IF NOT EXISTS idx_promoted_importance "
                + "ON ox_promoted(agent_id, importance)");

        // 5. 向量索引
        d.execSQL("CREATE TABLE IF NOT EXISTS ox_vectors ("
                + "id INTEGER PRIMARY KEY AUTOINCREMENT,"
                + "agent_id TEXT NOT NULL,"
                + "owner_table TEXT NOT NULL,"
                + "owner_id INTEGER NOT NULL,"
                + "vec BLOB NOT NULL,"
                + "dim INTEGER NOT NULL,"
                + "model TEXT NOT NULL,"
                + "built_at INTEGER NOT NULL)");
        d.execSQL("CREATE UNIQUE INDEX IF NOT EXISTS uq_vectors_owner "
                + "ON ox_vectors(agent_id, owner_table, owner_id)");
        d.execSQL("CREATE INDEX IF NOT EXISTS idx_vectors_model "
                + "ON ox_vectors(agent_id, model)");

        // 6. 规则库
        d.execSQL("CREATE TABLE IF NOT EXISTS ox_output_rules ("
                + "id INTEGER PRIMARY KEY AUTOINCREMENT,"
                + "agent_id TEXT NOT NULL,"
                + "rule_id TEXT NOT NULL,"
                + "kind TEXT NOT NULL,"
                + "pattern TEXT NOT NULL,"
                + "action TEXT NOT NULL,"
                + "priority INTEGER NOT NULL DEFAULT 100,"
                + "enabled INTEGER NOT NULL DEFAULT 1,"
                + "created_at INTEGER NOT NULL,"
                // P4-2：权重与命中计数（回流用）
                + "weight REAL NOT NULL DEFAULT 1.0,"
                + "hit_count INTEGER NOT NULL DEFAULT 0,"
                + "false_positive_count INTEGER NOT NULL DEFAULT 0,"
                // P4-2：规则向量（独立列，与 L1 共用迁移流程）
                + "vec BLOB,"
                + "vec_model TEXT,"
                + "vec_dim INTEGER NOT NULL DEFAULT 0,"
                + "vec_built_at INTEGER NOT NULL DEFAULT 0,"
                // P4-2：系统内置硬边界不可禁用
                + "builtin INTEGER NOT NULL DEFAULT 0)");
        d.execSQL("CREATE UNIQUE INDEX IF NOT EXISTS uq_rules_id "
                + "ON ox_output_rules(agent_id, rule_id)");
        d.execSQL("CREATE INDEX IF NOT EXISTS idx_rules_kind "
                + "ON ox_output_rules(agent_id, kind, enabled)");

        // 7. 插件注册表
        d.execSQL("CREATE TABLE IF NOT EXISTS ox_plugins ("
                + "id INTEGER PRIMARY KEY AUTOINCREMENT,"
                + "agent_id TEXT NOT NULL,"
                + "plugin_id TEXT NOT NULL,"
                + "kind TEXT NOT NULL,"
                + "config TEXT,"
                + "enabled INTEGER NOT NULL DEFAULT 1,"
                + "order_index INTEGER NOT NULL DEFAULT 0,"
                + "created_at INTEGER NOT NULL)");
        d.execSQL("CREATE UNIQUE INDEX IF NOT EXISTS uq_plugins_id "
                + "ON ox_plugins(agent_id, plugin_id)");
        d.execSQL("CREATE INDEX IF NOT EXISTS idx_plugins_kind "
                + "ON ox_plugins(agent_id, kind, enabled)");

        // 8. 提示词 Profile
        d.execSQL("CREATE TABLE IF NOT EXISTS ox_profiles ("
                + "id INTEGER PRIMARY KEY AUTOINCREMENT,"
                + "agent_id TEXT NOT NULL,"
                + "profile_id TEXT NOT NULL,"
                + "name TEXT NOT NULL,"
                + "dims TEXT NOT NULL,"
                + "body TEXT NOT NULL,"
                + "priority INTEGER NOT NULL DEFAULT 100,"
                + "enabled INTEGER NOT NULL DEFAULT 1,"
                + "created_at INTEGER NOT NULL)");
        d.execSQL("CREATE UNIQUE INDEX IF NOT EXISTS uq_profiles_id "
                + "ON ox_profiles(agent_id, profile_id)");
        d.execSQL("CREATE INDEX IF NOT EXISTS idx_profiles_prio "
                + "ON ox_profiles(agent_id, enabled, priority)");

        // 9. 端点能力
        d.execSQL("CREATE TABLE IF NOT EXISTS ox_endpoints ("
                + "id INTEGER PRIMARY KEY AUTOINCREMENT,"
                + "agent_id TEXT NOT NULL,"
                + "endpoint TEXT NOT NULL,"
                + "capabilities TEXT NOT NULL,"
                + "max_context INTEGER NOT NULL DEFAULT 0,"
                + "probed_at INTEGER NOT NULL)");
        d.execSQL("CREATE UNIQUE INDEX IF NOT EXISTS uq_endpoints "
                + "ON ox_endpoints(agent_id, endpoint)");

        // 10. 输出判定记录
        d.execSQL("CREATE TABLE IF NOT EXISTS ox_output_events ("
                + "id INTEGER PRIMARY KEY AUTOINCREMENT,"
                + "agent_id TEXT NOT NULL,"
                + "turn_id TEXT NOT NULL,"
                + "verdict TEXT NOT NULL,"
                + "rule_id TEXT,"
                + "original TEXT,"
                + "rewritten TEXT,"
                + "created_at INTEGER NOT NULL,"
                // P4-1：三档判定与耗时
                + "tier TEXT NOT NULL DEFAULT 'fast',"
                + "score REAL NOT NULL DEFAULT 0,"
                + "elapsed_ms INTEGER NOT NULL DEFAULT 0,"
                // P4-1：慢判超时降级标记
                + "degraded INTEGER NOT NULL DEFAULT 0,"
                + "feedback INTEGER NOT NULL DEFAULT 0)");
        d.execSQL("CREATE INDEX IF NOT EXISTS idx_output_agent_time "
                + "ON ox_output_events(agent_id, created_at)");
        d.execSQL("CREATE INDEX IF NOT EXISTS idx_output_turn "
                + "ON ox_output_events(agent_id, turn_id)");

        // 11. 语音会话
        d.execSQL("CREATE TABLE IF NOT EXISTS ox_voice_sessions ("
                + "id INTEGER PRIMARY KEY AUTOINCREMENT,"
                + "agent_id TEXT NOT NULL,"
                + "session_id TEXT NOT NULL,"
                + "started_at INTEGER NOT NULL,"
                + "ended_at INTEGER NOT NULL DEFAULT 0,"
                + "turn_count INTEGER NOT NULL DEFAULT 0,"
                + "pipeline_state TEXT,"
                + "error TEXT,"
                // P6-3：分段延迟（毫秒）
                + "stt_ms INTEGER NOT NULL DEFAULT 0,"
                + "llm_first_token_ms INTEGER NOT NULL DEFAULT 0,"
                + "tts_first_chunk_ms INTEGER NOT NULL DEFAULT 0,"
                + "playback_ms INTEGER NOT NULL DEFAULT 0,"
                + "e2e_ms INTEGER NOT NULL DEFAULT 0,"
                // P6-2：走的哪条路径（A 托管 / B 自托管 / C 离线）
                + "path TEXT NOT NULL DEFAULT 'A',"
                // P6-1：被打断次数
                + "interrupt_count INTEGER NOT NULL DEFAULT 0)");
        d.execSQL("CREATE UNIQUE INDEX IF NOT EXISTS uq_voice_session "
                + "ON ox_voice_sessions(agent_id, session_id)");
        d.execSQL("CREATE INDEX IF NOT EXISTS idx_voice_time "
                + "ON ox_voice_sessions(agent_id, started_at)");

        // 12. 性能采样
        d.execSQL("CREATE TABLE IF NOT EXISTS ox_perf_samples ("
                + "id INTEGER PRIMARY KEY AUTOINCREMENT,"
                + "agent_id TEXT NOT NULL,"
                + "sampled_at INTEGER NOT NULL,"
                + "rss_mb INTEGER NOT NULL,"
                + "heap_mb INTEGER NOT NULL,"
                + "cpu_pct REAL NOT NULL,"
                + "foreground INTEGER NOT NULL DEFAULT 1,"
                + "thermal TEXT)");
        d.execSQL("CREATE INDEX IF NOT EXISTS idx_perf_time "
                + "ON ox_perf_samples(agent_id, sampled_at)");

        // 13. 设备档位（不带 agent_id——全局）
        d.execSQL("CREATE TABLE IF NOT EXISTS ox_device_profile ("
                + "id INTEGER PRIMARY KEY AUTOINCREMENT,"
                + "device_key TEXT NOT NULL,"
                + "soc TEXT NOT NULL,"
                + "ram_gb INTEGER NOT NULL,"
                + "tier TEXT NOT NULL,"
                + "probed_at INTEGER NOT NULL)");
        d.execSQL("CREATE UNIQUE INDEX IF NOT EXISTS uq_device "
                + "ON ox_device_profile(device_key)");
    }

    /**
     * P6-3：v7 → v8，语音会话表加分段延迟字段。
     *
     * <p>SQLite 的 ALTER TABLE 不支持 IF NOT EXISTS，逐条 try-catch。
     */
    private static void addV8Columns(@NonNull SQLiteDatabase d) {
        String[] cols = {
                "stt_ms INTEGER NOT NULL DEFAULT 0",
                "llm_first_token_ms INTEGER NOT NULL DEFAULT 0",
                "tts_first_chunk_ms INTEGER NOT NULL DEFAULT 0",
                "playback_ms INTEGER NOT NULL DEFAULT 0",
                "e2e_ms INTEGER NOT NULL DEFAULT 0",
                "path TEXT NOT NULL DEFAULT 'A'",
                "interrupt_count INTEGER NOT NULL DEFAULT 0",
        };
        for (String col : cols) {
            try {
                d.execSQL("ALTER TABLE ox_voice_sessions ADD COLUMN " + col);
            } catch (Throwable ignored) {
                // 字段已存在
            }
        }
    }

    /**
     * P5-2：v6 → v7，加 {@code ox_wiki} 表。
     *
     * <p>V1 只留数据结构——不做渲染、不做页面树。列够用就行。
     */
    private static void createWikiTable(@NonNull SQLiteDatabase d) {
        try {
            d.execSQL("CREATE TABLE IF NOT EXISTS ox_wiki ("
                    + "id INTEGER PRIMARY KEY AUTOINCREMENT,"
                    + "agent_id TEXT NOT NULL,"
                    + "page_id TEXT NOT NULL,"
                    + "title TEXT NOT NULL,"
                    + "body TEXT NOT NULL,"
                    + "links TEXT,"
                    + "source_note_ids TEXT,"
                    + "confidence REAL NOT NULL DEFAULT 0.5,"
                    + "created_at INTEGER NOT NULL,"
                    + "updated_at INTEGER NOT NULL)");
            d.execSQL("CREATE UNIQUE INDEX IF NOT EXISTS uq_wiki_page "
                    + "ON ox_wiki(agent_id, page_id)");
            d.execSQL("CREATE INDEX IF NOT EXISTS idx_wiki_agent "
                    + "ON ox_wiki(agent_id, updated_at)");
        } catch (Throwable ignored) {
            // 表已存在
        }
    }

    /**
     * P4-2：v5 → v6，给已有表补字段。
     *
     * <p>SQLite 的 ALTER TABLE 不支持 IF NOT EXISTS，所以逐条 try-catch——
     * 字段已存在就跳过。
     */
    private static void addV6Columns(@NonNull SQLiteDatabase d) {
        String[] rulesCols = {
                "weight REAL NOT NULL DEFAULT 1.0",
                "hit_count INTEGER NOT NULL DEFAULT 0",
                "false_positive_count INTEGER NOT NULL DEFAULT 0",
                "vec BLOB",
                "vec_model TEXT",
                "vec_dim INTEGER NOT NULL DEFAULT 0",
                "vec_built_at INTEGER NOT NULL DEFAULT 0",
                "builtin INTEGER NOT NULL DEFAULT 0",
        };
        for (String col : rulesCols) {
            try {
                d.execSQL("ALTER TABLE ox_output_rules ADD COLUMN " + col);
            } catch (Throwable ignored) {
                // 字段已存在
            }
        }
        String[] eventCols = {
                "tier TEXT NOT NULL DEFAULT 'fast'",
                "score REAL NOT NULL DEFAULT 0",
                "elapsed_ms INTEGER NOT NULL DEFAULT 0",
                "degraded INTEGER NOT NULL DEFAULT 0",
                "feedback INTEGER NOT NULL DEFAULT 0",
        };
        for (String col : eventCols) {
            try {
                d.execSQL("ALTER TABLE ox_output_events ADD COLUMN " + col);
            } catch (Throwable ignored) {
                // 字段已存在
            }
        }
        // 内置硬边界规则的唯一索引（rule_id 以 builtin: 开头）
        try {
            d.execSQL("CREATE INDEX IF NOT EXISTS idx_rules_builtin "
                    + "ON ox_output_rules(builtin, enabled)");
        } catch (Throwable ignored) {
            // 忽略
        }
    }

    /**
     * P1-1：把旧的 {@code mem_embeddings} 迁到 {@code ox_vectors}。
     *
     * <p>旧表只有 {@code mem_id}，没有 owner_table——统一标成 {@code 'l2'}。
     * 旧表保留只读，不删。
     */
    private static void migrateEmbeddings(@NonNull SQLiteDatabase d) {
        try {
            d.execSQL("INSERT OR IGNORE INTO ox_vectors"
                    + "(agent_id, owner_table, owner_id, vec, dim, model, built_at) "
                    + "SELECT agent_id, 'l2', mem_id, vec, dim, model, built_at "
                    + "FROM mem_embeddings WHERE vec IS NOT NULL");
        } catch (Throwable ignored) {
            // 旧表不存在（全新安装）或结构不符，跳过
        }
    }

    /**
     * P1-1：给 {@code OxMemoryStore.Helper} 用的建表入口。
     *
     * <p>把 {@code createAllTables} 暴露成 public，这样旧 Helper 的
     * onCreate 也能建 13 张新表，不用复制一份 SQL。
     */
    public static void createAllTablesFor(@NonNull SQLiteDatabase d) {
        createAllTables(d);
        // P4-2：新装的库也补 v6 列——createAllTables 里的 CREATE TABLE
        // 已经带了这些列，但老库（v5 建的表）没有。逐条 try-catch 幂等。
        addV6Columns(d);
        createWikiTable(d);
        addV8Columns(d);
    }

    /**
     * P1-1：v4 → v5 迁移入口。
     *
     * <p>建 13 张新表 + 迁 {@code mem_embeddings} → {@code ox_vectors}。
     * 不删任何旧表。
     */
    public static void migrateToV5(@NonNull SQLiteDatabase d) {
        createAllTables(d);
        migrateEmbeddings(d);
    }

    /**
     * P4-2：v5 → v6 迁移入口。
     *
     * <p>给 {@code OxMemoryStore.Helper.onUpgrade} 用。只补字段，不删数据。
     */
    public static void migrateToV6(@NonNull SQLiteDatabase d) {
        addV6Columns(d);
    }

    /**
     * P5-2：v6 → v7 迁移入口。
     */
    public static void migrateToV7(@NonNull SQLiteDatabase d) {
        createWikiTable(d);
    }

    /**
     * P6-3：v7 → v8 迁移入口。
     */
    public static void migrateToV8(@NonNull SQLiteDatabase d) {
        addV8Columns(d);
    }

    /** 13 张表都建好了吗（测试和诊断用）。 */
    public static boolean hasAllTables(@NonNull SQLiteDatabase d) {
        for (String t : TABLES) {
            if (!tableExists(d, t)) return false;
        }
        return true;
    }

    /** 某张表存在吗。 */
    public static boolean tableExists(@NonNull SQLiteDatabase d, @NonNull String table) {
        android.database.Cursor c = null;
        try {
            c = d.rawQuery(
                    "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
                    new String[]{table});
            return c != null && c.moveToFirst();
        } catch (Throwable ignored) {
            return false;
        } finally {
            if (c != null) c.close();
        }
    }
}
