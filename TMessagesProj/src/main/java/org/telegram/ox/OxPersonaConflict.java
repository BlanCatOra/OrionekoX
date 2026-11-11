package org.telegram.ox;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * M-02：冲突矩阵与合成算法。
 *
 * <p>优先级（高 → 低）：
 * <pre>
 *   agentsMd  &gt;  依恋类型  &gt;  价值观  &gt;  大五人格  &gt;  MBTI  &gt;  说话风格
 * </pre>
 *
 * <p>合成算法是<b>纯函数</b>：{@link #compose(Map)} 只依赖入参，
 * 同一输入必出同一字符串。
 *
 * <p>冲突检测：同一维度被多个模块定义时，按优先级取高的。
 * 5×5 矩阵见 {@link #MATRIX}，每格都有明确裁决。
 */
public final class OxPersonaConflict {

    private OxPersonaConflict() {}

    /** 裁决：谁赢。 */
    public enum Verdict {
        /** 左边赢。 */
        LEFT,
        /** 右边赢。 */
        RIGHT,
        /** 两者共存（不同维度，不冲突）。 */
        BOTH,
        /** 两者互斥，按优先级高的赢。 */
        HIGHER_WINS,
    }

    /** 矩阵里的一格。 */
    public static final class Cell {
        @NonNull public final String left;
        @NonNull public final String right;
        @NonNull public final Verdict verdict;
        @NonNull public final String note;

        Cell(@NonNull String left, @NonNull String right,
             @NonNull Verdict verdict, @NonNull String note) {
            this.left = left;
            this.right = right;
            this.verdict = verdict;
            this.note = note;
        }
    }

    /**
     * 优先级顺序（高 → 低）。索引越小优先级越高。
     *
     * <p>与 {@link OxPersonaModule#ORDER} 反向——那个是从低到高的渲染顺序。
     */
    @NonNull
    public static final String[] PRIORITY = {
            OxPersonaModule.ATTACHMENT,
            OxPersonaModule.VALUES,
            OxPersonaModule.BIGFIVE,
            OxPersonaModule.MBTI,
            OxPersonaModule.STYLE,
    };

    /** 某一类的优先级（越小越高）。 */
    public static int rankOf(@NonNull String moduleId) {
        for (int i = 0; i < PRIORITY.length; i++) {
            if (PRIORITY[i].equals(moduleId)) return i;
        }
        return PRIORITY.length;
    }

    /**
     * 5×5 冲突矩阵。
     *
     * <p>行/列顺序同 {@link #PRIORITY}。对角线是「自己和自己」——不冲突。
     * 每格都有裁决，没有空白。
     */
    @NonNull
    public static final Cell[][] MATRIX = buildMatrix();

    @NonNull
    private static Cell[][] buildMatrix() {
        int n = PRIORITY.length;
        Cell[][] m = new Cell[n][n];
        for (int i = 0; i < n; i++) {
            for (int j = 0; j < n; j++) {
                String a = PRIORITY[i];
                String b = PRIORITY[j];
                m[i][j] = cell(a, b, i, j);
            }
        }
        return m;
    }

    @NonNull
    private static Cell cell(@NonNull String a, @NonNull String b, int ia, int ib) {
        if (ia == ib) {
            return new Cell(a, b, Verdict.BOTH, "同一类，不冲突");
        }
        // 依恋 vs 价值观：M-02 明确「依恋 > 价值观」
        if (is(a, OxPersonaModule.ATTACHMENT) && is(b, OxPersonaModule.VALUES)) {
            return new Cell(a, b, Verdict.LEFT, "依恋 > 价值观");
        }
        if (is(a, OxPersonaModule.VALUES) && is(b, OxPersonaModule.ATTACHMENT)) {
            return new Cell(a, b, Verdict.RIGHT, "依恋 > 价值观");
        }
        // 大五 vs MBTI：M-02 明确「大五 > MBTI」
        if (is(a, OxPersonaModule.BIGFIVE) && is(b, OxPersonaModule.MBTI)) {
            return new Cell(a, b, Verdict.LEFT, "大五 > MBTI");
        }
        if (is(a, OxPersonaModule.MBTI) && is(b, OxPersonaModule.BIGFIVE)) {
            return new Cell(a, b, Verdict.RIGHT, "大五 > MBTI");
        }
        // 说话风格是最低的，任何一类都压它
        if (is(a, OxPersonaModule.STYLE)) {
            return new Cell(a, b, Verdict.RIGHT, "说话风格优先级最低");
        }
        if (is(b, OxPersonaModule.STYLE)) {
            return new Cell(a, b, Verdict.LEFT, "说话风格优先级最低");
        }
        // 其余组合：不同维度，共存
        return new Cell(a, b, Verdict.BOTH, "不同维度，共存");
    }

    private static boolean is(@NonNull String a, @NonNull String b) {
        return a.equals(b);
    }

    /**
     * 查矩阵里一格。
     */
    @NonNull
    public static Cell lookup(@NonNull String left, @NonNull String right) {
        int i = rankOf(left);
        int j = rankOf(right);
        if (i >= PRIORITY.length || j >= PRIORITY.length) {
            return new Cell(left, right, Verdict.BOTH, "未知模块，按共存处理");
        }
        return MATRIX[i][j];
    }

    /**
     * 合成算法——纯函数。
     *
     * <p>入参 {@code modules}：模块 id → 启用的值集合（可为 null 或空）。
     * 输出：按 {@link OxPersonaModule#ORDER} 顺序渲染的文本；全空时返回空串。
     *
     * <p>同一输入必出同一字符串：内部用 {@link LinkedHashMap} 和固定顺序数组，
     * 不用 {@code HashSet} 迭代。
     */
    @NonNull
    public static String compose(@Nullable Map<String, List<String>> modules) {
        if (modules == null || modules.isEmpty()) return "";
        // 按 ORDER 固定顺序遍历
        StringBuilder sb = new StringBuilder();
        for (String id : OxPersonaModule.ORDER) {
            List<String> vals = modules.get(id);
            if (vals == null || vals.isEmpty()) continue;
            OxPersonaModule.Module mod = OxPersonaModule.MODULES.get(id);
            if (mod == null) continue;
            // 按 slots 定义顺序过滤，保证确定性
            List<String> ordered = new ArrayList<>();
            for (String key : mod.slots.keySet()) {
                if (vals.contains(key)) ordered.add(key);
            }
            if (ordered.isEmpty()) continue;
            StringBuilder joined = new StringBuilder();
            for (int i = 0; i < ordered.size(); i++) {
                if (i > 0) joined.append('、');
                String label = mod.slots.get(ordered.get(i));
                joined.append(label == null ? ordered.get(i) : label);
            }
            if (sb.length() > 0) sb.append('\n');
            sb.append(mod.template.replace("{value}", joined.toString()));
        }
        return sb.toString();
    }

    /**
     * 从 persona JSON 抽出模块 → 值集合，再调 {@link #compose(Map)}。
     *
     * <p>这是 M-01 的 {@code OxPersonaModule.render} 的等价实现，
     * 但走显式的 Map，方便测试和冲突检测。
     */
    @NonNull
    public static String composeFromJson(@Nullable JSONObject persona) {
        if (persona == null) return "";
        Map<String, List<String>> modules = new LinkedHashMap<>();
        for (String id : OxPersonaModule.ORDER) {
            List<String> enabled = OxPersonaModule.enabledOf(persona, id);
            if (!enabled.isEmpty()) modules.put(id, enabled);
        }
        return compose(modules);
    }

    /**
     * 检测两个模块是否冲突（同一维度被两边定义）。
     *
     * <p>按矩阵裁决：{@link Verdict#BOTH} 不算冲突，其余算。
     */
    public static boolean conflicts(@NonNull String left, @NonNull String right) {
        return lookup(left, right).verdict != Verdict.BOTH;
    }

    /**
     * 按优先级裁决：两个模块冲突时谁赢。
     *
     * @return 赢的那个模块 id；不冲突时返回 null
     */
    @Nullable
    public static String winner(@NonNull String left, @NonNull String right) {
        Cell c = lookup(left, right);
        switch (c.verdict) {
            case LEFT:
                return left;
            case RIGHT:
                return right;
            case HIGHER_WINS:
                return rankOf(left) <= rankOf(right) ? left : right;
            case BOTH:
            default:
                return null;
        }
    }
}
