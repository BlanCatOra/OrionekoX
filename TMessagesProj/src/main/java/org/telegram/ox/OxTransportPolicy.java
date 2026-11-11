package org.telegram.ox;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.util.Locale;

public final class OxTransportPolicy {

    /** 传输协议。 */
    public enum Transport {
        /** harness bridge，NDJSON 流。默认。 */
        HTTP,
        /** Agent Client Protocol，JSON-RPC。 */
        ACP,
        /** 裸 SSH shell。能力最弱。 */
        SSH;

        @NonNull
        public String key() {
            return name().toLowerCase(Locale.ROOT);
        }

        /** 从存盘字符串还原。认不出返回 {@link #HTTP}。 */
        @NonNull
        public static Transport fromKey(@Nullable String key) {
            if (key == null) return HTTP;
            switch (key.trim().toLowerCase(Locale.ROOT)) {
                case "acp": return ACP;
                case "ssh": return SSH;
                case "http":
                default: return HTTP;
            }
        }

        /** 中文名，给设置页显示。 */
        @NonNull
        public String label() {
            switch (this) {
                case ACP: return "ACP（Agent Client Protocol）";
                case SSH: return "SSH（裸 shell）";
                case HTTP:
                default: return "HTTP（harness bridge）";
            }
        }

        /** 这个协议支不支持流式。SSH 只能整段返回。 */
        public boolean supportsStreaming() {
            return this != SSH;
        }

        /** 这个协议支不支持工具调用事件。SSH 不行。 */
        public boolean supportsToolEvents() {
            return this != SSH;
        }
    }

    /** 重连决策。 */
    public static final class Decision {
        /** 该不该重试。 */
        public final boolean retry;
        /** 下次等多久（毫秒）。不重试时为 0。 */
        public final long delayMs;
        /** 给人看的原因。 */
        @NonNull public final String reason;

        Decision(boolean retry, long delayMs, @NonNull String reason) {
            this.retry = retry;
            this.delayMs = delayMs;
            this.reason = reason;
        }
    }

    /** 最大重试次数。超过就放弃，让用户手动重连。 */
    public static final int MAX_ATTEMPTS = 6;

    /** 退避封顶（毫秒）。 */
    public static final long MAX_DELAY_MS = 30_000L;

    /** 抖动幅度（±20%）。 */
    private static final double JITTER = 0.20;

    private OxTransportPolicy() {}

    /**
     * 按 endpoint 和用户选择决定传输层。
     *
     * @param endpoint 用户填的地址（可能是 {@code http://...} / {@code ssh://...} / 裸 host:port）
     * @param explicit 用户在设置里显式选的协议，null 表示「自动」
     * @return 最终用哪个协议
     */
    @NonNull
    public static Transport choose(@Nullable String endpoint, @Nullable Transport explicit) {
        if (explicit != null) return explicit;
        if (endpoint == null) return Transport.HTTP;
        String e = endpoint.trim().toLowerCase(Locale.ROOT);
        if (e.startsWith("ssh://")) return Transport.SSH;
        if (e.startsWith("acp://")) return Transport.ACP;
        // http:// / https:// / 裸 host:port 都当 HTTP
        return Transport.HTTP;
    }

    /**
     * 第 {@code attempt} 次失败后该不该重试、等多久。
     *
     * @param attempt     已经失败了几次（从 1 开始）
     * @param httpStatus  HTTP 状态码，0 表示不是 HTTP 错误（网络异常）
     * @param jitterSeed 抖动种子（用请求 id 的 hash，保证同一请求可重现）
     * @return 决策
     */
    @NonNull
    public static Decision afterFailure(int attempt, int httpStatus, int jitterSeed) {
        // 认证失败：重试没用，要用户改配置
        if (httpStatus == 401 || httpStatus == 403) {
            return new Decision(false, 0,
                    "认证失败（" + httpStatus + "）。检查 Token 或鉴权方式。");
        }
        // 4xx（除 429）：请求本身有问题
        if (httpStatus >= 400 && httpStatus < 500 && httpStatus != 429) {
            return new Decision(false, 0,
                    "请求被拒绝（" + httpStatus + "）。重试不会成功。");
        }
        // 超过最大次数
        if (attempt >= MAX_ATTEMPTS) {
            return new Decision(false, 0,
                    "已重试 " + attempt + " 次仍失败。请手动重连。");
        }
        // 429 限流：退避更久（×3）
        long base = baseDelay(attempt);
        if (httpStatus == 429) base *= 3;
        long delay = withJitter(base, jitterSeed, attempt);
        String why = httpStatus == 429
                ? "被限流（429），退避 " + (delay / 1000) + "s 后重试"
                : httpStatus >= 500
                ? "对端故障（" + httpStatus + "），" + (delay / 1000) + "s 后重试"
                : "网络异常，" + (delay / 1000) + "s 后重试";
        return new Decision(true, delay, why);
    }

    /** 指数退避的基准值（不含抖动）。 */
    static long baseDelay(int attempt) {
        int n = Math.max(1, attempt);
        long d = 1000L << Math.min(n - 1, 20);   // 1s, 2s, 4s, 8s, 16s...
        return Math.min(d, MAX_DELAY_MS);
    }

    /** 加 ±20% 抖动。同一次尝试的抖动是确定的（可重现）。 */
    static long withJitter(long base, int seed, int attempt) {
        if (base <= 0) return 0;
        // 用 seed 和 attempt 混出一个 [-1, 1] 的确定性伪随机
        int h = (seed * 31 + attempt * 17) & 0x7FFFFFFF;
        double unit = (h % 2001) / 1000.0 - 1.0;   // [-1.0, 1.0]
        long jittered = base + Math.round(base * JITTER * unit);
        return Math.max(1, Math.min(jittered, MAX_DELAY_MS));
    }

    /**
     * 连接状态，给 UI 显示。
     */
    public enum State {
        /** 没连过。 */
        IDLE,
        /** 正在连。 */
        CONNECTING,
        /** 连着。 */
        CONNECTED,
        /** 断了，正在退避等待重连。 */
        RETRYING,
        /** 放弃了，要用户手动重连。 */
        FAILED;

        /** 中文名。 */
        @NonNull
        public String label() {
            switch (this) {
                case CONNECTING: return "连接中…";
                case CONNECTED: return "已连接";
                case RETRYING: return "重连中…";
                case FAILED: return "连接失败";
                case IDLE:
                default: return "未连接";
            }
        }

        /** 是不是「不用管」的状态。 */
        public boolean isSettled() {
            return this == CONNECTED || this == FAILED || this == IDLE;
        }
    }

    /**
     * 状态机：根据上一次状态和这次结果推下一个状态。
     *
     * @param current 当前状态
     * @param ok      这次尝试成功了没
     * @param decision 失败时的重连决策（成功时传 null）
     * @return 下一个状态
     */
    @NonNull
    public static State next(@NonNull State current, boolean ok, @Nullable Decision decision) {
        if (ok) return State.CONNECTED;
        if (decision != null && decision.retry) return State.RETRYING;
        if (current == State.IDLE) return State.IDLE;
        return State.FAILED;
    }
}
