package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;
import java.util.ArrayList;
import java.util.List;

/**
 * D09=A / M1.5：行的箭头与操作语义。
 *
 * <p>约定：跳新页用 ›；本页弹选择器用「当前值 + ▾」；本页直接动作用着色文字、无箭头；
 * 纯状态行不可点、无箭头。之前设置子页里 30 多处都用了带 › 的通用行，
 * 选择器和直接动作看起来都像「会跳页」，点下去却是弹窗或立即执行。
 *
 * <p>这里直接扫源码钉住：非导航行不得再使用带箭头的 {@code row(...)}。
 */
public class OxV5RowSemanticRegressionTest {

    private static String src(String path) throws Exception {
        return new String(Files.readAllBytes(Paths.get(path)), StandardCharsets.UTF_8);
    }

    @Test
    public void nonNavigationRowsDoNotUseChevronRow() throws Exception {
        String s = src("src/main/java/org/telegram/ox/ui/settings/OxSettingsSubActivity.java");
        List<String> bad = new ArrayList<>();
        int idx = 0;
        while (true) {
            int at = s.indexOf("row(", idx);
            if (at < 0) break;
            // 跳过 rowInternal / pickerRow / actionRow / statusRow 等定义与调用
            if (at >= 3 && Character.isLetterOrDigit(s.charAt(at - 1))) { idx = at + 4; continue; }
            String before = s.substring(Math.max(0, at - 80), at);
            if (before.contains("private View row") || before.contains("private LinearLayout row")
                    || s.substring(at, Math.min(s.length(), at + 40)).contains("String label")) {
                idx = at + 4;
                continue;
            }
            int depth = 0;
            int i = at + 3;
            while (i < s.length()) {
                char c = s.charAt(i);
                if (c == '(') depth++;
                else if (c == ')') {
                    depth--;
                    if (depth == 0) { i++; break; }
                }
                i++;
            }
            String call = s.substring(at, i);
            if (!call.contains("startActivity") && !call.contains("Intent(")) {
                bad.add(call.replaceAll("\\s+", " ").substring(0, Math.min(90, call.length())));
            }
            idx = i;
        }
        assertTrue("非导航行仍在用带 › 的 row()：" + bad, bad.isEmpty());
    }

    @Test
    public void semanticHelpersExist() throws Exception {
        String s = src("src/main/java/org/telegram/ox/ui/settings/OxSettingsSubActivity.java");
        assertTrue(s.contains("MODE_NAV"));
        assertTrue(s.contains("MODE_PICKER"));
        assertTrue(s.contains("MODE_ACTION"));
        assertTrue("页内选择器要显示 ▾", s.contains("\\u25be"));
        int statusAt = s.indexOf("private View statusRowInternal");
        assertTrue("状态行实现应存在", statusAt > 0);
        String statusBody = s.substring(statusAt, Math.min(s.length(), statusAt + 900));
        assertTrue("状态行必须显式不可点", statusBody.contains("setClickable(false)"));
    }

    @Test
    public void sharedRowsKeepTheirOwnSemantics() throws Exception {
        String s = src("src/main/java/org/telegram/ox/ui/settings/OxRows.java");
        assertTrue("pickerRow 显示 ▾", s.contains("pickerRow"));
        assertTrue(s.contains("\\u25be"));
        assertTrue("actionRow 不加箭头", s.contains("actionRow"));
    }

    @Test
    public void sharedSemanticRowsAreUsedElsewhere() throws Exception {
        // 其他页面通过 OxRows 的语义函数渲染行，而不是各自拼箭头。
        String s = src("src/main/java/org/telegram/ox/ui/settings/OxSettingsSubActivity.java");
        for (String fn : new String[]{"pickerRow(", "actionRow(", "statusRow("}) {
            assertTrue("应使用 " + fn, s.indexOf("OxRows." + fn) >= 0 || s.indexOf(fn) >= 0);
        }
    }
}
