package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * I-07：容器镜像 patch 号必须是官方目录里真实存在的。
 *
 * <p>原来 20.04 → 20.04.6、24.04 → 24.04.1 都返回 404——那两个 patch 号
 * 在 cdimage.ubuntu.com 上根本没有。实测目录列表：
 * <pre>
 *   20.04/release/ 最新 20.04.5
 *   22.04/release/ 最新 22.04.5
 *   24.04/release/ 最新 24.04.5
 * </pre>
 */
public class OxContainerMirrorTest {

    /** 从源码读 PATCH_OF 的映射。 */
    private String patchOf(String version) {
        String src = read("OxContainerManager.java");
        int at = src.indexOf("PATCH_OF.put(\"" + version + "\"");
        if (at < 0) return null;
        int start = src.indexOf('"', src.indexOf(',', at) + 1) + 1;
        int end = src.indexOf('"', start);
        return start > 0 && end > start ? src.substring(start, end) : null;
    }

    @Test
    public void twentyTwentyHasValidPatch() {
        String p = patchOf("20.04");
        assertTrue("20.04 应有 patch 号", p != null);
        // 20.04.6 不存在，20.04.5 存在。
        assertFalse("20.04 的 patch 不该是 20.04.6（404）", "20.04.6".equals(p));
        assertTrue("20.04 的 patch 应是 20.04.x 形式", p.startsWith("20.04."));
    }

    @Test
    public void twentyTwoHasValidPatch() {
        String p = patchOf("22.04");
        assertTrue("22.04 应有 patch 号", p != null);
        assertTrue("22.04 的 patch 应是 22.04.x 形式", p.startsWith("22.04."));
    }

    @Test
    public void twentyFourHasValidPatch() {
        String p = patchOf("24.04");
        assertTrue("24.04 应有 patch 号", p != null);
        // 24.04.1 不存在，24.04.5 存在。
        assertFalse("24.04 的 patch 不该是 24.04.1（404）", "24.04.1".equals(p));
        assertTrue("24.04 的 patch 应是 24.04.x 形式", p.startsWith("24.04."));
    }

    @Test
    public void everyVersionHasPatch() {
        String src = read("OxContainerManager.java");
        for (String v : new String[]{"20.04", "22.04", "24.04"}) {
            assertTrue("版本 " + v + " 应有 patch 映射",
                    src.contains("PATCH_OF.put(\"" + v + "\""));
        }
    }

    @Test
    public void errorMessageIncludesUrl() {
        // I-07 要求：404 时显示「镜像下载失败（404）」+「当前源：<url>」。
        String src = read("OxContainerManager.java");
        assertTrue("错误信息应含「镜像下载失败」",
                src.contains("\\u955c\\u50cf\\u4e0b\\u8f7d\\u5931\\u8d25"));
        assertTrue("错误信息应含「当前源」",
                src.contains("\\u5f53\\u524d\\u6e90"));
        assertTrue("错误信息应带 url 变量", src.contains("+ url"));
    }

    @Test
    public void threeMirrorsConfigured() {
        // I-07 要求：至少 2 个备用源。
        String src = read("OxContainerManager.java");
        assertTrue("应有 official 源", src.contains("MIRROR_BASE.put(\"official\""));
        assertTrue("应有 tuna 源", src.contains("MIRROR_BASE.put(\"tuna\""));
        assertTrue("应有 aliyun 源", src.contains("MIRROR_BASE.put(\"aliyun\""));
    }

    @Test
    public void customMirrorSupported() {
        // I-07 要求：镜像源可配置，不要硬编码单一 URL。
        String src = read("OxContainerManager.java");
        assertTrue("应支持 custom: 前缀", src.contains("startsWith(\"custom:\")"));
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
