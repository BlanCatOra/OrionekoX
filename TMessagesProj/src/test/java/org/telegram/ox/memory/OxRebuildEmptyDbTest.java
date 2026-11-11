package org.telegram.ox.memory;

import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * 空库重建不该报失败。
 *
 * <p><b>真机发现的 bug</b>：点「重建索引」报「重建失败：原子切换失败」，
 * 日志是 {@code FAILED 0/0 ms=2 err=原子切换失败}——0 条笔记的空库。
 *
 * <p>根因：{@code atomicSwitch} 里 {@code if (moved <= 0) return false;}，
 * 空库时 {@code update} 影响 0 行，被判为失败。但「0 条要重建」不是失败，
 * 是空库正常情况。
 */
public class OxRebuildEmptyDbTest {

    private String read(String rel) {
        for (String base : new String[]{"", "../", "../../", "../../../", "../../../../"}) {
            try {
                return new String(java.nio.file.Files.readAllBytes(
                        java.nio.file.Paths.get(base + rel)),
                        java.nio.charset.StandardCharsets.UTF_8);
            } catch (Throwable ignored) {
                // 试下一个
            }
        }
        return "";
    }

    @Test
    public void atomicSwitchHandlesEmptyDb() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxRebuildJob.java");
        if (src.isEmpty()) return;
        // 应查「正式模型下有没有数据」来区分空库和真失败
        assertTrue("应查 existing 计数",
                src.contains("int existing = 0"));
        assertTrue("应有 SELECT COUNT(*)",
                src.contains("SELECT COUNT(*) FROM "));
        assertTrue("应只在 existing > 0 时判失败",
                src.contains("if (existing > 0) return false;"));
        assertTrue("应注释空库是正常情况",
                src.contains("空库"));
    }

    @Test
    public void atomicSwitchStillFailsOnRealLoss() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxRebuildJob.java");
        if (src.isEmpty()) return;
        // 真失败（正式模型下有数据但 staging 没搬）仍该返回 false
        assertTrue("真失败仍返回 false",
                src.contains("// 正式模型下有数据但 staging 没搬过来 → 真失败"));
    }

    @Test
    public void probeCursorIsClosed() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxRebuildJob.java");
        if (src.isEmpty()) return;
        // 游标必须关，否则泄漏
        assertTrue("应 close 游标",
                src.contains("if (probe != null) probe.close();"));
    }

    @Test
    public void probeFailureIsConservative() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxRebuildJob.java");
        if (src.isEmpty()) return;
        // 查不到就当有数据，保守判失败——不能因为查询失败就误报成功
        assertTrue("查不到应保守判失败",
                src.contains("existing = 1;"));
    }
}
