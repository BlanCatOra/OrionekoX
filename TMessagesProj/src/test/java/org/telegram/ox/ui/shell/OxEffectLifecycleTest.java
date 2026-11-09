package org.telegram.ox.ui.shell;

import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.ArrayList;
import java.util.List;

/**
 * 绘制层的生命周期（LeiBox 共性约束）。
 *
 * <p>这些 View 用 postInvalidateOnAnimation 自循环——只要 running 为 true
 * 就一直重绘。View 从窗口移除后（切页、页面销毁、特效层被 GONE），
 * 如果不在这里停，动画会在后台继续跑，白耗电。
 *
 * <p>原来 41 个绘制层没有一个有 onDetachedFromWindow，这是共性缺陷。
 * 这个测试扫源码，确保每个自循环的 View 都有这个钩子。
 */
public class OxEffectLifecycleTest {

    @Test
    public void everySelfLoopingViewStopsOnDetach() throws Exception {
        File dir = new File("src/main/java/org/telegram/ox/ui/shell");
        if (!dir.isDirectory()) {
            dir = new File("TMessagesProj/src/main/java/org/telegram/ox/ui/shell");
        }
        assertTrue("找不到 shell 目录", dir.isDirectory());

        File[] files = dir.listFiles((d, n) -> n.startsWith("Ox") && n.endsWith("View.java"));
        assertTrue("没扫到 View 文件", files != null && files.length > 0);

        List<String> missing = new ArrayList<>();
        int selfLooping = 0;
        for (File f : files) {
            String src = new String(Files.readAllBytes(f.toPath()), StandardCharsets.UTF_8);
            if (!src.contains("postInvalidateOnAnimation")) continue;
            selfLooping++;
            if (!src.contains("onDetachedFromWindow")) {
                missing.add(f.getName());
            }
        }
        assertTrue("应该有自循环的 View", selfLooping > 0);
        if (!missing.isEmpty()) {
            throw new AssertionError(
                    "这些 View 会自循环但没有 onDetachedFromWindow（离窗后仍在重绘）：" + missing);
        }
    }

    /**
     * 钩子必须真的调停绘方法，不能只是空实现。
     *
     * <p>只有 {@code super.onDetachedFromWindow()} 而没有停循环的调用，
     * 等于没修。
     */
    @Test
    public void detachHookActuallyStops() throws Exception {
        File dir = new File("src/main/java/org/telegram/ox/ui/shell");
        if (!dir.isDirectory()) {
            dir = new File("TMessagesProj/src/main/java/org/telegram/ox/ui/shell");
        }
        File[] files = dir.listFiles((d, n) -> n.startsWith("Ox") && n.endsWith("View.java"));
        assertTrue(files != null && files.length > 0);

        List<String> hollow = new ArrayList<>();
        for (File f : files) {
            String src = new String(Files.readAllBytes(f.toPath()), StandardCharsets.UTF_8);
            if (!src.contains("onDetachedFromWindow")) continue;
            // 钩子里必须调 stopLoop 或某个 setXxx(false)
            boolean stops = src.contains("stopLoop()")
                    || src.matches("(?s).*onDetachedFromWindow.*set[A-Z]\\w*\\(false\\).*");
            if (!stops) hollow.add(f.getName());
        }
        if (!hollow.isEmpty()) {
            throw new AssertionError("这些 View 的 onDetachedFromWindow 是空实现：" + hollow);
        }
    }
}
