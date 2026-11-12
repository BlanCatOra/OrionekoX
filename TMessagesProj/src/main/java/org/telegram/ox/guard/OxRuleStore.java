package org.telegram.ox.guard;

import android.content.ContentValues;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;
import org.telegram.ox.memory.OxMemoryStoreImpl;

import java.util.ArrayList;
import java.util.List;

/**
 * P1-5：规则库（{@code ox_output_rules}）的 CRUD。
 *
 * <p><b>只做数据层</b>：不判断、不匹配、不执行——那是 P4 的 {@code OutputGuard} 的事。
 *
 * <p>规则三要素：
 * <ul>
 *   <li>{@code kind} —— style / safety / nsfw</li>
 *   <li>{@code pattern} —— 匹配模式</li>
 *   <li>{@code action} —— block / rewrite / warn</li>
 * </ul>
 */
public final class OxRuleStore {

    private OxRuleStore() {}

    /** 表名。 */
    public static final String TABLE = "ox_output_rules";

    /** 规则类型：风格。 */
    public static final String KIND_STYLE = "style";
    /** 规则类型：安全。 */
    public static final String KIND_SAFETY = "safety";
    /** 规则类型：NSFW。 */
    public static final String KIND_NSFW = "nsfw";

    /** 动作：拦截。 */
    public static final String ACTION_BLOCK = "block";
    /** 动作：改写。 */
    public static final String ACTION_REWRITE = "rewrite";
    /** 动作：警告。 */
    public static final String ACTION_WARN = "warn";

    /** 一条规则。 */
    public static final class Rule {
        public long id;
        @NonNull public String agentId = "";
        @NonNull public String ruleId = "";
        @NonNull public String kind = KIND_STYLE;
        @NonNull public String pattern = "";
        @NonNull public String action = ACTION_WARN;
        public int priority = 100;
        public boolean enabled = true;
        public long createdAt;

