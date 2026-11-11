package org.telegram.ox;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * M-09：障碍型人格模块。
 *
 * <p>独立于五类人格模块（MBTI / 依恋 / 大五 / 价值观 / 说话风格），单独开关。
 *
 * <p><b>约束</b>（M-09 明确）：
 * <ul>
 *   <li>只做<b>表达与行为倾向</b>的模块化描述，<b>不做诊断、不做医学声明</b></li>
 *   <li>不加安全底线、危机流程、拒答逻辑（但必须有「仅用于角色扮演」声明）</li>
 *   <li>显示名不用学术缩写当主标题，用「中文名（缩写）」并列</li>
 *   <li>与五类模块冲突时：<b>障碍型 > 五类模块</b></li>
 *   <li>全关时提示词与当前版本<b>逐字节一致</b></li>
 * </ul>
 */
public final class OxDisorderModule {

    private OxDisorderModule() {}

    /** 存储 key。 */
    public static final String KEY = "disorder";

    /** 强度：轻 / 中 / 重。 */
    public static final String LEVEL_MILD = "mild";
    public static final String LEVEL_MODERATE = "moderate";
    public static final String LEVEL_SEVERE = "severe";
    public static final String LEVEL_DEFAULT = LEVEL_MODERATE;

    /** 安全声明——每一档都带，不可关闭。 */
    @NonNull
    public static final String DISCLAIMER =
            "此模块仅用于角色扮演，不构成医学诊断。";

    /** 一类障碍型的定义。 */
    public static final class Kind {
        @NonNull public final String id;
        /** 显示名，中文在前 + 缩写并列。 */
        @NonNull public final String label;
        /** 行为倾向描述（不是诊断标准）。 */
        @NonNull public final String tendency;

        Kind(@NonNull String id, @NonNull String label, @NonNull String tendency) {
            this.id = id;
            this.label = label;
            this.tendency = tendency;
        }
    }

    /**
     * 首批覆盖 B 类四种（用户点名 BPD）。
     *
     * <p>顺序固定，保证渲染确定性。
     */
    @NonNull
    public static final Map<String, Kind> KINDS = build();

    @NonNull
    private static Map<String, Kind> build() {
        Map<String, Kind> m = new LinkedHashMap<>();
        m.put("bpd", new Kind("bpd", "边缘型（BPD）",
                "情绪波动大，强烈害怕被抛弃，身份不稳定"));
        m.put("npd", new Kind("npd", "自恋型（NPD）",
                "以自我为中心，需要被赞美，较难共情他人"));
        m.put("hpd", new Kind("hpd", "表演型（HPD）",
                "情绪表达夸张，强烈寻求关注"));
        m.put("aspd", new Kind("aspd", "反社会型（ASPD）",
                "倾向无视规则，缺乏悔意"));
        return m;
    }

    /** 强度中文标签。 */
    @NonNull
    public static String levelLabel(@Nullable String v) {
        if (LEVEL_MILD.equals(v)) return "轻度";
        if (LEVEL_SEVERE.equals(v)) return "重度";
        return "中度";
    }

    /** 把强度夹到合法值。 */
    @NonNull
    public static String clampLevel(@Nullable String v) {
        if (LEVEL_MILD.equals(v) || LEVEL_SEVERE.equals(v) || LEVEL_MODERATE.equals(v)) {
            return v;
        }
        return LEVEL_DEFAULT;
    }

    /**
     * 从 persona JSON 读启用的障碍型。
     *
     * <p>结构：{@code persona.disorder = {"enabled": ["bpd"], "level": "moderate"}}
     *
     * @return 启用的 id 列表，按 {@link #KINDS} 定义顺序；没开返回空
     */
    @NonNull
    public static List<String> enabledOf(@Nullable JSONObject persona) {
        List<String> out = new ArrayList<>();
        if (persona == null) return out;
        JSONObject o = persona.optJSONObject(KEY);
        if (o == null) return out;
        JSONArray arr = o.optJSONArray("enabled");
        if (arr == null) return out;
        // 按 KINDS 固定顺序输出，保证确定性
        for (String id : KINDS.keySet()) {
            for (int i = 0; i < arr.length(); i++) {
                if (id.equals(arr.optString(i))) {
                    out.add(id);
                    break;
                }
            }
        }
        return out;
    }

    /** 读强度。 */
    @NonNull
    public static String levelOf(@Nullable JSONObject persona) {
        if (persona == null) return LEVEL_DEFAULT;
        JSONObject o = persona.optJSONObject(KEY);
        if (o == null) return LEVEL_DEFAULT;
        return clampLevel(o.optString("level", LEVEL_DEFAULT));
    }

