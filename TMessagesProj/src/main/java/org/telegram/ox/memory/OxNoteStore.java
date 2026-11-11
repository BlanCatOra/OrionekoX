package org.telegram.ox.memory;

import android.content.ContentValues;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.List;

/**
 * P1-4：L2 长期记忆（{@code ox_memory_notes}）的增删改查。
 *
 * <p>带 {@code provenance}（来源）和 {@code status}（active / superseded / archived）。
 *
 * <p><b>与 L0 的区别</b>：L0 只追加不可改；L2 可改可删——它是「提炼后的记忆」，
 * 用户有权修正。
 */
public final class OxNoteStore {

    private OxNoteStore() {}

    /** 表名。 */
    public static final String TABLE = "ox_memory_notes";

    /** 状态：有效。 */
    public static final String STATUS_ACTIVE = "active";
    /** 状态：被替代。 */
    public static final String STATUS_SUPERSEDED = "superseded";
    /** 状态：已归档。 */
    public static final String STATUS_ARCHIVED = "archived";

    /** 一条 L2 笔记。 */
    public static final class Note {
        public long id;
        @NonNull public String agentId = "";
        @NonNull public String publicId = "";
        @NonNull public String text = "";
        /** JSON 数组，人名。 */
        @NonNull public String people = "[]";
        /** JSON 数组，话题。 */
        @NonNull public String topics = "[]";
        /** 来源（哪次对话 / 哪个工具）。 */
        @NonNull public String provenance = "";
        public double importance = 0.5;
        public double stability = 3;
        public double difficulty = 5;
        public long validFrom;
        public long invalidAt;
        @NonNull public String status = STATUS_ACTIVE;
        /** 被这条替代的 public_id。 */
        @NonNull public String supersedes = "";
        public long createdAt;

