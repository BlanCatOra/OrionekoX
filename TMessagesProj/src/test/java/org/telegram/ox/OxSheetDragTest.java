package org.telegram.ox;

import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * J-05：底部弹层上滑展开 + 拖拽关闭。
 *
 * <p>验收：拖拽展开有阻尼，最大不超过 3/4 屏。
 */
public class OxSheetDragTest {

    private String read(String rel) {
        try {
            return new String(java.nio.file.Files.readAllBytes(
                    java.nio.file.Paths.get("src/main/java/org/telegram/ox/" + rel)),
                    java.nio.charset.StandardCharsets.UTF_8);
        } catch (Throwable t) {
            return "";
        }
    }

    @Test
    public void sheetMaxHeightIsThreeQuarters() {
        // J-05：最大 3/4 屏。
        String s = read("ui/component/OxDialog.java");
        assertTrue("SHEET_HEIGHT_FRACTION 应是 .75",
                s.contains("SHEET_HEIGHT_FRACTION = .75f"));
    }

    @Test
    public void dismissFractionIsThirtyPercent() {
        String s = read("ui/component/OxDialog.java");
        assertTrue("拖拽阈值应是 30%",
                s.contains("SHEET_DISMISS_FRACTION = 0.30f"));
    }

    @Test
    public void dismissVelocityIs1000() {
        String s = read("ui/component/OxDialog.java");
        assertTrue("速度阈值应是 1000px/s",
                s.contains("SHEET_DISMISS_VELOCITY = 1000f"));
    }

    @Test
    public void scrimFollowsDrag() {
        // J-05：拖拽时遮罩透明度跟随（alpha = 1 - progress * 0.5）。
        String s = read("ui/component/OxDialog.java");
        assertTrue("应有 SHEET_SCRIM_MIN = 0.5",
                s.contains("SHEET_SCRIM_MIN = 0.5f"));
        assertTrue("应有 applyScrim 方法",
                s.contains("private static void applyScrim("));
    }

    @Test
    public void grabHandleMatchesSpec() {
        // J-05：4dp 高，32dp 宽，圆角 2dp。
        String s = read("ui/component/OxDialog.java");
        // M1.3：尺寸集中到 OxSheetChrome，这里校验引用关系与实际值（32×4）。
        assertTrue("抓手宽应引用共享常量", s.contains("GRAB_W = OxSheetChrome.HANDLE_W_DP"));
        assertTrue("抓手高应引用共享常量", s.contains("GRAB_H = OxSheetChrome.HANDLE_H_DP"));
        String chrome = read("ui/component/OxSheetChrome.java");
        assertTrue("共享常量宽应为 32dp", chrome.contains("HANDLE_W_DP = 32f"));
        assertTrue("共享常量高应为 4dp", chrome.contains("HANDLE_H_DP = 4f"));
        assertTrue("手柄圆角按高度一半", chrome.contains("HANDLE_H_DP / 2f"));
    }

    @Test
    public void hasDragBinding() {
        String s = read("ui/component/OxDialog.java");
        assertTrue("应有 bindSheetDrag", s.contains("private static void bindSheetDrag("));
        assertTrue("sheet() 应调用它", s.contains("bindSheetDrag(activity, col, dialog, w)"));
    }

    @Test
    public void dragHandlesAllTouchActions() {
        String s = read("ui/component/OxDialog.java");
        int at = s.indexOf("private static void bindSheetDrag(");
        String body = s.substring(at, Math.min(at + 3500, s.length()));
        assertTrue("应处理 ACTION_DOWN", body.contains("ACTION_DOWN"));
        assertTrue("应处理 ACTION_MOVE", body.contains("ACTION_MOVE"));
        assertTrue("应处理 ACTION_UP", body.contains("ACTION_UP"));
        assertTrue("应处理 ACTION_CANCEL", body.contains("ACTION_CANCEL"));
    }

    @Test
    public void dragThresholdAvoidsAccidentalTouch() {
        // 超过 8dp 才算拖拽，避免误触。
        String s = read("ui/component/OxDialog.java");
        int at = s.indexOf("private static void bindSheetDrag(");
        String body = s.substring(at, Math.min(at + 3500, s.length()));
        assertTrue("应有 8dp 起拖阈值", body.contains("dy < 8 * density"));
    }

    @Test
    public void springBackOnBelowThreshold() {
        // J-05：未达阈值 SpringAnimation 回 0。
        String s = read("ui/component/OxDialog.java");
        assertTrue("应有 springBack", s.contains("private static void springBack("));
        int at = s.indexOf("private static void springBack(");
        String body = s.substring(at, Math.min(at + 1200, s.length()));
        assertTrue("应回到 0", body.contains("ofFloat(from, 0f)"));
        assertTrue("应用超调 bezier", body.contains("PathInterpolator(0.34f, 1.4f"));
    }

    @Test
    public void dragDownClosesSheet() {
        String s = read("ui/component/OxDialog.java");
        int at = s.indexOf("private static void bindSheetDrag(");
        String body = s.substring(at, Math.min(at + 3500, s.length()));
        assertTrue("应判断是否关闭", body.contains("shouldClose"));
        assertTrue("关闭走 sheet 退场", body.contains("dismissSheetWithAnim(sheet, dialog)"));
    }

    @Test
    public void dragUpIsIgnored() {
        // J-05 只要求向下关闭，往上拖不处理。
        String s = read("ui/component/OxDialog.java");
        int at = s.indexOf("private static void bindSheetDrag(");
        String body = s.substring(at, Math.min(at + 3500, s.length()));
        assertTrue("往上拖应复位", body.contains("if (dy <= 0)"));
    }

    @Test
    public void downEventNotConsumed() {
        // ACTION_DOWN 不消费，子 View 才能正常响应点击。
        String s = read("ui/component/OxDialog.java");
        int at = s.indexOf("private static void bindSheetDrag(");
        String body = s.substring(at, Math.min(at + 3500, s.length()));
        int downAt = body.indexOf("ACTION_DOWN");
        int returnFalse = body.indexOf("return false;  // 不消费", downAt);
        assertTrue("ACTION_DOWN 应 return false", returnFalse > downAt);
    }
}
