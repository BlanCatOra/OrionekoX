package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

public class OxTransportPolicyTest {

    // ── 一、传输层选型 ──

    @Test
    public void explicitChoiceWins() {
        // 用户显式选了就听用户的，不管 endpoint 长什么样
        assertEquals(OxTransportPolicy.Transport.SSH,
                OxTransportPolicy.choose("http://example.com", OxTransportPolicy.Transport.SSH));
        assertEquals(OxTransportPolicy.Transport.ACP,
                OxTransportPolicy.choose("http://example.com", OxTransportPolicy.Transport.ACP));
    }

    @Test
    public void autoDetectFromScheme() {
        assertEquals(OxTransportPolicy.Transport.SSH,
                OxTransportPolicy.choose("ssh://host:22", null));
        assertEquals(OxTransportPolicy.Transport.ACP,
                OxTransportPolicy.choose("acp://host:9000", null));
        assertEquals(OxTransportPolicy.Transport.HTTP,
                OxTransportPolicy.choose("http://host:8765", null));
        assertEquals(OxTransportPolicy.Transport.HTTP,
                OxTransportPolicy.choose("https://host:8765", null));
    }

    @Test
    public void bareHostDefaultsToHttp() {
        assertEquals(OxTransportPolicy.Transport.HTTP,
                OxTransportPolicy.choose("192.0.2.10:8765", null));
        assertEquals(OxTransportPolicy.Transport.HTTP,
                OxTransportPolicy.choose("pc.local:8765", null));
    }

    @Test
    public void nullEndpointDefaultsToHttp() {
        assertEquals(OxTransportPolicy.Transport.HTTP,
                OxTransportPolicy.choose(null, null));
    }

    @Test
    public void schemeDetectionIsCaseInsensitive() {
        assertEquals(OxTransportPolicy.Transport.SSH,
                OxTransportPolicy.choose("SSH://host", null));
        assertEquals(OxTransportPolicy.Transport.ACP,
                OxTransportPolicy.choose("Acp://host", null));
    }

    @Test
    public void transportKeysRoundTrip() {
        for (OxTransportPolicy.Transport t : OxTransportPolicy.Transport.values()) {
            assertEquals(t, OxTransportPolicy.Transport.fromKey(t.key()));
        }
        // 认不出的返回 HTTP
        assertEquals(OxTransportPolicy.Transport.HTTP,
                OxTransportPolicy.Transport.fromKey("websocket"));
        assertEquals(OxTransportPolicy.Transport.HTTP,
                OxTransportPolicy.Transport.fromKey(null));
    }

    @Test
    public void sshHasWeakestCapabilities() {
        assertFalse("SSH 不支持流式",
                OxTransportPolicy.Transport.SSH.supportsStreaming());
        assertFalse("SSH 不支持工具事件",
                OxTransportPolicy.Transport.SSH.supportsToolEvents());
        assertTrue("HTTP 支持流式",
                OxTransportPolicy.Transport.HTTP.supportsStreaming());
        assertTrue("ACP 支持流式",
                OxTransportPolicy.Transport.ACP.supportsStreaming());
    }

    @Test
    public void everyTransportHasLabel() {
        for (OxTransportPolicy.Transport t : OxTransportPolicy.Transport.values()) {
            assertNotNull(t.label());
            assertFalse("标签不该为空", t.label().isEmpty());
        }
    }

    // ── 二、断线重连 ──

    @Test
    public void authFailureIsNotRetried() {
        for (int status : new int[]{401, 403}) {
            OxTransportPolicy.Decision d = OxTransportPolicy.afterFailure(1, status, 0);
            assertFalse(status + " 不该重试", d.retry);
            assertEquals("不重试时延迟应为 0", 0, d.delayMs);
            assertTrue("应说明是认证问题", d.reason.contains("认证"));
        }
    }

    @Test
    public void clientErrorIsNotRetried() {
        for (int status : new int[]{400, 404, 422}) {
            OxTransportPolicy.Decision d = OxTransportPolicy.afterFailure(1, status, 0);
            assertFalse(status + " 不该重试", d.retry);
        }
    }

    @Test
    public void serverErrorIsRetried() {
        for (int status : new int[]{500, 502, 503}) {
            OxTransportPolicy.Decision d = OxTransportPolicy.afterFailure(1, status, 0);
            assertTrue(status + " 该重试", d.retry);
            assertTrue("延迟应 > 0", d.delayMs > 0);
        }
    }

    @Test
    public void rateLimitIsRetriedWithLongerBackoff() {
        OxTransportPolicy.Decision normal = OxTransportPolicy.afterFailure(1, 500, 0);
        OxTransportPolicy.Decision limited = OxTransportPolicy.afterFailure(1, 429, 0);
        assertTrue("429 该重试", limited.retry);
        assertTrue("429 退避应更久（×3）", limited.delayMs > normal.delayMs);
        assertTrue("应说明被限流", limited.reason.contains("限流"));
    }

