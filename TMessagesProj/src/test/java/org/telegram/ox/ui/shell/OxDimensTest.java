package org.telegram.ox.ui.shell;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/** G-14：圆角阶梯的取值与收敛规则。 */
public class OxDimensTest {

    @Test
    public void tokenValuesMatchSpec() {
        // G-14 定的五档。
        assertEquals(4f, OxDimens.R_HAIR, 0f);
        assertEquals(8f, OxDimens.R_SMALL, 0f);
        assertEquals(16f, OxDimens.R_CARD, 0f);
        assertEquals(28f, OxDimens.R_PILL, 0f);
        assertEquals(999f, OxDimens.R_CIRCLE, 0f);
    }

    @Test
    public void tokensAreStrictlyIncreasing() {
        // 阶梯必须单调递增，否则 snap() 的区间判断会错。
        assertTrue(OxDimens.R_HAIR < OxDimens.R_SMALL);
        assertTrue(OxDimens.R_SMALL < OxDimens.R_CARD);
        assertTrue(OxDimens.R_CARD < OxDimens.R_PILL);
        assertTrue(OxDimens.R_PILL < OxDimens.R_CIRCLE);
    }

    @Test
    public void snapCollapsesLegacyValues() {
        // 迁移前散落的 3/6/12/14/18/20 都要收敛到最近的档。
        assertEquals(OxDimens.R_HAIR, OxDimens.snap(3f), 0f);
        assertEquals(OxDimens.R_HAIR, OxDimens.snap(6f), 0f);
        assertEquals(OxDimens.R_SMALL, OxDimens.snap(9f), 0f);
        assertEquals(OxDimens.R_SMALL, OxDimens.snap(10f), 0f);
        assertEquals(OxDimens.R_SMALL, OxDimens.snap(12f), 0f);
        assertEquals(OxDimens.R_CARD, OxDimens.snap(14f), 0f);
        assertEquals(OxDimens.R_CARD, OxDimens.snap(18f), 0f);
        assertEquals(OxDimens.R_CARD, OxDimens.snap(20f), 0f);
        assertEquals(OxDimens.R_PILL, OxDimens.snap(21f), 0f);
        assertEquals(OxDimens.R_PILL, OxDimens.snap(24f), 0f);
        assertEquals(OxDimens.R_PILL, OxDimens.snap(30f), 0f);
    }

    @Test
    public void snapKeepsTokenValues() {
        // 已经是 token 的值不能被改。
        assertEquals(OxDimens.R_HAIR, OxDimens.snap(OxDimens.R_HAIR), 0f);
        assertEquals(OxDimens.R_SMALL, OxDimens.snap(OxDimens.R_SMALL), 0f);
        assertEquals(OxDimens.R_CARD, OxDimens.snap(OxDimens.R_CARD), 0f);
        assertEquals(OxDimens.R_PILL, OxDimens.snap(OxDimens.R_PILL), 0f);
    }

    @Test
    public void bubbleRadiiHasSharpTopLeft() {
        // G-14：用户气泡左上角 4dp，其余 16dp。
        float[] r = OxDimens.bubbleRadii(1f);
        assertEquals(8, r.length);
        assertEquals(OxDimens.R_HAIR, r[0], 0f);   // 左上 x
        assertEquals(OxDimens.R_HAIR, r[1], 0f);   // 左上 y
        assertEquals(OxDimens.R_CARD, r[2], 0f);   // 右上
        assertEquals(OxDimens.R_CARD, r[4], 0f);   // 右下
        assertEquals(OxDimens.R_CARD, r[6], 0f);   // 左下
    }

    @Test
    public void bubbleRadiiScalesWithDensity() {
        float[] r1 = OxDimens.bubbleRadii(1f);
        float[] r2 = OxDimens.bubbleRadii(2f);
        assertEquals(r1[0] * 2f, r2[0], 0.01f);
        assertEquals(r1[2] * 2f, r2[2], 0.01f);
    }

    @Test
    public void allCornersIsUniform() {
        float[] r = OxDimens.allCorners(OxDimens.R_CARD, 1f);
        assertEquals(8, r.length);
        for (float v : r) assertEquals(OxDimens.R_CARD, v, 0f);
    }
}
