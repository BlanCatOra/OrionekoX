package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * M-02：冲突矩阵与合成算法。
 *
 * <p>验收：矩阵里每个格子都有裁决；9 个例子逐条断言通过。
 */
public class OxPersonaConflictTest {

    private Map<String, List<String>> mods(Object... pairs) {
        Map<String, List<String>> m = new LinkedHashMap<>();
        for (int i = 0; i < pairs.length; i += 2) {
            String id = (String) pairs[i];
            @SuppressWarnings("unchecked")
            List<String> vals = (List<String>) pairs[i + 1];
            m.put(id, vals);
        }
        return m;
    }

    private List<String> vals(String... v) {
        return new ArrayList<>(Arrays.asList(v));
    }

    // ── 矩阵完整性 ──

    @Test
    public void matrixIs5x5() {
        assertEquals("矩阵应是 5×5", 5, OxPersonaConflict.MATRIX.length);
        for (int i = 0; i < 5; i++) {
            assertEquals("第 " + i + " 行应是 5 列", 5, OxPersonaConflict.MATRIX[i].length);
        }
    }

    @Test
    public void everyCellHasVerdict() {
        // M-02 验收：矩阵里每个格子都有裁决。
        for (int i = 0; i < 5; i++) {
            for (int j = 0; j < 5; j++) {
                OxPersonaConflict.Cell c = OxPersonaConflict.MATRIX[i][j];
                assertNotNull("格子 [" + i + "][" + j + "] 不该为 null", c);
                assertNotNull("格子 [" + i + "][" + j + "] 应有裁决", c.verdict);
                assertNotNull("格子 [" + i + "][" + j + "] 应有说明", c.note);
                assertFalse("格子 [" + i + "][" + j + "] 说明不该为空",
                        c.note.trim().isEmpty());
            }
        }
    }

    @Test
    public void diagonalIsBoth() {
        // 自己和自己不冲突。
        for (int i = 0; i < 5; i++) {
            assertEquals("对角线应是 BOTH", OxPersonaConflict.Verdict.BOTH,
                    OxPersonaConflict.MATRIX[i][i].verdict);
        }
    }

    @Test
    public void priorityOrderIsCorrect() {
        // M-02：依恋 > 价值观 > 大五 > MBTI > 说话风格。
        assertEquals("依恋优先级最高", 0,
                OxPersonaConflict.rankOf(OxPersonaModule.ATTACHMENT));
        assertEquals("价值观第二", 1,
                OxPersonaConflict.rankOf(OxPersonaModule.VALUES));
        assertEquals("大五第三", 2,
                OxPersonaConflict.rankOf(OxPersonaModule.BIGFIVE));
        assertEquals("MBTI 第四", 3,
                OxPersonaConflict.rankOf(OxPersonaModule.MBTI));
        assertEquals("说话风格最低", 4,
                OxPersonaConflict.rankOf(OxPersonaModule.STYLE));
    }

    // ── 9 个具体例子 ──

    @Test
    public void example1_attachmentBeatsValues() {
        // 例 1：依恋 vs 价值观 → 依恋赢
        OxPersonaConflict.Cell c = OxPersonaConflict.lookup(
                OxPersonaModule.ATTACHMENT, OxPersonaModule.VALUES);
        assertEquals("依恋应赢", OxPersonaConflict.Verdict.LEFT, c.verdict);
        assertEquals("说明应含「依恋 > 价值观」", "依恋 > 价值观", c.note);
        assertEquals("winner 应是依恋", OxPersonaModule.ATTACHMENT,
                OxPersonaConflict.winner(OxPersonaModule.ATTACHMENT, OxPersonaModule.VALUES));
    }

    @Test
    public void example2_valuesLosesToAttachment() {
        // 例 2：反向查也一样
        OxPersonaConflict.Cell c = OxPersonaConflict.lookup(
                OxPersonaModule.VALUES, OxPersonaModule.ATTACHMENT);
        assertEquals("价值观应输", OxPersonaConflict.Verdict.RIGHT, c.verdict);
        assertEquals("winner 仍是依恋", OxPersonaModule.ATTACHMENT,
                OxPersonaConflict.winner(OxPersonaModule.VALUES, OxPersonaModule.ATTACHMENT));
    }

