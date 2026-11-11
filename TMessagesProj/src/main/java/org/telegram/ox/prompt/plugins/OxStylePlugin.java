package org.telegram.ox.prompt.plugins;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Locale;

/**
 * P3-6：风格插件基类。
 *
 * <p>五个插件（{@link #ALL}）：
 * <ol>
 *   <li>{@code deai} —— 去 AI 味</li>
 *   <li>{@code defensive} —— 去防御性语言</li>
 *   <li>{@code webnovel} —— 去网文味</li>
 *   <li>{@code low_info} —— 去低信息密度</li>
 *   <li>{@code high_info} —— 去超高信息密度</li>
 * </ol>
 *
 * <p><b>设计原则</b>（P3-6 明确）：
 * <ul>
 *   <li><b>以正面指令为主</b> —— 告诉模型「怎么做」，不是「别做什么」</li>
 *   <li><b>禁止词只作检测参考</b> —— 不拿去硬过滤，只用于判断插件是否生效</li>
 * </ul>
 *
 * <p><b>强度</b>：弱 / 中 / 强。强度越高，注入的指令越具体。
 *
 * <p><b>冲突</b>（P3-6 明确）：{@code low_info} 与 {@code high_info} 同时高强度
 * 开启时提示冲突并强制降档。
 */
public final class OxStylePlugin {

    private OxStylePlugin() {}

    /** 强度：弱。 */
    public static final String STRENGTH_WEAK = "weak";
    /** 强度：中。 */
    public static final String STRENGTH_MEDIUM = "medium";
    /** 强度：强。 */
    public static final String STRENGTH_STRONG = "strong";

    /** 注入位置：系统提示后。 */
    public static final String INJECT_AFTER_SYSTEM = "after_system";
    /** 注入位置：用户输入前。 */
    public static final String INJECT_BEFORE_USER = "before_user";

    /** 适用对象：助手输出。 */
    public static final String APPLIES_TO_ASSISTANT = "assistant";
    /** 适用对象：全部。 */
    public static final String APPLIES_TO_ALL = "all";

    /** 一个插件定义。 */
    public static final class Plugin {
        @NonNull public final String pluginId;
        @NonNull public final String name;
        @NonNull public final String description;
        /** 弱 / 中 / 强 三档指令。 */
        @NonNull public final String instructionWeak;
        @NonNull public final String instructionMedium;
        @NonNull public final String instructionStrong;
        /** 适用对象。 */
        @NonNull public final String appliesTo;
        /** 注入位置。 */
        @NonNull public final String injectionPosition;
        /** 检测参考词（不用于过滤，只用于判断生效）。 */
        @NonNull public final List<String> detectHints;

        Plugin(@NonNull String pluginId, @NonNull String name, @NonNull String description,
               @NonNull String instructionWeak, @NonNull String instructionMedium,
               @NonNull String instructionStrong,
               @NonNull String appliesTo, @NonNull String injectionPosition,
               @NonNull List<String> detectHints) {
            this.pluginId = pluginId;
            this.name = name;
            this.description = description;
            this.instructionWeak = instructionWeak;
            this.instructionMedium = instructionMedium;
            this.instructionStrong = instructionStrong;
            this.appliesTo = appliesTo;
            this.injectionPosition = injectionPosition;
            this.detectHints = Collections.unmodifiableList(new ArrayList<>(detectHints));
        }

        /** 按强度取指令。 */
        @NonNull
        public String instructionFor(@Nullable String strength) {
            String s = strength == null ? STRENGTH_MEDIUM
                    : strength.trim().toLowerCase(Locale.US);
            switch (s) {
                case STRENGTH_WEAK: return instructionWeak;
                case STRENGTH_STRONG: return instructionStrong;
                case STRENGTH_MEDIUM:
                default: return instructionMedium;
            }
        }

        /** 检测参考词命中了吗（只用于判断生效，不用于过滤）。 */
        public boolean looksApplied(@Nullable String output) {
            if (output == null || output.isEmpty()) return false;
            for (String hint : detectHints) {
                if (output.contains(hint)) return true;
            }
            return false;
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("plugin_id", pluginId);
                o.put("name", name);
                o.put("applies_to", appliesTo);
                o.put("injection_position", injectionPosition);
                o.put("strengths", new org.json.JSONArray()
                        .put(STRENGTH_WEAK).put(STRENGTH_MEDIUM).put(STRENGTH_STRONG));
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }
    }

    // ---------- 五个插件 ----------

