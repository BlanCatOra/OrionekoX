package org.telegram.ox.prompt;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * P3-1：提示词 Profile 数据结构。
 *
 * <p>字段按 v4 需求 5.2：{@code id} / {@code name} / {@code version} /
 * {@code blocks} / {@code params} / {@code memoryBinding} / {@code toolBinding} /
 * {@code guardBinding} / {@code injectionPosition} / {@code plugins}。
 *
 * <p><b>红线</b>（P3-1 明确）：<b>不得</b>把用户自建 Profile 写进仓库或 APK 资源。
 * 这个类只做数据结构 + JSON 导入导出，不碰 assets、不碰源码目录。
 *
 * <p><b>11 个块</b>（P3-3 组装时按固定顺序）：
 * <ol>
 *   <li>{@code system} —— 主系统提示（永不截断）</li>
 *   <li>{@code persona} —— 人设</li>
 *   <li>{@code world} —— 前置世界信息</li>
 *   <li>{@code memory_core} —— 记忆核心（永不截断）</li>
 *   <li>{@code memory_top} —— 记忆摘要</li>
 *   <li>{@code tools} —— 工具说明</li>
 *   <li>{@code examples} —— 示例（先截这个）</li>
 *   <li>{@code style} —— 风格指令</li>
 *   <li>{@code guard} —— 安全/NSFW 规则</li>
 *   <li>{@code post_world} —— 后置世界信息（第二个截）</li>
 *   <li>{@code user} —— 用户输入（永不截断）</li>
 * </ol>
 */
public final class OxPromptProfile {

    /** Profile 格式版本。 */
    public static final int FORMAT_VERSION = 1;

    /** 11 个块的固定顺序（P3-3 组装用）。 */
    @NonNull
    public static final List<String> BLOCK_ORDER = Collections.unmodifiableList(
            java.util.Arrays.asList(
                    "system", "persona", "world", "memory_core", "memory_top",
                    "tools", "examples", "style", "guard", "post_world", "user"));

    /** 永不截断的块（P3-3 明确）。 */
    @NonNull
    public static final List<String> NEVER_TRUNCATE = Collections.unmodifiableList(
            java.util.Arrays.asList("system", "memory_core", "user"));

    /** 先截的块（P3-3 明确：先截示例）。 */
    @NonNull
    public static final List<String> TRUNCATE_FIRST = Collections.unmodifiableList(
            java.util.Arrays.asList("examples"));

    /** 第二个截的块（P3-3 明确：再截后置世界信息）。 */
    @NonNull
    public static final List<String> TRUNCATE_SECOND = Collections.unmodifiableList(
            java.util.Arrays.asList("post_world"));

    /** 注入位置。 */
    public static final String INJECT_BEFORE_SYSTEM = "before_system";
    public static final String INJECT_AFTER_SYSTEM = "after_system";
    public static final String INJECT_BEFORE_USER = "before_user";

    /** 一个块。 */
    public static final class Block {
        @NonNull public String key = "";
        @NonNull public String content = "";
        /** 这个块启用吗。 */
        public boolean enabled = true;
        /** token 预算（0 = 不限制）。 */
        public int tokenBudget;

        public Block() {}

        public Block(@NonNull String key, @NonNull String content) {
            this.key = key;
            this.content = content;
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("key", key);
                o.put("content", content);
                o.put("enabled", enabled);
                o.put("token_budget", tokenBudget);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }

        @Nullable
        public static Block fromJson(@Nullable JSONObject o) {
            if (o == null) return null;
            Block b = new Block();
            b.key = o.optString("key", "");
            if (b.key.isEmpty()) return null;
            b.content = o.optString("content", "");
            b.enabled = o.optBoolean("enabled", true);
            b.tokenBudget = o.optInt("token_budget", 0);
            return b;
        }
    }

    // ---------- 10 个字段 ----------

    /** 1. 稳定 id。 */
    @NonNull public String id = "";
    /** 2. 显示名。 */
    @NonNull public String name = "";
    /** 3. 版本（用户改了就加一）。 */
    public int version = 1;

    /** 4. 11 个块，按 key 索引。 */
    @NonNull public final Map<String, Block> blocks = new LinkedHashMap<>();

