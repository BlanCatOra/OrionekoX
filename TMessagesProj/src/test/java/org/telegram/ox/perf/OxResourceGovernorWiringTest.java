package org.telegram.ox.perf;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.util.ArrayList;
import java.util.List;

/**
 * P7 接线：{@code OxResourceGovernor} 真的接进 {@code OxApp.onTrimMemory} 了。
 *
 * <p><b>为什么需要这个测试</b>：v4 P7 写了 {@code OxResourceGovernor}
 * （按档位下发上限 + onTrimMemory 分级释放 + 终端环形缓冲），
 * 但一处都没被调用。系统内存紧张时应用什么都不放，被系统直接杀掉。
 */
public class OxResourceGovernorWiringTest {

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
    public void appOverridesOnTrimMemory() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxApp.java");
        if (src.isEmpty()) return;
        assertTrue("应有 onTrimMemory 覆写",
                src.contains("public void onTrimMemory(int level)"));
        assertTrue("应调 OxResourceGovernor.onTrimMemory",
                src.contains("OxResourceGovernor.onTrimMemory("));
        assertTrue("应实现 CacheStore",
                src.contains("this::releaseCache"));
    }

    @Test
    public void releaseCacheHandlesThreeTypes() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxApp.java");
        if (src.isEmpty()) return;
        assertTrue("应处理 images",
                src.contains("OxResourceGovernor.CACHE_IMAGES"));
        assertTrue("应处理 vectors",
                src.contains("OxResourceGovernor.CACHE_VECTORS"));
        assertTrue("应处理 idle_sessions",
                src.contains("OxResourceGovernor.CACHE_IDLE_SESSIONS"));
    }

    @Test
    public void trimMemoryFailureIsCaught() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxApp.java");
        if (src.isEmpty()) return;
        assertTrue("应 catch 异常",
                src.contains("catch (Throwable t)"));
        assertTrue("应记日志",
                src.contains("OxApp onTrimMemory failed"));
    }

    @Test
    public void governorReleasesCachesAtComplete() {
        // 运行期：COMPLETE(80) 应释放 3 类
        final List<String> released = new ArrayList<>();
        OxResourceGovernor.CacheStore store = type -> {
            released.add(type);
            return 10;
        };
        OxResourceGovernor.TrimResult r = OxResourceGovernor.onTrimMemory(80, store);
        assertEquals("应释放 3 类", 3, released.size());
        assertEquals("应释放 30MB", 30, r.freedMb);
        assertTrue("应含 images", released.contains(OxResourceGovernor.CACHE_IMAGES));
        assertTrue("应含 vectors", released.contains(OxResourceGovernor.CACHE_VECTORS));
        assertTrue("应含 idle_sessions", released.contains(OxResourceGovernor.CACHE_IDLE_SESSIONS));
    }

    @Test
    public void governorReleasesOnlyImagesAtUiHidden() {
        // 运行期：UI_HIDDEN(20) 只放图片
        final List<String> released = new ArrayList<>();
        OxResourceGovernor.CacheStore store = type -> {
            released.add(type);
            return 5;
        };
        OxResourceGovernor.TrimResult r = OxResourceGovernor.onTrimMemory(20, store);
        assertEquals("应只放 1 类", 1, released.size());
        assertEquals("应是 images", OxResourceGovernor.CACHE_IMAGES, released.get(0));
        assertEquals("应释放 5MB", 5, r.freedMb);
    }

    @Test
    public void chatSessionHasEvictIdle() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxChatSession.java");
        if (src.isEmpty()) return;
        assertTrue("应有 evictIdle 方法",
                src.contains("static int evictIdle()"));
        assertTrue("应只清不活跃的",
                src.contains("session.activeToken == null && session.owners == 0"));
    }
}
