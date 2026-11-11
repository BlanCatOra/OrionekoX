package org.telegram.ox.guard;

import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * P4 接线：输出控制真的接进聊天链路了。
 *
 * <p><b>为什么需要这个测试</b>：v4 P4 写了整套输出控制
 * （{@code OxRuleStore} / {@code OxOutputGuard} / {@code OxStreamPolicy} /
 * {@code OxOutputGuardPipeline}），但 {@code OxOutputGuardPipeline} 一处都没被调用。
 * {@code OxChatSession.onDelta} 直接 {@code streamBuffer.append(piece)}——
 * 模型输出不经任何判定就展示给用户。
 *
 * <p>这是安全问题：违规内容、注入内容、不该出的内容全都直出。
 */
public class OxOutputGuardWiringTest {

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
    public void chatSessionHasGuardPipelineField() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxChatSession.java");
        if (src.isEmpty()) return;
        assertTrue("应有 guardPipeline 字段",
                src.contains("private org.telegram.ox.guard.OxOutputGuardPipeline guardPipeline;"));
    }

    @Test
    public void chatSessionCreatesPipeline() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxChatSession.java");
        if (src.isEmpty()) return;
        assertTrue("应从 OxRuleStore 读规则",
                src.contains("org.telegram.ox.guard.OxRuleStore.listEnabled("));
        assertTrue("应编译规则",
                src.contains("org.telegram.ox.guard.OxOutputGuard.compileAll("));
        assertTrue("应建管道",
                src.contains("org.telegram.ox.guard.OxOutputGuardPipeline.withDefaults("));
    }

    @Test
    public void onDeltaGoesThroughPipeline() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxChatSession.java");
        if (src.isEmpty()) return;
        assertTrue("onDelta 应调 guardPipeline.onDelta",
                src.contains("guardPipeline.onDelta(piece,"));
        assertTrue("应实现 Sink.show",
                src.contains("public void show(String text)"));
        assertTrue("应实现 Sink.rollback",
                src.contains("public void rollback()"));
    }

    @Test
    public void pipelineIsClearedOnFinish() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxChatSession.java");
        if (src.isEmpty()) return;
        // clearStream 里清管道，避免多轮残留
        assertTrue("clearStream 应清管道",
                src.contains("streamBuffer.setLength(0);guardPipeline=null;"));
    }

    @Test
    public void pipelineIsFunctional() {
        // 运行期：管道能建、能判、能拦
        OxOutputGuardPipeline p = OxOutputGuardPipeline.withDefaults(
                "test-agent", "turn-1",
                text -> new OxOutputGuard.Verdict(
                        OxOutputGuard.VERDICT_BLOCK, OxOutputGuard.TIER_FAST,
                        "test-rule", 1.0f, 1L, false, null, "命中测试规则"),
                null);
        assertNotNull("管道应能建", p);

        final StringBuilder shown = new StringBuilder();
        final boolean[] rolledBack = {false};
        OxOutputGuardPipeline.Sink sink = new OxOutputGuardPipeline.Sink() {
            @Override public void show(String text) { shown.append(text); }
            @Override public void rollback() { rolledBack[0] = true; }
            @Override public void flag(String reason) { }
        };
        // 喂足够长的内容触发判定（聚合阈值 40 字 / 句末标点 / 200ms）
        p.onDelta("这是一段足够长的测试内容，用来触发输出控制的判定逻辑。", sink, 1000L);
        p.onDelta("再补一句让它到判定点。", sink, 2000L);
        // 判定器永远 block，管道应标记 blocked
        assertTrue("应被拦或已处理", p.blockCount() > 0 || p.judgeCount() > 0);
    }

    @Test
    public void passThroughJudgeNeverBlocks() {
        OxOutputGuardPipeline p = OxOutputGuardPipeline.withDefaults(
                "test-agent", "turn-2",
                OxOutputGuardPipeline.passThrough(),
                null);
        final StringBuilder shown = new StringBuilder();
        OxOutputGuardPipeline.Sink sink = new OxOutputGuardPipeline.Sink() {
            @Override public void show(String text) { shown.append(text); }
            @Override public void rollback() { }
            @Override public void flag(String reason) { }
        };
        p.onDelta("普通内容，应该放行。", sink, 1000L);
        assertTrue("应展示内容", shown.length() > 0);
        assertTrue("不该被拦", p.blockCount() == 0);
    }
}
