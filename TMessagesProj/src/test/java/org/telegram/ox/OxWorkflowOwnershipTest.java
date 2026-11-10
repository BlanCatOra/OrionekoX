package org.telegram.ox;

import org.junit.Test;

import static org.junit.Assert.*;

/**
 * 工作流运行归属（F06.7）。
 *
 * <p>核心语义：只有回调带的 runId 等于当前 {@code activeRunId} 时才允许
 * 写入结果。否则说明这条回调属于已经被取代或删除的那次运行——写进去会把
 * 旧结果盖到新运行上。
 *
 * <p>源码注释原文：「Null means deleted or superseded, so an old completion
 * can never recreate a definition.」
 *
 * <p>null 和空串等价（都表示「没有活动运行」）。
 */
public class OxWorkflowOwnershipTest {

    /** 回调的 runId 等于当前活动 runId：归属成立，允许写入。 */
    @Test public void matchingRunOwnsResult() {
        assertTrue(OxWorkflowStore.ownsRun("run-1", "run-1"));
    }

    /** runId 不同：归属不成立——旧回调不能盖新运行。 */
    @Test public void differentRunDoesNotOwnResult() {
        assertFalse("旧运行的完成回调不该写进新运行",
                OxWorkflowStore.ownsRun("run-old", "run-new"));
    }

    /** null 与空串等价：都表示「没有活动运行」。 */
    @Test public void nullAndEmptyAreEquivalent() {
        assertTrue(OxWorkflowStore.ownsRun(null, ""));
        assertTrue(OxWorkflowStore.ownsRun("", null));
        assertTrue(OxWorkflowStore.ownsRun(null, null));
        assertTrue(OxWorkflowStore.ownsRun("", ""));
    }

    /** 有活动运行但回调没带 runId：归属不成立。 */
    @Test public void missingExpectedRunDoesNotOwnActiveRun() {
        assertFalse(OxWorkflowStore.ownsRun(null, "run-1"));
        assertFalse(OxWorkflowStore.ownsRun("", "run-1"));
    }

    /** 回调带 runId 但当前没有活动运行：归属不成立（可能已被删除）。 */
    @Test public void expectedRunDoesNotOwnAbsentActiveRun() {
        assertFalse("工作流可能已被删除，旧回调不该重建它",
                OxWorkflowStore.ownsRun("run-1", null));
        assertFalse(OxWorkflowStore.ownsRun("run-1", ""));
    }

    /** 大小写敏感：RUN-1 不等于 run-1。 */
    @Test public void runIdIsCaseSensitive() {
        assertFalse(OxWorkflowStore.ownsRun("RUN-1", "run-1"));
        assertTrue(OxWorkflowStore.ownsRun("RUN-1", "RUN-1"));
    }

    /** 前缀相同但不同：run-1 和 run-10 不相等。 */
    @Test public void prefixIsNotEquality() {
        assertFalse(OxWorkflowStore.ownsRun("run-1", "run-10"));
        assertFalse(OxWorkflowStore.ownsRun("run-10", "run-1"));
    }

    /** 空白字符串不是 null，按字面比较。 */
    @Test public void whitespaceIsLiteral() {
        assertFalse(OxWorkflowStore.ownsRun(" ", ""));
        assertTrue(OxWorkflowStore.ownsRun(" ", " "));
    }

    /**
     * 场景：工作流跑了一次被取代，旧回调迟到。
     *
     * <p>第一次 run-1 启动 → 被 run-2 取代（activeRunId 变成 run-2）→
     * run-1 的完成回调迟到。归属判定必须拒绝它。
     */
    @Test public void lateCallbackFromSupersededRunIsRejected() {
        String activeRunId = "run-2";
        assertFalse("run-1 的回调迟到，不该写进 run-2",
                OxWorkflowStore.ownsRun("run-1", activeRunId));
        assertTrue("run-2 自己的回调可以写",
                OxWorkflowStore.ownsRun("run-2", activeRunId));
    }

    /**
     * 场景：工作流被删除后，旧回调迟到。
     *
     * <p>删除后 activeRunId 是空串。旧回调带 run-1，归属判定必须拒绝，
     * 否则会把已删除的定义重新建出来。
     */
    @Test public void lateCallbackAfterDeletionIsRejected() {
        assertFalse("删除后旧回调不该重建定义",
                OxWorkflowStore.ownsRun("run-1", ""));
    }
}
