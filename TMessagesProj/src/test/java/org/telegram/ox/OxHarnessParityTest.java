package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.LinkedHashSet;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

public class OxHarnessParityTest {

    private static final String BRIDGE = "tools/ox-harness-bridge.py";

    /** 读 bridge 的 HARNESSES 元组。找不到返回空集。 */
    private Set<String> bridgeHarnesses() {
        Set<String> out = new LinkedHashSet<>();
        String src = readBridge();
        if (src.isEmpty()) return out;
        // HARNESSES = ( "a", "b", ... )
        Matcher block = Pattern.compile(
                "HARNESSES\\s*=\\s*\\(([^)]*)\\)", Pattern.DOTALL).matcher(src);
        if (!block.find()) return out;
        Matcher name = Pattern.compile("\"([a-z_]+)\"").matcher(block.group(1));
        while (name.find()) out.add(name.group(1));
        return out;
    }

    private String readBridge() {
        for (String base : new String[]{"", "../", "../../", "../../../", "../../../../"}) {
            try {
                File f = new File(base + BRIDGE);
                if (f.isFile()) {
                    return new String(Files.readAllBytes(f.toPath()), StandardCharsets.UTF_8);
                }
            } catch (Throwable ignored) {
                // 试下一个
            }
        }
        return "";
    }

    @Test
    public void appSupportsEveryBridgeHarness() {
        Set<String> bridge = bridgeHarnesses();
        if (bridge.isEmpty()) return;   // 找不到 bridge 源码，跳过

        StringBuilder bad = new StringBuilder();
        for (String h : bridge) {
            if (!OxHarnessTransport.supports(h)) {
                bad.append("  ").append(h).append('\n');
            }
        }
        assertTrue("这些 harness bridge 支持但 App 不认：\n" + bad,
                bad.length() == 0);
    }

    @Test
    public void bridgeHasExpectedCount() {
        Set<String> bridge = bridgeHarnesses();
        if (bridge.isEmpty()) return;
        // 2026-11-12：4 原生 + 5 通用模板 + fake = 10
        assertTrue("bridge 应有 10 个 harness，实际 " + bridge.size()
                + ": " + bridge, bridge.size() == 10);
    }

    @Test
    public void genericCliHarnessesAreSupported() {
        // 这 5 个是 2026-11-12 新增的通用 CLI 模板 harness
        for (String h : new String[]{"hermes", "codebuddy", "dsh", "pi", "generic"}) {
            assertTrue("App 应支持 " + h, OxHarnessTransport.supports(h));
        }
    }

    @Test
    public void nativeCliHarnessesAreSupported() {
        for (String h : new String[]{"claude", "commandcode", "opencode", "openclaw"}) {
            assertTrue("App 应支持 " + h, OxHarnessTransport.supports(h));
        }
    }

    @Test
    public void fakeIsSupportedForTesting() {
        // fake 是 bridge 的测试 harness。App 允许它走 bridge——
        // bridge 没开 --enable-fake 会返回明确错误，比 App 直接拒绝好。
        assertTrue("App 应允许 fake 走 bridge", OxHarnessTransport.supports("fake"));
    }

    @Test
    public void nonBridgeHarnessesAreNotSupported() {
        // 这 4 个有各自通道，不走 host bridge
        for (String h : new String[]{"api", "lan", "oxlinux", "device"}) {
            assertFalse(h + " 不该走 bridge", OxHarnessTransport.supports(h));
        }
    }

    @Test
    public void nullAndUnknownAreNotSupported() {
        assertFalse("null 不该支持", OxHarnessTransport.supports(null));
        assertFalse("未知名字不该支持", OxHarnessTransport.supports("not-a-harness"));
        assertFalse("空串不该支持", OxHarnessTransport.supports(""));
    }
}