    /** 5. 参数（temperature 等，覆盖 agent 默认）。 */
    @NonNull public final Map<String, String> params = new LinkedHashMap<>();

    /** 6. 记忆绑定：用哪个记忆模式 / 多少条。 */
    @NonNull public String memoryBinding = "";
    /** 7. 工具绑定：启用哪些工具（逗号分隔，空 = 全部）。 */
    @NonNull public String toolBinding = "";
    /** 8. 规则绑定：用哪些规则（逗号分隔，空 = 全部）。 */
    @NonNull public String guardBinding = "";
    /** 9. 注入位置。 */
    @NonNull public String injectionPosition = INJECT_AFTER_SYSTEM;
    /** 10. 插件（逗号分隔的 plugin_id）。 */
    @NonNull public final List<String> plugins = new ArrayList<>();

    public OxPromptProfile() {}

    public OxPromptProfile(@NonNull String id, @NonNull String name) {
        this.id = id;
        this.name = name;
    }

    // ---------- 块操作 ----------

    /** 设一个块。 */
    public void setBlock(@NonNull String key, @NonNull String content) {
        Block b = blocks.get(key);
        if (b == null) {
            b = new Block(key, content);
            blocks.put(key, b);
        } else {
            b.content = content;
        }
    }

    /** 取一个块的内容；没有返回空串。 */
    @NonNull
    public String blockContent(@NonNull String key) {
        Block b = blocks.get(key);
        return b == null ? "" : b.content;
    }

    /** 某个块启用了吗。 */
    public boolean isBlockEnabled(@NonNull String key) {
        Block b = blocks.get(key);
        return b != null && b.enabled;
    }

    /** 按固定顺序列出启用的块。 */
    @NonNull
    public List<Block> orderedBlocks() {
        List<Block> out = new ArrayList<>();
        for (String key : BLOCK_ORDER) {
            Block b = blocks.get(key);
            if (b != null && b.enabled) out.add(b);
        }
        return out;
    }

    /** 缺哪些块（诊断用）。 */
    @NonNull
    public List<String> missingBlocks() {
        List<String> out = new ArrayList<>();
        for (String key : BLOCK_ORDER) {
            if (!blocks.containsKey(key)) out.add(key);
        }
        return out;
    }

    // ---------- 校验 ----------

    /**
     * 校验 Profile。
     *
     * @return 错误信息；null 表示通过
     */
    @Nullable
    public String validate() {
        if (id.isEmpty()) return "id 不能为空";
        if (name.isEmpty()) return "name 不能为空";
        if (version < 1) return "version 必须 ≥ 1";
        if (!isValidInjectionPosition(injectionPosition)) {
            return "injectionPosition 非法：" + injectionPosition;
        }
        // 未知的块 key
        for (String key : blocks.keySet()) {
            if (!BLOCK_ORDER.contains(key)) return "未知的块 key：" + key;
        }
        return null;
    }

    /** 注入位置合法吗。 */
    public static boolean isValidInjectionPosition(@Nullable String pos) {
        return INJECT_BEFORE_SYSTEM.equals(pos)
                || INJECT_AFTER_SYSTEM.equals(pos)
                || INJECT_BEFORE_USER.equals(pos);
    }

    // ---------- JSON 导出 / 导入 ----------

    /** 导出成 JSON。 */
    @NonNull
    public JSONObject toJson() {
        JSONObject o = new JSONObject();
        try {
            o.put("format_version", FORMAT_VERSION);
            o.put("id", id);
            o.put("name", name);
            o.put("version", version);

            JSONArray blockArr = new JSONArray();
            // 按固定顺序导出，方便人读
            for (String key : BLOCK_ORDER) {
                Block b = blocks.get(key);
                if (b != null) blockArr.put(b.toJson());
            }
            // 未知 key 也导出（向前兼容）
            for (Map.Entry<String, Block> e : blocks.entrySet()) {
                if (!BLOCK_ORDER.contains(e.getKey())) blockArr.put(e.getValue().toJson());
            }
            o.put("blocks", blockArr);

            JSONObject paramObj = new JSONObject();
            for (Map.Entry<String, String> e : params.entrySet()) {
                paramObj.put(e.getKey(), e.getValue());
            }
            o.put("params", paramObj);

            o.put("memory_binding", memoryBinding);
            o.put("tool_binding", toolBinding);
            o.put("guard_binding", guardBinding);
            o.put("injection_position", injectionPosition);

            JSONArray pluginArr = new JSONArray();
            for (String p : plugins) pluginArr.put(p);
            o.put("plugins", pluginArr);
        } catch (Exception ignored) {
            // key 都是常量
        }
        return o;
    }

