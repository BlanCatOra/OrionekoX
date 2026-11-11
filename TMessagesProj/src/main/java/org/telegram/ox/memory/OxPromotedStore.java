package org.telegram.ox.memory;

import android.content.ContentValues;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.util.ArrayList;
import java.util.List;

/**
 * P1-4：L3 归档 / 晋级（{@code ox_promoted}）。
 *
 * <p><b>L3 是什么</b>：从 L2 里挑出「最重要的几条」，长期保留在 prompt 里。
 * 它是有预算的——不能无限增长，否则 prompt 会爆。
 *
 * <p><b>预算</b>（P1-4 明确）：
 * <ul>
 *   <li>最多 <b>20 条</b></li>
 *   <li>最多 <b>2000 token</b></li>
 * </ul>
 * 超限时按 <b>重要度</b> 淘汰（低的先走）。
 */
public final class OxPromotedStore {

    private OxPromotedStore() {}

    /** 表名。 */
    public static final String TABLE = "ox_promoted";

    /** P1-4：L3 最多 20 条。 */
    public static final int MAX_ENTRIES = 20;

    /** P1-4：L3 最多 2000 token。 */
    public static final int MAX_TOKENS = 2000;

    /** 一条 L3 条目。 */
    public static final class Promoted {
        public long id;
        @NonNull public String agentId = "";
        public long noteId;
        @NonNull public String publicId = "";
        @NonNull public String text = "";
        public double importance = 0.5;
        public int tokens;
        public long promotedAt;

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("id", id);
                o.put("agent_id", agentId);
                o.put("note_id", noteId);
                o.put("public_id", publicId);
                o.put("text", text);
                o.put("importance", importance);
                o.put("tokens", tokens);
                o.put("promoted_at", promotedAt);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }
    }

    // ---------- 晋级 ----------

    /**
     * 把一条 L2 笔记晋级到 L3。
     *
     * <p>晋级后自动做预算校验：超限就淘汰重要度最低的。
     *
     * @return 新行 id；已存在或失败返回 -1
     */
    public static long promote(@NonNull OxNoteStore.Note note) {
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return -1L;
        try {
            ContentValues v = new ContentValues();
            v.put("agent_id", note.agentId);
            v.put("note_id", note.id);
            v.put("public_id", note.publicId);
            v.put("text", note.text);
            v.put("importance", note.importance);
            v.put("tokens", estimateTokens(note.text));
            v.put("promoted_at", System.currentTimeMillis());
            long id = d.insert(TABLE, null, v);
            if (id > 0) enforceBudget(note.agentId);
            return id;
        } catch (Throwable t) {
            return -1L;
        }
    }

    // ---------- 查 ----------

    /** 列某个 agent 的全部 L3，按重要度降序。 */
    @NonNull
    public static List<Promoted> list(@NonNull String agentId) {
        List<Promoted> out = new ArrayList<>();
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return out;
        Cursor c = null;
        try {
            c = d.query(TABLE, null, "agent_id=?", new String[]{agentId},
                    null, null, "importance DESC, promoted_at ASC", null);
            while (c != null && c.moveToNext()) out.add(read(c));
        } catch (Throwable ignored) {
            // 表不存在
        } finally {
            if (c != null) c.close();
        }
        return out;
    }

    /** L3 条数。 */
    public static int count(@NonNull String agentId) {
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return 0;
        Cursor c = null;
        try {
            c = d.rawQuery("SELECT COUNT(*) FROM " + TABLE + " WHERE agent_id=?",
                    new String[]{agentId});
            return c != null && c.moveToFirst() ? c.getInt(0) : 0;
        } catch (Throwable t) {
            return 0;
        } finally {
            if (c != null) c.close();
        }
    }

    /** L3 总 token 数。 */
    public static int totalTokens(@NonNull String agentId) {
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return 0;
        Cursor c = null;
        try {
            c = d.rawQuery("SELECT SUM(tokens) FROM " + TABLE + " WHERE agent_id=?",
                    new String[]{agentId});
            return c != null && c.moveToFirst() ? c.getInt(0) : 0;
        } catch (Throwable t) {
            return 0;
        } finally {
            if (c != null) c.close();
        }
    }

    /** 是否已超预算。 */
    public static boolean isOverBudget(@NonNull String agentId) {
        return count(agentId) > MAX_ENTRIES || totalTokens(agentId) > MAX_TOKENS;
    }

    // ---------- 淘汰 ----------

    /**
     * 预算校验：超限就按重要度淘汰。
     *
     * <p>两条规则：
     * <ol>
     *   <li>条数 &gt; 20 → 删到 20 条</li>
     *   <li>token &gt; 2000 → 继续删，直到 ≤ 2000</li>
     * </ol>
     * 每次都删当前重要度最低的那条。
     *
     * @return 淘汰了几条
     */
    public static int enforceBudget(@NonNull String agentId) {
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return 0;
        int evicted = 0;
        try {
            // 规则 1：条数超限
            while (count(agentId) > MAX_ENTRIES) {
                if (!evictLowest(agentId)) break;
                evicted++;
            }
            // 规则 2：token 超限
            while (totalTokens(agentId) > MAX_TOKENS) {
                if (!evictLowest(agentId)) break;
                evicted++;
            }
        } catch (Throwable ignored) {
            // 失败就停
        }
        return evicted;
    }

    /**
     * 删当前重要度最低的一条。
     *
     * <p>重要度相同时删最早晋级的（先来的先走）。
     *
     * @return 删成功了吗
     */
    private static boolean evictLowest(@NonNull String agentId) {
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return false;
        Cursor c = null;
        try {
            c = d.query(TABLE, new String[]{"id"}, "agent_id=?",
                    new String[]{agentId}, null, null,
                    "importance ASC, promoted_at ASC", "1");
            if (c == null || !c.moveToFirst()) return false;
            long id = c.getLong(0);
            return d.delete(TABLE, "id=?", new String[]{String.valueOf(id)}) > 0;
        } catch (Throwable t) {
            return false;
        } finally {
            if (c != null) c.close();
        }
    }

    // ---------- 删 ----------

    /** 按 id 删一条。 */
    public static int remove(long id) {
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return 0;
        try {
            return d.delete(TABLE, "id=?", new String[]{String.valueOf(id)});
        } catch (Throwable t) {
            return 0;
        }
    }

    /** 按 note_id 撤下一条（从 L3 退回 L2）。 */
    public static int demote(long noteId) {
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return 0;
        try {
            return d.delete(TABLE, "note_id=?", new String[]{String.valueOf(noteId)});
        } catch (Throwable t) {
            return 0;
        }
    }

    /** 清空某个 agent 的 L3。 */
    public static int clear(@NonNull String agentId) {
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return 0;
        try {
            return d.delete(TABLE, "agent_id=?", new String[]{agentId});
        } catch (Throwable t) {
            return 0;
        }
    }

    // ---------- 内部 ----------

    /**
     * 粗估 token 数。
     *
     * <p>中文按 1 字 ≈ 1 token，英文按 4 字符 ≈ 1 token。
     * 不用真 tokenizer——L3 预算只要量级对。
     */
    public static int estimateTokens(@Nullable String text) {
        if (text == null || text.isEmpty()) return 0;
        int cjk = 0, other = 0;
        for (int i = 0; i < text.length(); i++) {
            char ch = text.charAt(i);
            if (ch >= 0x4E00 && ch <= 0x9FFF) cjk++;
            else other++;
        }
        return cjk + (other + 3) / 4;
    }

    @NonNull
    private static Promoted read(@NonNull Cursor c) {
        Promoted p = new Promoted();
        p.id = c.getLong(c.getColumnIndexOrThrow("id"));
        p.agentId = str(c, "agent_id");
        p.noteId = num(c, "note_id");
        p.publicId = str(c, "public_id");
        p.text = str(c, "text");
        int ii = c.getColumnIndex("importance");
        p.importance = ii < 0 ? 0.5 : c.getDouble(ii);
        p.tokens = (int) num(c, "tokens");
        p.promotedAt = num(c, "promoted_at");
        return p;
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