    @Test
    public void example3_bigfiveBeatsMbti() {
        // 例 3：大五 vs MBTI → 大五赢
        OxPersonaConflict.Cell c = OxPersonaConflict.lookup(
                OxPersonaModule.BIGFIVE, OxPersonaModule.MBTI);
        assertEquals("大五应赢", OxPersonaConflict.Verdict.LEFT, c.verdict);
        assertEquals("说明应含「大五 > MBTI」", "大五 > MBTI", c.note);
    }

    @Test
    public void example4_mbtiLosesToBigfive() {
        // 例 4：反向
        assertEquals("MBTI 应输", OxPersonaModule.BIGFIVE,
                OxPersonaConflict.winner(OxPersonaModule.MBTI, OxPersonaModule.BIGFIVE));
    }

    @Test
    public void example5_styleAlwaysLoses() {
        // 例 5：说话风格 vs 任何一类 → 说话风格输
        String[] others = {
                OxPersonaModule.MBTI, OxPersonaModule.BIGFIVE,
                OxPersonaModule.VALUES, OxPersonaModule.ATTACHMENT,
        };
        for (String other : others) {
            assertEquals("说话风格应输给 " + other, other,
                    OxPersonaConflict.winner(OxPersonaModule.STYLE, other));
            assertEquals("反查也应输给 " + other, other,
                    OxPersonaConflict.winner(other, OxPersonaModule.STYLE));
        }
    }

    @Test
    public void example6_mbtiAndValuesCoexist() {
        // 例 6：MBTI vs 价值观 → 不同维度，共存
        OxPersonaConflict.Cell c = OxPersonaConflict.lookup(
                OxPersonaModule.MBTI, OxPersonaModule.VALUES);
        assertEquals("应共存", OxPersonaConflict.Verdict.BOTH, c.verdict);
        assertNull("共存时没有赢家", OxPersonaConflict.winner(
                OxPersonaModule.MBTI, OxPersonaModule.VALUES));
        assertFalse("共存不算冲突", OxPersonaConflict.conflicts(
                OxPersonaModule.MBTI, OxPersonaModule.VALUES));
    }

    @Test
    public void example7_bigfiveAndAttachmentCoexist() {
        // 例 7：大五 vs 依恋 → 共存
        assertEquals("应共存", OxPersonaConflict.Verdict.BOTH,
                OxPersonaConflict.lookup(OxPersonaModule.BIGFIVE,
                        OxPersonaModule.ATTACHMENT).verdict);
    }

    @Test
    public void example8_composeAllFive() {
        // 例 8：五类全开，按 ORDER 顺序输出 5 行
        Map<String, List<String>> m = mods(
                OxPersonaModule.MBTI, vals("INTJ"),
                OxPersonaModule.ATTACHMENT, vals("secure"),
                OxPersonaModule.BIGFIVE, vals("openness"),
                OxPersonaModule.VALUES, vals("honesty"),
                OxPersonaModule.STYLE, vals("terse"));
        String out = OxPersonaConflict.compose(m);
        assertEquals("应有 5 行", 5, out.split("\n").length);
        // ORDER: MBTI → BIGFIVE → VALUES → ATTACHMENT → STYLE
        assertTrue("MBTI 应在最前", out.startsWith("你的性格类型是"));
        assertTrue("说话风格应在最后", out.endsWith("你的说话风格是 简洁。"));
    }

    @Test
    public void example9_composeEmptyIsEmpty() {
        // 例 9：全空 → 空串（与 M-01 硬约束一致）
        assertEquals("null 应返回空串", "", OxPersonaConflict.compose(null));
        assertEquals("空 Map 应返回空串", "", OxPersonaConflict.compose(
                new LinkedHashMap<>()));
        assertEquals("空值列表应返回空串", "", OxPersonaConflict.compose(
                mods(OxPersonaModule.MBTI, vals())));
    }

