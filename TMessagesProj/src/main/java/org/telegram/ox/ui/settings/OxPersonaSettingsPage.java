package org.telegram.ox.ui.settings;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;
import org.telegram.ox.OxPersonaModule;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * M-08：人设设置页——四块结构（照 Chatbox {@code Agent & Memory}）。
 *
 * <p><b>四块</b>：
 * <ol>
 *   <li>{@code 行为}：Smart Switching 开关</li>
 *   <li>{@code 记忆}：记忆开关 + 上限</li>
 *   <li>{@code 人设}：5 类模块的开关 + 选项（M-01 的 UI）</li>
 *   <li>{@code 记忆列表}：{@code 0/100} + 列表</li>
 * </ol>
 *
 * <p><b>顶部预览</b>：{@code 已启用：MBTI-INTJ、安全型、简洁风格}。
 *
 * <p><b>不加确认弹窗</b>（M-08 明确）——开关就是开关，点了就生效。
 *
 * <p><b>为什么把结构抽成纯数据</b>：真正建 View 要 Activity，
 * 纯 JVM 测不了。这个类管「四块该显示什么、预览文案怎么拼、上限怎么夹」。
 */
public final class OxPersonaSettingsPage {

    private OxPersonaSettingsPage() {}

    /** 块 id：行为。 */
    public static final String BLOCK_BEHAVIOR = "behavior";
    /** 块 id：记忆。 */
    public static final String BLOCK_MEMORY = "memory";
    /** 块 id：人设。 */
    public static final String BLOCK_PERSONA = "persona";
    /** 块 id：记忆列表。 */
    public static final String BLOCK_MEMORY_LIST = "memory_list";

    /** 四块固定顺序。 */
    @NonNull
    public static final List<String> BLOCKS = Collections.unmodifiableList(
            java.util.Arrays.asList(BLOCK_BEHAVIOR, BLOCK_MEMORY,
                    BLOCK_PERSONA, BLOCK_MEMORY_LIST));

    /** 记忆条数上限的默认值。 */
    public static final int DEFAULT_MEMORY_LIMIT = 100;

    /** 记忆条数上限的可选档位。 */
    @NonNull
    public static final List<Integer> MEMORY_LIMIT_OPTIONS = Collections.unmodifiableList(
            java.util.Arrays.asList(20, 50, 100, 200, 500));

    /** 记忆条数上限的硬上限。 */
    public static final int MEMORY_LIMIT_MAX = 500;

    /** 记忆条数上限的硬下限。 */
    public static final int MEMORY_LIMIT_MIN = 1;

    // ---------- 一块 ----------

    /** 一块的内容。 */
    public static final class Block {
        @NonNull public final String id;
        @NonNull public final String title;
        /** 说明（每块有说明 + 控件，Chatbox 惯例）。 */
        @NonNull public final String description;
        /** 有开关吗。 */
        public final boolean hasSwitch;
        /** 开关当前开着吗。 */
        public final boolean switchOn;
        /** 开关的右对齐值（如「开启」/「关闭」）。 */
        @NonNull public final String switchValue;
        /** 展开后的选项（人设块用）。 */
        @NonNull public final List<Option> options;

        Block(@NonNull String id, @NonNull String title, @NonNull String description,
              boolean hasSwitch, boolean switchOn, @NonNull String switchValue,
              @NonNull List<Option> options) {
            this.id = id;
            this.title = title;
            this.description = description;
            this.hasSwitch = hasSwitch;
            this.switchOn = switchOn;
            this.switchValue = switchValue;
            this.options = Collections.unmodifiableList(new ArrayList<>(options));
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("id", id);
                o.put("title", title);
                o.put("description", description);
                o.put("has_switch", hasSwitch);
                o.put("switch_on", switchOn);
                o.put("switch_value", switchValue);
                o.put("option_count", options.size());
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }
    }

    /** 一个选项（人设模块的一个槽位）。 */
    public static final class Option {
        @NonNull public final String moduleId;
        @NonNull public final String key;
        @NonNull public final String label;
        public final boolean enabled;

        public Option(@NonNull String moduleId, @NonNull String key,
                      @NonNull String label, boolean enabled) {
            this.moduleId = moduleId;
            this.key = key;
            this.label = label;
            this.enabled = enabled;
        }

