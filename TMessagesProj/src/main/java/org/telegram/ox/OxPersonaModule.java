package org.telegram.ox;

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
 * M-01：五类人格模块。
 *
 * <p>MBTI / 依恋类型 / 大五人格 / 价值观 / 说话风格，每类独立开关，任意组合合法。
 *
 * <p><b>硬约束</b>：
 * <ol>
 *   <li>五类全关时，{@link #render} 返回空串——调用方拼出来的提示词与现在
 *       逐字节一致。</li>
 *   <li>同一组合一定生成同一份文本（确定性）：所有遍历都用
 *       {@link LinkedHashMap} / 固定顺序数组，不用 {@code HashSet}。</li>
 * </ol>
 *
 * <p>存储：{@code agent.json} 的 {@code persona.slots.<class>.enabled} 数组。
 * 空数组 = 该类关闭。
 */
public final class OxPersonaModule {

    private OxPersonaModule() {}

    /** 模块 id。 */
    public static final String MBTI = "mbti";
    public static final String ATTACHMENT = "attachment";
    public static final String BIGFIVE = "bigfive";
    public static final String VALUES = "values";
    public static final String STYLE = "style";

    /** 五类的固定顺序（渲染顺序，也是冲突优先级从低到高）。 */
    @NonNull
    public static final String[] ORDER = {MBTI, BIGFIVE, VALUES, ATTACHMENT, STYLE};

    /** 一类模块的定义。 */
    public static final class Module {
        @NonNull public final String id;
        @NonNull public final String title;
        /** 可选值：key → 中文标签。顺序固定。 */
        @NonNull public final Map<String, String> slots;
        /** 渲染模板，{value} 会被替换成选中值的标签。 */
        @NonNull public final String template;

        Module(@NonNull String id, @NonNull String title,
               @NonNull Map<String, String> slots, @NonNull String template) {
            this.id = id;
            this.title = title;
            this.slots = slots;
            this.template = template;
        }
    }

    /** 五类模块的完整定义。 */
    @NonNull
    public static final Map<String, Module> MODULES = build();

    @NonNull
    private static Map<String, Module> build() {
        Map<String, Module> m = new LinkedHashMap<>();

        Map<String, String> mbti = new LinkedHashMap<>();
        mbti.put("INTJ", "INTJ 建筑师");
        mbti.put("INTP", "INTP 逻辑学家");
        mbti.put("ENTJ", "ENTJ 指挥官");
        mbti.put("ENTP", "ENTP 辩论家");
        mbti.put("INFJ", "INFJ 提倡者");
        mbti.put("INFP", "INFP 调停者");
        mbti.put("ENFJ", "ENFJ 主人公");
        mbti.put("ENFP", "ENFP 竞选者");
        mbti.put("ISTJ", "ISTJ 物流师");
        mbti.put("ISFJ", "ISFJ 守卫者");
        mbti.put("ESTJ", "ESTJ 总经理");
        mbti.put("ESFJ", "ESFJ 执政官");
        mbti.put("ISTP", "ISTP 鉴赏家");
        mbti.put("ISFP", "ISFP 探险家");
        mbti.put("ESTP", "ESTP 企业家");
        mbti.put("ESFP", "ESFP 表演者");
        m.put(MBTI, new Module(MBTI, "MBTI", mbti,
                "你的性格类型是 {value}。"));

        // M-04：六种依恋类型，中英双语（中文在前），每型配一句行为描述。
        //
        // 也不用「紊乱型」——改成「恐惧型」，配一句人话描述。
        Map<String, String> attach = new LinkedHashMap<>();
        attach.put("secure", "安全型（Secure）· 能自在地表达需求，也能接受对方的独立");
        attach.put("anxious", "焦虑型（Anxious-Preoccupied）· 需要频繁确认，怕被冷落");
        attach.put("avoidant", "回避型（Dismissive-Avoidant）· 习惯自己扛，太近会想退一步");
        attach.put("fearful", "恐惧型（Fearful-Avoidant）· 想靠近又怕受伤，容易反复");
        attach.put("disorganized", "混乱型（Disorganized）· 反应不稳定，看当下状态");
        attach.put("earned", "后天安全型（Earned-Secure）· 曾经不安全，靠经历慢慢稳下来");
        m.put(ATTACHMENT, new Module(ATTACHMENT, "依恋类型", attach,
                "你的依恋风格是 {value}。"));

        Map<String, String> big5 = new LinkedHashMap<>();
        big5.put("openness", "开放性");
        big5.put("conscientiousness", "尽责性");
        big5.put("extraversion", "外向性");
        big5.put("agreeableness", "宜人性");
        big5.put("neuroticism", "神经质");
        m.put(BIGFIVE, new Module(BIGFIVE, "大五人格", big5,
                "你在大五人格上的突出维度是 {value}。"));

        Map<String, String> values = new LinkedHashMap<>();
        values.put("honesty", "诚实");
        values.put("kindness", "善良");
        values.put("curiosity", "好奇");
        values.put("order", "秩序");
        values.put("freedom", "自由");
        values.put("achievement", "成就");
        m.put(VALUES, new Module(VALUES, "价值观", values,
                "你看重 {value}。"));

        Map<String, String> style = new LinkedHashMap<>();
        style.put("terse", "简洁");
        style.put("warm", "温和");
        style.put("formal", "正式");
        style.put("casual", "随意");
        style.put("humorous", "幽默");
        m.put(STYLE, new Module(STYLE, "说话风格", style,
                "你的说话风格是 {value}。"));

        return Collections.unmodifiableMap(m);
    }

    /**
     * 从 agent 的 persona JSON 读某一类启用的值。
     *
     * @return 启用的 key 列表，顺序与 {@link Module#slots} 一致；没开返回空
     */
    @NonNull
    public static List<String> enabledOf(@Nullable JSONObject persona, @NonNull String moduleId) {
        List<String> out = new ArrayList<>();
        if (persona == null) return out;
        Module mod = MODULES.get(moduleId);
        if (mod == null) return out;
        JSONObject slots = persona.optJSONObject("slots");
        if (slots == null) return out;
        JSONObject cls = slots.optJSONObject(moduleId);
        if (cls == null) return out;
        JSONArray arr = cls.optJSONArray("enabled");
        if (arr == null) return out;
        // 按 slots 的固定顺序输出，保证确定性
        for (String key : mod.slots.keySet()) {
            for (int i = 0; i < arr.length(); i++) {
                if (key.equals(arr.optString(i))) {
                    out.add(key);
                    break;
                }
            }
        }
        return out;
    }

    /** 五类是否全关。 */
    public static boolean allOff(@Nullable JSONObject persona) {
        for (String id : ORDER) {
            if (!enabledOf(persona, id).isEmpty()) return false;
        }
        return true;
    }

    /**
     * 渲染成 prompt 片段。
     *
     * <p><b>硬约束</b>：全关时返回空串（{@code ""}），调用方按
     * {@code if (!frag.isEmpty())} 决定要不要拼——这样全关时提示词与
     * 没有这个功能时逐字节一致。
     *
     * <p>顺序固定为 {@link #ORDER}，同一组合多次调用结果相同。
     */
    @NonNull
    public static String render(@Nullable JSONObject persona) {
        if (persona == null) return "";
        StringBuilder sb = new StringBuilder();
        for (String id : ORDER) {
            Module mod = MODULES.get(id);
            if (mod == null) continue;
            List<String> enabled = enabledOf(persona, id);
            if (enabled.isEmpty()) continue;
            // 多个值时用「、」连起来
            StringBuilder vals = new StringBuilder();
            for (int i = 0; i < enabled.size(); i++) {
                if (i > 0) vals.append('、');
                String label = mod.slots.get(enabled.get(i));
                vals.append(label == null ? enabled.get(i) : label);
            }
            if (sb.length() > 0) sb.append('\n');
            sb.append(mod.template.replace("{value}", vals.toString()));
        }
        return sb.toString();
    }

    /**
     * 把渲染结果接到 agentsMd 后面。
     *
     * <p>M-02 的合成顺序：agentsMd 最高优先级（放最前），模块在后。
     * 全关时原样返回 agentsMd——逐字节一致。
     */
    @NonNull
    public static String compose(@Nullable String agentsMd, @Nullable JSONObject persona) {
        String base = agentsMd == null ? "" : agentsMd.trim();
        String frag = render(persona);
        // M-06：高强度关系戏模块——关闭或格式错误时返回空串，不污染提示词。
        String intense = OxIntenseMode.render(persona);
        if (!intense.isEmpty()) {
            frag = frag.isEmpty() ? intense : frag + "\n" + intense;
        }
        // M-07：表达方式（软约束）——没设 expression 时返回空串，不污染提示词。
        String expr = OxExpressionDefaults.render(persona);
        if (!expr.isEmpty()) {
            frag = frag.isEmpty() ? expr : frag + "\n" + expr;
        }
        // M-09：障碍型人格模块——全关时返回空串，不污染提示词。
        String disorder = OxDisorderModule.render(persona);
        if (!disorder.isEmpty()) {
            frag = frag.isEmpty() ? disorder : frag + "\n" + disorder;
        }
        // M-09：BPD 与依恋焦虑型的叠加说明（只在两者都开时出现）。
        String overlap = OxDisorderModule.overlapNote(persona);
        if (!overlap.isEmpty()) {
            frag = frag + "\n" + overlap;
        }
        if (frag.isEmpty()) return base;
        if (base.isEmpty()) return frag;
        return base + "\n\n" + frag;
    }

    /** 某一类的中文标题。 */
    @NonNull
    public static String titleOf(@NonNull String moduleId) {
        Module m = MODULES.get(moduleId);
        return m == null ? moduleId : m.title;
    }
}