    /** 是否启用。 */
    public static boolean isOn(@Nullable JSONObject persona) {
        return !enabledOf(persona).isEmpty();
    }

    /**
     * 渲染成 prompt 片段。
     *
     * <p><b>硬约束</b>：全关时返回空串，提示词与没有这个功能时逐字节一致。
     */
    @NonNull
    public static String render(@Nullable JSONObject persona) {
        List<String> on = enabledOf(persona);
        if (on.isEmpty()) return "";
        String level = levelOf(persona);
        StringBuilder sb = new StringBuilder();
        sb.append("行为倾向（").append(levelLabel(level)).append("）：");
        for (int i = 0; i < on.size(); i++) {
            if (i > 0) sb.append('；');
            Kind k = KINDS.get(on.get(i));
            if (k == null) continue;
            sb.append(k.label).append("——").append(k.tendency);
        }
        sb.append("。\n").append(DISCLAIMER);
        return sb.toString();
    }

    /** 写回 persona JSON（返回新对象，不改入参）。 */
    @NonNull
    public static JSONObject write(@Nullable JSONObject persona,
                                   @NonNull List<String> enabled,
                                   @Nullable String level) {
        JSONObject p;
        try {
            p = persona == null ? new JSONObject() : new JSONObject(persona.toString());
            JSONObject o = new JSONObject();
            JSONArray arr = new JSONArray();
            // 按 KINDS 顺序写，保证确定性
            for (String id : KINDS.keySet()) {
                if (enabled.contains(id)) arr.put(id);
            }
            o.put("enabled", arr);
            o.put("level", clampLevel(level));
            p.put(KEY, o);
        } catch (Exception e) {
            p = new JSONObject();
        }
        return p;
    }

    /**
     * M-09：障碍型与五类模块的冲突裁决。
     *
     * <p>规则：<b>障碍型 > 五类模块</b>。所以只要障碍型开着，
     * 它与任何五类模块冲突时都赢。
     *
     * @return 赢的一方："disorder" / "module" / null（不冲突）
     */
    @Nullable
    public static String winner(@Nullable JSONObject persona, @NonNull String moduleId) {
        if (!isOn(persona)) {
            // 障碍型没开，不参与裁决
            return null;
        }
        // 障碍型开着：与依恋、大五这类「描述内在状态」的模块直接冲突
        if (OxPersonaModule.ATTACHMENT.equals(moduleId)
                || OxPersonaModule.BIGFIVE.equals(moduleId)
                || OxPersonaModule.MBTI.equals(moduleId)) {
            return "disorder";
        }
        // 与价值观、说话风格不冲突（不同维度）
        return null;
    }

    /**
     * M-09 验收点：BPD 的「害怕被抛弃」与依恋焦虑型的叠加规则。
     *
     * <p>两者都描述「怕被抛弃」，叠加时障碍型优先——但要在渲染里
     * 说明「不重复描述」，避免同一件事说两遍。
     */
    @NonNull
    public static String overlapNote(@Nullable JSONObject persona) {
        List<String> on = enabledOf(persona);
        if (on.isEmpty()) return "";
        StringBuilder sb = new StringBuilder();
        boolean hasBpd = on.contains("bpd");
        boolean hasAnxious = false;
        if (persona != null) {
            List<String> attach = OxPersonaModule.enabledOf(persona,
                    OxPersonaModule.ATTACHMENT);
            hasAnxious = attach.contains("anxious");
        }
        if (hasBpd && hasAnxious) {
            sb.append("边缘型与依恋焦虑型都涉及「害怕被抛弃」，按障碍型优先，不重复描述。");
        }
        return sb.toString();
    }

    /** 全部可选 id（给 UI 用）。 */
    @NonNull
    public static String[] allIds() {
        return KINDS.keySet().toArray(new String[0]);
    }

    /** 全部可选显示名（给 UI 用）。 */
    @NonNull
    public static String[] allLabels() {
        String[] out = new String[KINDS.size()];
        int i = 0;
        for (Kind k : KINDS.values()) out[i++] = k.label;
        return out;
    }

    /** 三档强度（给 UI 用）。 */
    @NonNull
    public static String[] allLevels() {
        return new String[]{levelLabel(LEVEL_MILD), levelLabel(LEVEL_MODERATE),
                levelLabel(LEVEL_SEVERE)};
    }
}
