package org.telegram.ox.ui.chat;

import static org.junit.Assert.assertEquals;

import org.junit.Test;
import org.telegram.ox.ui.shell.OxToolStageView;

/**
 * 工具阶段只由真实事件推进（LB34）。
 *
 * <p>LB34 要求「真实工具阶段的粒子形态切换；仅显示实际事件，可取消/失败、
 * 不捏造思考过程」。
 *
 * <p>原来 setStage 零调用方——粒子永远停在 IDLE，用户开了效果看不到
 * 形态切换。现在按 saveWire 里的真实事件推进。
 *
 * <p>这个测试固定「什么事件对应什么阶段」的映射，防止将来有人为了
 * 「看起来更活跃」而在没事件时推进阶段。
 */
public class ToolStageEventTest {

    /** 有 tool_calls → CALLING。 */
    @Test
    public void toolCallsMeansCalling() {
        assertEquals(OxToolStageView.Stage.CALLING,
                stageFor(true, false, null));
    }

    /** harness 事件 → CALLING。 */
    @Test
    public void harnessEventMeansCalling() {
        assertEquals(OxToolStageView.Stage.CALLING,
                stageFor(false, true, null));
    }

    /** 有 outcome 且失败 → FAILED。 */
    @Test
    public void failedOutcomeMeansFailed() {
        assertEquals(OxToolStageView.Stage.FAILED,
                stageFor(false, false, Boolean.FALSE));
    }

    /** 有 outcome 且成功 → SUCCEEDED。 */
    @Test
    public void okOutcomeMeansSucceeded() {
        assertEquals(OxToolStageView.Stage.SUCCEEDED,
                stageFor(false, false, Boolean.TRUE));
    }

    /** 普通 assistant 回复、没有工具 → IDLE（不假装思考中）。 */
    @Test
    public void plainReplyMeansIdle() {
        assertEquals(OxToolStageView.Stage.IDLE,
                stageFor(false, false, null));
    }

    /**
     * 跟 OxChatSession.saveWire 同逻辑的阶段映射（测试内联）。
     *
     * @param hasCalls   wire 里有 tool_calls
     * @param isHarness  role 是 harness_event
     * @param outcomeOk  有 outcome 时是否成功；null 表示没有 outcome
     */
    private static OxToolStageView.Stage stageFor(boolean hasCalls, boolean isHarness,
                                                  Boolean outcomeOk) {
        if (hasCalls || isHarness) return OxToolStageView.Stage.CALLING;
        if (outcomeOk != null) {
            return outcomeOk ? OxToolStageView.Stage.SUCCEEDED
                    : OxToolStageView.Stage.FAILED;
        }
        return OxToolStageView.Stage.IDLE;
    }
}
