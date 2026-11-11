package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * G-05：「数据已备份」页面重做。
 *
 * <p>验收：WebUI 交付；返回按钮在安全区内。
 */
public class OxBackupPageRedoTest {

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

    private String page() {
        return read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxBackupPage.java");
    }

    private String local() {
        return read("TMessagesProj/src/main/java/org/telegram/ox/OxLocalBackup.java");
    }

    @Test
    public void backButtonInSafeArea() {
        // G-05 核心：返回按钮不要塞进状态栏。
        String s = page();
        assertTrue("应调 edgeToEdge", s.contains("OxInsets.edgeToEdge(this)"));
        assertTrue("应调 applyTop(root)", s.contains("OxInsets.applyTop(root)"));
    }

    @Test
    public void hasBackupStatus() {
        // G-05：结构 = 最近一次 + 备份 + 恢复（2026-11-11 按用户定稿改名）。
        String s = page();
        // 2026-11-11：用户定稿改成「最近一次」
        assertTrue("应有「最近一次」", s.contains("\"最近一次\""));
        assertTrue("应有「备份」", s.contains("\"备份\""));
        assertTrue("应有「恢复」", s.contains("\"恢复\""));
    }

    @Test
    public void hasContentListWithSizes() {
        // G-05：备份内容列表——对话 / 设置 / Agent 配置 / 记忆，每项带大小。
        String s = local();
        assertTrue("应有对话", s.contains("\"对话\""));
        assertTrue("应有设置", s.contains("\"设置\""));
        assertTrue("应有 Agent 配置", s.contains("\"Agent 配置\""));
        assertTrue("应有记忆", s.contains("\"记忆\""));
        assertTrue("应有 sizeText", s.contains("public String sizeText()"));
    }

    @Test
    public void backupGoesToFilesBackups() {
        // G-05：备份文件存 files/backups/<timestamp>.zip。
        String s = local();
        assertTrue("应有 DIR = backups", s.contains("public static final String DIR = \"backups\""));
        assertTrue("应用 getFilesDir", s.contains("new File(c.getFilesDir(), DIR)"));
        assertTrue("时间戳格式", s.contains("yyyyMMdd-HHmmss"));
        assertTrue("应写 zip", s.contains("ZipOutputStream"));
    }

    @Test
    public void restoreNeedsConfirmation() {
        // G-05：恢复前二次确认。
        String s = page();
        int at = s.indexOf("private void restoreFromBackup()");
        String body = s.substring(at, Math.min(at + 2200, s.length()));
        assertTrue("应用 OxDialog.confirm", body.contains("OxDialog.confirm("));
        assertTrue("应说明无法撤销", body.contains("无法撤销"));
    }

    @Test
    public void backupRunsOffMainThread() {
        // 几十 MB 会 ANR。
        String s = page();
        int at = s.indexOf("private void doBackup()");
        String body = s.substring(at, Math.min(at + 1200, s.length()));
        assertTrue("应用后台线程", body.contains("new Thread("));
        assertTrue("应回主线程刷新", body.contains("runOnUiThread("));
    }

    @Test
    public void backupWritesManifest() {
        // 恢复时用来核对。
        String s = local();
        assertTrue("应写 backup-manifest.txt", s.contains("backup-manifest.txt"));
    }

    @Test
    public void latestBackupIsReadable() {
        String s = local();
        assertTrue("应有 latest()", s.contains("public static Snapshot latest("));
        assertTrue("应有 list()", s.contains("public static File[] list("));
        assertTrue("应按时间倒序", s.contains("reversed()"));
    }

    @Test
    public void humanReadableSizes() {
        String s = local();
        assertTrue("应有 human()", s.contains("public static String human(long bytes)"));
        assertTrue("应支持 KB", s.contains("\"%.1f KB\""));
        assertTrue("应支持 MB", s.contains("\"%.1f MB\""));
    }

    @Test
    public void importExportStillWorks() {
        // G-05 不能破坏已有的导入导出。
        String s = page();
        assertTrue("应保留 Kelivo 导入", s.contains("\"Kelivo 备份\""));
        assertTrue("应保留导出", s.contains("\"导出\""));
        assertTrue("应保留 exportAll", s.contains("private void exportAll()"));
    }
}
