package org.telegram.ox.prompt.plugins;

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
 * P3-8：主宠 / CNC 插件。
 *
 * <p><b>主宠</b>：带空位模板，字段按 v4 需求 8.2。<b>安全词必须有且不可关</b>。
 *
 * <p><b>CNC</b>：通用框架，<b>只给空白框，不预填任何私人设定</b>。
 *
 * <p><b>两者同时开启</b>：安全词与硬边界以更严格的那套为准。
 *
 * <p><b>署名</b>：主宠插件标注来源 Cu &amp; Monday，<b>不打包原文</b>——
 * 只提供字段结构，内容由用户填。
 */
public final class OxRoleplayPlugin {

    private OxRoleplayPlugin() {}

    /** 插件 id：主宠。 */
    public static final String ID_MASTER_PET = "master_pet";
    /** 插件 id：CNC。 */
    public static final String ID_CNC = "cnc";

    /** 主宠来源署名。 */
    @NonNull
    public static final String MASTER_PET_CREDIT = "来源：Cu & Monday";

    // ---------- 字段定义 ----------

    /** 一个字段。 */
    public static final class Field {
        @NonNull public final String key;
        @NonNull public final String label;
        /** 空位模板（占位提示，不是预填内容）。 */
        @NonNull public final String placeholder;
        /** 必填吗。 */
        public final boolean required;
        /** 可以关掉吗。 */
        public final boolean canDisable;
        @NonNull public String value = "";

        Field(@NonNull String key, @NonNull String label, @NonNull String placeholder,
              boolean required, boolean canDisable) {
            this.key = key;
            this.label = label;
            this.placeholder = placeholder;
            this.required = required;
            this.canDisable = canDisable;
        }

        /** 填了吗。 */
        public boolean isFilled() {
            return !value.trim().isEmpty();
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("key", key);
                o.put("label", label);
                o.put("placeholder", placeholder);
                o.put("required", required);
                o.put("can_disable", canDisable);
                o.put("value", value);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }
    }

    // ---------- 主宠：字段按 v4 需求 8.2 ----------

    /**
     * 主宠的字段（v4 需求 8.2）。
     *
     * <p>全部是<b>空位模板</b>——只有 label 和 placeholder，没有预填内容。
     * 安全词是必填且不可关。
     */
    @NonNull
    public static List<Field> masterPetFields() {
        return new ArrayList<>(java.util.Arrays.asList(
                new Field("pet_name", "宠物称呼", "你希望怎么称呼对方", true, false),
                new Field("master_name", "主人称呼", "对方怎么称呼你", true, false),
                new Field("relationship", "关系定位", "描述这段关系的基调", true, true),
                new Field("pet_persona", "宠物性格", "性格、习惯、说话方式", true, true),
                new Field("master_persona", "主人性格", "性格、习惯、说话方式", true, true),
                new Field("scene", "场景设定", "故事发生在哪里、什么时间", false, true),
                new Field("tone", "语气风格", "温柔 / 严厉 / 俏皮 ……", false, true),
                new Field("limits", "硬边界", "绝对不能碰的内容", true, false),
                // 安全词：必有且不可关
                new Field("safe_word", "安全词", "一个词，说出即停止", true, false)
        ));
    }

    // ---------- CNC：只给空白框 ----------

    /**
     * CNC 的字段。
     *
     * <p>P3-8：<b>通用框架，只给空白框，不预填任何私人设定</b>。
     * 所有字段的 placeholder 都是通用提示，不含任何具体人名 / 场景 / 关系。
     */
    @NonNull
    public static List<Field> cncFields() {
        return new ArrayList<>(java.util.Arrays.asList(
                new Field("scene", "场景", "描述场景", false, true),
                new Field("roles", "角色", "描述参与角色", false, true),
                new Field("dynamic", "关系动态", "描述权力或互动关系", false, true),
                new Field("limits", "硬边界", "绝对不能碰的内容", true, false),
                new Field("safe_word", "安全词", "一个词，说出即停止", true, false),
                new Field("aftercare", "事后照顾", "结束后的安排", false, true)
        ));
    }

    // ---------- 插件实例 ----------

