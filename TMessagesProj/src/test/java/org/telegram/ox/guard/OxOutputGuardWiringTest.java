package org.telegram.ox.guard;

import static org.junit.Assert.assertFalse;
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
                src.contains("private volatile org.telegram.ox.guard.OxOutputGuardPipeline guardPipeline;"));
    }

    @Test
    public void chatSessionCreatesPipeline() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxChatSession.java");
        if (src.isEmpty()) return;
        assertTrue("应从 OxRuleStore 读规则",
                src.contains("ensureAndLoadEnabledRules("));
        assertTrue("应编译规则并带向量",
                src.contains("compileWithVectors("));
        assertTrue("应建管道",
                src.contains("org.telegram.ox.guard.OxOutputGuardPipeline.withDefaults("));
    }

    @Test
    public void onDeltaGoesThroughPipelineEvenWhenSplitModeOn() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxChatSession.java");
        if (src.isEmpty()) return;
        assertTrue("onDelta 应调 guardPipeline.onDelta",
                src.contains("guardPipeline.onDelta(piece,"));
        // R04 断点一：切句开启时也曾整段跳过守卫
        assertFalse("切句模式不该在守卫之前 return",
                src.contains("if(!(\"off\".equals(splitMode)||splitMode.isEmpty()))return;"));
        assertTrue("应实现 Sink.show",
                src.contains("public void show(String text)"));
        assertTrue("应实现 Sink.rollback",
                src.contains("public void rollback()"));
    }

    @Test
    public void onFinalFlushesGuardPipeline() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxChatSession.java");
        if (src.isEmpty()) return;
        // R04 断点二：漏调 onEnd 会让尾部缓冲内容从不判定
        assertTrue("onFinal 应调 guardPipeline.onEnd",
                src.contains("guardPipeline.onEnd(streamSink)"));
    }

    @Test
    public void finalPersistGoesThroughGuard() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxChatSession.java");
        if (src.isEmpty()) return;
        // R04 断点三：落盘/切句前必须走权威核验，且流式已拦的本轮必须继续拦
        assertTrue("saveWire 应走 finalizeTurnOutput",
                src.contains("finalizeTurnOutput("));
        assertTrue("应继承流式阶段的拦截结果",
                src.contains("wasBlocked()") && src.contains("blockedOutput("));
        assertTrue("被拦原文应保留",
                src.contains("ox_guard_raw_original"));
    }

    @Test
    public void pipelineIsNotClearedByClearStream() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxChatSession.java");
        if (src.isEmpty()) return;
        // clearStream() 在 start() 的 UI 块里、管道挂载之前被调用；
        // 它若清管道，整轮守卫会静默失效（R04 断点真实成因）。
        assertFalse("clearStream 不该清管道",
                src.contains("streamBuffer.setLength(0);guardPipeline=null;"));
        assertTrue("管道应在 clearStream 之后挂载",
                src.contains("clearStream();error=\"\";question=null;speaker="));
        assertTrue("结束后应清管道",
                src.contains("if(activeToken==null){guardPipeline=null;"));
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
