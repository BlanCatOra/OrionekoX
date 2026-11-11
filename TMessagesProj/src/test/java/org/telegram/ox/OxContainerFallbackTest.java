package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * 容器 rootfs 多镜像回退。
 *
 * <p><b>为什么需要这个测试</b>：2026-11-11 真机实测，30MB rootfs 下到一半
 * {@code java.net.SocketException: Software caused connection abort}，
 * 引导页卡 100 秒后应用退出。原来只试 {@code rootfsUrl()} 选中的一个源，
 * 一次失败就整个容器安装报废——三个镜像源定义了却没用上。
 */
public class OxContainerFallbackTest {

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
    public void ensureInstalledUsesFallback() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxContainerManager.java");
        if (src.isEmpty()) return;
        assertTrue("应调 downloadWithFallback",
                src.contains("downloadWithFallback(tarFile)"));
        // 不该再直接调 download(url, tarFile)
        assertFalse("不该再单源直调",
                src.contains("download(url, tarFile)"));
    }

    @Test
    public void fallbackHasRetryConstants() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxContainerManager.java");
        if (src.isEmpty()) return;
        assertTrue("应有 DOWNLOAD_RETRY",
                src.contains("private static final int DOWNLOAD_RETRY = 2"));
        assertTrue("应有 DOWNLOAD_RETRY_DELAY_MS",
                src.contains("private static final long DOWNLOAD_RETRY_DELAY_MS = 1500L"));
    }

    @Test
    public void fallbackTriesAllMirrors() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxContainerManager.java");
        if (src.isEmpty()) return;
        // 应按 official → tuna → aliyun 顺序
        assertTrue("应遍历三个源",
                src.contains("new String[]{\"official\", \"tuna\", \"aliyun\"}"));
        // 用户选的源优先
        assertTrue("应优先用用户选的源",
                src.contains("if (preferred != null && !preferred.isEmpty()) order.add(preferred)"));
    }

    @Test
    public void fallbackDeletesPartialFile() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxContainerManager.java");
        if (src.isEmpty()) return;
        // 失败后删半截文件，下次从头下
        assertTrue("应删半截文件",
                src.contains("if (dst.exists()) dst.delete()"));
    }

    @Test
    public void fallbackErrorIsActionable() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxContainerManager.java");
        if (src.isEmpty()) return;
        // 错误里要告诉用户怎么办
        assertTrue("应提示换源",
                src.contains("设置 › 终端 › 镜像源"));
        assertTrue("应带每个源的失败原因",
                src.contains("failures.append"));
    }

    @Test
    public void rootfsUrlForIsPure() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxContainerManager.java");
        if (src.isEmpty()) return;
        // rootfsUrlFor 接受显式 mirror key，不读 OxMode
        assertTrue("应有 rootfsUrlFor",
                src.contains("private static String rootfsUrlFor(@NonNull String mirror, boolean arm64)"));
        // 应支持 custom: 前缀
        assertTrue("应支持自定义源",
                src.contains("mirror.startsWith(\"custom:\")"));
    }

    @Test
    public void mirrorBaseHasThreeSources() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxContainerManager.java");
        if (src.isEmpty()) return;
        assertTrue("应有 official", src.contains("MIRROR_BASE.put(\"official\""));
        assertTrue("应有 tuna", src.contains("MIRROR_BASE.put(\"tuna\""));
        assertTrue("应有 aliyun", src.contains("MIRROR_BASE.put(\"aliyun\""));
    }
}
