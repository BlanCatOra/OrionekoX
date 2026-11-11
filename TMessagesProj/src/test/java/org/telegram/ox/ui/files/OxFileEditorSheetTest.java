package org.telegram.ox.ui.files;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * H-07：设定文件新建/编辑流程。
 *
 * <p>验收：点文件 → 多行编辑器；有重命名入口。
 *
 * <p>UI 部分（sheet 渲染）依赖 Android，这里测纯逻辑：
 * <ul>
 *   <li>文件名扩展名补全</li>
 *   <li>内容改动检测</li>
 *   <li>sheet 高度比例</li>
 *   <li>源码级确认：不再用单行 prompt</li>
 * </ul>
 */
public class OxFileEditorSheetTest {

    // ── 1. 扩展名补全 ──

    @Test
    public void addsMarkdownExtensionWhenMissing() {
        assertEquals("没扩展名应补 .md", "notes.md",
                OxFileEditorSheet.ensureMarkdownExtension("notes"));
        assertEquals("已有 .md 不动", "notes.md",
                OxFileEditorSheet.ensureMarkdownExtension("notes.md"));
        assertEquals("其他扩展名不动", "data.json",
                OxFileEditorSheet.ensureMarkdownExtension("data.json"));
        assertEquals("多点文件名不动", "v1.2.3.md",
                OxFileEditorSheet.ensureMarkdownExtension("v1.2.3.md"));
    }

    @Test
    public void extensionHelperTrimsWhitespace() {
        assertEquals("前后空白应去掉", "notes.md",
                OxFileEditorSheet.ensureMarkdownExtension("  notes  "));
        assertEquals("空串返回空", "",
                OxFileEditorSheet.ensureMarkdownExtension(""));
        assertEquals("纯空白返回空", "",
                OxFileEditorSheet.ensureMarkdownExtension("   "));
    }

    @Test
    public void hasExtensionDetectsDot() {
        assertTrue("notes.md 有扩展名", OxFileEditorSheet.hasExtension("notes.md"));
        assertTrue("a.b 有扩展名", OxFileEditorSheet.hasExtension("a.b"));
        assertFalse("notes 没扩展名", OxFileEditorSheet.hasExtension("notes"));
        assertFalse("空串没扩展名", OxFileEditorSheet.hasExtension(""));
    }

    // ── 2. 改动检测 ──

    @Test
    public void isDirtyDetectsContentChange() {
        assertFalse("相同不算改", OxFileEditorSheet.isDirty("abc", "abc"));
        assertTrue("不同算改", OxFileEditorSheet.isDirty("abc", "abd"));
        assertTrue("加内容算改", OxFileEditorSheet.isDirty("", "x"));
        assertFalse("都空不算改", OxFileEditorSheet.isDirty("", ""));
    }

    @Test
    public void isDirtyIsCaseSensitive() {
        assertTrue("大小写不同算改",
                OxFileEditorSheet.isDirty("ABC", "abc"));
    }

    @Test
    public void isDirtyDetectsWhitespaceChange() {
        assertTrue("多一个空格也算改",
                OxFileEditorSheet.isDirty("a b", "a  b"));
        assertTrue("多一个换行也算改",
                OxFileEditorSheet.isDirty("a\nb", "a\n\nb"));
    }

    // ── 3. sheet 参数 ──

    @Test
    public void heightFractionIs85Percent() {
        // H-07 明确：高度 85vh。
        assertEquals("应是 85%", 0.85f, OxFileEditorSheet.HEIGHT_FRACTION, 1e-6);
    }

    @Test
    public void contentMinHeightIsReasonable() {
        // 多行编辑器要有足够高度，不能是一条横线。
        assertTrue("最小高度应 ≥ 200dp，实际 " + OxFileEditorSheet.CONTENT_MIN_HEIGHT_DP,
                OxFileEditorSheet.CONTENT_MIN_HEIGHT_DP >= 200);
    }

    // ── 4. 源码级：不再用单行 prompt ──

    @Test
    public void openEditorNoLongerUsesPrompt() {
        // H-07 的核心：点进去是编辑内容，不是改名字。
        // 原来 OxFilesActivity.openEditor 用 OxDialog.prompt（单行）。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/files/OxFilesActivity.java");
        assertFalse("openEditor 不该再用 prompt",
                src.contains("OxDialog.prompt(this, name, initial"));
        assertTrue("应改用 OxFileEditorSheet",
                src.contains("OxFileEditorSheet.open"));
    }

    @Test
    public void newFileUsesSheetNotPrompt() {
        // 新建也该一步到位（文件名 + 内容一起填）。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/files/OxFilesActivity.java");
        assertFalse("newFile 不该再用 prompt",
                src.contains("OxDialog.prompt(this, \"\\u65b0\\u5efa\\u6587\\u4ef6\""));
        assertTrue("新建应走 sheet", src.contains("OxFileEditorSheet.open(this, \"notes.md\""));
    }

    @Test
    public void sheetUsesSheetContent() {
        // H-07：底部 sheet，不是全屏页。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/files/OxFileEditorSheet.java");
        assertTrue("应用 OxDialog.sheetContent", src.contains("OxDialog.sheetContent"));
    }

    @Test
    public void contentInputIsMultiline() {
        // H-07：内容是多行文本框。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/files/OxFileEditorSheet.java");
        assertTrue("应设 setSingleLine(false)", src.contains("setSingleLine(false)"));
        assertTrue("应设 MULTI_LINE", src.contains("TYPE_TEXT_FLAG_MULTI_LINE"));
    }

    @Test
    public void contentInputUsesMonospace() {
        // H-07：等宽字体——markdown 结构对齐要靠它。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/files/OxFileEditorSheet.java");
        assertTrue("应用等宽字体", src.contains("Typeface.MONOSPACE"));
    }

    @Test
    public void hasRenameEntry() {
        // H-07 验收：有重命名入口。
        // 文件名输入框就是重命名入口——改了就 rename。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/files/OxFileEditorSheet.java");
        assertTrue("应有文件名输入框", src.contains("fileNameInput"));
        assertTrue("应检测重命名", src.contains("boolean renamed = !name.equals(originalName)"));
    }

    @Test
    public void renameHandledInActivity() {
        // 重命名要真的落盘：写新文件 + 删旧文件。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/files/OxFilesActivity.java");
        assertTrue("应处理 renamed", src.contains("if (renamed)"));
        assertTrue("应删旧文件", src.contains("f.delete()"));
    }

    @Test
    public void hasDiscardConfirm() {
        // H-07：有改动时返回前弹确认。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/files/OxFileEditorSheet.java");
        assertTrue("应有 confirmDiscard", src.contains("confirmDiscard"));
        assertTrue("应问「放弃修改？」", src.contains("\\u653e\\u5f03\\u4fee\\u6539"));
    }

    @Test
    public void saveRefreshesList() {
        // H-07：保存后立即刷新列表。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/files/OxFilesActivity.java");
        assertTrue("保存后应 refreshFiles", src.contains("refreshFiles()"));
    }

    private String read(String rel) {
        for (String base : new String[]{"", "../", "../../"}) {
            try {
                return new String(java.nio.file.Files.readAllBytes(
                        java.nio.file.Paths.get(base + rel)),
                        java.nio.charset.StandardCharsets.UTF_8);
            } catch (Throwable ignored) {
                // 试下一个 base
            }
        }
        return "";
    }
}
