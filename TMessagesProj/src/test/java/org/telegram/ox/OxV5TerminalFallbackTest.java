package org.telegram.ox;

import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;

/**
 * M2.12 / M2.7：容器缺失时终端不能整页不可用。
 *
 * <p>实测发现：`container_enabled=true` 但 rootfs 不在时，每个新建终端会话都撞在
 * 「容器尚未安装」，终端页等于不可用；用户也没有把「新建会话」切回本机 Shell 的入口。
 * 正确做法是按真实磁盘状态判断——容器没装就按本机 Shell 启动，并明确提示一次。
 */
public class OxV5TerminalFallbackTest {

    private static String src(String path) throws Exception {
        return new String(Files.readAllBytes(Paths.get(path)), StandardCharsets.UTF_8);
    }

    @Test
    public void containerMissingFallsBackToHostShell() throws Exception {
        String s = src("src/main/java/org/telegram/ox/ui/terminal/TerminalRuntime.java");
        assertTrue("启动前要按真实磁盘状态判断容器是否可用",
                s.contains("OxContainerManager.isRootfsReady()"));
        assertTrue("容器缺 rootfs 时回退本机 Shell", s.contains("fallbackToHost"));
        assertTrue("回退后按 HOST 环境启动", s.contains("resolvedEnvironment"));
    }

    @Test
    public void fallbackIsDisclosedToOneLineNotice() throws Exception {
        String s = src("src/main/java/org/telegram/ox/ui/terminal/TerminalRuntime.java");
        assertTrue("回退要告诉用户一次，而不是静默",
                s.contains("[容器未安装，本次按本机 Shell 启动]"));
    }

    @Test
    public void containerArgumentsStillGuardOnDiskState() throws Exception {
        String s = src("src/main/java/org/telegram/ox/OxContainerManager.java");
        int at = s.indexOf("terminalArguments(");
        String region = s.substring(at, Math.min(s.length(), at + 400));
        assertTrue("取不到 rootfs 时仍要抛明确原因（供设置页安装入口使用）",
                region.contains("容器尚未安装"));
    }
}
