package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;

/**
 * M5.17：全设置实机回归里最要紧的一类问题——**设置能存、但运行时没人读**。
 *
 * <p>本轮用脚本把 {@code OxMode} 的偏好读取方法逐个对照消费点，找出 4 个「写了但没人用」
 * 的开关，并把有真实实现可接的接上：
 * <ul>
 *   <li>「日志级别」：{@code getLogLevel()} 只被设置页读，{@code OxLog} 从不看它；</li>
 *   <li>「消息引导线」：竖线渲染里写死 VISIBLE，开关没有消费方；</li>
 *   <li>「温度」：请求只读 {@code agent.temperature}（默认 0.7），全局温度对已有 Agent 无效；</li>
 *   <li>「自动摘要」：压缩+蒸馏流程无条件执行，开关关了也照跑。</li>
 * </ul>
 */
public class OxV5SettingsWiringTest {

    private static String src(String path) throws Exception {
        return new String(Files.readAllBytes(Paths.get(path)), StandardCharsets.UTF_8);
    }

    @Test
    public void logLevelControlsRealOutput() throws Exception {
        String log = src("src/main/java/org/telegram/ox/OxLog.java");
        assertTrue("日志要读设置里的级别", log.contains("OxMode.getLogLevel()"));
        assertTrue("仅错误要能压掉 warn", log.contains("allowsWarn"));
        assertTrue("详细要能放开 i/ignorable", log.contains("allowsVerbose"));
        assertFalse("i 不能只看 DEBUG", log.contains("if (DEBUG) Log.d("));
        assertFalse("ignorable 不能只看 DEBUG", log.contains("if (!DEBUG) return;"));
    }

    @Test
    public void railToggleControlsBarVisibility() throws Exception {
        String row = src("src/main/java/org/telegram/ox/ui/chat/MessageRow.java");
        assertTrue("竖线可见性要读开关", row.contains("OxMode.isShowRail()"));
        assertFalse("不能写死 VISIBLE", row.contains("bar.setVisibility(VISIBLE)"));
    }

    @Test
    public void globalTemperatureIsUsedAsFallback() throws Exception {
        String agent = src("src/main/java/org/telegram/ox/OxAgent.java");
        assertTrue("缺省温度取全局设置", agent.contains("OxMode.getTemperature()"));
        assertFalse("不能再写死 0.7 作为默认",
                agent.contains("optDouble(\"temperature\", 0.7)"));
        String create = src("src/main/java/org/telegram/ox/ui/agents/OxAgentCreateSheet.java");
        assertTrue("新建 Agent 用全局温度", create.contains("created.temperature = OxMode.getTemperature()"));
    }

    @Test
    public void autoSummaryToggleGatesMemoryWrites() throws Exception {
        String ctx = src("src/main/java/org/telegram/ox/OxMemoryContext.java");
        assertTrue("记忆装配要读自动摘要开关", ctx.contains("OxMode.isAutoSummaryOn()"));
        assertTrue("关闭时只截断不蒸馏", ctx.contains("&& !autoSummary"));
    }

    @Test
    public void remainingDeadSwitchesAreDocumented() throws Exception {
        // 这些开关背后还没有可接的真实实现，本轮不硬造功能，只登记在回执里。
        String mode = src("src/main/java/org/telegram/ox/OxMode.java");
        for (String getter : new String[]{"isVectorMemoryOn", "isSmartSwitching"}) {
            assertTrue("设置读取方法仍存在（待接线）: " + getter, mode.contains(getter));
        }
    }
}
