package org.telegram.ox.ui.chat;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/**
 * 投递状态机（F06.5）。
 *
 * <p>一条用户请求的生命周期：
 * <pre>
 *   queued ──开始──▶ sending ──成功──▶ complete
 *      │                │
 *      │                ├──失败──▶ failed
 *      │                ├──中断──▶ interrupted
 *      │                └──取消──▶ cancelled
 *      │
 *      └──取消──▶ cancelled
 * </pre>
 *
 * <p>重试只对 {@code failed/interrupted/cancelled} 生效，回到 {@code queued}
 * （如果这一轮已经有最终回复则直接 {@code complete}，不重跑）。
 *
 * <p>抽成纯函数是因为 {@link OxChatSession} 依赖 Handler/Looper，纯 JVM
 * 测不了；而状态转换规则本身不依赖 Android。
 */
public final class OxDeliveryState {
    private OxDeliveryState() { }

    /** 可终结的状态。 */
    private static final java.util.Set<String> TERMINAL =
            new java.util.HashSet<>(java.util.Arrays.asList(
                    "complete", "failed", "cancelled", "interrupted", "partial"));

    /** 可重试的状态——只有失败/中断/取消能重试。 */
    private static final java.util.Set<String> RETRYABLE =
            new java.util.HashSet<>(java.util.Arrays.asList(
                    "failed", "interrupted", "cancelled"));

    /** 是否终结态。 */
    public static boolean terminal(@Nullable String delivery) {
        return delivery != null && TERMINAL.contains(delivery);
    }

    /** 是否可重试。 */
    public static boolean retryable(@Nullable String delivery) {
        return delivery != null && RETRYABLE.contains(delivery);
    }

    /**
     * 重试后的状态。
     *
     * @param current  当前状态
     * @param hasFinal 这一轮是否已有最终回复
     * @return 新状态；不可重试时返回 null（调用方保持原状）
     */
    @Nullable
    public static String afterRetry(@Nullable String current, boolean hasFinal) {
        if (!retryable(current)) return null;
        return hasFinal ? "complete" : "queued";
    }

    /**
     * 进程结束时未完成的状态怎么标。
     *
     * <p>queued/sending 说明进程死之前还没跑完——标 interrupted 并给
     * 明确提示，让用户知道要手动重试，而不是假装还在跑。
     *
     * @return 新状态；已经是终结态时返回 null（不动）
     */
    @Nullable
    public static String afterProcessDeath(@Nullable String current) {
        if (current == null) return null;
        if ("queued".equals(current) || "sending".equals(current)) return "interrupted";
        return null;
    }

    /** 进程结束时的错误文案。 */
    @NonNull
    public static String processDeathError() {
        return "进程结束前未完成，请明确重试";
    }

    /** 取消是否生效：只有 queued/sending 能被取消。 */
    public static boolean cancellable(@Nullable String current) {
        return "queued".equals(current) || "sending".equals(current);
    }

    /** 取消后的状态；不可取消时返回 null。 */
    @Nullable
    public static String afterCancel(@Nullable String current) {
        return cancellable(current) ? "cancelled" : null;
    }
}