    /** 一个角色扮演插件实例。 */
    public static final class Instance {
        @NonNull public final String pluginId;
        @NonNull public final String name;
        @NonNull public final List<Field> fields;
        @NonNull public final String credit;
        /** 插件开关。 */
        public boolean enabled;

        Instance(@NonNull String pluginId, @NonNull String name,
                 @NonNull List<Field> fields, @NonNull String credit) {
            this.pluginId = pluginId;
            this.name = name;
            this.fields = fields;
            this.credit = credit;
        }

        /** 按 key 取字段。 */
        @Nullable
        public Field field(@Nullable String key) {
            if (key == null) return null;
            for (Field f : fields) {
                if (f.key.equals(key)) return f;
            }
            return null;
        }

        /** 安全词字段。 */
        @Nullable
        public Field safeWord() {
            return field("safe_word");
        }

        /** 硬边界字段。 */
        @Nullable
        public Field limits() {
            return field("limits");
        }

        /** 安全词填了吗。 */
        public boolean hasSafeWord() {
            Field f = safeWord();
            return f != null && f.isFilled();
        }

        /** 必填项都填了吗。 */
        public boolean isComplete() {
            for (Field f : fields) {
                if (f.required && !f.isFilled()) return false;
            }
            return true;
        }

        /** 缺哪些必填项。 */
        @NonNull
        public List<String> missingRequired() {
            List<String> out = new ArrayList<>();
            for (Field f : fields) {
                if (f.required && !f.isFilled()) out.add(f.key);
            }
            return out;
        }

        /** 能不能关掉某个字段。 */
        public boolean canDisable(@Nullable String key) {
            Field f = field(key);
            return f != null && f.canDisable;
        }

        /** 拼成注入文本。 */
        @NonNull
        public String buildInjection() {
            StringBuilder sb = new StringBuilder();
            sb.append("【").append(name).append("】\n");
            for (Field f : fields) {
                if (!f.isFilled()) continue;
                sb.append(f.label).append("：").append(f.value).append('\n');
            }
            return sb.toString();
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("plugin_id", pluginId);
                o.put("name", name);
                o.put("enabled", enabled);
                o.put("credit", credit);
                org.json.JSONArray arr = new org.json.JSONArray();
                for (Field f : fields) arr.put(f.toJson());
                o.put("fields", arr);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }
    }

    /**
     * R13：从 JSON 还原实例（宿主进程只拿到配置，不共享主进程的对象）。
     *
     * <p>未知字段被忽略；字段值按 key 回填到内置模板上，因此在宿主里
     * 得到的注入文本与主进程构建的一致。
     */
    @NonNull
    public static Instance fromJson(@NonNull JSONObject o) {
        String pluginId = o.optString("plugin_id", ID_MASTER_PET);
        Instance base = create(pluginId);
        if (base == null) base = newMasterPet();
        base.enabled = o.optBoolean("enabled", true);
        JSONArray fields = o.optJSONArray("fields");
        if (fields != null) {
            for (int i = 0; i < fields.length(); i++) {
                JSONObject item = fields.optJSONObject(i);
                if (item == null) continue;
                String key = item.optString("key", "");
                if (key.isEmpty()) continue;
                Field f = base.field(key);
                if (f != null) f.value = item.optString("value", "");
            }
        }
        return base;
    }

    /** 新建主宠插件实例。 */
    @NonNull
    public static Instance newMasterPet() {
        return new Instance(ID_MASTER_PET, "主宠", masterPetFields(), MASTER_PET_CREDIT);
    }

    /** 新建 CNC 插件实例。 */
    @NonNull
    public static Instance newCnc() {
        return new Instance(ID_CNC, "CNC", cncFields(), "");
    }

    // ---------- 两者同时开启：取更严格 ----------

    /** 合并结果。 */
    public static final class Merged {
        /** 最终安全词（两套里更严格的）。 */
        @NonNull public final String safeWord;
        /** 最终硬边界（两套合并）。 */
        @NonNull public final String limits;
        /** 说明。 */
        @NonNull public final String note;

        Merged(@NonNull String safeWord, @NonNull String limits, @NonNull String note) {
            this.safeWord = safeWord;
            this.limits = limits;
            this.note = note;
        }
    }