        // P4-2：权重与命中计数（回流用）
        /** 权重，影响快 gate 的有效分数。默认 1.0。 */
        public double weight = 1.0;
        /** 命中次数。 */
        public int hitCount;
        /** 误报次数。 */
        public int falsePositiveCount;
        /** 规则向量（独立列，与 L1 共用迁移流程）。 */
        @Nullable public float[] vec;
        @NonNull public String vecModel = "";
        public int vecDim;
        public long vecBuiltAt;
        /** 系统内置硬边界——不可禁用。 */
        public boolean builtin;

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("id", id);
                o.put("agent_id", agentId);
                o.put("rule_id", ruleId);
                o.put("kind", kind);
                o.put("pattern", pattern);
                o.put("action", action);
                o.put("priority", priority);
                o.put("enabled", enabled);
                o.put("created_at", createdAt);
                o.put("weight", weight);
                o.put("hit_count", hitCount);
                o.put("false_positive_count", falsePositiveCount);
                o.put("vec_model", vecModel);
                o.put("vec_dim", vecDim);
                o.put("builtin", builtin);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }
    }

    // ---------- 字段校验 ----------

    /** kind 合法吗。 */
    public static boolean isValidKind(@Nullable String kind) {
        return KIND_STYLE.equals(kind) || KIND_SAFETY.equals(kind) || KIND_NSFW.equals(kind);
    }

    /** action 合法吗。 */
    public static boolean isValidAction(@Nullable String action) {
        return ACTION_BLOCK.equals(action) || ACTION_REWRITE.equals(action)
                || ACTION_WARN.equals(action);
    }

    /**
     * 校验匹配模式。
     *
     * <p>支持三种写法：{@code regex:表达式}（必须能编译）、{@code literal:字面量}，
     * 以及不带前缀的纯文本（只参与向量比对，不做正则解释）。
     *
     * @return 错误信息；null 表示通过
     */
    @Nullable
    public static String isValidPattern(@Nullable String pattern) {
        if (pattern == null) return "匹配模式不能为空";
        String p = pattern.trim();
        if (p.isEmpty()) return "匹配模式不能为空";
        if (p.length() > 300) return "匹配模式最多 300 个字符";
        if (p.startsWith("regex:")) {
            String expr = p.substring("regex:".length());
            if (expr.trim().isEmpty()) return "正则内容不能为空";
            if (expr.length() > 300) return "正则内容最多 300 个字符";
            try {
                java.util.regex.Pattern.compile(expr);
            } catch (RuntimeException failure) {
                String message = failure.getMessage();
                return "正则语法错误：" + (message == null ? "无法编译" : message);
            }
            return null;
        }
        if (p.startsWith("literal:")) {
            return p.substring("literal:".length()).trim().isEmpty() ? "字面内容不能为空" : null;
        }
        return null;
    }

    /**
     * 校验一条规则。
     *
     * @return 错误信息；null 表示通过
     */
    @Nullable
    public static String validate(@Nullable Rule r) {
        if (r == null) return "规则为空";
        if (r.agentId.isEmpty()) return "agent_id 不能为空";
        if (r.ruleId.isEmpty()) return "rule_id 不能为空";
        if (!isValidKind(r.kind)) return "kind 非法：" + r.kind;
        if (!isValidAction(r.action)) return "action 非法：" + r.action;
        if (r.pattern.isEmpty()) return "pattern 不能为空";
        String patternError = isValidPattern(r.pattern);
        if (patternError != null) return patternError;
        return null;
    }

    // ---------- 增 ----------

    /**
     * 插入一条规则。
     *
     * @return 新行 id；校验失败或 rule_id 重复返回 -1
     */
    public static long insert(@NonNull Rule r) {
        if (validate(r) != null) return -1L;
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return -1L;
        try {
            ContentValues v = new ContentValues();
            v.put("agent_id", r.agentId);
            v.put("rule_id", r.ruleId);
            v.put("kind", r.kind);
            v.put("pattern", r.pattern);
            v.put("action", r.action);
            v.put("priority", r.priority);
            v.put("enabled", r.enabled ? 1 : 0);
            v.put("created_at", r.createdAt > 0 ? r.createdAt : System.currentTimeMillis());
            v.put("weight", r.weight);
            v.put("hit_count", r.hitCount);
            v.put("false_positive_count", r.falsePositiveCount);
            if (r.vec != null) {
                v.put("vec", org.telegram.ox.memory.OxMemoryTableIndex.toBlob(r.vec));
                v.put("vec_model", r.vecModel);
                v.put("vec_dim", r.vec.length);
                v.put("vec_built_at", r.vecBuiltAt > 0 ? r.vecBuiltAt : System.currentTimeMillis());
            }
            v.put("builtin", r.builtin ? 1 : 0);
            return d.insert(TABLE, null, v);
        } catch (Throwable t) {
            return -1L;
        }
    }

    // ---------- 查 ----------

    /** 按 rule_id 查。 */
    @Nullable
    public static Rule findByRuleId(@NonNull String agentId, @NonNull String ruleId) {
        List<Rule> list = query("agent_id=? AND rule_id=?",
                new String[]{agentId, ruleId}, null, 1);
        return list.isEmpty() ? null : list.get(0);
    }

    /** 按 id 查。 */
    @Nullable
    public static Rule findById(long id) {
        List<Rule> list = query("id=?", new String[]{String.valueOf(id)}, null, 1);
        return list.isEmpty() ? null : list.get(0);
    }

    /** 列某个 agent 的全部规则，按 priority 升序（小的先执行）。 */
    @NonNull
    public static List<Rule> listAll(@NonNull String agentId) {
        return query("agent_id=?", new String[]{agentId}, "priority ASC, id ASC", 0);
    }

    /** 列某个 agent 的启用规则。 */
    @NonNull
    public static List<Rule> listEnabled(@NonNull String agentId) {
        return query("agent_id=? AND enabled=?",
                new String[]{agentId, "1"}, "priority ASC, id ASC", 0);
    }

    /** 按类型列启用规则。 */
    @NonNull
    public static List<Rule> listEnabledByKind(@NonNull String agentId, @NonNull String kind) {
        return query("agent_id=? AND kind=? AND enabled=?",
                new String[]{agentId, kind, "1"}, "priority ASC, id ASC", 0);
    }

    /** 规则总数。 */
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

    // ---------- 改 ----------

    /** 更新一条规则。 */
    public static int update(@NonNull Rule r) {
        if (validate(r) != null) return 0;
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return 0;
        try {
            ContentValues v = new ContentValues();
            v.put("kind", r.kind);
            v.put("pattern", r.pattern);
            v.put("action", r.action);
            v.put("priority", r.priority);
            v.put("enabled", r.enabled ? 1 : 0);
            return d.update(TABLE, v, "id=?", new String[]{String.valueOf(r.id)});
        } catch (Throwable t) {
            return 0;
        }
    }

    /**
     * 开关一条规则。
     *
     * <p>P4-2：<b>系统内置硬边界规则不可禁用</b>——{@code builtin=1} 的行
     * 直接返回 0，不改状态。这是硬约束，不是提示。
     *
     * @return 受影响行数；内置规则被禁用时返回 0
     */
    public static int setEnabled(long id, boolean enabled) {
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return 0;
        try {
            // P4-2：禁用内置规则 → 拒绝。
            if (!enabled && isBuiltin(id)) return 0;
            ContentValues v = new ContentValues();
            v.put("enabled", enabled ? 1 : 0);
            return d.update(TABLE, v, "id=?", new String[]{String.valueOf(id)});
        } catch (Throwable t) {
            return 0;
        }
    }

    /** 这条规则是内置硬边界吗。 */
    public static boolean isBuiltin(long id) {
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return false;
        Cursor c = null;
        try {
            c = d.query(TABLE, new String[]{"builtin"}, "id=?",
                    new String[]{String.valueOf(id)}, null, null, null, "1");
            return c != null && c.moveToFirst() && c.getInt(0) != 0;
        } catch (Throwable t) {
            return false;
        } finally {
            if (c != null) c.close();
        }
    }

    /**
     * 更新权重（回流用）。
     *
     * <p>P4-2：权重更新。内置规则的权重也不该乱改，但允许调——
     * 因为权重只影响灵敏度，不影响「能不能关」。
     */
    public static int setWeight(long id, double weight) {
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return 0;
        try {
            ContentValues v = new ContentValues();
            v.put("weight", Math.max(0.0, Math.min(5.0, weight)));
            return d.update(TABLE, v, "id=?", new String[]{String.valueOf(id)});
        } catch (Throwable t) {
            return 0;
        }
    }

    /** 命中计数 +1。 */
    public static int bumpHitCount(long id) {
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return 0;
        try {
            d.execSQL("UPDATE " + TABLE + " SET hit_count = hit_count + 1 WHERE id=?",
                    new Object[]{id});
            return 1;
        } catch (Throwable t) {
            return 0;
        }
    }

    /** 误报计数 +1。 */
    public static int bumpFalsePositiveCount(long id) {
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return 0;
        try {
            d.execSQL("UPDATE " + TABLE
                            + " SET false_positive_count = false_positive_count + 1 WHERE id=?",
                    new Object[]{id});
            return 1;
        } catch (Throwable t) {
            return 0;
        }
    }

    /** 列内置规则（硬边界）。 */
    @NonNull
    public static List<Rule> listBuiltin(@NonNull String agentId) {
        return query("agent_id=? AND builtin=?", new String[]{agentId, "1"},
                "priority ASC, id ASC", 0);
    }

    // ---------- 删 ----------

    /** 按 id 删。 */
    public static int delete(long id) {
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return 0;
        try {
            return d.delete(TABLE, "id=?", new String[]{String.valueOf(id)});
        } catch (Throwable t) {
            return 0;
        }
    }

    /** 删某个 agent 的全部规则。 */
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
    private static List<Rule> query(@NonNull String where,
                                    @NonNull String[] args,
                                    @Nullable String orderBy,
                                    int limit) {
        List<Rule> out = new ArrayList<>();
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return out;
        Cursor c = null;
        try {
            c = d.query(TABLE, null, where, args, null, null, orderBy,
                    limit > 0 ? String.valueOf(limit) : null);
            while (c != null && c.moveToNext()) out.add(read(c));
        } catch (Throwable ignored) {
            // 表不存在
        } finally {
            if (c != null) c.close();
        }
        return out;
    }

    @NonNull
    private static Rule read(@NonNull Cursor c) {
        Rule r = new Rule();
        r.id = c.getLong(c.getColumnIndexOrThrow("id"));
        r.agentId = str(c, "agent_id");
        r.ruleId = str(c, "rule_id");
        r.kind = str(c, "kind");
        r.pattern = str(c, "pattern");
        r.action = str(c, "action");
        int pi = c.getColumnIndex("priority");
        r.priority = pi < 0 ? 100 : c.getInt(pi);
        int ei = c.getColumnIndex("enabled");
        r.enabled = ei >= 0 && c.getInt(ei) != 0;
        r.createdAt = num(c, "created_at");
        int wi = c.getColumnIndex("weight");
        r.weight = wi < 0 ? 1.0 : c.getDouble(wi);
        r.hitCount = (int) num(c, "hit_count");
        r.falsePositiveCount = (int) num(c, "false_positive_count");
        r.vecModel = str(c, "vec_model");
        r.vecDim = (int) num(c, "vec_dim");
        r.vecBuiltAt = num(c, "vec_built_at");
        int bi = c.getColumnIndex("builtin");
        r.builtin = bi >= 0 && c.getInt(bi) != 0;
        int vi = c.getColumnIndex("vec");
        if (vi >= 0 && r.vecDim > 0) {
            r.vec = org.telegram.ox.memory.OxMemoryTableIndex.fromBlob(c.getBlob(vi), r.vecDim);
        }
        return r;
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
