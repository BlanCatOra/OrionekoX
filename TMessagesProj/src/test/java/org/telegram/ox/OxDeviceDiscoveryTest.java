package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

public class OxDeviceDiscoveryTest {

    @Test
    public void serviceTypeIsStable() {
        assertEquals("_ox-harness._tcp.", OxDeviceDiscovery.SERVICE_TYPE);
    }

    @Test
    public void endpointFormat() {
        OxDeviceDiscovery.Device d = new OxDeviceDiscovery.Device("mac-mini", "192.0.2.10", 8765);
        assertEquals("http://192.0.2.10:8765", d.endpoint());
    }

    @Test
    public void endpointWithHostname() {
        OxDeviceDiscovery.Device d = new OxDeviceDiscovery.Device("pc", "pc.local", 9000);
        assertEquals("http://pc.local:9000", d.endpoint());
    }

    @Test
    public void toStringIncludesNameAndEndpoint() {
        OxDeviceDiscovery.Device d = new OxDeviceDiscovery.Device("mac-mini", "192.0.2.20", 8765);
        String s = d.toString();
        assertTrue("应含名字", s.contains("mac-mini"));
        assertTrue("应含地址", s.contains("http://192.0.2.20:8765"));
    }

    @Test
    public void deviceFieldsArePublic() {
        OxDeviceDiscovery.Device d = new OxDeviceDiscovery.Device("a", "1.2.3.4", 80);
        assertEquals("a", d.name);
        assertEquals("1.2.3.4", d.host);
        assertEquals(80, d.port);
    }

    @Test
    public void listenerInterfaceHasBothCallbacks() throws Exception {
        // 编译期保证：两个回调都必须存在
        Class<?> c = OxDeviceDiscovery.Listener.class;
        assertNotNull(c.getMethod("onChanged", java.util.List.class));
        assertNotNull(c.getMethod("onError", String.class));
    }

    @Test
    public void serviceTypeIsDnsSdFormat() {
        String t = OxDeviceDiscovery.SERVICE_TYPE;
        assertTrue(t.matches("_[a-z][a-z0-9-]{0,14}\\._tcp\\."));
    }

    @Test
    public void endpointNeverDoubleSlashes() {
        OxDeviceDiscovery.Device d = new OxDeviceDiscovery.Device("x", "host", 1);
        String e = d.endpoint();
        assertFalse("不该有 ////", e.contains("////"));
        assertTrue("应是 http://", e.startsWith("http://"));
    }
}
