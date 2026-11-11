package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * I-05：执行记录改成页面，不再弹窗。
 *
 * <p>原来 {@code showPlanLog()} 用 {@code OxDialog.alert} 弹窗显示记录——
 * 记录一多就撑满屏幕，还滚不动。现在跳 {@code PAGE_PLANLOG} 独立页面。
 */
public class OxPlanLogPageTest {

    @Test
    public void showPlanLogNoLongerUsesDialog() {
        String src = read("ui/settings/OxSettingsSubActivity.java");
        assertFalse("showPlanLog 不该再用 OxDialog.alert 显示记录",
                src.contains("OxDialog.alert(this, \"执行记录\""));
    }

    @Test
    public void showPlanLogNavigatesToPage() {
        String src = read("ui/settings/OxSettingsSubActivity.java");
        assertTrue("showPlanLog 应跳 PAGE_PLANLOG",
                src.contains("putExtra(EXTRA_PAGE, PAGE_PLANLOG)"));
    }

    @Test
    public void planLogPageIsRegistered() {
        String src = read("ui/settings/OxSettingsSubActivity.java");
        assertTrue("应有 PAGE_PLANLOG 常量", src.contains("PAGE_PLANLOG = \"planlog\""));
        assertTrue("buildContent 应分发到 buildPlanLog",
                src.contains("case PAGE_PLANLOG: buildPlanLog(col); break;"));
        // K-05 之后标题走 i18n，不再是单行 return "执行记录"。
        assertTrue("应有页面标题（走 i18n）",
                src.contains("case PAGE_PLANLOG:") &&
                src.contains("OxPagePlanLog"));
    }

    @Test
    public void planLogPageRendersCards() {
        String src = read("ui/settings/OxSettingsSubActivity.java");
        assertTrue("应定义 buildPlanLog", src.contains("private void buildPlanLog"));
        assertTrue("每条记录应有卡片", src.contains("card.setTag(\"planCard\")"));
        assertTrue("应有时间行", src.contains("time.setTag(\"planTime\")"));
        assertTrue("应有类型行", src.contains("kind.setTag(\"planKind\")"));
        assertTrue("应有正文行", src.contains("body.setTag(\"planBody\")"));
        assertTrue("应有细节行", src.contains("detail.setTag(\"planDetail\")"));
    }

    @Test
    public void planLogPageHasEmptyState() {
        String src = read("ui/settings/OxSettingsSubActivity.java");
        // 空态要有说明，不能空白。
        assertTrue("空态应有「还没有记录」", src.contains("\\u8fd8\\u6ca1\\u6709\\u8bb0\\u5f55"));
        assertTrue("空态应有引导说明", src.contains("\\u88c5\\u7ec4\\u4ef6\\u3001\\u7533\\u8bf7\\u6743\\u9650\\u3001"));
    }

    @Test
    public void planLogStatusUsesColorCoding() {
        String src = read("ui/settings/OxSettingsSubActivity.java");
        // I-05 要求：成功绿 / 失败红。
        assertTrue("失败应为红色", src.contains("0xFFD9534F"));
        assertTrue("成功应为绿色", src.contains("0xFF5A9E3A"));
        assertTrue("其他应为灰色", src.contains("0xFF8A8F98"));
    }

    @Test
    public void planLogEntryHasRequiredFields() {
        // 页面渲染依赖 Entry 的五个字段，缺一个就渲染不全。
        String src = read("OxPlanLog.java");
        assertTrue("Entry 应有 kind", src.contains("public final Kind kind"));
        assertTrue("Entry 应有 subject", src.contains("public final String subject"));
        assertTrue("Entry 应有 result", src.contains("public final String result"));
        assertTrue("Entry 应有 detail", src.contains("public final String detail"));
        assertTrue("Entry 应有 at", src.contains("public final long at"));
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
