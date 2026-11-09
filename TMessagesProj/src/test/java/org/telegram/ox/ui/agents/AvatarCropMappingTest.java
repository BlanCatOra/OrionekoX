package org.telegram.ox.ui.agents;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * 头像裁切框到原图坐标的映射（E01）。
 *
 * <p>E01 要求「选择图片后支持裁切、缩放和保存」。裁切页用
 * OxCropHandlesView 拿用户拖的框，再映射回原图像素去裁。
 *
 * <p>这段映射最容易出错：FIT_CENTER 会留黑边，偏移方向搞反就裁错位置；
 * 缩放比例算错就裁错大小；不钳制就越界崩。模拟器上选图链路不可靠，
 * 靠真机验不出来，所以把算法抽成静态方法用单测钉住。
 */
public class AvatarCropMappingTest {

    /** 正方形图 + 正方形 View：框居中占 80%，映射回原图也应是居中的 80%。 */
    @Test
    public void squareImageInSquareView() {
        // View 1000x1000，图 400x400，FIT_CENTER 后正好铺满，无黑边。
        float[] box = {100, 100, 900, 900};   // 80%
        int[] r = OxAgentsActivity.mapCropToImage(box, 1000f, 1000f, 400, 400);
        assertEquals("x", 40, r[0]);
        assertEquals("y", 40, r[1]);
        assertEquals("w", 320, r[2]);
        assertEquals("h", 320, r[3]);
    }

    /** 宽图 + 方形 View：左右铺满、上下留黑边，映射要减掉上下偏移。 */
    @Test
    public void wideImageHasVerticalLetterbox() {
        // View 1000x1000，图 800x400 → scale=1.25，显示 1000x500，上下各留 250。
        float[] box = {0, 250, 1000, 750};    // 正好框住图片区域
        int[] r = OxAgentsActivity.mapCropToImage(box, 1000f, 1000f, 800, 400);
        assertEquals("x 应为 0", 0, r[0]);
        assertEquals("y 应为 0", 0, r[1]);
        assertEquals("w 应为整宽", 800, r[2]);
        assertEquals("h 应为整高", 400, r[3]);
    }

    /** 高图 + 方形 View：上下铺满、左右留黑边。 */
    @Test
    public void tallImageHasHorizontalLetterbox() {
        // View 1000x1000，图 400x800 → scale=1.25，显示 500x1000，左右各留 250。
        float[] box = {250, 0, 750, 1000};
        int[] r = OxAgentsActivity.mapCropToImage(box, 1000f, 1000f, 400, 800);
        assertEquals("x", 0, r[0]);
        assertEquals("y", 0, r[1]);
        assertEquals("w", 400, r[2]);
        assertEquals("h", 800, r[3]);
    }

    /** 框超出图片区域时钳制在原图内，不越界。 */
    @Test
    public void boxOutsideImageIsClamped() {
        // 框从 -100 到 1200，远大于 View。
        float[] box = {-100, -100, 1200, 1200};
        int[] r = OxAgentsActivity.mapCropToImage(box, 1000f, 1000f, 400, 400);
        assertTrue("x 不小于 0", r[0] >= 0);
        assertTrue("y 不小于 0", r[1] >= 0);
        assertTrue("w 不超过原图宽", r[0] + r[2] <= 400);
        assertTrue("h 不超过原图高", r[1] + r[3] <= 400);
    }

    /** 极小框至少裁 1 像素，不产生 0 宽高（createBitmap 会崩）。 */
    @Test
    public void tinyBoxStillProducesOnePixel() {
        float[] box = {500, 500, 500.5f, 500.5f};
        int[] r = OxAgentsActivity.mapCropToImage(box, 1000f, 1000f, 400, 400);
        assertTrue("w 至少 1", r[2] >= 1);
        assertTrue("h 至少 1", r[3] >= 1);
    }

    /** 非法尺寸（0 或负）返回安全的 1x1，不抛。 */
    @Test
    public void invalidDimensionsReturnSafeDefault() {
        float[] box = {0, 0, 10, 10};
        int[] zeroView = OxAgentsActivity.mapCropToImage(box, 0f, 0f, 400, 400);
        assertEquals(1, zeroView[2]);
        assertEquals(1, zeroView[3]);
        int[] zeroImage = OxAgentsActivity.mapCropToImage(box, 1000f, 1000f, 0, 0);
        assertEquals(1, zeroImage[2]);
        assertEquals(1, zeroImage[3]);
    }

    /** 裁切结果的宽高比跟框的宽高比一致（缩放不改变比例）。 */
    @Test
    public void aspectRatioIsPreserved() {
        // 框 400x200（2:1），图 800x800。
        float[] box = {300, 400, 700, 600};
        int[] r = OxAgentsActivity.mapCropToImage(box, 1000f, 1000f, 800, 800);
        float boxRatio = 400f / 200f;
        float outRatio = (float) r[2] / r[3];
        assertTrue("比例应接近 2:1，实际 " + outRatio,
                Math.abs(boxRatio - outRatio) < 0.05f);
    }
}
