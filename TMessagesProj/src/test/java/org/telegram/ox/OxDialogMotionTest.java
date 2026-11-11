package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import org.junit.Test;
import org.telegram.ox.ui.motion.OxMotion;

/**
 * J-04：弹窗进场/退场动画统一。
 *
 * <p>中心弹窗：进场 scale 0.92→1.0 + alpha 0→1，280ms；退场 scale 1.0→0.95，200ms。
 * 底部 sheet：进场 translationY 100%→0，300ms；退场 0→100%，250ms。
 * 关键：进场比退场慢。
 */
public class OxDialogMotionTest {

    @Test
    public void dialogInIs280ms() {
        assertEquals(280L, OxMotion.DIALOG_IN_MS);
    }

    @Test
    public void dialogOutIs200ms() {
        assertEquals(200L, OxMotion.DIALOG_OUT_MS);
    }

    @Test
    public void dialogInSlowerThanOut() {
        // J-04 明确：进场比退场慢，这是大厂惯例。
        assertTrue("进场应比退场慢",
                OxMotion.DIALOG_IN_MS > OxMotion.DIALOG_OUT_MS);
    }

    @Test
    public void dialogFromScaleIsPointNineTwo() {
        assertEquals(0.92f, OxMotion.DIALOG_FROM_SCALE, 0.001f);
    }

    @Test
    public void dialogOutScaleIsPointNineFive() {
        // J-04：退场缩到 0.95，不是回到 0.92。
        assertEquals(0.95f, OxMotion.DIALOG_OUT_SCALE, 0.001f);
        assertTrue("退场缩放应比进场浅",
                OxMotion.DIALOG_OUT_SCALE > OxMotion.DIALOG_FROM_SCALE);
    }

    @Test
    public void sheetInIs300ms() {
        assertEquals(300L, OxMotion.SHEET_IN_MS);
    }

    @Test
    public void sheetOutIs250ms() {
        assertEquals(250L, OxMotion.SHEET_OUT_MS);
    }

    @Test
    public void sheetInSlowerThanOut() {
        assertTrue("sheet 进场应比退场慢",
                OxMotion.SHEET_IN_MS > OxMotion.SHEET_OUT_MS);
    }

    @Test
    public void dialogInUsesSpringEasing() {
        // J-04：进场用 OvershootInterpolator(1.1)。
        String s = read("ui/motion/OxMotion.java");
        int at = s.indexOf("public static void dialogIn(");
        String body = s.substring(at, Math.min(at + 600, s.length()));
        assertTrue("dialogIn 应用 spring", body.contains("easing(\"spring\")"));
        assertTrue("dialogIn 应用 DIALOG_IN_MS", body.contains("DIALOG_IN_MS"));
    }

    @Test
    public void dialogOutUsesAccelerateEasing() {
        String s = read("ui/motion/OxMotion.java");
        int at = s.indexOf("public static void dialogOut(");
        String body = s.substring(at, Math.min(at + 700, s.length()));
        assertTrue("dialogOut 应用 accelerate", body.contains("easing(\"accelerate\")"));
        assertTrue("dialogOut 应用 DIALOG_OUT_MS", body.contains("DIALOG_OUT_MS"));
        assertTrue("dialogOut 应用 DIALOG_OUT_SCALE", body.contains("DIALOG_OUT_SCALE"));
    }

    @Test
    public void sheetInSlidesFromBottom() {
        // J-04：sheet 是 translationY 100%→0，不是缩放。
        String s = read("ui/motion/OxMotion.java");
        int at = s.indexOf("public static void sheetIn(");
        String body = s.substring(at, Math.min(at + 800, s.length()));
        assertTrue("应设 translationY 起点", body.contains("setTranslationY(h)"));
        assertTrue("应滑到 0", body.contains("translationY(0f)"));
        assertTrue("应用 SHEET_IN_MS", body.contains("SHEET_IN_MS"));
    }

    @Test
    public void sheetOutSlidesToBottom() {
        String s = read("ui/motion/OxMotion.java");
        int at = s.indexOf("public static void sheetOut(");
        String body = s.substring(at, Math.min(at + 800, s.length()));
        assertTrue("应滑回底部", body.contains("translationY(h)"));
        assertTrue("应用 SHEET_OUT_MS", body.contains("SHEET_OUT_MS"));
    }

    @Test
    public void sheetUsesSlideNotFade() {
        // 原来 sheet 用 fadeSlideIn，J-04 要求改成滑入。
        String s = read("ui/component/OxDialog.java");
        int at = s.indexOf("public static void sheet(");
        String body = s.substring(at, Math.min(at + 6000, s.length()));
        assertTrue("sheet 应用 sheetIn", body.contains("OxMotion.sheetIn(col)"));
        assertTrue("sheet 不该再用 fadeSlideIn", !body.contains("fadeSlideIn"));
    }

    @Test
    public void sheetDismissUsesSheetOut() {
        String s = read("ui/component/OxDialog.java");
        assertTrue("应有 dismissSheetWithAnim", s.contains("dismissSheetWithAnim"));
        assertTrue("onPick 应走 sheet 退场",
                s.contains("dismissSheetWithAnim(col, dialog, () -> onPick.onIndex(idx))"));
        assertTrue("取消按钮应走 sheet 退场",
                s.contains("cancel.setOnClickListener(v -> dismissSheetWithAnim(col, dialog))"));
    }

    @Test
    public void reducedMotionRespected() {
        // 无障碍「减少动态效果」时不播动画。
        String s = read("ui/motion/OxMotion.java");
        int at = s.indexOf("public static void dialogIn(");
        String body = s.substring(at, Math.min(at + 600, s.length()));
        assertTrue("应尊重 reduced()", body.contains("reduced() ? 0L"));
    }

    private String read(String rel) {
        try {
            return new String(java.nio.file.Files.readAllBytes(
                    java.nio.file.Paths.get("src/main/java/org/telegram/ox/" + rel)),
                    java.nio.charset.StandardCharsets.UTF_8);
        } catch (Throwable t) {
            return "";
        }
    }
}