        @NonNull
        public String display() {
            return label;
        }
    }

    // ---------- 建四块 ----------

    /**
     * 建四块。
     *
     * @param persona        persona JSON（{@code agent.json} 的 {@code persona} 字段）
     * @param smartSwitching Smart Switching 开着吗
     * @param memoryEnabled  记忆开着吗
     * @param memoryLimit    记忆上限
     * @param memoryCount    当前记忆条数
     * @return 四块
     */
    @NonNull
    public static List<Block> blocks(@Nullable JSONObject persona,
                                     boolean smartSwitching,
                                     boolean memoryEnabled,
                                     int memoryLimit,
                                     int memoryCount) {
        List<Block> out = new ArrayList<>();

        // 1. 行为
        out.add(new Block(BLOCK_BEHAVIOR, "行为",
                "根据对话内容自动切换人设模块的组合。",
                true, smartSwitching, smartSwitching ? "开启" : "关闭",
                new ArrayList<>()));

        // 2. 记忆
        int limit = clampMemoryLimit(memoryLimit);
        out.add(new Block(BLOCK_MEMORY, "记忆",
                "记住对话里的事实与偏好，下次自动带上。上限 " + limit + " 条。",
                true, memoryEnabled, memoryEnabled ? "开启" : "关闭",
                new ArrayList<>()));

        // 3. 人设（5 类模块）
        List<Option> personaOptions = new ArrayList<>();
        for (String moduleId : OxPersonaModule.ORDER) {
            OxPersonaModule.Module m = OxPersonaModule.MODULES.get(moduleId);
            if (m == null) continue;
            List<String> enabled = OxPersonaModule.enabledOf(persona, moduleId);
            for (Map.Entry<String, String> e : m.slots.entrySet()) {
                personaOptions.add(new Option(moduleId, e.getKey(), e.getValue(),
                        enabled.contains(e.getKey())));
            }
        }
        int enabledModules = countEnabledModules(persona);
        out.add(new Block(BLOCK_PERSONA, "人设",
                "5 类模块，每类可独立开关，任意组合合法。当前启用 " + enabledModules + " 类。",
                false, false, "",
                personaOptions));

        // 4. 记忆列表
        int count = Math.max(0, memoryCount);
        out.add(new Block(BLOCK_MEMORY_LIST, "记忆列表",
                count + "/" + limit + " 条",
                false, false, "",
                new ArrayList<>()));

        return out;
    }

    /** 默认四块（无 persona）。 */
    @NonNull
    public static List<Block> defaultBlocks() {
        return blocks(null, false, true, DEFAULT_MEMORY_LIMIT, 0);
    }

    // ---------- 顶部预览 ----------

    /**
     * 顶部预览文案。
     *
     * <p>M-08：{@code 已启用：MBTI-INTJ、安全型、简洁风格}。
     *
     * @param persona persona JSON
     * @return 预览文案；全关时返回「未启用人设模块」
     */
    @NonNull
    public static String previewText(@Nullable JSONObject persona) {
        if (OxPersonaModule.allOff(persona)) {
            return "未启用人设模块";
        }
        List<String> parts = new ArrayList<>();
        for (String moduleId : OxPersonaModule.ORDER) {
            OxPersonaModule.Module m = OxPersonaModule.MODULES.get(moduleId);
            if (m == null) continue;
            List<String> enabled = OxPersonaModule.enabledOf(persona, moduleId);
            for (String key : enabled) {
                String label = m.slots.get(key);
                if (label != null) {
                    // 模块名 + 值：MBTI-INTJ
                    parts.add(shortTitle(moduleId) + "-" + label);
                }
            }
        }
        if (parts.isEmpty()) return "未启用人设模块";
        return "已启用：" + String.join("、", parts);
    }

    /** 模块短名（用于预览拼接）。 */
    @NonNull
    public static String shortTitle(@Nullable String moduleId) {
        if (moduleId == null) return "";
        switch (moduleId) {
            case OxPersonaModule.MBTI: return "MBTI";
            case OxPersonaModule.BIGFIVE: return "大五";
            case OxPersonaModule.VALUES: return "价值观";
            case OxPersonaModule.ATTACHMENT: return "依恋";
            case OxPersonaModule.STYLE: return "风格";
            default: return moduleId;
        }
    }