    // ── 纯函数 / 确定性 ──

    @Test
    public void composeIsPureFunction() {
        // M-02：同一输入必出同一字符串。
        Map<String, List<String>> m = mods(
                OxPersonaModule.MBTI, vals("INTJ"),
                OxPersonaModule.STYLE, vals("terse"));
        String a = OxPersonaConflict.compose(m);
        String b = OxPersonaConflict.compose(m);
        String c = OxPersonaConflict.compose(m);
        assertEquals("第一次和第二次应相同", a, b);
        assertEquals("第二次和第三次应相同", b, c);
        // 入参没被改
        assertEquals("入参不该被修改", 2, m.size());
    }

    @Test
    public void composeIgnoresInputOrder() {
        // 同一组合，Map 插入顺序不同，输出应相同。
        Map<String, List<String>> m1 = mods(
                OxPersonaModule.MBTI, vals("INTJ"),
                OxPersonaModule.STYLE, vals("terse"));
        Map<String, List<String>> m2 = mods(
                OxPersonaModule.STYLE, vals("terse"),
                OxPersonaModule.MBTI, vals("INTJ"));
        assertEquals("插入顺序不该影响输出",
                OxPersonaConflict.compose(m1), OxPersonaConflict.compose(m2));
    }

    @Test
    public void composeIgnoresValueOrder() {
        // 同一组值，列表顺序不同，输出应相同（按 slots 定义排序）。
        Map<String, List<String>> m1 = mods(
                OxPersonaModule.VALUES, vals("honesty", "kindness"));
        Map<String, List<String>> m2 = mods(
                OxPersonaModule.VALUES, vals("kindness", "honesty"));
        assertEquals("值顺序不该影响输出",
                OxPersonaConflict.compose(m1), OxPersonaConflict.compose(m2));
        assertTrue("应按 slots 顺序（诚实在前）",
                OxPersonaConflict.compose(m1).contains("诚实、善良"));
    }

    @Test
    public void composeFromJsonMatchesRender() throws Exception {
        // M-02 的 composeFromJson 应与 M-01 的 render 等价。
        org.json.JSONObject p = new org.json.JSONObject();
        org.json.JSONObject slots = new org.json.JSONObject();
        org.json.JSONObject mbti = new org.json.JSONObject();
        mbti.put("enabled", new org.json.JSONArray().put("INTJ"));
        slots.put(OxPersonaModule.MBTI, mbti);
        p.put("slots", slots);

        assertEquals("两条路径结果应一致",
                OxPersonaModule.render(p), OxPersonaConflict.composeFromJson(p));
    }

    @Test
    public void composeFromNullJsonIsEmpty() {
        assertEquals("null 应返回空串", "", OxPersonaConflict.composeFromJson(null));
    }

    @Test
    public void unknownModuleHandled() {
        // 未知模块按共存处理，不崩。
        OxPersonaConflict.Cell c = OxPersonaConflict.lookup("unknown_a", "unknown_b");
        assertNotNull("应有裁决", c.verdict);
        assertEquals("未知按共存", OxPersonaConflict.Verdict.BOTH, c.verdict);
    }

    @Test
    public void conflictsDetectsRealConflicts() {
        // 依恋 vs 价值观 算冲突
        assertTrue("依恋 vs 价值观应算冲突",
                OxPersonaConflict.conflicts(OxPersonaModule.ATTACHMENT, OxPersonaModule.VALUES));
        // 大五 vs MBTI 算冲突
        assertTrue("大五 vs MBTI 应算冲突",
                OxPersonaConflict.conflicts(OxPersonaModule.BIGFIVE, OxPersonaModule.MBTI));
        // 说话风格 vs 任何都算冲突
        assertTrue("说话风格 vs MBTI 应算冲突",
                OxPersonaConflict.conflicts(OxPersonaModule.STYLE, OxPersonaModule.MBTI));
    }
}
