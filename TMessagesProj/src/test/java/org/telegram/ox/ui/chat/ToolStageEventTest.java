package org.telegram.ox.ui.chat;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;
import org.telegram.ox.ui.shell.OxToolStageView;

/**
 * 工具阶段只由真实事件推进（LB34）。
 *
 * <p>LB34 要求「真实工具阶段的粒子形态切换；仅显示实际事件，可取消/失败、
 * 不捏造思考过程」。
 *
 * <p><b>X-05</b>：这个测试原来复制了一份映射逻辑自己测（注释写着
 * 「跟 OxChatSession.saveWire 同逻辑（测试内联）」），没调真实代码——
 * 重构出问题测不出来。现在直接调
 * {@link OxToolStageRules#stageForWire}，也就是 {@code OxChatSession.saveWire}
 * 调用的那一份。
 */
public class ToolStageEventTest {

    /** 有 tool_calls → CALLING。 */
    @Test
    public void toolCallsMeansCalling() {
        assertEquals(OxToolStageView.Stage.CALLING,
                OxToolStageRules.stageForWire(true, "assistant", false, false));
    }

    /** harness 事件 → CALLING。 */
    @Test
    public void harnessEventMeansCalling() {
        assertEquals(OxToolStageView.Stage.CALLING,
                OxToolStageRules.stageForWire(false, "harness_event", false, false));
    }

    /** 有 outcome 且失败 → FAILED。 */
    @Test
    public void failedOutcomeMeansFailed() {
        assertEquals(OxToolStageView.Stage.FAILED,
                OxToolStageRules.stageForWire(false, "tool", true, true));
    }

    /** 有 outcome 且成功 → SUCCEEDED。 */
    @Test
    public void okOutcomeMeansSucceeded() {
        assertEquals(OxToolStageView.Stage.SUCCEEDED,
                OxToolStageRules.stageForWire(false, "tool", true, false));
    }

    /** 普通 assistant 回复、没有工具 → IDLE（不假装思考中）。 */
    @Test
    public void plainReplyMeansIdle() {
        assertEquals(OxToolStageView.Stage.IDLE,
                OxToolStageRules.stageForWire(false, "assistant", false, false));
    }

    // ── X-05 补充：边界与优先级 ──

    /** tool_calls 优先于 outcome：有工具调用时不该直接判成功/失败。 */
    @Test
    public void toolCallsBeatsOutcome() {
        assertEquals("有 tool_calls 时应 CALLING，不是 FAILED",
                OxToolStageView.Stage.CALLING,
                OxToolStageRules.stageForWire(true, "assistant", true, true));
        assertEquals("有 tool_calls 时应 CALLING，不是 SUCCEEDED",
                OxToolStageView.Stage.CALLING,
                OxToolStageRules.stageForWire(true, "assistant", true, false));
    }

    /** harness 事件优先于 outcome。 */
    @Test
    public void harnessBeatsOutcome() {
        assertEquals(OxToolStageView.Stage.CALLING,
                OxToolStageRules.stageForWire(false, "harness_event", true, true));
    }

    /** 有 outcome 优先于 role=assistant：工具结果该判成功/失败，不是 IDLE。 */
    @Test
    public void outcomeBeatsAssistantRole() {
        assertEquals("有 outcome 时应 SUCCEEDED，不是 IDLE",
                OxToolStageView.Stage.SUCCEEDED,
                OxToolStageRules.stageForWire(false, "assistant", true, false));
        assertEquals("有 outcome 时应 FAILED，不是 IDLE",
                OxToolStageView.Stage.FAILED,
                OxToolStageRules.stageForWire(false, "assistant", true, true));
    }

    /** role 是 user / system 且无工具无结果 → null（不该改阶段）。 */
    @Test
    public void userRoleDoesNotChangeStage() {
        assertNull("user 消息不该改阶段",
                OxToolStageRules.stageForWire(false, "user", false, false));
        assertNull("system 消息不该改阶段",
                OxToolStageRules.stageForWire(false, "system", false, false));
    }

    /** role 是 null 且无工具无结果 → null（不该改阶段，不该崩）。 */
    @Test
    public void nullRoleDoesNotChangeStage() {
        assertNull("null role 不该改阶段",
                OxToolStageRules.stageForWire(false, null, false, false));
    }

    /** 空 role 且无工具无结果 → null。 */
    @Test
    public void emptyRoleDoesNotChangeStage() {
        assertNull("空 role 不该改阶段",
                OxToolStageRules.stageForWire(false, "", false, false));
    }

    /** 纯函数：同一输入多次调用结果相同。 */
    @Test
    public void isPureFunction() {
        OxToolStageView.Stage a = OxToolStageRules.stageForWire(true, "assistant", false, false);
        OxToolStageView.Stage b = OxToolStageRules.stageForWire(true, "assistant", false, false);
        OxToolStageView.Stage c = OxToolStageRules.stageForWire(true, "assistant", false, false);
        assertEquals("第一次和第二次应相同", a, b);
        assertEquals("第二次和第三次应相同", b, c);
    }

    /**
     * X-05 验收：这个测试真的在测生产代码。
     *
     * <p>如果 {@code stageForWire} 被删或改名，这个测试编译不过——
     * 那就是「重构后测试能失败」的证明。这里额外断言方法存在且是 static。
     */
    @Test
    public void testsRealProductionMethod() throws Exception {
        java.lang.reflect.Method m = OxToolStageRules.class.getDeclaredMethod(
                "stageForWire", boolean.class, String.class, boolean.class, boolean.class);
        assertEquals("stageForWire 应是 static",
                java.lang.reflect.Modifier.STATIC, m.getModifiers() & java.lang.reflect.Modifier.STATIC);
        assertEquals("stageForWire 应返回 Stage",
                OxToolStageView.Stage.class, m.getReturnType());
    }

    /**
     * X-05 验收：{@code OxChatSession.saveWire} 真的调 {@link OxToolStageRules}。
     *
     * <p>如果 saveWire 又内联回一份自己的映射，这个测试会失败。
     */
    @Test
    public void saveWireCallsTheSharedRules() throws Exception {
        String path = "src/main/java/org/telegram/ox/ui/chat/OxChatSession.java";
        String src = null;
        for (String base : new String[]{"", "../", "../../"}) {
            try {
                src = new String(java.nio.file.Files.readAllBytes(
                        java.nio.file.Paths.get(base + path)),
                        java.nio.charset.StandardCharsets.UTF_8);
                break;
            } catch (Throwable ignored) {
                // 试下一个 base
            }
        }
        assertNotNull("应能读到 OxChatSession.java", src);
        assertTrue("saveWire 应调 OxToolStageRules.stageForWire",
                src.contains("OxToolStageRules.stageForWire("));
        // 不该再有内联的 Stage.CALLING 赋值（那说明又复制了一份）
        assertFalse("saveWire 不该再内联 Stage.CALLING 赋值",
                src.contains("toolStage = org.telegram.ox.ui.shell.OxToolStageView.Stage.CALLING"));
    }
}
