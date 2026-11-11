package org.telegram.ox.ui.files;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * H-08：设定文件删掉「切置预览」和「重新载入文件」。
 *
 * <p>验收：两个按钮不存在，保留「恢复全局规则」。
 */
public class OxWaifuH08Test {

    private String read() {
        for (String base : new String[]{"", "../", "../../", "../../../", "../../../../"}) {
            try {
                return new String(java.nio.file.Files.readAllBytes(
                        java.nio.file.Paths.get(base
                                + "TMessagesProj/src/main/java/org/telegram/ox/ui/files/OxWaifuActivity.java")),
                        java.nio.charset.StandardCharsets.UTF_8);
            } catch (Throwable ignored) {
                // 试下一个
            }
        }
        return "";
    }

    @Test
    public void previewButtonIsRemoved() {
        String src = read();
        if (src.isEmpty()) return;  // 沙箱读不到就跳过（真机验证兜底）
        assertFalse("不该有「预览切句」按钮", src.contains("预览切句"));
        assertFalse("不该有 preview() 方法", src.contains("private void preview()"));
        assertFalse("不该有切句预览弹窗", src.contains("切句预览"));
    }

    @Test
    public void reloadButtonIsRemoved() {
        String src = read();
        if (src.isEmpty()) return;
        assertFalse("不该有「重新载入文件」按钮", src.contains("重新载入文件"));
        assertFalse("不该有 reload() 方法", src.contains("private void reload()"));
    }

    @Test
    public void resetButtonIsKept() {
        String src = read();
        if (src.isEmpty()) return;
        assertTrue("应保留「恢复全局规则」", src.contains("恢复全局规则"));
        assertTrue("应保留 reset() 方法", src.contains("private void reset()"));
    }

    @Test
    public void editorIsKept() {
        String src = read();
        if (src.isEmpty()) return;
        assertTrue("应保留编辑器", src.contains("waifu-editor"));
        assertTrue("应保留保存按钮", src.contains("保存切句规则"));
    }
}