        /** 转 JSON。 */
        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("id", id);
                o.put("agent_id", agentId);
                o.put("public_id", publicId);
                o.put("text", text);
                o.put("people", people);
                o.put("topics", topics);
                o.put("provenance", provenance);
                o.put("importance", importance);
                o.put("stability", stability);
                o.put("difficulty", difficulty);
                o.put("valid_from", validFrom);
                o.put("invalid_at", invalidAt);
                o.put("status", status);
                o.put("supersedes", supersedes);
                o.put("created_at", createdAt);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }
    }

    // ---------- 增 ----------

    /**
     * 插入一条笔记。
     *
     * @return 新行 id；public_id 重复或失败返回 -1
     */
    public static long insert(@NonNull Note n) {
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return -1L;
        try {
            ContentValues v = new ContentValues();
            v.put("agent_id", n.agentId);
            v.put("public_id", n.publicId);
            v.put("text", n.text);
            v.put("people", n.people);
            v.put("topics", n.topics);
            v.put("provenance", n.provenance);
            v.put("importance", n.importance);
            v.put("stability", n.stability);
            v.put("difficulty", n.difficulty);
            v.put("valid_from", n.validFrom > 0 ? n.validFrom : System.currentTimeMillis());
            v.put("invalid_at", n.invalidAt);
            v.put("status", n.status);
            v.put("supersedes", n.supersedes);
            v.put("created_at", n.createdAt > 0 ? n.createdAt : System.currentTimeMillis());
            return d.insert(TABLE, null, v);
        } catch (Throwable t) {
            return -1L;
        }
    }

    // ---------- 查 ----------

    /** 按 public_id 查一条。 */
    @Nullable
    public static Note findByPublicId(@NonNull String agentId, @NonNull String publicId) {
        List<Note> list = query("agent_id=? AND public_id=?",
                new String[]{agentId, publicId}, null, 1);
        return list.isEmpty() ? null : list.get(0);
    }

    /** 按 id 查一条。 */
    @Nullable
    public static Note findById(long id) {
        List<Note> list = query("id=?", new String[]{String.valueOf(id)}, null, 1);
        return list.isEmpty() ? null : list.get(0);
    }

    /** 列某个 agent 的全部笔记，按重要度降序。 */
    @NonNull
    public static List<Note> listActive(@NonNull String agentId) {
        return query("agent_id=? AND status=?",
                new String[]{agentId, STATUS_ACTIVE}, "importance DESC", 0);
    }

    /** 列某个 agent 的全部笔记（含已替代），按创建时间降序。 */
    @NonNull
    public static List<Note> listAll(@NonNull String agentId) {
        return query("agent_id=?", new String[]{agentId}, "created_at DESC", 0);
    }

    /** 某个 agent 的有效笔记数。 */
    public static int countActive(@NonNull String agentId) {
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return 0;
        Cursor c = null;
        try {
            c = d.rawQuery("SELECT COUNT(*) FROM " + TABLE
                    + " WHERE agent_id=? AND status=?", new String[]{agentId, STATUS_ACTIVE});
            return c != null && c.moveToFirst() ? c.getInt(0) : 0;
        } catch (Throwable t) {
            return 0;
        } finally {
            if (c != null) c.close();
        }
    }

    // ---------- 改 ----------

    /**
     * 更新一条笔记的内容。
     *
     * @return 受影响行数
     */
    public static int update(@NonNull Note n) {
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return 0;
        try {
            ContentValues v = new ContentValues();
            v.put("text", n.text);
            v.put("people", n.people);
            v.put("topics", n.topics);
            v.put("provenance", n.provenance);
            v.put("importance", n.importance);
            v.put("stability", n.stability);
            v.put("difficulty", n.difficulty);
            v.put("invalid_at", n.invalidAt);
            v.put("status", n.status);
            return d.update(TABLE, v, "id=?", new String[]{String.valueOf(n.id)});
        } catch (Throwable t) {
            return 0;
        }
    }

    /**
     * 标记一条笔记为「被替代」。
     *
     * @param byPublicId 被哪个 public_id 替代
     * @return 受影响行数
     */
    public static int supersede(@NonNull String agentId,
                                @NonNull String publicId,
                                @NonNull String byPublicId) {
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return 0;
        try {
            ContentValues v = new ContentValues();
            v.put("status", STATUS_SUPERSEDED);
            v.put("invalid_at", System.currentTimeMillis());
            v.put("supersedes", byPublicId);
            return d.update(TABLE, v, "agent_id=? AND public_id=?",
                    new String[]{agentId, publicId});
        } catch (Throwable t) {
            return 0;
        }
    }

    // ---------- 删 ----------

    /** 按 id 删一条。 */
    public static int delete(long id) {
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return 0;
        try {
            return d.delete(TABLE, "id=?", new String[]{String.valueOf(id)});
        } catch (Throwable t) {
            return 0;
        }
    }

    /** 删某个 agent 的全部笔记。 */
    public static int deleteAll(@NonNull String agentId) {
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return 0;
        try {
            return d.delete(TABLE, "agent_id=?", new String[]{agentId});
        } catch (Throwable t) {
            return 0;
        }
    }

    // ---------- 内部 ----------

    @NonNull
    private static List<Note> query(@NonNull String where,
                                    @NonNull String[] args,
                                    @Nullable String orderBy,
                                    int limit) {
        List<Note> out = new ArrayList<>();
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return out;
        Cursor c = null;
        try {
            c = d.query(TABLE, null, where, args, null, null, orderBy,
                    limit > 0 ? String.valueOf(limit) : null);
            while (c != null && c.moveToNext()) out.add(read(c));
        } catch (Throwable ignored) {
            // 表不存在或列不符
        } finally {
            if (c != null) c.close();
        }
        return out;
    }

    @NonNull
    private static Note read(@NonNull Cursor c) {
        Note n = new Note();
        n.id = c.getLong(c.getColumnIndexOrThrow("id"));
        n.agentId = str(c, "agent_id");
        n.publicId = str(c, "public_id");
        n.text = str(c, "text");
        n.people = str(c, "people");
        n.topics = str(c, "topics");
        n.provenance = str(c, "provenance");
        n.importance = dbl(c, "importance", 0.5);
        n.stability = dbl(c, "stability", 3);
        n.difficulty = dbl(c, "difficulty", 5);
        n.validFrom = num(c, "valid_from");
        n.invalidAt = num(c, "invalid_at");
        n.status = str(c, "status");
        n.supersedes = str(c, "supersedes");
        n.createdAt = num(c, "created_at");
        return n;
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

    private static double dbl(@NonNull Cursor c, @NonNull String col, double fallback) {
        int i = c.getColumnIndex(col);
        return i < 0 ? fallback : c.getDouble(i);
    }

    /** 把 people / topics 的 JSON 数组解析成 List（给 UI 用）。 */
    @NonNull
    public static List<String> parseArray(@Nullable String json) {
        List<String> out = new ArrayList<>();
        if (json == null || json.trim().isEmpty()) return out;
        try {
            JSONArray a = new JSONArray(json);
            for (int i = 0; i < a.length(); i++) {
                String s = a.optString(i, "");
                if (!s.isEmpty()) out.add(s);
            }
        } catch (Throwable ignored) {
            // 非法 JSON，返回空
        }
        return out;
    }
}
