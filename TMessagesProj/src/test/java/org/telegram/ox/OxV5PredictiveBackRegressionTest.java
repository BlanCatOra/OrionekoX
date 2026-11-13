package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import org.junit.Test;
import org.telegram.ox.ui.shell.OxPredictiveBack;

/**
 * M2.11：预测性返回的进度换算。
 *
 * <p>提交与否由系统回调决定，这里只钉住「进度 → 位移/缩放/透明度」的换算：
 * 进度必须夹在 0..1、边界处不越界、回滑到 0 能回到原位。
 */
public class OxV5PredictiveBackRegressionTest {

    @Test
    public void progressIsClampedToUnitRange() {
        assertEquals(0f, OxPredictiveBack.clampProgress(-3f), 0f);
        assertEquals(0f, OxPredictiveBack.clampProgress(0f), 0f);
        assertEquals(0.5f, OxPredictiveBack.clampProgress(0.5f), 0f);
        assertEquals(1f, OxPredictiveBack.clampProgress(1f), 0f);
        assertEquals(1f, OxPredictiveBack.clampProgress(2f), 0f);
    }

    @Test
    public void zeroProgressMeansOriginalState() {
        int width = 1080;
        assertEquals(0f, OxPredictiveBack.translationFor(0f, width), 0.001f);
        assertEquals(1f, OxPredictiveBack.scaleFor(0f), 0.001f);
        assertEquals(1f, OxPredictiveBack.alphaFor(0f), 0.001f);
    }

    @Test
    public void fullProgressMovesRightWithoutLeavingScreen() {
        int width = 1080;
        float tx = OxPredictiveBack.translationFor(1f, width);
        assertTrue("位移应为屏宽的一小段，而不是整页飞出", tx > 0 && tx < width * 0.25f);
        assertEquals(OxPredictiveBack.MIN_SCALE, OxPredictiveBack.scaleFor(1f), 0.001f);
        assertEquals(OxPredictiveBack.MIN_ALPHA, OxPredictiveBack.alphaFor(1f), 0.001f);
        assertTrue(OxPredictiveBack.scaleFor(1f) > 0.9f);
        assertTrue(OxPredictiveBack.alphaFor(1f) > 0.8f);
    }

    @Test
    public void progressIsMonotonic() {
        float lastTx = -1f, lastScale = 2f;
        for (int i = 0; i <= 10; i++) {
            float p = i / 10f;
            float tx = OxPredictiveBack.translationFor(p, 1080);
            float scale = OxPredictiveBack.scaleFor(p);
            assertTrue("位移随进度单调增加", tx >= lastTx);
            assertTrue("缩放随进度单调减小", scale <= lastScale + 0.0001f);
            lastTx = tx;
            lastScale = scale;
        }
    }

    @Test
    public void outOfRangeProgressIsSafe() {
        // 系统回收/异常事件可能给出越界值，不能把页面移出屏幕或缩成负值。
        assertTrue(OxPredictiveBack.translationFor(9f, 1080) == OxPredictiveBack.translationFor(1f, 1080));
        assertTrue(OxPredictiveBack.scaleFor(9f) == OxPredictiveBack.scaleFor(1f));
        assertTrue(OxPredictiveBack.alphaFor(-4f) == OxPredictiveBack.alphaFor(0f));
    }
}