    @Test
    public void networkErrorIsRetried() {
        // status = 0 表示不是 HTTP 错误（连接超时 / DNS 失败）
        OxTransportPolicy.Decision d = OxTransportPolicy.afterFailure(1, 0, 0);
        assertTrue("网络异常该重试", d.retry);
        assertTrue("应说明是网络问题", d.reason.contains("网络"));
    }

    @Test
    public void backoffGrowsExponentially() {
        long d1 = OxTransportPolicy.baseDelay(1);
        long d2 = OxTransportPolicy.baseDelay(2);
        long d3 = OxTransportPolicy.baseDelay(3);
        long d4 = OxTransportPolicy.baseDelay(4);
        assertEquals("第 1 次 1s", 1000, d1);
        assertEquals("第 2 次 2s", 2000, d2);
        assertEquals("第 3 次 4s", 4000, d3);
        assertEquals("第 4 次 8s", 8000, d4);
    }

    @Test
    public void backoffIsCapped() {
        long d = OxTransportPolicy.baseDelay(20);
        assertEquals("封顶 30s", OxTransportPolicy.MAX_DELAY_MS, d);
    }

    @Test
    public void givesUpAfterMaxAttempts() {
        OxTransportPolicy.Decision d =
                OxTransportPolicy.afterFailure(OxTransportPolicy.MAX_ATTEMPTS, 500, 0);
        assertFalse("超过最大次数该放弃", d.retry);
        assertTrue("应提示手动重连", d.reason.contains("手动"));
    }

    @Test
    public void jitterIsDeterministic() {
        // 同样的 seed + attempt 必须得到同样的延迟（可重现）
        long a = OxTransportPolicy.afterFailure(3, 500, 12345).delayMs;
        long b = OxTransportPolicy.afterFailure(3, 500, 12345).delayMs;
        assertEquals("同 seed 同 attempt 应一致", a, b);
    }

    @Test
    public void jitterStaysWithinBounds() {
        // 抖动幅度 ±20%，不能超出
        for (int seed = 0; seed < 100; seed++) {
            long base = OxTransportPolicy.baseDelay(3);   // 4000
            long d = OxTransportPolicy.afterFailure(3, 500, seed).delayMs;
            assertTrue("延迟不该低于基准 80%: " + d, d >= base * 0.79);
            assertTrue("延迟不该高于基准 120%: " + d, d <= base * 1.21);
        }
    }

    @Test
    public void differentSeedsGiveDifferentDelays() {
        // 不同 seed 应该给出不同延迟（否则抖动没意义）
        long a = OxTransportPolicy.afterFailure(3, 500, 1).delayMs;
        long b = OxTransportPolicy.afterFailure(3, 500, 999).delayMs;
        assertTrue("不同 seed 应有差异", a != b);
    }

    // ── 三、状态机 ──

    @Test
    public void successGoesToConnected() {
        assertEquals(OxTransportPolicy.State.CONNECTED,
                OxTransportPolicy.next(OxTransportPolicy.State.CONNECTING, true, null));
        assertEquals(OxTransportPolicy.State.CONNECTED,
                OxTransportPolicy.next(OxTransportPolicy.State.RETRYING, true, null));
    }

    @Test
    public void retryableFailureGoesToRetrying() {
        OxTransportPolicy.Decision d = OxTransportPolicy.afterFailure(1, 500, 0);
        assertEquals(OxTransportPolicy.State.RETRYING,
                OxTransportPolicy.next(OxTransportPolicy.State.CONNECTING, false, d));
    }

    @Test
    public void terminalFailureGoesToFailed() {
        OxTransportPolicy.Decision d = OxTransportPolicy.afterFailure(1, 401, 0);
        assertEquals(OxTransportPolicy.State.FAILED,
                OxTransportPolicy.next(OxTransportPolicy.State.CONNECTING, false, d));
    }

    @Test
    public void idleStaysIdleOnFailure() {
        // 从没连过就失败，不该显示「连接失败」——显示「未连接」更准确
        OxTransportPolicy.Decision d = OxTransportPolicy.afterFailure(1, 401, 0);
        assertEquals(OxTransportPolicy.State.IDLE,
                OxTransportPolicy.next(OxTransportPolicy.State.IDLE, false, d));
    }

    @Test
    public void everyStateHasLabel() {
        for (OxTransportPolicy.State s : OxTransportPolicy.State.values()) {
            assertNotNull(s.label());
            assertFalse("标签不该为空", s.label().isEmpty());
        }
    }

    @Test
    public void settledStates() {
        assertTrue(OxTransportPolicy.State.CONNECTED.isSettled());
        assertTrue(OxTransportPolicy.State.FAILED.isSettled());
        assertTrue(OxTransportPolicy.State.IDLE.isSettled());
        assertFalse("连接中不该算 settled", OxTransportPolicy.State.CONNECTING.isSettled());
        assertFalse("重连中不该算 settled", OxTransportPolicy.State.RETRYING.isSettled());
    }
}
