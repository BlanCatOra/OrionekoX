package org.telegram.ox.memory;

import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;

import androidx.annotation.NonNull;

import org.telegram.ox.OxMemoryStore;

import java.util.ArrayList;
import java.util.List;

/**
 * P1-2：{@link OxMemoryStoreApi} 的 SQLite 实现。
 *
 * <p>四个核心方法直接读写 {@code ox_turns} 表；兼容方法委托给
 * {@link OxMemoryStore} 的现有实现（那些还没迁过来）。
 *
 * <p><b>为什么用单例</b>：{@code OxMemoryStore} 内部是静态状态，
 * 每次 new 一个实现没有意义。单例让调用方拿到同一个实例。
 */
public final class OxMemoryStoreImpl implements OxMemoryStoreApi {

    private static volatile OxMemoryStoreImpl INSTANCE;

    private OxMemoryStoreImpl() {}

    /** 拿单例。 */
    @NonNull
    public static OxMemoryStoreImpl get() {
        if (INSTANCE == null) {
            synchronized (OxMemoryStoreImpl.class) {
                if (INSTANCE == null) INSTANCE = new OxMemoryStoreImpl();
            }
        }
        return INSTANCE;
    }

    // ---------- 四个核心方法 ----------

    @Override
    public long append(@NonNull String agentId,
                       @NonNull String sessionId,
                       @NonNull String turnId,
                       @NonNull String role,
                       @NonNull String content,
                       int tokens) {
        // P1-3 会加「只追加」约束，这里先只做 INSERT。
        SQLiteDatabase d = OxMemoryStore.database();
        if (d == null) return -1L;
        try {
            android.content.ContentValues v = new android.content.ContentValues();
            v.put("agent_id", agentId);
            v.put("session_id", sessionId);
            v.put("turn_id", turnId);
            v.put("role", role);
            v.put("content", content);
            v.put("tokens", tokens);
            v.put("created_at", System.currentTimeMillis());
            v.put("sealed", 0);
            // P1-3：L0 的 INSERT 永远合法，这里只是让调用点语义对称。
            OxL0Guard.checkInsert("ox_turns");
            return d.insert("ox_turns", null, v);
        } catch (Throwable t) {
            return -1L;
        }
    }

    @NonNull
    @Override
    public List<Turn> readBySession(@NonNull String agentId,
                                    @NonNull String sessionId,
                                    int limit) {
        return query("agent_id=? AND session_id=?",
                new String[]{agentId, sessionId},
                limit > 0 ? limit : 100);
    }

    @NonNull
    @Override
    public List<Turn> readByTurn(@NonNull String agentId, @NonNull String turnId) {
        return query("agent_id=? AND turn_id=?",
                new String[]{agentId, turnId}, 0);
    }

    @NonNull
    @Override
    public String search(@NonNull String agentId,
                         @NonNull String query,
                         int limit,
                         @NonNull String mode) {
        // 检索走现有实现——它已经有全文 + 向量的完整逻辑。
        return OxMemoryStore.recall(agentId, query, limit, mode);
    }

    // ---------- 兼容方法 ----------

    @NonNull
    @Override
    public String recall(@NonNull String agentId, @NonNull String query, int limit, @NonNull String mode) {
        return OxMemoryStore.recall(agentId, query, limit, mode);
    }

    @NonNull
    @Override
    public String rememberFact(@NonNull String agentId, @NonNull String text) {
        return OxMemoryStore.rememberFact(agentId, text);
    }

    @NonNull
    @Override
    public String stats(@NonNull String agentId) {
        return OxMemoryStore.stats(agentId);
    }

    @NonNull
    @Override
    public String recent(@NonNull String agentId, int maxResults) {
        return OxMemoryStore.recent(agentId, maxResults);
    }

    @Override
    public void clear(@NonNull String agentId) {
        // P1-3：清空是用户主动删除，走授权窗口。
        OxL0Guard.allowUserDelete(() -> OxMemoryStore.clear(agentId));
    }

    @Override
    public int count() {
        return OxMemoryStore.count();
    }

    // ---------- 内部工具（委托给现有实现）----------

    @NonNull
    @Override
    public List<String> tokenize(@NonNull String text) {
        return OxMemoryStore.tokenize(text);
    }