    /** 导出成字符串（缩进，人可读）。 */
    @NonNull
    public String toJsonString() {
        try {
            return toJson().toString(2);
        } catch (Throwable t) {
            return toJson().toString();
        }
    }

    /**
     * 从 JSON 导入。
     *
     * @return Profile；JSON 非法或缺 id 返回 null
     */
    @Nullable
    public static OxPromptProfile fromJson(@Nullable JSONObject o) {
        if (o == null) return null;
        try {
            OxPromptProfile p = new OxPromptProfile();
            p.id = o.optString("id", "");
            if (p.id.isEmpty()) return null;
            p.name = o.optString("name", p.id);
            p.version = Math.max(1, o.optInt("version", 1));

            JSONArray blockArr = o.optJSONArray("blocks");
            if (blockArr != null) {
                for (int i = 0; i < blockArr.length(); i++) {
                    Block b = Block.fromJson(blockArr.optJSONObject(i));
                    if (b != null) p.blocks.put(b.key, b);
                }
            }

            JSONObject paramObj = o.optJSONObject("params");
            if (paramObj != null) {
                java.util.Iterator<String> it = paramObj.keys();
                while (it.hasNext()) {
                    String k = it.next();
                    p.params.put(k, paramObj.optString(k, ""));
                }
            }

            p.memoryBinding = o.optString("memory_binding", "");
            p.toolBinding = o.optString("tool_binding", "");
            p.guardBinding = o.optString("guard_binding", "");
            String pos = o.optString("injection_position", INJECT_AFTER_SYSTEM);
            p.injectionPosition = isValidInjectionPosition(pos) ? pos : INJECT_AFTER_SYSTEM;

            JSONArray pluginArr = o.optJSONArray("plugins");
            if (pluginArr != null) {
                for (int i = 0; i < pluginArr.length(); i++) {
                    String v = pluginArr.optString(i, "");
                    if (!v.isEmpty()) p.plugins.add(v);
                }
            }

            return p;
        } catch (Throwable t) {
            return null;
        }
    }

    /** 从字符串导入。 */
    @Nullable
    public static OxPromptProfile fromJsonString(@Nullable String json) {
        if (json == null || json.trim().isEmpty()) return null;
        try {
            return fromJson(new JSONObject(json));
        } catch (Throwable t) {
            return null;
        }
    }

    // ---------- 复制 / 比较 ----------

    /** 深拷贝。 */
    @NonNull
    public OxPromptProfile copy() {
        OxPromptProfile p = new OxPromptProfile(id, name);
        p.version = version;
        for (Map.Entry<String, Block> e : blocks.entrySet()) {
            Block src = e.getValue();
            Block dst = new Block(src.key, src.content);
            dst.enabled = src.enabled;
            dst.tokenBudget = src.tokenBudget;
            p.blocks.put(e.getKey(), dst);
        }
        p.params.putAll(params);
        p.memoryBinding = memoryBinding;
        p.toolBinding = toolBinding;
        p.guardBinding = guardBinding;
        p.injectionPosition = injectionPosition;
        p.plugins.addAll(plugins);
        return p;
    }

    /**
     * 内容相等吗（比 JSON 序列化结果）。
     *
     * <p>P3-1 验收：导出 JSON → 导入 → 内容一致。
     */
    public boolean contentEquals(@Nullable OxPromptProfile other) {
        if (other == null) return false;
        return toJson().toString().equals(other.toJson().toString());
    }

    @NonNull
    @Override
    public String toString() {
        return "Profile(" + id + " v" + version + ", " + blocks.size() + " blocks)";
    }
}