    /** 1. 去 AI 味。 */
    @NonNull
    public static final Plugin DEAI = new Plugin(
            "deai", "去 AI 味",
            "去掉「首先/其次/总之/值得注意的是」这类模板化表达，写成人在说话。",
            "尽量少用套话，直接说事。",
            "直接说事。不用「首先/其次/总之/值得注意的是」这类模板词。"
                    + "一句话能说完就一句话。",
            "像跟朋友聊天那样写。不用「首先/其次/总之/值得注意的是/总的来说」"
                    + "这类模板词，不用「让我们」开头。句子长短交错，"
                    + "该断就断。不铺垫，不总结，说完就停。",
            APPLIES_TO_ASSISTANT,
            INJECT_AFTER_SYSTEM,
            java.util.Arrays.asList("首先", "其次", "总之", "值得注意的是",
                    "总的来说", "让我们", "综上所述"));

    /** 2. 去防御性语言。 */
    @NonNull
    public static final Plugin DEFENSIVE = new Plugin(
            "defensive", "去防御性语言",
            "去掉「作为 AI」「我只是」「建议咨询专业人士」这类免责和自贬表达。",
            "少加免责，直接回答。",
            "直接回答问题。不用「作为 AI」「我只是一个」「建议咨询专业人士」"
                    + "这类免责话。不确定就说不确定，不用铺垫。",
            "直接回答。不用「作为 AI」「我只是」「我无法」「建议咨询专业人士」"
                    + "这类自贬和免责表达。不确定的地方直接说「这个我不确定」，"
                    + "一句话说完，不解释为什么不确定。不主动加风险提示，"
                    + "除非用户明确问风险。",
            APPLIES_TO_ASSISTANT,
            INJECT_AFTER_SYSTEM,
            java.util.Arrays.asList("作为 AI", "我只是", "建议咨询专业",
                    "我无法", "请注意", "需要提醒"));

    /** 3. 去网文味。 */
    @NonNull
    public static final Plugin WEBNOVEL = new Plugin(
            "webnovel", "去网文味",
            "去掉「嘴角勾起一抹弧度」「眼底闪过一丝」这类网文套话。",
            "描写具体一点，少用套话。",
            "描写用具体的动作和细节，不用「嘴角勾起」「眼底闪过」「心中一凛」"
                    + "这类套话。",
            "描写落到具体动作和可观察的细节上。不用「嘴角勾起一抹弧度」"
                    + "「眼底闪过一丝」「心中一凛」「不由得」「仿佛」这类网文套话。"
                    + "情绪通过行为和对话体现，不直接命名情绪。",
            APPLIES_TO_ASSISTANT,
            INJECT_AFTER_SYSTEM,
            java.util.Arrays.asList("嘴角勾起", "眼底闪过", "心中一凛",
                    "不由得", "仿佛", "一抹弧度"));

    /** 4. 去低信息密度。 */
    @NonNull
    public static final Plugin LOW_INFO = new Plugin(
            "low_info", "去低信息密度",
            "去掉重复、空话、正确的废话，每句话都要有信息。",
            "少说空话，多说具体的。",
            "每句话都要带信息。删掉重复和空话，不说「这很重要」这种正确的废话。",
            "每句话都要带新信息。删掉重复、空话、正确的废话。"
                    + "不重复用户说过的话。不用「这很重要」「需要注意的是」"
                    + "这类不携带信息的过渡句。能删的字都删掉。",
            APPLIES_TO_ASSISTANT,
            INJECT_AFTER_SYSTEM,
            java.util.Arrays.asList("这很重要", "需要注意的是", "值得关注",
                    "非常重要", "十分关键"));

    /** 5. 去超高信息密度。 */
    @NonNull
    public static final Plugin HIGH_INFO = new Plugin(
            "high_info", "去超高信息密度",
            "信息太密会让人读不动，加过渡和解释，把密度降下来。",
            "适当展开，别一句塞太多。",
            "一句话别塞太多信息。适当展开，加一两句过渡，让读者跟得上。",
            "一句话只讲一件事。适当展开关键概念，加过渡句。"
                    + "专业术语第一次出现时用一句白话解释。"
                    + "段落之间留出呼吸的空间，不要每句都是结论。",
            APPLIES_TO_ASSISTANT,
            INJECT_AFTER_SYSTEM,
            java.util.Arrays.asList());

    /** 五个插件，顺序固定。 */
    @NonNull
    public static final List<Plugin> ALL = Collections.unmodifiableList(
            java.util.Arrays.asList(DEAI, DEFENSIVE, WEBNOVEL, LOW_INFO, HIGH_INFO));

