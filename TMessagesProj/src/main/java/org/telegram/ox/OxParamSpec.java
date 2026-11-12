package org.telegram.ox;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * B-04：模型参数规格（Kelivo 的 {@code ro} 模式）。
 *
 * <p><b>核心思想</b>：参数定义写在元数据里，UI 按 {@code type} 渲染控件，
 * 不用硬编码「哪个模型显示哪个滑块」。
 *
 * <p>四种控件类型：
 * <ul>
 *   <li>{@code toggle} → Switch</li>
 *   <li>{@code effort} → 分段控件（只显示勾选过的子集）</li>
 *   <li>{@code budget_tokens} → 滑块 + 数字输入（上限取 {@code max}）</li>
 *   <li>{@code slider} → 滑块 + 数字输入（temperature / top_p / top_k 等）</li>
 * </ul>
 *
 * <p>B-04 要求覆盖的 10 个参数：
 * {@code temperature} / {@code top_p} / {@code top_k} / {@code max_tokens} /
 * {@code context_window} / {@code reasoning_effort} / {@code reasoning_budget} /
 * {@code frequency_penalty} / {@code presence_penalty} / {@code stop}。
 */
public final class OxParamSpec {

    private OxParamSpec() {}

    /** 控件类型。 */
    public static final String TYPE_TOGGLE = "toggle";
    public static final String TYPE_EFFORT = "effort";
    public static final String TYPE_BUDGET = "budget_tokens";
    public static final String TYPE_SLIDER = "slider";

    /** 思考等级的全部可选值（B-04 要求可勾选子集）。 */
    @NonNull
    public static final List<String> EFFORT_VALUES =
            Collections.unmodifiableList(Arrays.asList("low", "medium", "high", "xhigh", "max"));

    /** 一个参数的规格。 */
    public static final class Spec {
        @NonNull public final String key;
        @NonNull public final String label;
        @NonNull public final String type;
        /** 数值型的最小值。 */
        public final double min;
        /** 数值型的最大值。 */
        public final double max;
        /** 步进。 */
        public final double step;
        /** 默认值（数值型）。 */
        public final double defaultValue;
        /** effort 类型的可选值。 */
        @NonNull public final List<String> values;
        /** 说明文字。 */
        @NonNull public final String hint;

        Spec(@NonNull String key, @NonNull String label, @NonNull String type,
             double min, double max, double step, double defaultValue,
             @NonNull List<String> values, @NonNull String hint) {
            this.key = key;
            this.label = label;
            this.type = type;
            this.min = min;
            this.max = max;
            this.step = step;
            this.defaultValue = defaultValue;
            this.values = values;
            this.hint = hint;
        }

        /** 是不是数值型（滑块/预算）。 */
        public boolean isNumeric() {
            return TYPE_SLIDER.equals(type) || TYPE_BUDGET.equals(type);
        }

        /** 把值夹到合法范围。 */
        public double clamp(double v) {
            if (v < min) return min;
            if (v > max) return max;
            return v;
        }

        /** 用户改过没有（和默认值比）。 */
        public boolean isModified(double v) {
            return Math.abs(v - defaultValue) > 1e-9;
        }
    }

    /** 全部参数规格，顺序固定。 */
    @NonNull
    public static final Map<String, Spec> ALL = build();

    @NonNull
    private static Map<String, Spec> build() {
        Map<String, Spec> m = new LinkedHashMap<>();

        m.put("temperature", new Spec("temperature", "温度", TYPE_SLIDER,
                0, 2, 0.01, 0.7, Collections.emptyList(),
                "越高越发散，越低越确定。常用 0.7。"));

        m.put("top_p", new Spec("top_p", "Top P", TYPE_SLIDER,
                0, 1, 0.01, 1.0, Collections.emptyList(),
                "核采样。1.0 表示不截断，0.9 表示只考虑累计概率前 90%。"));

        m.put("top_k", new Spec("top_k", "Top K", TYPE_SLIDER,
                0, 200, 1, 0, Collections.emptyList(),
                "只从概率最高的 K 个词里选。0 表示不限制。"));

        m.put("max_tokens", new Spec("max_tokens", "最大输出", TYPE_SLIDER,
                0, 262144, 1, 0, Collections.emptyList(),
                "单次回复的最大 token 数。0 表示交给服务端决定。"));

        m.put("context_window", new Spec("context_window", "上下文窗口", TYPE_SLIDER,
                0, 2000000, 1, 0, Collections.emptyList(),
                "模型能记住的最大 token 数。0 表示用模型默认值。"));

        m.put("reasoning_effort", new Spec("reasoning_effort", "思考等级", TYPE_EFFORT,
                0, 0, 0, 0, EFFORT_VALUES,
                "越高思考越久。可在设置里勾选允许的等级。"));

        m.put("reasoning_budget", new Spec("reasoning_budget", "思考预算", TYPE_BUDGET,
                0, 262144, 1, 0, Collections.emptyList(),
                "思考过程最多用多少 token。0 表示不限制。"));

        m.put("frequency_penalty", new Spec("frequency_penalty", "频率惩罚", TYPE_SLIDER,
                -2, 2, 0.01, 0, Collections.emptyList(),
                "按出现次数惩罚重复词。正数减少重复，负数鼓励重复。"));

        m.put("presence_penalty", new Spec("presence_penalty", "存在惩罚", TYPE_SLIDER,
                -2, 2, 0.01, 0, Collections.emptyList(),
                "只要出现过就惩罚。正数鼓励换话题。"));

        m.put("stop", new Spec("stop", "停止序列", TYPE_TOGGLE,
                0, 0, 0, 0, Collections.emptyList(),
                "遇到这些字符串就停止生成。多个用逗号分隔。"));

        return Collections.unmodifiableMap(m);
    }

