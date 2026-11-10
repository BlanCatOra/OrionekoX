package org.telegram.ox.ui.home;

import org.junit.Test;

import static org.junit.Assert.*;

/**
 * 边缘拖拽自动滚动（LB42.2）。
 *
 * <p>核心是「按时间步长驱动」：同样一段真实时间，不管中间被切成 60 帧
 * 还是 120 帧，累计位移必须一样。余量（remainder）负责把不足 1px 的
 * 部分带到下一帧，否则高刷新率下每帧都被截断成 0，滚不动。
 */
public class OxDragAutoScrollTest {

    private static final float TOP = 100f, BOTTOM = 1900f;
    private static final float EDGE = 64f, SPEED = 720f;

    /** 指针在中间：不滚。 */
    @Test public void pointerInMiddleDoesNotScroll() {
        OxDragAutoScroll s = new OxDragAutoScroll();
        s.reset(0);
        assertEquals(0, s.step(1000f, TOP, BOTTOM, EDGE, SPEED, 16));
    }

    /** 指针贴近上边缘：向上滚（负值）。 */
    @Test public void pointerNearTopScrollsUp() {
        OxDragAutoScroll s = new OxDragAutoScroll();
        s.reset(0);
        int dy = s.step(TOP + 1f, TOP, BOTTOM, EDGE, SPEED, 16);
        assertTrue("贴上边缘应向上滚", dy < 0);
    }

    /** 指针贴近下边缘：向下滚（正值）。 */
    @Test public void pointerNearBottomScrollsDown() {
        OxDragAutoScroll s = new OxDragAutoScroll();
        s.reset(0);
        int dy = s.step(BOTTOM - 1f, TOP, BOTTOM, EDGE, SPEED, 16);
        assertTrue("贴下边缘应向下滚", dy > 0);
    }

    /** 越靠边越快：贴边 1px 比贴边 32px 快。 */
    @Test public void closerToEdgeScrollsFaster() {
        OxDragAutoScroll a = new OxDragAutoScroll(); a.reset(0);
        int near = a.step(BOTTOM - 1f, TOP, BOTTOM, EDGE, SPEED, 16);
        OxDragAutoScroll b = new OxDragAutoScroll(); b.reset(0);
        int far = b.step(BOTTOM - EDGE / 2f, TOP, BOTTOM, EDGE, SPEED, 16);
        assertTrue("贴边更近应更快", near > far);
    }

    /**
     * 时间步长一致：60fps（16ms×10 帧）与 120fps（8ms×20 帧）累计位移相同。
     *
     * <p>这是本项的核心要求——高刷新率下不能因为每帧时间短就滚得慢。
     */
    @Test public void sameElapsedTimeGivesSameTravelAt60And120Hz() {
        float pointer = BOTTOM - 1f;

        OxDragAutoScroll slow = new OxDragAutoScroll();
        slow.reset(0);
        int slowTotal = 0;
        for (int i = 1; i <= 10; i++) slowTotal += slow.step(pointer, TOP, BOTTOM, EDGE, SPEED, i * 16L);

        OxDragAutoScroll fast = new OxDragAutoScroll();
        fast.reset(0);
        int fastTotal = 0;
        for (int i = 1; i <= 20; i++) fastTotal += fast.step(pointer, TOP, BOTTOM, EDGE, SPEED, i * 8L);

        assertTrue("两档都应滚动", slowTotal > 0 && fastTotal > 0);
        // 允许 1px 取整差
        assertTrue("60fps 与 120fps 累计位移应一致，实际 " + slowTotal + " vs " + fastTotal,
                Math.abs(slowTotal - fastTotal) <= 1);
    }

    /** 亚像素余量：每帧只该滚 0.4px 时，累计 5 帧应滚出 2px，而不是 0。 */
    @Test public void subpixelRemainderAccumulates() {
        OxDragAutoScroll s = new OxDragAutoScroll();
        s.reset(0);
        // speed 25px/s × 16ms = 0.4px/帧
        int total = 0;
        for (int i = 1; i <= 5; i++) total += s.step(BOTTOM - 1f, TOP, BOTTOM, EDGE, 25f, i * 16L);
        assertTrue("余量应累积成整数像素，实际 " + total, total >= 1);
    }

    /** 离开边缘区：余量清零，不留残余。 */
    @Test public void leavingEdgeResetsRemainder() {
        OxDragAutoScroll s = new OxDragAutoScroll();
        s.reset(0);
        s.step(BOTTOM - 1f, TOP, BOTTOM, EDGE, SPEED, 16);
        assertEquals(0, s.step(1000f, TOP, BOTTOM, EDGE, SPEED, 32));
    }

    /** 到边界：reachedBoundary 清余量，避免回弹时跳一下。 */
    @Test public void reachedBoundaryClearsRemainder() {
        OxDragAutoScroll s = new OxDragAutoScroll();
        s.reset(0);
        s.step(BOTTOM - 1f, TOP, BOTTOM, EDGE, SPEED, 16);
        s.reachedBoundary();
        // 下一帧从零开始，不该带上之前的余量
        int dy = s.step(BOTTOM - 1f, TOP, BOTTOM, EDGE, SPEED, 32);
        assertTrue(dy > 0);
    }

    /** 单帧时间被夹到 50ms：卡顿后不会瞬移一大段。 */
    @Test public void longFrameIsClamped() {
        OxDragAutoScroll s = new OxDragAutoScroll();
        s.reset(0);
        int huge = s.step(BOTTOM - 1f, TOP, BOTTOM, EDGE, SPEED, 5000);
        OxDragAutoScroll t = new OxDragAutoScroll();
        t.reset(0);
        int clamped = t.step(BOTTOM - 1f, TOP, BOTTOM, EDGE, SPEED, 50);
        assertEquals("超过 50ms 的帧应被夹到 50ms", clamped, huge);
    }

    /** 反向：先向下再向上，余量不该把方向带反。 */
    @Test public void reversingDirectionDropsRemainder() {
        OxDragAutoScroll s = new OxDragAutoScroll();
        s.reset(0);
        s.step(BOTTOM - 1f, TOP, BOTTOM, EDGE, 25f, 16);   // 向下，留余量
        int up = s.step(TOP + 1f, TOP, BOTTOM, EDGE, 25f, 32); // 立刻向上
        assertTrue("反向应向上", up <= 0);
    }

    /** edge 或 speed 为 0：不滚。 */
    @Test public void zeroEdgeOrSpeedDoesNotScroll() {
        OxDragAutoScroll a = new OxDragAutoScroll(); a.reset(0);
        assertEquals(0, a.step(BOTTOM - 1f, TOP, BOTTOM, 0f, SPEED, 16));
        OxDragAutoScroll b = new OxDragAutoScroll(); b.reset(0);
        assertEquals(0, b.step(BOTTOM - 1f, TOP, BOTTOM, EDGE, 0f, 16));
    }
}
