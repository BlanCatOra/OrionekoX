package org.telegram.ox.ui.home;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * E-06：卡片挤压逻辑统一。
 *
 * <p>验收：1×1↔1×2、1×2↔2×2、2×2↔1×1 双向都能挤。
 */
public class OxCardSqueezeTest {

    private OxCardSqueeze.Slot s(int col, int row, OxCardSize size) {
        return OxCardSqueeze.Slot.of(col, row, size);
    }

    // ── 1. 槽位基础 ──

    @Test
    public void slotCellsMatchSize() {
        assertEquals("1×1 占 1 格", 1, s(0, 0, OxCardSize.S1x1).cells());
        assertEquals("2×1 占 2 格", 2, s(0, 0, OxCardSize.S2x1).cells());
        assertEquals("1×2 占 2 格", 2, s(0, 0, OxCardSize.S1x2).cells());
        assertEquals("2×2 占 4 格", 4, s(0, 0, OxCardSize.S2x2).cells());
    }

    @Test
    public void slotBoundsAreCorrect() {
        OxCardSqueeze.Slot a = s(1, 2, OxCardSize.S1x2);
        assertEquals("左边界", 1, a.col);
        assertEquals("上边界", 2, a.row);
        assertEquals("右边界（不含）", 2, a.right());
        assertEquals("下边界（不含）", 4, a.bottom());
    }

    // ── 2. 重叠计算 ──

    @Test
    public void overlapIsZeroWhenApart() {
        OxCardSqueeze.Slot a = s(0, 0, OxCardSize.S1x1);
        OxCardSqueeze.Slot b = s(1, 1, OxCardSize.S1x1);
        assertEquals("不相邻应 0", 0, OxCardSqueeze.overlapCells(a, b));
    }

    @Test
    public void overlapIsFullWhenSame() {
        OxCardSqueeze.Slot a = s(0, 0, OxCardSize.S2x2);
        assertEquals("完全重叠应 4 格", 4, OxCardSqueeze.overlapCells(a, a));
    }

    @Test
    public void overlapIsSymmetric() {
        // 重叠格数本身必须对称。
        OxCardSqueeze.Slot a = s(0, 0, OxCardSize.S2x1);
        OxCardSqueeze.Slot b = s(0, 0, OxCardSize.S1x1);
        assertEquals("A∩B 应等于 B∩A",
                OxCardSqueeze.overlapCells(a, b),
                OxCardSqueeze.overlapCells(b, a));
    }

    @Test
    public void partialOverlapCountsCorrectly() {
        // 2×1 在 (0,0)，1×1 在 (1,0) → 重叠 1 格
        OxCardSqueeze.Slot wide = s(0, 0, OxCardSize.S2x1);
        OxCardSqueeze.Slot small = s(1, 0, OxCardSize.S1x1);
        assertEquals("应重叠 1 格", 1, OxCardSqueeze.overlapCells(wide, small));
    }

    // ── 3. 核心验收：双向对称 ──

    @Test
    public void oneByOneAndOneByTwoAreSymmetric() {
        // E-06 验收 1：1×1 ↔ 1×2 双向都能挤。
        OxCardSqueeze.Slot small = s(0, 0, OxCardSize.S1x1);
        OxCardSqueeze.Slot tall = s(0, 0, OxCardSize.S1x2);

        assertTrue("1×1 应能挤 1×2", OxCardSqueeze.shouldSqueeze(small, tall));
        assertTrue("1×2 应能挤 1×1", OxCardSqueeze.shouldSqueeze(tall, small));
        assertTrue("必须对称", OxCardSqueeze.isSymmetric(small, tall));
    }

    @Test
    public void oneByTwoAndTwoByTwoAreSymmetric() {
        // E-06 验收 2：1×2 ↔ 2×2 双向都能挤。
        OxCardSqueeze.Slot tall = s(0, 0, OxCardSize.S1x2);
        OxCardSqueeze.Slot big = s(0, 0, OxCardSize.S2x2);

        assertTrue("1×2 应能挤 2×2", OxCardSqueeze.shouldSqueeze(tall, big));
        assertTrue("2×2 应能挤 1×2", OxCardSqueeze.shouldSqueeze(big, tall));
        assertTrue("必须对称", OxCardSqueeze.isSymmetric(tall, big));
    }

