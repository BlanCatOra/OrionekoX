package org.telegram.ox;

import org.json.JSONObject;
import org.junit.Test;

import static org.junit.Assert.*;

/**
 * NX07：Harness 实际能力状态。
 *
 * <p>核心不变量：能力只从真实握手结果取，不从静态枚举抄。握手没说的
 * 字段一律按不支持处理。
 */
public class OxHarnessCapabilityTest {

    @Test public void unconfiguredIsNotUsable() {
        OxHarnessCapability c = OxHarnessCapability.unconfigured("claude");
        assertEquals(OxHarnessCapability.State.UNCONFIGURED, c.state);
        assertFalse(c.usable());
        assertTrue(c.summary().contains("未配置"));
    }

    @Test public void unprobedIsNotUsable() {
        OxHarnessCapability c = OxHarnessCapability.unprobed("claude");
        assertEquals(OxHarnessCapability.State.UNPROBED, c.state);
        assertFalse("没探测过不能算可用", c.usable());
    }

    @Test public void failedKeepsReason() {
        OxHarnessCapability c = OxHarnessCapability.failed("claude", "connection refused");
        assertEquals(OxHarnessCapability.State.FAILED, c.state);
        assertFalse(c.usable());
        assertTrue(c.summary().contains("connection refused"));
    }

    @Test public void readyWithEmptyHandshakeClaimsNothing() {
        OxHarnessCapability c = OxHarnessCapability.ready("claude", new JSONObject());
        assertEquals(OxHarnessCapability.State.READY, c.state);
        assertTrue(c.usable());
        // 握手什么都没说：不能凭空声称支持续轮或非文本事件。
        assertFalse(c.resume);
        assertFalse(c.nonTextEvents);
        assertEquals("", c.protocolVersion);
        // 本地 compact 不依赖后端，握手成功就能用。
        assertEquals("local", c.compact);
    }

    @Test public void readyReadsCapabilitiesFromHandshake() throws Exception {
        JSONObject handshake = new JSONObject()
                .put("protocolVersion", "2025-06-18")
                .put("capabilities", new JSONObject()
                        .put("compact", true)
                        .put("resume", true)
                        .put("nonTextEvents", true));
        OxHarnessCapability c = OxHarnessCapability.ready("opencode", handshake);
        assertEquals("2025-06-18", c.protocolVersion);
        assertEquals("harness", c.compact);
        assertTrue(c.resume);
        assertTrue(c.nonTextEvents);
    }

    @Test public void partialCapabilitiesAreNotInflated() throws Exception {
        JSONObject handshake = new JSONObject()
                .put("capabilities", new JSONObject().put("resume", true));
        OxHarnessCapability c = OxHarnessCapability.ready("claude", handshake);
        assertTrue(c.resume);
        assertFalse("没说的不能猜成支持", c.nonTextEvents);
        assertEquals("local", c.compact);
    }

    @Test public void supportsCompactFlagAloneIsEnough() throws Exception {
        JSONObject handshake = new JSONObject().put("supportsCompact", true);
        assertEquals("harness", OxHarnessCapability.ready("x", handshake).compact);
    }

    @Test public void nullHandshakeIsSafe() {
        OxHarnessCapability c = OxHarnessCapability.ready("x", null);
        assertEquals(OxHarnessCapability.State.READY, c.state);
        assertEquals("local", c.compact);
    }

    @Test public void summaryStatesAreDistinct() {
        String a = OxHarnessCapability.unconfigured("x").summary();
        String b = OxHarnessCapability.unprobed("x").summary();
        String c = OxHarnessCapability.failed("x", "e").summary();
        String d = OxHarnessCapability.ready("x", new JSONObject()).summary();
        assertEquals(4, new java.util.HashSet<>(
                java.util.Arrays.asList(a, b, c, d)).size());
    }
}