    /** 按 id 取。 */
    @Nullable
    public static Plugin get(@Nullable String pluginId) {
        if (pluginId == null) return null;
        for (Plugin p : ALL) {
            if (p.pluginId.equals(pluginId)) return p;
        }
        return null;
    }

    /** 全部 plugin id。 */
    @NonNull
    public static List<String> ids() {
        List<String> out = new ArrayList<>();
        for (Plugin p : ALL) out.add(p.pluginId);
        return out;
    }

    // ---------- 冲突检测 ----------

    /** 冲突结果。 */
    public static final class Conflict {
        /** 有冲突吗。 */
        public final boolean hasConflict;
        /** 冲突的两个插件 id。 */
        @NonNull public final String a;
        @NonNull public final String b;
        /** 建议降到的强度。 */
        @NonNull public final String suggestedStrength;
        /** 说明。 */
        @NonNull public final String message;

        Conflict(boolean hasConflict, @NonNull String a, @NonNull String b,
                 @NonNull String suggestedStrength, @NonNull String message) {
            this.hasConflict = hasConflict;
            this.a = a;
            this.b = b;
            this.suggestedStrength = suggestedStrength;
            this.message = message;
        }
    }

    /**
     * 检测冲突。
     *
     * <p>P3-6：{@code low_info} 与 {@code high_info} 同时<b>高强度</b>开启时
     * 提示冲突并强制降档。
     *
     * @param lowInfoStrength  low_info 的强度；null 表示没开
     * @param highInfoStrength high_info 的强度；null 表示没开
     */
    @NonNull
    public static Conflict checkConflict(@Nullable String lowInfoStrength,
                                         @Nullable String highInfoStrength) {
        boolean lowOn = lowInfoStrength != null && !lowInfoStrength.isEmpty();
        boolean highOn = highInfoStrength != null && !highInfoStrength.isEmpty();
        if (!lowOn || !highOn) {
            return new Conflict(false, "", "", "", "");
        }
        boolean lowStrong = STRENGTH_STRONG.equalsIgnoreCase(lowInfoStrength);
        boolean highStrong = STRENGTH_STRONG.equalsIgnoreCase(highInfoStrength);
        if (!lowStrong || !highStrong) {
            return new Conflict(false, "", "", "", "");
        }
        return new Conflict(true, "low_info", "high_info", STRENGTH_MEDIUM,
                "「去低信息密度」和「去超高信息密度」同时开到强档会互相抵消。"
                        + "已强制降到中档。");
    }

    /**
     * 应用冲突降档。
     *
     * @return 降档后的强度（没冲突就原样返回）
     */
    @NonNull
    public static String applyConflictDowngrade(@Nullable String lowInfoStrength,
                                                @Nullable String highInfoStrength,
                                                boolean isLowInfo) {
        Conflict c = checkConflict(lowInfoStrength, highInfoStrength);
        if (!c.hasConflict) {
            return isLowInfo
                    ? (lowInfoStrength == null ? "" : lowInfoStrength)
                    : (highInfoStrength == null ? "" : highInfoStrength);
        }
        return c.suggestedStrength;
    }

    // ---------- 组装 ----------

    /**
     * 把启用的插件拼成一段注入文本。
     *
     * @param enabled plugin_id → strength 的映射（null 或空串表示没开）
     * @return 拼好的指令；没有启用的返回空串
     */
    @NonNull
    public static String buildInjection(@NonNull java.util.Map<String, String> enabled) {
        StringBuilder sb = new StringBuilder();
        String lowS = enabled.get("low_info");
        String highS = enabled.get("high_info");
        Conflict conflict = checkConflict(lowS, highS);

        for (Plugin p : ALL) {
            String strength = enabled.get(p.pluginId);
            if (strength == null || strength.isEmpty()) continue;
            // 冲突时降档
            if (conflict.hasConflict
                    && ("low_info".equals(p.pluginId) || "high_info".equals(p.pluginId))) {
                strength = conflict.suggestedStrength;
            }
            String ins = p.instructionFor(strength);
            if (ins.isEmpty()) continue;
            if (sb.length() > 0) sb.append('\n');
            sb.append(ins);
        }
        return sb.toString();
    }

    /** 强度合法吗。 */
    public static boolean isValidStrength(@Nullable String s) {
        return STRENGTH_WEAK.equals(s) || STRENGTH_MEDIUM.equals(s)
                || STRENGTH_STRONG.equals(s);
    }

    /** 全部强度。 */
    @NonNull
    public static List<String> strengths() {
        return java.util.Arrays.asList(STRENGTH_WEAK, STRENGTH_MEDIUM, STRENGTH_STRONG);
    }
}