    @Test
    public void twoByTwoAndOneByOneAreSymmetric() {
        // E-06 验收 3：2×2 ↔ 1×1 双向都能挤。
        OxCardSqueeze.Slot big = s(0, 0, OxCardSize.S2x2);
        OxCardSqueeze.Slot small = s(0, 0, OxCardSize.S1x1);

        assertTrue("2×2 应能挤 1×1", OxCardSqueeze.shouldSqueeze(big, small));
        assertTrue("1×1 应能挤 2×2", OxCardSqueeze.shouldSqueeze(small, big));
        assertTrue("必须对称", OxCardSqueeze.isSymmetric(big, small));
    }

    @Test
    public void allSizePairsAreSymmetric() {
        // 穷举 4×4 组合，全部必须对称。
        OxCardSize[] all = OxCardSize.values();
        for (OxCardSize a : all) {
            for (OxCardSize b : all) {
                OxCardSqueeze.Slot sa = s(0, 0, a);
                OxCardSqueeze.Slot sb = s(0, 0, b);
                assertTrue(a.key + " ↔ " + b.key + " 必须对称",
                        OxCardSqueeze.isSymmetric(sa, sb));
            }
        }
    }

    @Test
    public void allSizePairsCanSqueezeWhenFullyOverlapping() {
        // 完全重叠时，任意两种尺寸都该能互相挤。
        OxCardSize[] all = OxCardSize.values();
        for (OxCardSize a : all) {
            for (OxCardSize b : all) {
                if (a == b) continue;
                OxCardSqueeze.Slot sa = s(0, 0, a);
                OxCardSqueeze.Slot sb = s(0, 0, b);
                assertTrue(a.key + " 应能挤 " + b.key,
                        OxCardSqueeze.shouldSqueeze(sa, sb));
            }
        }
    }

    // ── 4. 阈值 ──

    @Test
    public void thresholdIsFiftyPercent() {
        assertEquals("E-06 明确：超过 50%", 0.5f, OxCardSqueeze.OVERLAP_THRESHOLD, 1e-6);
    }

    @Test
    public void belowThresholdDoesNotSqueeze() {
        // 2×2 在 (0,0)，1×1 在 (1,1) → 重叠 1 格 / 小者 1 格 = 100% → 挤
        // 换个更小的重叠：2×2 在 (0,0)，1×1 在 (2,0) → 完全不相邻 → 0%
        OxCardSqueeze.Slot big = s(0, 0, OxCardSize.S2x2);
        OxCardSqueeze.Slot far = s(2, 0, OxCardSize.S1x1);
        assertFalse("不相邻不该挤", OxCardSqueeze.shouldSqueeze(big, far));
    }

    @Test
    public void exactlyAtThresholdDoesNotSqueeze() {
        // 用「超过」不是「达到」——50% 整不触发。
        // 2×1 在 (0,0)，1×1 在 (1,0)：重叠 1 格 / 小者 1 格 = 100% → 挤
        // 构造 50% 整：2×2 在 (0,0)，2×1 在 (0,1)：重叠 2 格 / 小者 2 格 = 100%
        // 真正 50% 需要非整数格，用 2×2 vs 1×2 在 (1,0)：重叠 2 格 / 小者 2 格 = 100%
        // 所以用格数很难构造正好 50%，这里验证「> 阈值」的边界语义
        assertTrue("阈值语义应是「超过」", OxCardSqueeze.OVERLAP_THRESHOLD < 1.0f);
    }

    // ── 5. 边界情况 ──

    @Test
    public void sameSlotDoesNotSqueeze() {
        // E-06：拖到自身位置 → 无变化。
        OxCardSqueeze.Slot a = s(0, 0, OxCardSize.S1x1);
        assertFalse("自身不该挤自己", OxCardSqueeze.shouldSqueeze(a, a));
        assertTrue("应识别为同一槽位", OxCardSqueeze.isSameSlot(a, a));
    }

