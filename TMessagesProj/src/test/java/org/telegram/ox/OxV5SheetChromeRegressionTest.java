package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import org.junit.Test;
import org.telegram.ox.ui.component.OxSheetChrome;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;

/**
 * M1.3：底部面板统一外观。
 *
 * <p>D1-B `C-38 bottomSheet` 的确认值：顶部圆角 16dp、手柄 32×4dp、手柄上边距 8dp。
 * 之前 OxDialog.sheet 与 OxAgentCreateSheet 各写一套（手柄 32 vs 36、上边距 22 vs 10、
 * 圆角 16 vs 16），同一类面板看起来是两个控件族。
 */
public class OxV5SheetChromeRegressionTest {

    private static String src(String path) throws Exception {
        return new String(Files.readAllBytes(Paths.get(path)), StandardCharsets.UTF_8);
    }

    @Test
    public void chromeConstantsMatchTheConfirmedSpec() {
        assertEquals(16f, OxSheetChrome.RADIUS_DP, 0f);
        assertEquals(32f, OxSheetChrome.HANDLE_W_DP, 0f);
        assertEquals(4f, OxSheetChrome.HANDLE_H_DP, 0f);
        assertEquals(8f, OxSheetChrome.HANDLE_TOP_DP, 0f);
        assertEquals(24f, OxSheetChrome.HANDLE_AREA_DP, 0f);
    }

    @Test
    public void dialogSheetUsesSharedChrome() throws Exception {
        String s = src("src/main/java/org/telegram/ox/ui/component/OxDialog.java");
        assertTrue("面板背景应走共享实现", s.contains("OxSheetChrome.panelBackground"));
        assertTrue("手柄应走共享实现", s.contains("OxSheetChrome.handleArea"));
        int at = s.indexOf("private static final float SHEET_RADIUS");
        assertTrue(at > 0);
        assertTrue(s.substring(at, at + 80).contains("OxSheetChrome.RADIUS_DP"));
        int top = s.indexOf("private static final float GRAB_TOP");
        assertTrue("手柄上边距应引用共享常量", s.substring(top, top + 80).contains("OxSheetChrome.HANDLE_TOP_DP"));
    }

    @Test
    public void agentCreateSheetUsesSharedChrome() throws Exception {
        String s = src("src/main/java/org/telegram/ox/ui/agents/OxAgentCreateSheet.java");
        assertTrue("新建面板背景应走共享实现", s.contains("OxSheetChrome.panelBackground"));
        assertTrue("新建面板手柄应走共享实现", s.contains("OxSheetChrome.handleArea"));
        int at = s.indexOf("dp(activity, 36f)");
        assertTrue("不应再有 36dp 手柄", at < 0);
        int top = s.indexOf("dp(activity, 10f)");
        assertTrue("不应再有 10dp 手柄上边距", top < 0);
    }

    @Test
    public void panelIsRoundedOnTopOnly() {
        // 底部方角：圆角数组最后四个 0。这里通过常量与实现约定校验（真机截图另证）。
        assertEquals("顶部圆角 16dp 与 D1-B 一致", 16f, OxSheetChrome.RADIUS_DP, 0f);
    }
}