    /** 按 key 取规格。 */
    @Nullable
    public static Spec get(@Nullable String key) {
        if (key == null) return null;
        return ALL.get(key);
    }

    /** 全部 key，顺序固定。 */
    @NonNull
    public static List<String> keys() {
        return new ArrayList<>(ALL.keySet());
    }

    // ── 思考等级的「勾选可用集」 ──

    /** 默认勾选的等级（B-04：快速选择默认显示这三档，xhigh/max 由 EFFORT_VALUES 提供可勾选与全局设置）。 */
    @NonNull
    public static final List<String> DEFAULT_ENABLED_EFFORTS =
            Collections.unmodifiableList(Arrays.asList("low", "medium", "high"));

    /**
     * 从 agent 读「勾选可用的思考等级」。
     *
     * <p>存储：{@code agent.enabledEfforts}（逗号分隔）。
     * 空 = 用默认集。
     */
    @NonNull
    public static List<String> enabledEfforts(@Nullable String stored) {
        if (stored == null || stored.trim().isEmpty()) {
            return new ArrayList<>(DEFAULT_ENABLED_EFFORTS);
        }
        List<String> out = new ArrayList<>();
        for (String part : stored.split(",")) {
            String v = part.trim().toLowerCase(Locale.US);
            // 只接受合法值，顺序按 EFFORT_VALUES
            if (EFFORT_VALUES.contains(v) && !out.contains(v)) out.add(v);
        }
        // 按 EFFORT_VALUES 的固定顺序排
        List<String> ordered = new ArrayList<>();
        for (String v : EFFORT_VALUES) {
            if (out.contains(v)) ordered.add(v);
        }
        return ordered.isEmpty() ? new ArrayList<>(DEFAULT_ENABLED_EFFORTS) : ordered;
    }

    /** 把勾选集写成存储字符串。 */
    @NonNull
    public static String encodeEfforts(@NonNull List<String> enabled) {
        StringBuilder sb = new StringBuilder();
        for (String v : EFFORT_VALUES) {
            if (!enabled.contains(v)) continue;
            if (sb.length() > 0) sb.append(',');
            sb.append(v);
        }
        return sb.toString();
    }

    /**
     * B-04 验收：快速选择面板只渲染已勾选的子集。
     *
     * @param stored 存储的勾选集
     * @return 快速选择该显示的等级
     */
    @NonNull
    public static List<String> quickPickEfforts(@Nullable String stored) {
        return enabledEfforts(stored);
    }

    // ── 数字格式化（Chatbox 的千分位做法）──

    /** 千分位格式化。{@code 262144} → {@code "262,144"}。 */
    @NonNull
    public static String formatNumber(long n) {
        return String.format(Locale.US, "%,d", n);
    }

    /** 十进制格式化（保留必要小数，去掉尾随 0）。 */
    @NonNull
    public static String formatDecimal(double v) {
        if (Math.abs(v - Math.rint(v)) < 1e-9) {
            return formatNumber((long) Math.rint(v));
        }
        // 最多两位小数，去掉尾随 0
        String s = String.format(Locale.US, "%.2f", v);
        while (s.endsWith("0")) s = s.substring(0, s.length() - 1);
        if (s.endsWith(".")) s = s.substring(0, s.length() - 1);
        return s;
    }

    /** 按规格格式化。 */
    @NonNull
    public static String format(@NonNull Spec spec, double v) {
        if (TYPE_SLIDER.equals(spec.type) || TYPE_BUDGET.equals(spec.type)) {
            // 整数型参数（step >= 1）用千分位整数
            if (spec.step >= 1) return formatNumber(Math.round(v));
            return formatDecimal(v);
        }
        return formatDecimal(v);
    }

    // ── 生成 UI 用的 JSON（Kelivo 的 ro 数组）──

    /**
     * 把参数规格导出成 JSON 数组，UI 按 {@code type} 渲染。
     *
     * <p>这就是 Kelivo 的 {@code ro} 模式：
     * <pre>
     * [{"key":"temperature","type":"slider","min":0,"max":2,"step":0.01,"default":0.7},
     *  {"key":"reasoning_effort","type":"effort","values":["low","medium","high"]}]
     * </pre>
     */
    @NonNull
    public static JSONArray toUiSpec(@Nullable String enabledEffortsStored) {
        JSONArray arr = new JSONArray();
        List<String> efforts = enabledEfforts(enabledEffortsStored);
        for (Spec s : ALL.values()) {
            JSONObject o = new JSONObject();
            try {
                o.put("key", s.key);
                o.put("label", s.label);
                o.put("type", s.type);
                o.put("hint", s.hint);
                if (s.isNumeric()) {
                    o.put("min", s.min);
                    o.put("max", s.max);
                    o.put("step", s.step);
                    o.put("default", s.defaultValue);
                }
                if (TYPE_EFFORT.equals(s.type)) {
                    JSONArray vals = new JSONArray();
                    for (String v : efforts) vals.put(v);
                    o.put("values", vals);
                }
            } catch (Exception ignored) {
                // key 都是常量
            }
            arr.put(o);
        }
        return arr;
    }
}
