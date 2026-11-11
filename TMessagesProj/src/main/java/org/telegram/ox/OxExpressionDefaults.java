package org.telegram.ox;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.util.Locale;

/**
 * M-07：表达方式默认值。
 *
 * <p><b>软约束</b>——写进 prompt 让模型自己遵守，<b>不做硬过滤</b>
 * （硬过滤会把用户想保留的感叹号也砍掉）。
 *
 * <p>默认值（v0.2.1 定稿）：
 * <ul>
 *   <li>每 100 字最多 <b>5</b> 个感叹号（密度）</li>
 *   <li>同一个感叹号总数上限 <b>8</b>（{@code exclamationCap}）</li>
 *   <li>同一个称呼最多叫 <b>2</b> 次</li>
 *   <li>同一个语气词最多连着 <b>3</b> 个</li>
 *   <li>句子长度偏好 {@code short} / {@code medium} / {@code long}，默认 {@code short}</li>
 *   <li>表情使用 {@code none} / {@code sparse} / {@code frequent}，默认 {@code sparse}</li>
 * </ul>
 *
 * <p><b>用户可覆盖任何默认值</b>——改了就用用户的。
 */
public final class OxExpressionDefaults {

    private OxExpressionDefaults() {}

    /** 每 100 字感叹号密度上限。 */
    public static final int EXCLAMATION_PER_100 = 5;
    /** 感叹号总数上限。 */
    public static final int EXCLAMATION_CAP = 8;
    /** 同一个称呼最多叫几次。 */
    public static final int SAME_ADDRESS_MAX = 2;
    /** 同一个语气词最多连着几个。 */
    public static final int SAME_PARTICLE_MAX = 3;

    /** 句子长度偏好。 */
    public static final String LEN_SHORT = "short";
    public static final String LEN_MEDIUM = "medium";
    public static final String LEN_LONG = "long";
    public static final String LEN_DEFAULT = LEN_SHORT;

    /** 表情使用。 */
    public static final String EMOJI_NONE = "none";
    public static final String EMOJI_SPARSE = "sparse";
    public static final String EMOJI_FREQUENT = "frequent";
    public static final String EMOJI_DEFAULT = EMOJI_SPARSE;

    /** 一份表达方式设置。 */
    public static final class Settings {
        public int exclamationPer100 = EXCLAMATION_PER_100;
        public int exclamationCap = EXCLAMATION_CAP;
        public int sameAddressMax = SAME_ADDRESS_MAX;
        public int sameParticleMax = SAME_PARTICLE_MAX;
        @NonNull public String sentenceLength = LEN_DEFAULT;
        @NonNull public String emojiUsage = EMOJI_DEFAULT;

        /** 人类可读描述。 */
        @NonNull
        public String describe() {
            return String.format(Locale.US,
                    "每 100 字最多 %d 个感叹号（总数 ≤ %d）· 同一称呼 ≤ %d 次 · "
                            + "同一语气词 ≤ %d 连 · 句子%s · 表情%s",
                    exclamationPer100, exclamationCap, sameAddressMax, sameParticleMax,
                    lengthLabel(sentenceLength), emojiLabel(emojiUsage));
        }
    }

    /** 句子长度的中文标签。 */
    @NonNull
    public static String lengthLabel(@Nullable String v) {
        if (LEN_MEDIUM.equals(v)) return "中等长度";
        if (LEN_LONG.equals(v)) return "偏长";
        return "短句";
    }

    /** 表情使用的中文标签。 */
    @NonNull
    public static String emojiLabel(@Nullable String v) {
        if (EMOJI_NONE.equals(v)) return "不用";
        if (EMOJI_FREQUENT.equals(v)) return "常用";
        return "偶尔用";
    }

    /** 把句子长度夹到合法值。 */
    @NonNull
    public static String clampLength(@Nullable String v) {
        if (LEN_MEDIUM.equals(v) || LEN_LONG.equals(v) || LEN_SHORT.equals(v)) return v;
        return LEN_DEFAULT;
    }

    /** 把表情使用夹到合法值。 */
    @NonNull
    public static String clampEmoji(@Nullable String v) {
        if (EMOJI_NONE.equals(v) || EMOJI_FREQUENT.equals(v) || EMOJI_SPARSE.equals(v)) return v;
        return EMOJI_DEFAULT;
    }

    /**
     * 从 persona JSON 读，缺省用默认值，超范围夹回。
     *
     * <p>结构：{@code persona.expression.{exclamationPer100,exclamationCap,
     * sameAddressMax,sameParticleMax,sentenceLength,emojiUsage}}
     */
    @NonNull
    public static Settings read(@Nullable JSONObject persona) {
        Settings s = new Settings();
        if (persona == null) return s;
        JSONObject o = persona.optJSONObject("expression");
        if (o == null) return s;
        s.exclamationPer100 = clampInt(o.optInt("exclamationPer100", EXCLAMATION_PER_100), 1, 50);
        s.exclamationCap = clampInt(o.optInt("exclamationCap", EXCLAMATION_CAP), 0, 50);
        s.sameAddressMax = clampInt(o.optInt("sameAddressMax", SAME_ADDRESS_MAX), 1, 20);
        s.sameParticleMax = clampInt(o.optInt("sameParticleMax", SAME_PARTICLE_MAX), 1, 20);
        s.sentenceLength = clampLength(o.optString("sentenceLength", LEN_DEFAULT));
        s.emojiUsage = clampEmoji(o.optString("emojiUsage", EMOJI_DEFAULT));
        return s;
    }

    /** 写回 persona JSON（返回新对象，不改入参）。 */
    @NonNull
    public static JSONObject write(@Nullable JSONObject persona, @NonNull Settings s) {
        JSONObject p;
        try {
            p = persona == null ? new JSONObject() : new JSONObject(persona.toString());
            JSONObject o = new JSONObject();
            o.put("exclamationPer100", clampInt(s.exclamationPer100, 1, 50));
            o.put("exclamationCap", clampInt(s.exclamationCap, 0, 50));
            o.put("sameAddressMax", clampInt(s.sameAddressMax, 1, 20));
            o.put("sameParticleMax", clampInt(s.sameParticleMax, 1, 20));
            o.put("sentenceLength", clampLength(s.sentenceLength));
            o.put("emojiUsage", clampEmoji(s.emojiUsage));
            p.put("expression", o);
        } catch (Exception e) {
            p = new JSONObject();
        }
        return p;
    }

    /**
     * 渲染成 prompt 片段（软约束）。
     *
     * <p>只有用户<b>显式设过</b> {@code expression} 才渲染；
     * 没设时返回空串，提示词与没有这个功能时逐字节一致。
     */
    @NonNull
    public static String render(@Nullable JSONObject persona) {
        if (persona == null) return "";
        if (!persona.has("expression")) return "";
        Settings s = read(persona);
        return "表达方式：" + s.describe() + "。";
    }

    private static int clampInt(int v, int min, int max) {
        return Math.max(min, Math.min(max, v));
    }
}