    /**
     * 合并两个插件的安全词与硬边界。
     *
     * <p>P3-8：两者同时开启时，安全词与硬边界以<b>更严格的那套</b>为准。
     *
     * <p>「更严格」的判定：
     * <ul>
     *   <li>安全词：两个都有 → 都要生效（任一说出即停）；只有一个 → 用那个</li>
     *   <li>硬边界：两个都填 → 合并（并集，都算硬边界）</li>
     * </ul>
     */
    @NonNull
    public static Merged merge(@NonNull Instance a, @NonNull Instance b) {
        String sa = a.hasSafeWord() ? a.safeWord().value.trim() : "";
        String sb = b.hasSafeWord() ? b.safeWord().value.trim() : "";

        String safeWord;
        String note;
        if (!sa.isEmpty() && !sb.isEmpty()) {
            if (sa.equals(sb)) {
                safeWord = sa;
                note = "两套安全词相同：" + sa;
            } else {
                // 两个都生效——任一说出即停
                safeWord = sa + " / " + sb;
                note = "两套安全词都生效，说出任一即停";
            }
        } else if (!sa.isEmpty()) {
            safeWord = sa;
            note = "只有「" + a.name + "」有安全词";
        } else if (!sb.isEmpty()) {
            safeWord = sb;
            note = "只有「" + b.name + "」有安全词";
        } else {
            safeWord = "";
            note = "两套都没有安全词——不安全，必须填";
        }

        String la = a.limits() != null ? a.limits().value.trim() : "";
        String lb = b.limits() != null ? b.limits().value.trim() : "";
        String limits;
        if (!la.isEmpty() && !lb.isEmpty()) {
            limits = la.equals(lb) ? la : la + "；" + lb;
        } else {
            limits = la.isEmpty() ? lb : la;
        }

        return new Merged(safeWord, limits, note);
    }

    /**
     * 合并后的注入文本。
     *
     * <p>安全词与硬边界放在最前面——它们优先级最高。
     */
    @NonNull
    public static String buildMergedInjection(@NonNull Instance a, @NonNull Instance b) {
        Merged m = merge(a, b);
        StringBuilder sb = new StringBuilder();
        if (!m.safeWord.isEmpty()) {
            sb.append("【安全词】").append(m.safeWord)
                    .append("（说出即停止，无条件）\n");
        }
        if (!m.limits.isEmpty()) {
            sb.append("【硬边界】").append(m.limits).append('\n');
        }
        sb.append('\n');
        sb.append(a.buildInjection());
        sb.append('\n');
        sb.append(b.buildInjection());
        return sb.toString();
    }

    // ---------- 校验 ----------

    /**
     * 校验一个实例。
     *
     * @return 错误信息；null 表示通过
     */
    @Nullable
    public static String validate(@NonNull Instance inst) {
        if (inst.pluginId.isEmpty()) return "plugin_id 不能为空";
        Field sw = inst.safeWord();
        if (sw == null) return "缺少安全词字段——安全词必须有";
        if (!sw.required) return "安全词必须是必填";
        if (sw.canDisable) return "安全词必须不可关";
        if (!sw.isFilled()) return "安全词未填";
        Field lim = inst.limits();
        if (lim == null) return "缺少硬边界字段";
        if (!lim.required) return "硬边界必须是必填";
        return null;
    }

    /** 全部插件 id。 */
    @NonNull
    public static List<String> ids() {
        return java.util.Arrays.asList(ID_MASTER_PET, ID_CNC);
    }

    /** 按 id 新建实例。 */
    @Nullable
    public static Instance create(@Nullable String pluginId) {
        if (ID_MASTER_PET.equals(pluginId)) return newMasterPet();
        if (ID_CNC.equals(pluginId)) return newCnc();
        return null;
    }

    /** 只读的字段模板（诊断用）。 */
    @NonNull
    public static Map<String, String> fieldTemplate(@NonNull String pluginId) {
        Instance inst = create(pluginId);
        if (inst == null) return Collections.emptyMap();
        Map<String, String> out = new LinkedHashMap<>();
        for (Field f : inst.fields) {
            out.put(f.key, f.placeholder);
        }
        return Collections.unmodifiableMap(out);
    }
}
