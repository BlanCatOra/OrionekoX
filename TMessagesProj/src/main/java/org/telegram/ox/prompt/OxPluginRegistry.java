package org.telegram.ox.prompt;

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
 * P1-5：插件注册表（{@code ox_plugins}）的注册、开关、字段校验。
 *
 * <p><b>只做数据层</b>：不执行插件、不组装 prompt——那是 P3 的
 * {@code PromptAssembler} 的事。
 *
 * <p>插件三要素：
 * <ul>
 *   <li>{@code kind} —— style / safety / nsfw</li>
 *   <li>{@code config} —— JSON 配置</li>
 *   <li>{@code order_index} —— 执行顺序</li>
 * </ul>
 */
public final class OxPluginRegistry {

    private OxPluginRegistry() {}

    /** 表名。 */
    public static final String TABLE = "ox_plugins";

    /** 插件类型：风格。 */
    public static final String KIND_STYLE = "style";
    /** 插件类型：安全。 */
    public static final String KIND_SAFETY = "safety";
    /** 插件类型：NSFW。 */
    public static final String KIND_NSFW = "nsfw";

    /** 一个插件注册项。 */
    public static final class Plugin {
        public long id;
        @NonNull public String agentId = "";
        @NonNull public String pluginId = "";
        @NonNull public String kind = KIND_STYLE;
        /** JSON 配置，可为空串。 */
        @NonNull public String config = "";
        public boolean enabled = true;
        public int orderIndex;
        public long createdAt;

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("id", id);
                o.put("agent_id", agentId);
                o.put("plugin_id", pluginId);
                o.put("kind", kind);
                o.put("config", config);
                o.put("enabled", enabled);
                o.put("order_index", orderIndex);
                o.put("created_at", createdAt);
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

    /**
     * config 是合法 JSON 吗。
     *
     * <p>空串算合法（插件可以没有配置）。
     */
    public static boolean isValidConfig(@Nullable String config) {
        if (config == null || config.trim().isEmpty()) return true;
        try {
            new JSONObject(config);
            return true;
        } catch (Throwable t) {
            return false;
        }
    }

    /**
     * 校验一个插件注册项。
     *
     * @return 错误信息；null 表示通过
     */
    @Nullable
    public static String validate(@Nullable Plugin p) {
        if (p == null) return "插件为空";
        if (p.agentId.isEmpty()) return "agent_id 不能为空";
        if (p.pluginId.isEmpty()) return "plugin_id 不能为空";
        if (!isValidKind(p.kind)) return "kind 非法：" + p.kind;
        if (!isValidConfig(p.config)) return "config 不是合法 JSON";
        if (p.orderIndex < 0) return "order_index 不能为负";
        return null;
    }

    // ---------- 注册 ----------

    /**
     * 注册一个插件。
     *
     * @return 新行 id；校验失败或 plugin_id 重复返回 -1
     */
    public static long register(@NonNull Plugin p) {
        if (validate(p) != null) return -1L;
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return -1L;
        try {
            ContentValues v = new ContentValues();
            v.put("agent_id", p.agentId);
            v.put("plugin_id", p.pluginId);
            v.put("kind", p.kind);
            v.put("config", p.config);
            v.put("enabled", p.enabled ? 1 : 0);
            v.put("order_index", p.orderIndex);
            v.put("created_at", p.createdAt > 0 ? p.createdAt : System.currentTimeMillis());
            return d.insert(TABLE, null, v);
        } catch (Throwable t) {
            return -1L;
        }
    }

    // ---------- 查 ----------

    /** 按 plugin_id 查。 */
    @Nullable
    public static Plugin findByPluginId(@NonNull String agentId, @NonNull String pluginId) {
        List<Plugin> list = query("agent_id=? AND plugin_id=?",
                new String[]{agentId, pluginId}, null, 1);
        return list.isEmpty() ? null : list.get(0);
    }

    /** 按 id 查。 */
    @Nullable
    public static Plugin findById(long id) {
        List<Plugin> list = query("id=?", new String[]{String.valueOf(id)}, null, 1);
        return list.isEmpty() ? null : list.get(0);
    }

    /** 列某个 agent 的全部插件，按 order_index 升序。 */
    @NonNull
    public static List<Plugin> listAll(@NonNull String agentId) {
        return query("agent_id=?", new String[]{agentId}, "order_index ASC, id ASC", 0);
    }

    /** 列某个 agent 的启用插件。 */
    @NonNull
    public static List<Plugin> listEnabled(@NonNull String agentId) {
        return query("agent_id=? AND enabled=?",
                new String[]{agentId, "1"}, "order_index ASC, id ASC", 0);
    }

    /** 按类型列启用插件。 */
    @NonNull
    public static List<Plugin> listEnabledByKind(@NonNull String agentId, @NonNull String kind) {
        return query("agent_id=? AND kind=? AND enabled=?",
                new String[]{agentId, kind, "1"}, "order_index ASC, id ASC", 0);
    }

    /** 插件总数。 */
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

    // ---------- 开关 ----------

    /** 开关一个插件。 */
    public static int setEnabled(long id, boolean enabled) {
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return 0;
        try {
            ContentValues v = new ContentValues();
            v.put("enabled", enabled ? 1 : 0);
            return d.update(TABLE, v, "id=?", new String[]{String.valueOf(id)});
        } catch (Throwable t) {
            return 0;
        }
    }

    /** 改执行顺序。 */
    public static int setOrderIndex(long id, int orderIndex) {
        if (orderIndex < 0) return 0;
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return 0;
        try {
            ContentValues v = new ContentValues();
            v.put("order_index", orderIndex);
            return d.update(TABLE, v, "id=?", new String[]{String.valueOf(id)});
        } catch (Throwable t) {
            return 0;
        }
    }

    /** 改配置。 */
    public static int setConfig(long id, @NonNull String config) {
        if (!isValidConfig(config)) return 0;
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return 0;
        try {
            ContentValues v = new ContentValues();
            v.put("config", config);
            return d.update(TABLE, v, "id=?", new String[]{String.valueOf(id)});
        } catch (Throwable t) {
            return 0;
        }
    }

    // ---------- 删 ----------

    /** 按 id 注销。 */
    public static int unregister(long id) {
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return 0;
        try {
            return d.delete(TABLE, "id=?", new String[]{String.valueOf(id)});
        } catch (Throwable t) {
            return 0;
        }
    }

    /** 注销某个 agent 的全部插件。 */
    public static int unregisterAll(@NonNull String agentId) {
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
    private static List<Plugin> query(@NonNull String where,
                                      @NonNull String[] args,
                                      @Nullable String orderBy,
                                      int limit) {
        List<Plugin> out = new ArrayList<>();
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
    private static Plugin read(@NonNull Cursor c) {
        Plugin p = new Plugin();
        p.id = c.getLong(c.getColumnIndexOrThrow("id"));
        p.agentId = str(c, "agent_id");
        p.pluginId = str(c, "plugin_id");
        p.kind = str(c, "kind");
        p.config = str(c, "config");
        int ei = c.getColumnIndex("enabled");
        p.enabled = ei >= 0 && c.getInt(ei) != 0;
        int oi = c.getColumnIndex("order_index");
        p.orderIndex = oi < 0 ? 0 : c.getInt(oi);
        p.createdAt = num(c, "created_at");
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
