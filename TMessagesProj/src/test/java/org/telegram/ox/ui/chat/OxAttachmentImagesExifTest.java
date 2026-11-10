package org.telegram.ox.ui.chat;

import org.junit.Test;

import static org.junit.Assert.*;

/**
 * 8 种 EXIF 方向映射（D04.4）。
 *
 * <p>映射藏在 androidx 的 {@code getRotationDegrees()/isFlipped()} 里，
 * 抽成 {@link OxAttachmentImages#exifTransform(int)} 才能测。
 *
 * <p>关键点：5 和 7 的旋转是「翻转之后」的坐标系里算的，所以 5 是 270°、
 * 7 是 90°，跟不看翻转时的标准表相反。用矩阵验过与手写
 * {@code setRotate(90)+postScale(-1,1)} 等价。
 */
public class OxAttachmentImagesExifTest {

    private static void assertTransform(int orientation, int rotation, boolean flipped) {
        int[] t = OxAttachmentImages.exifTransform(orientation);
        assertEquals("orientation " + orientation + " 的旋转角度", rotation, t[0]);
        assertEquals("orientation " + orientation + " 的翻转", flipped ? 1 : 0, t[1]);
    }

    /** 1 = 正常：不转不翻。 */
    @Test public void normal() { assertTransform(1, 0, false); }

    /** 2 = 水平镜像：只翻不转。 */
    @Test public void horizontalFlip() { assertTransform(2, 0, true); }

    /** 3 = 旋转 180：只转不翻。 */
    @Test public void rotate180() { assertTransform(3, 180, false); }

    /** 4 = 垂直镜像：转 180 + 翻。 */
    @Test public void verticalFlip() { assertTransform(4, 180, true); }

    /** 5 = 转置：270° + 翻（翻转后坐标系）。 */
    @Test public void transpose() { assertTransform(5, 270, true); }

    /** 6 = 顺时针 90：只转不翻。 */
    @Test public void rotate90() { assertTransform(6, 90, false); }

    /** 7 = transverse：90° + 翻（翻转后坐标系）。 */
    @Test public void transverse() { assertTransform(7, 90, true); }

    /** 8 = 逆时针 90：只转不翻。 */
    @Test public void rotate270() { assertTransform(8, 270, false); }

    /** 非法值（0、9、-1、999）当正常处理，不崩。 */
    @Test public void invalidOrientationsFallBackToNormal() {
        for (int bad : new int[]{0, 9, -1, 999, Integer.MIN_VALUE}) {
            assertTransform(bad, 0, false);
        }
    }

    /** 翻转的只有 2/4/5/7 —— 其余都不翻。 */
    @Test public void onlyOrientations2_4_5_7Flip() {
        for (int o = 1; o <= 8; o++) {
            boolean expected = (o == 2 || o == 4 || o == 5 || o == 7);
            assertEquals("orientation " + o + " 是否翻转", expected,
                    OxAttachmentImages.exifTransform(o)[1] != 0);
        }
    }

    /** 旋转角度只可能是 0/90/180/270，不会出现别的值。 */
    @Test public void rotationIsAlwaysRightAngle() {
        for (int o = 0; o <= 9; o++) {
            int r = OxAttachmentImages.exifTransform(o)[0];
            assertTrue("orientation " + o + " 的旋转 " + r + " 应是 0/90/180/270",
                    r == 0 || r == 90 || r == 180 || r == 270);
        }
    }

    /**
     * 5 和 7 的旋转值必须交换过：不看翻转的标准表里 5 是 90°、7 是 270°，
     * 但翻转先做，所以这里 5 是 270°、7 是 90°。
     */
    @Test public void transposeAndTransverseAreSwappedByFlipOrder() {
        assertEquals("5 应是 270 而非标准表的 90", 270, OxAttachmentImages.exifTransform(5)[0]);
        assertEquals("7 应是 90 而非标准表的 270", 90, OxAttachmentImages.exifTransform(7)[0]);
    }
}