    /** 启用了几个模块类。 */
    public static int countEnabledModules(@Nullable JSONObject persona) {
        int n = 0;
        for (String moduleId : OxPersonaModule.ORDER) {
            if (!OxPersonaModule.enabledOf(persona, moduleId).isEmpty()) n++;
        }
        return n;
    }

    // ---------- 记忆上限 ----------

    /**
     * 夹取记忆上限。
     *
     * <p>M-08 的待确认项之一是「步进控件上限」——这里给 1-500，
     * 可选档位 20/50/100/200/500。
     */
    public static int clampMemoryLimit(int v) {
        return Math.max(MEMORY_LIMIT_MIN, Math.min(MEMORY_LIMIT_MAX, v));
    }

    /** 记忆列表的计数文案（{@code 0/100}）。 */
    @NonNull
    public static String memoryCounter(int count, int limit) {
        return Math.max(0, count) + "/" + clampMemoryLimit(limit);
    }

    // ---------- 开关切换（纯逻辑） ----------

    /**
     * 切换一个模块槽位。
     *
     * <p>M-08：<b>不加确认弹窗</b>——点了就生效。
     *
     * @param persona  persona JSON（会被就地修改）
     * @param moduleId 模块 id
     * @param key      槽位 key
     * @param on       开还是关
     * @return 改后的 persona
     */
    @NonNull
    public static JSONObject toggleSlot(@Nullable JSONObject persona,
                                        @NonNull String moduleId,
                                        @NonNull String key,
                                        boolean on) {
        JSONObject p = persona == null ? new JSONObject() : persona;
        try {
            JSONObject slots = p.optJSONObject("slots");
            if (slots == null) {
                slots = new JSONObject();
                p.put("slots", slots);
            }
            JSONObject mod = slots.optJSONObject(moduleId);
            if (mod == null) {
                mod = new JSONObject();
                slots.put(moduleId, mod);
            }
            org.json.JSONArray arr = mod.optJSONArray("enabled");
            if (arr == null) {
                arr = new org.json.JSONArray();
                mod.put("enabled", arr);
            }
            // 重建数组
            List<String> cur = new ArrayList<>();
            for (int i = 0; i < arr.length(); i++) {
                String s = arr.optString(i, "");
                if (!s.isEmpty() && !s.equals(key)) cur.add(s);
            }
            if (on) cur.add(key);
            org.json.JSONArray next = new org.json.JSONArray();
            for (String s : cur) next.put(s);
            mod.put("enabled", next);
        } catch (Exception ignored) {
            // key 都是常量
        }
        return p;
    }

    /** 全部关掉（回到「与现状字节一致」的状态）。 */
    @NonNull
    public static JSONObject clearAll(@Nullable JSONObject persona) {
        JSONObject p = persona == null ? new JSONObject() : persona;
        try {
            p.put("slots", new JSONObject());
        } catch (Exception ignored) {
            // key 都是常量
        }
        return p;
    }

    // ---------- 待确认项（M-08 明确要 Cheng 定） ----------

    /**
     * 5 个待确认项。
     *
     * <p>M-08 原文：「5 个待确认项（步进控件上限、要不要暴露
     * {@code waiting.enabled} 等）需要 Cheng 定」。
     *
     * <p>这里把已知的 2 项列出来，其余 3 项在方案文件
     * {@code persona-settings-ui-v0.2.md} 里——那个文件不存在，
     * 所以只能列已知的。
     */
    @NonNull
    public static List<String> pendingDecisions() {
        return Collections.unmodifiableList(java.util.Arrays.asList(
                "步进控件上限：记忆条数上限给到多少（当前实现 1-500，档位 20/50/100/200/500）",
                "要不要暴露 waiting.enabled：Smart Switching 的等待开关是否给用户看到"));
    }

    /** 说明文案。 */
    @NonNull
    public static String noticeText() {
        return "人设设置页四块：行为 / 记忆 / 人设 / 记忆列表。"
                + "人设块 5 类模块各自独立开关，任意组合合法；全关时提示词与现状字节一致。"
                + "不加确认弹窗。";
    }

    /** 空 Map（测试辅助）。 */
    @NonNull
    static Map<String, String> emptyMap() {
        return new LinkedHashMap<>();
    }
}
