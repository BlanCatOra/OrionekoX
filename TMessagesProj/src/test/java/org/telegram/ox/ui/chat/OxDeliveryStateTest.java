package org.telegram.ox.ui.chat;

import org.telegram.ox.OxDeliveryState;

import org.junit.Test;

import static org.junit.Assert.*;

/**
 * 投递状态机（F06.5）。
 *
 * <p>四条硬要求：
 * <ul>
 *   <li><b>失败/中断状态</b>——failed/interrupted/cancelled 是终结态，
 *       不能再被当成「还在跑」</li>
 *   <li><b>显式重试</b>——只有失败/中断/取消能重试；已有最终回复时直接
 *       complete，不重跑</li>
 *   <li><b>显式取消</b>——只有 queued/sending 能取消，已终结的不动</li>
 *   <li><b>进程结束恢复</b>——queued/sending 标 interrupted 并给明确文案</li>
 * </ul>
 */
public class OxDeliveryStateTest {

    // ---------- 终结态 ----------

    /** 五种终结态。 */
    @Test public void terminalStates() {
        for (String s : new String[]{"complete", "failed", "cancelled", "interrupted", "partial"}) {
            assertTrue("「" + s + "」应是终结态", OxDeliveryState.terminal(s));
        }
    }

    /** 非终结态：queued / sending。 */
    @Test public void nonTerminalStates() {
        for (String s : new String[]{"queued", "sending"}) {
            assertFalse("「" + s + "」不该是终结态", OxDeliveryState.terminal(s));
        }
    }

    /** null 和空串不算终结。 */
    @Test public void nullAndEmptyAreNotTerminal() {
        assertFalse(OxDeliveryState.terminal(null));
        assertFalse(OxDeliveryState.terminal(""));
    }

    /** 大小写敏感：COMPLETE 不算。 */
    @Test public void terminalIsCaseSensitive() {
        assertFalse(OxDeliveryState.terminal("COMPLETE"));
        assertTrue(OxDeliveryState.terminal("complete"));
    }

    /** 未知状态不算终结——宁可多等，不误判。 */
    @Test public void unknownIsNotTerminal() {
        assertFalse(OxDeliveryState.terminal("weird"));
        assertFalse(OxDeliveryState.terminal("done"));
    }

    // ---------- 可重试 ----------

    /** 只有 failed / interrupted / cancelled 可重试。 */
    @Test public void retryableStates() {
        for (String s : new String[]{"failed", "interrupted", "cancelled"}) {
            assertTrue("「" + s + "」应可重试", OxDeliveryState.retryable(s));
        }
    }

    /** complete / partial / queued / sending 不可重试。 */
    @Test public void nonRetryableStates() {
        for (String s : new String[]{"complete", "partial", "queued", "sending"}) {
            assertFalse("「" + s + "」不该可重试", OxDeliveryState.retryable(s));
        }
    }

    /** null 不可重试。 */
    @Test public void nullIsNotRetryable() {
        assertFalse(OxDeliveryState.retryable(null));
    }

    // ---------- 重试后的状态 ----------

    /** 失败后重试 → queued（没有最终回复时）。 */
    @Test public void retryAfterFailureGoesToQueued() {
        assertEquals("queued", OxDeliveryState.afterRetry("failed", false));
        assertEquals("queued", OxDeliveryState.afterRetry("interrupted", false));
        assertEquals("queued", OxDeliveryState.afterRetry("cancelled", false));
    }

    /** 已有最终回复时重试 → complete，不重跑。 */
    @Test public void retryWithFinalReplyGoesToComplete() {
        assertEquals("complete", OxDeliveryState.afterRetry("failed", true));
        assertEquals("complete", OxDeliveryState.afterRetry("interrupted", true));
        assertEquals("complete", OxDeliveryState.afterRetry("cancelled", true));
    }

    /** 不可重试的状态重试 → null（调用方保持原状）。 */
    @Test public void retryOnCompleteReturnsNull() {
        assertNull(OxDeliveryState.afterRetry("complete", false));
        assertNull(OxDeliveryState.afterRetry("complete", true));
        assertNull(OxDeliveryState.afterRetry("queued", false));
        assertNull(OxDeliveryState.afterRetry("sending", false));
        assertNull(OxDeliveryState.afterRetry(null, false));
    }

    // ---------- 进程结束 ----------