    @NonNull
    @Override
    public String verify(@NonNull String agentId, @NonNull String query) {
        return OxMemoryStore.verify(agentId, query);
    }

    @NonNull
    @Override
    public String digest(@NonNull String agentId, int maxChars) {
        return OxMemoryStore.digest(agentId, maxChars);
    }

    @NonNull
    @Override
    public Object compressHistory(@NonNull String agentId, @NonNull List<org.telegram.ox.OxChatEntry> history, int keep) {
        return OxMemoryStore.compressHistory(agentId, history, keep);
    }

    @NonNull
    @Override
    public String latestSummary(@NonNull String agentId) {
        return OxMemoryStore.latestSummary(agentId);
    }

    @NonNull
    @Override
    public String metricsJson() {
        return OxMemoryStore.metricsJson();
    }

    @Override
    public int ingestModelMemory(@NonNull String agentId, @NonNull org.json.JSONObject result) {
        return OxMemoryStore.ingestModelMemory(agentId, result);
    }

    @Override
    public int ingestHarnessMirror(@NonNull String agentId, @NonNull String userText, @NonNull String assistantText, @NonNull List<String> tools, long ts) {
        return OxMemoryStore.ingestHarnessMirror(agentId, userText, assistantText, tools, ts);
    }

    @Override
    public void ensureOntology(@NonNull String agentId) {
        OxMemoryStore.ensureOntology(agentId);
    }

    @NonNull
    @Override
    public String coreSection(@NonNull String agentId, @NonNull String section) {
        return OxMemoryStore.coreSection(agentId, section);
    }

    @Override
    public void rebuildFromMarkdown(@NonNull String agentId) {
        OxMemoryStore.rebuildFromMarkdown(agentId);
    }

    @NonNull
    @Override
    public String exportJson() {
        return OxMemoryStore.exportJson();
    }

    @Override
    public int importJson(@NonNull String json) {
        return OxMemoryStore.importJson(json);
    }

    @Override
    public void warmUp() {
        OxMemoryStore.warmUp();
    }

    @Override
    public android.database.sqlite.SQLiteDatabase database() {
        return OxMemoryStore.database();
    }

    @Override
    public void upsertFromOntology(@NonNull String agentId, @NonNull List<org.telegram.ox.OxMemoryOntology.Entry> entries) {
        OxMemoryStore.upsertFromOntology(agentId, entries);
    }

    @NonNull
    @Override
    public List<org.telegram.ox.OxMemoryOntology.LegacyRow> exportLegacyRows(@NonNull String agentId) {
        return OxMemoryStore.exportLegacyRows(agentId);
    }

    // ---------- 内部 ----------

    /**
     * 查 {@code ox_turns}。
     *
     * @param limit ≤0 表示不限制
     */
    @NonNull
    private List<Turn> query(@NonNull String where,
                             @NonNull String[] args,
                             int limit) {
        List<Turn> out = new ArrayList<>();
        SQLiteDatabase d = OxMemoryStore.database();
        if (d == null) return out;
        Cursor c = null;
        try {
            c = d.query("ox_turns", null, where, args, null, null,
                    "created_at ASC", limit > 0 ? String.valueOf(limit) : null);
            while (c != null && c.moveToNext()) {
                Turn t = new Turn();
                t.id = c.getLong(c.getColumnIndexOrThrow("id"));
                t.agentId = str(c, "agent_id");
                t.sessionId = str(c, "session_id");
                t.turnId = str(c, "turn_id");
                t.role = str(c, "role");
                t.content = str(c, "content");
                t.tokens = (int) num(c, "tokens");
                t.createdAt = num(c, "created_at");
                t.sealed = num(c, "sealed") != 0;
                out.add(t);
            }
        } catch (Throwable ignored) {
            // 表不存在或列不符，返回空
        } finally {
            if (c != null) c.close();
        }
        return out;
    }

    @NonNull
    private static String str(@NonNull Cursor c, @NonNull String col) {
        int i = c.getColumnIndex(col);
        return i < 0 ? "" : (c.getString(i) == null ? "" : c.getString(i));
    }

    private static long num(@NonNull Cursor c, @NonNull String col) {
        int i = c.getColumnIndex(col);
        return i < 0 ? 0L : c.getLong(i);
    }
}
