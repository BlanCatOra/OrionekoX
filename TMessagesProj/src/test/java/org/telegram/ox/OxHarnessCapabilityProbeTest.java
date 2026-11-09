package org.telegram.ox;

import org.json.JSONObject;
import org.junit.Test;

import static org.junit.Assert.*;

/**
 * NX07：能力只从真实握手结果取，不从静态枚举抄。
 *
 * <p>这条最容易做错的地方是「后端枚举里有 resume，就当作能续轮」。枚举是
 * 静态声明，握手才是事实。这组用例把两者钉开。
 */
public class OxHarnessCapabilityProbeTest {

    @Test public void handshakeThatSaysNothingClaimsNothing() throws Exception {
        OxHarnessCapability capability = OxHarnessCapability.ready("claude", new JSONObject());
        assertEquals(OxHarnessCapability.State.READY, capability.state);
        assertEquals("", capability.protocolVersion);
        // Local compact does not depend on the backend, so a successful handshake
        // always has it. What must stay false is everything the backend would
        // have to provide.
        assertEquals("local", capability.compact);
        assertFalse(capability.resume);
        assertFalse(capability.nonTextEvents);
    }

    @Test public void declaredEnumCapabilitiesAreNotCopiedWhenHandshakeIsSilent() throws Exception {
        // OxHarnessAdapter says Claude Code supports harness compact + resume.
        // The handshake below says nothing, so the answer must be "no".
        OxHarnessAdapter.Capabilities declared = OxHarnessAdapter.capabilities(OxHarnessAdapter.CLAUDE);
        assertNotNull(declared);
        assertTrue("precondition: the static table claims harnessCompact", declared.harnessCompact);

        OxHarnessCapability capability = OxHarnessCapability.ready(OxHarnessAdapter.CLAUDE, new JSONObject());
        assertFalse("a silent handshake must not inherit the enum claim", capability.resume);
        assertEquals("a silent handshake must not claim harness compact",
                "local", capability.compact);
    }

    @Test public void handshakeReportedFieldsAreTakenVerbatim() throws Exception {
        JSONObject handshake = new JSONObject()
                .put("protocolVersion", "2025-01-15")
                .put("capabilities", new JSONObject()
                        .put("compact", true)
                        .put("resume", true)
                        .put("nonTextEvents", true));
        OxHarnessCapability capability = OxHarnessCapability.ready("claude", handshake);
        assertEquals("2025-01-15", capability.protocolVersion);
        assertEquals("harness", capability.compact);
        assertTrue(capability.resume);
        assertTrue(capability.nonTextEvents);
    }

    @Test public void partialHandshakeOnlyClaimsTheReportedPart() throws Exception {
        JSONObject handshake = new JSONObject()
                .put("capabilities", new JSONObject().put("resume", true));
        OxHarnessCapability capability = OxHarnessCapability.ready("hermes", handshake);
        assertTrue(capability.resume);
        assertFalse("nonTextEvents was not reported, so it is not supported", capability.nonTextEvents);
        assertEquals("harness compact was not reported, so only local is available",
                "local", capability.compact);
        assertEquals("", capability.protocolVersion);
    }

    @Test public void unconfiguredAndFailedAreDistinctStates() {
        OxHarnessCapability unconfigured = OxHarnessCapability.unconfigured("claude");
        OxHarnessCapability failed = OxHarnessCapability.failed("claude", "401 令牌被拒");
        assertEquals(OxHarnessCapability.State.UNCONFIGURED, unconfigured.state);
        assertEquals(OxHarnessCapability.State.FAILED, failed.state);
        assertEquals("401 令牌被拒", failed.error);
        assertNotEquals(unconfigured.state, failed.state);
    }

    @Test public void onlyReadyIsUsable() {
        assertFalse(OxHarnessCapability.unconfigured("x").usable());
        assertFalse(OxHarnessCapability.unprobed("x").usable());
        assertFalse(OxHarnessCapability.failed("x", "boom").usable());
        assertTrue(OxHarnessCapability.ready("x", new JSONObject()).usable());
    }
}