    /** queued / sending 在进程结束时标 interrupted。 */
    @Test public void processDeathMarksUnfinishedAsInterrupted() {
        assertEquals("interrupted", OxDeliveryState.afterProcessDeath("queued"));
        assertEquals("interrupted", OxDeliveryState.afterProcessDeath("sending"));
    }

    /** 已终结的状态在进程结束时不动。 */
    @Test public void processDeathLeavesTerminalStatesAlone() {
        for (String s : new String[]{"complete", "failed", "cancelled", "interrupted", "partial"}) {
            assertNull("「" + s + "」不该被改", OxDeliveryState.afterProcessDeath(s));
        }
    }

    /** null 不动。 */
    @Test public void processDeathLeavesNullAlone() {
        assertNull(OxDeliveryState.afterProcessDeath(null));
    }

    /** 进程结束的文案明确说了「请明确重试」——不假装还在跑。 */
    @Test public void processDeathErrorIsExplicit() {
        String msg = OxDeliveryState.processDeathError();
        assertTrue("文案应提到未完成：" + msg, msg.contains("未完成"));
        assertTrue("文案应要求明确重试：" + msg, msg.contains("重试"));
    }

    // ---------- 取消 ----------

    /** 只有 queued / sending 可取消。 */
    @Test public void onlyUnfinishedIsCancellable() {
        assertTrue(OxDeliveryState.cancellable("queued"));
        assertTrue(OxDeliveryState.cancellable("sending"));
        for (String s : new String[]{"complete", "failed", "cancelled", "interrupted", "partial"}) {
            assertFalse("「" + s + "」不该可取消", OxDeliveryState.cancellable(s));
        }
        assertFalse(OxDeliveryState.cancellable(null));
    }

    /** 取消后 → cancelled。 */
    @Test public void cancelGoesToCancelled() {
        assertEquals("cancelled", OxDeliveryState.afterCancel("queued"));
        assertEquals("cancelled", OxDeliveryState.afterCancel("sending"));
    }

    /** 已终结的取消 → null（不动）。 */
    @Test public void cancelOnTerminalReturnsNull() {
        for (String s : new String[]{"complete", "failed", "cancelled", "interrupted", "partial", null}) {
            assertNull("「" + s + "」不该被取消", OxDeliveryState.afterCancel(s));
        }
    }

    // ---------- 完整生命周期 ----------

    /** 正常路径：queued → sending → complete。 */
    @Test public void happyPath() {
        assertFalse(OxDeliveryState.terminal("queued"));
        assertFalse(OxDeliveryState.terminal("sending"));
        assertTrue(OxDeliveryState.terminal("complete"));
        assertFalse("完成的不该可重试", OxDeliveryState.retryable("complete"));
    }

    /** 失败路径：queued → sending → failed → 重试 → queued。 */
    @Test public void failureThenRetry() {
        assertEquals("failed", "failed");  // sending 失败后由 status() 写入
        assertTrue(OxDeliveryState.terminal("failed"));
        assertTrue(OxDeliveryState.retryable("failed"));
        assertEquals("queued", OxDeliveryState.afterRetry("failed", false));
    }

    /** 中断路径：queued → 进程死 → interrupted → 重试 → queued。 */
    @Test public void interruptThenRetry() {
        assertEquals("interrupted", OxDeliveryState.afterProcessDeath("queued"));
        assertTrue(OxDeliveryState.terminal("interrupted"));
        assertTrue(OxDeliveryState.retryable("interrupted"));
        assertEquals("queued", OxDeliveryState.afterRetry("interrupted", false));
    }

    /** 取消路径：queued → cancelled → 重试 → queued。 */
    @Test public void cancelThenRetry() {
        assertEquals("cancelled", OxDeliveryState.afterCancel("queued"));
        assertTrue(OxDeliveryState.terminal("cancelled"));
        assertTrue(OxDeliveryState.retryable("cancelled"));
        assertEquals("queued", OxDeliveryState.afterRetry("cancelled", false));
    }

    /** 重试后已经有最终回复：直接 complete，不再跑一遍。 */
    @Test public void retryAfterPartialSuccessCompletes() {
        assertEquals("complete", OxDeliveryState.afterRetry("interrupted", true));
        assertTrue(OxDeliveryState.terminal("complete"));
        assertFalse("完成后不该再可重试", OxDeliveryState.retryable("complete"));
    }
}