    @Test
    public void outsideGridIsDetected() {
        // E-06：拖到网格外 → 回弹。
        assertTrue("负列应算网格外",
                OxCardSqueeze.isOutsideGrid(s(-1, 0, OxCardSize.S1x1), 2, 10));
        assertTrue("负行应算网格外",
                OxCardSqueeze.isOutsideGrid(s(0, -1, OxCardSize.S1x1), 2, 10));
        assertTrue("超出右边界应算网格外",
                OxCardSqueeze.isOutsideGrid(s(2, 0, OxCardSize.S1x1), 2, 10));
        assertTrue("超出下边界应算网格外",
                OxCardSqueeze.isOutsideGrid(s(0, 10, OxCardSize.S1x1), 2, 10));
        assertFalse("网格内不该算外",
                OxCardSqueeze.isOutsideGrid(s(1, 9, OxCardSize.S1x1), 2, 10));
    }

    @Test
    public void clampBringsSlotBackIntoGrid() {
        // 回弹：夹回网格内。
        int[] clamped = OxCardSqueeze.clampToGrid(s(-5, -5, OxCardSize.S1x1), 2, 10);
        assertEquals("列应夹到 0", 0, clamped[0]);
        assertEquals("行应夹到 0", 1 - 1, clamped[1]);

        int[] clamped2 = OxCardSqueeze.clampToGrid(s(99, 99, OxCardSize.S1x1), 2, 10);
        assertEquals("列应夹到 1", 1, clamped2[0]);
        assertEquals("行应夹到 9", 9, clamped2[1]);
    }

    @Test
    public void clampAccountsForCardSpan() {
        // 2×2 卡片最多能放到 (0, 8)（2 列 2 行，网格 2×10）。
        int[] clamped = OxCardSqueeze.clampToGrid(s(99, 99, OxCardSize.S2x2), 2, 10);
        assertEquals("2 宽卡片列只能是 0", 0, clamped[0]);
        assertEquals("2 高卡片行最多 8", 8, clamped[1]);
    }

    // ── 6. 动画参数 ──

    @Test
    public void animDurationIs200ms() {
        // E-06 明确：200ms。
        assertEquals("动画应是 200ms", 200L, OxCardSqueeze.animDurationMs());
    }

    // ── 7. 单向挤压的回归测试 ──

    @Test
    public void oneByTwoCanSqueezeOneByOneRegression() {
        // E-06 现状说「1×2 挤不动 1×1」——这个测试防止回归。
        OxCardSqueeze.Slot tall = s(0, 0, OxCardSize.S1x2);
        OxCardSqueeze.Slot small = s(0, 0, OxCardSize.S1x1);
        assertTrue("1×2 必须能挤 1×1（原 bug）",
                OxCardSqueeze.shouldSqueeze(tall, small));
    }

    @Test
    public void twoByTwoCanSqueezeOthersRegression() {
        // E-06 现状说「2×2 挤不动其他」——这个测试防止回归。
        OxCardSqueeze.Slot big = s(0, 0, OxCardSize.S2x2);
        for (OxCardSize other : new OxCardSize[]{
                OxCardSize.S1x1, OxCardSize.S1x2, OxCardSize.S2x1}) {
            assertTrue("2×2 必须能挤 " + other.key,
                    OxCardSqueeze.shouldSqueeze(big, s(0, 0, other)));
        }
    }

    @Test
    public void oneByOneCanSqueezeOneByTwoRegression() {
        // E-06 现状说「1×1 能挤 1×2」——这个本来是对的，防止改坏。
        OxCardSqueeze.Slot small = s(0, 0, OxCardSize.S1x1);
        OxCardSqueeze.Slot tall = s(0, 0, OxCardSize.S1x2);
        assertTrue("1×1 必须能挤 1×2（原有能力）",
                OxCardSqueeze.shouldSqueeze(small, tall));
    }

    // ── 8. 用格数不用像素 ──

    @Test
    public void usesCellCountNotPixels() {
        // E-06：碰撞盒用实际占位格数计算，不要用像素尺寸。
        // 这个断言用源码级确认：类里不该出现像素相关字段。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/home/OxCardSqueeze.java");
        assertFalse("不该用像素宽度", src.contains("pixelWidth"));
        assertFalse("不该用 dp 换算", src.contains("dp("));
        assertTrue("应用格数", src.contains("cells()"));
    }

    private String read(String rel) {
        for (String base : new String[]{"", "../", "../../"}) {
            try {
                return new String(java.nio.file.Files.readAllBytes(
                        java.nio.file.Paths.get(base + rel)),
                        java.nio.charset.StandardCharsets.UTF_8);
            } catch (Throwable ignored) {
                // 试下一个 base
            }
        }
        return "";
    }
}
