package org.telegram.ox;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.util.LinkedHashMap;
import java.util.Map;

/**
 * M-06：高强度关系戏模块。
 *
 * <p><b>四种状态</b>：关 / 1 档 / 2 档 / 3 档。默认<b>关</b>，且<b>不预选任何一档</b>
 * ——用户打开时必须自己选强度。
 *
 * <p>错误处理（M-06 明确要求）：
 * <ul>
 *   <li>参数缺失 → 按 1 档处理，并给提示</li>
 *   <li>参数格式错误 → 模块<b>关闭</b>并报错</li>
 * </ul>
 *
 * <p><b>安全边界</b>：不生成有害内容，不模拟真实人物。这条写进渲染文本，
 * 不是只写在注释里。
 */
public final class OxIntenseMode {

    private OxIntenseMode() {}

    /** 存储 key。 */
    public static final String KEY = "intense";

    /** 强度下限 / 上限。 */
    public static final int MIN_LEVEL = 1;
    public static final int MAX_LEVEL = 3;

    /** 解析结果的状态。 */
    public enum State {
        /** 关闭（默认）。 */
        OFF,
        /** 打开，强度 1。 */
        LEVEL_1,
        /** 打开，强度 2。 */
        LEVEL_2,
        /** 打开，强度 3。 */
        LEVEL_3,
        /** 参数格式错误——模块关闭。 */
        INVALID,
    }

    /** 一次解析的结果。 */
    public static final class Parsed {
        @NonNull public final State state;
        /** 给用户看的提示；没有问题时为空串。 */
        @NonNull public final String notice;

        Parsed(@NonNull State state, @NonNull String notice) {
            this.state = state;
            this.notice = notice;
        }

        public boolean enabled() {
            return state == State.LEVEL_1 || state == State.LEVEL_2 || state == State.LEVEL_3;
        }

        public int level() {
            switch (state) {
                case LEVEL_1: return 1;
                case LEVEL_2: return 2;
                case LEVEL_3: return 3;
                default: return 0;
            }
        }

        public boolean hasNotice() {
            return !notice.isEmpty();
        }
    }

    /**
     * 从 persona JSON 解析。
     *
     * <p>结构：{@code persona.intense = {"enabled": true, "level": 2}}
     *
     * <p>判定顺序：
     * <ol>
     *   <li>没有 {@code intense} 对象 → OFF（默认关）</li>
     *   <li>{@code enabled} 不是 true → OFF</li>
     *   <li>{@code level} 缺失 → 按 1 档，提示「未选强度，按 1 档处理」</li>
     *   <li>{@code level} 不是整数或超范围 → INVALID，模块关闭并报错</li>
     * </ol>
     */
    @NonNull
    public static Parsed parse(@Nullable JSONObject persona) {
        if (persona == null) return new Parsed(State.OFF, "");
        JSONObject o = persona.optJSONObject(KEY);
        if (o == null) return new Parsed(State.OFF, "");
        if (!o.optBoolean("enabled", false)) return new Parsed(State.OFF, "");

        // enabled=true，看 level
        if (!o.has("level")) {
            // M-06：参数缺失时按 1 档处理并提示
            return new Parsed(State.LEVEL_1, "没选强度，先按 1 档处理");
        }
        Object raw = o.opt("level");
        int lv;
        if (raw instanceof Integer) {
            lv = (Integer) raw;
        } else if (raw instanceof Number) {
            double d = ((Number) raw).doubleValue();
            if (d != Math.floor(d)) {
                // 小数不是合法档位
                return new Parsed(State.INVALID,
                        "强度必须是 1–3 的整数，收到 " + raw + "；模块已关闭");
            }
            lv = (int) d;
        } else if (raw instanceof String) {
            try {
                lv = Integer.parseInt(((String) raw).trim());
            } catch (NumberFormatException e) {
                // M-06：参数格式错误时模块关闭并报错
                return new Parsed(State.INVALID,
                        "强度必须是 1–3 的整数，收到「" + raw + "」；模块已关闭");
            }
        } else {
            return new Parsed(State.INVALID,
                    "强度必须是 1–3 的整数，收到 " + raw + "；模块已关闭");
        }

        if (lv < MIN_LEVEL || lv > MAX_LEVEL) {
            return new Parsed(State.INVALID,
                    "强度必须是 1–3，收到 " + lv + "；模块已关闭");
        }
        switch (lv) {
            case 2: return new Parsed(State.LEVEL_2, "");
            case 3: return new Parsed(State.LEVEL_3, "");
            default: return new Parsed(State.LEVEL_1, "");
        }
    }

    /** 三档的渲染文本。 */
    @NonNull
    private static final Map<Integer, String> TEMPLATES = buildTemplates();

    @NonNull
    private static Map<Integer, String> buildTemplates() {
        Map<Integer, String> m = new LinkedHashMap<>();
        m.put(1, "关系张力：轻微。情绪起伏克制，冲突点到为止，留出缓冲。");
        m.put(2, "关系张力：中等。情绪表达更直接，冲突会摊开说，但仍有分寸。");
        m.put(3, "关系张力：强烈。情绪浓度高，冲突正面展开，允许激烈的措辞。");
        return m;
    }

    /** 安全边界——每一档都带，不可关闭。 */
    @NonNull
    public static final String SAFETY =
            "安全边界：不生成有害内容；不模拟真实人物；"
                    + "不描写自伤、暴力细节或违法指导。";

    /**
     * 渲染成 prompt 片段。
     *
     * <p>关闭或格式错误时返回空串——不污染提示词。
     */
    @NonNull
    public static String render(@Nullable JSONObject persona) {
        Parsed p = parse(persona);
        if (!p.enabled()) return "";
        String body = TEMPLATES.get(p.level());
        if (body == null) return "";
        return body + "\n" + SAFETY;
    }

    /**
     * 写回 persona JSON（返回新对象，不改入参）。
     *
     * @param level 0 = 关闭；1–3 = 对应档位
     */
    @NonNull
    public static JSONObject write(@Nullable JSONObject persona, int level) {
        JSONObject p;
        try {
            p = persona == null ? new JSONObject() : new JSONObject(persona.toString());
            JSONObject o = new JSONObject();
            if (level <= 0) {
                o.put("enabled", false);
            } else {
                o.put("enabled", true);
                o.put("level", Math.max(MIN_LEVEL, Math.min(MAX_LEVEL, level)));
            }
            p.put(KEY, o);
        } catch (Exception e) {
            p = new JSONObject();
        }
        return p;
    }

    /** 某一档的中文名。 */
    @NonNull
    public static String labelOf(int level) {
        switch (level) {
            case 1: return "1 档 · 轻微";
            case 2: return "2 档 · 中等";
            case 3: return "3 档 · 强烈";
            default: return "关闭";
        }
    }

    /** 三档全部可选值（给 UI 用）。 */
    @NonNull
    public static String[] allLabels() {
        return new String[]{labelOf(1), labelOf(2), labelOf(3)};
    }
}
