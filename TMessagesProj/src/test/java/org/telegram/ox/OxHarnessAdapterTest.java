package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.util.Set;

/**
 * 12 种 harness 的元数据表核对。
 *
 * <p>为什么值得单测：这张表决定了「Agent 编辑器里选某个 harness 之后，
 * 会不会显示『还没有可用的接入方式』」。表里 id 拼错一个字母、
 * label 忘了填、note 写空，UI 上就是一栏空白或者一条误导性提示，
 * 而手动点遍 12 种 harness 很容易漏。这里把它钉成断言。
 *
 * <p>清单 P9-1「12 种 harness 元数据表正确」就是这个测试。
 */
public class OxHarnessAdapterTest {

    /** 12 种 harness 的 id，顺序与 OxHarnessAdapter 的常量声明一致。 */
    private static final String[] ALL = {
            OxHarnessAdapter.API,
            OxHarnessAdapter.LAN,
            OxHarnessAdapter.OXLINUX,
            OxHarnessAdapter.CLAUDE,
            OxHarnessAdapter.OPENCODE,
            OxHarnessAdapter.COMMANDCODE,
            OxHarnessAdapter.OPENCLAW,
            OxHarnessAdapter.HERMES,
            OxHarnessAdapter.CODEBUDDY,
            OxHarnessAdapter.DSH,
            OxHarnessAdapter.PI,
            OxHarnessAdapter.DEVICE,
            OxHarnessAdapter.GENERIC,
    };

    @Test
    public void tableHasExactlyThirteenEntries() {
        Set<String> ids = OxHarnessAdapter.ids();
        assertEquals("CAPS 表应有 13 条", 13, ids.size());
        for (String id : ALL) {
            assertTrue("缺少 harness：" + id, ids.contains(id));
        }
    }

    @Test
    public void everyEntryHasLabelAndNote() {
        for (String id : ALL) {
            OxHarnessAdapter.Capabilities c = OxHarnessAdapter.capabilities(id);
            assertNotNull("capabilities(" + id + ") 返回 null", c);
            assertEquals("id 不一致：" + id, id, c.id);
            assertNotNull("label 为 null：" + id, c.label);
            assertFalse("label 为空：" + id, c.label.trim().isEmpty());
            // label 不能退化成 id 本身 —— label() 的兜底路径就是返回 id，
            // 如果表里 label 写成了 id，等于没填。
            assertFalse("label 与 id 相同（等于没填）：" + id, id.equals(c.label));
            assertNotNull("note 为 null：" + id, c.note);
            assertFalse("note 为空：" + id, c.note.trim().isEmpty());
            assertNotNull("toolProtocol 为 null：" + id, c.toolProtocol);
        }
    }

    @Test
    public void labelFallsBackToIdForUnknownHarness() {
        // 表里没有的 id，label() 应原样返回，不能抛异常
        assertEquals("brand-new-thing", OxHarnessAdapter.label("brand-new-thing"));
        // null 走 API 直连
        assertEquals("API 直连", OxHarnessAdapter.label(null));
    }

    @Test
    public void localApiOnlyForApiAndNull() {
        OxAgent api = new OxAgent();
        api.harness = OxHarnessAdapter.API;
        assertTrue(OxHarnessAdapter.isLocalApi(api));

        OxAgent empty = new OxAgent();
        empty.harness = "";
        assertTrue("空 harness 视为 API 直连", OxHarnessAdapter.isLocalApi(empty));

        OxAgent nullHarness = new OxAgent();
        nullHarness.harness = null;
        assertTrue("null harness 视为 API 直连", OxHarnessAdapter.isLocalApi(nullHarness));

        OxAgent claude = new OxAgent();
        claude.harness = OxHarnessAdapter.CLAUDE;
        assertFalse("Claude Code 不是本地 API", OxHarnessAdapter.isLocalApi(claude));

        OxAgent container = new OxAgent();
        container.harness = OxHarnessAdapter.OXLINUX;
        assertFalse("OxLinux 不是本地 API", OxHarnessAdapter.isLocalApi(container));

        assertTrue("null agent 视为本地 API", OxHarnessAdapter.isLocalApi(null));
    }

    /**
     * 有桥接实现的四种：Claude Code / OpenCode / CommandCode / OpenClaw。
     *
     * <p>{@code OxHarnessTransport.supports} 必须与这四种严格对齐 ——
     * 多算一种会让用户点了「测试连接」收到一个 NotImplemented，
     * 少算一种会让已经能跑通的 harness 掉进「还没有可用的接入方式」。
     */
    @Test
    public void transportSupportsEveryBridgedHarness() {
        // 2026-11-12：bridge 从 4 个扩到 9 个（+fake = 10），
        // App 侧 supports() 必须同步。
        //
        // 模拟器实测发现的 bug：agent.harness 设成 fake 发消息，
        // App 回「「fake」还没有可用的接入方式」——bridge 明明支持。
        String[] bridged = {
                // 原生 CLI harness
                OxHarnessAdapter.CLAUDE,
                OxHarnessAdapter.OPENCODE,
                OxHarnessAdapter.COMMANDCODE,
                OxHarnessAdapter.OPENCLAW,
                // 通用 CLI 模板 harness（2026-11-12 新增）
                OxHarnessAdapter.HERMES,
                OxHarnessAdapter.CODEBUDDY,
                OxHarnessAdapter.DSH,
                OxHarnessAdapter.PI,
                OxHarnessAdapter.GENERIC,
                // bridge 的测试 harness
                "fake",
        };
        for (String id : bridged) {
            assertTrue("应该支持：" + id, OxHarnessTransport.supports(id));
        }
        for (String id : ALL) {
            boolean isBridged = java.util.Arrays.asList(bridged).contains(id);
            assertEquals("supports(" + id + ") 与桥接实现不符",
                    isBridged, OxHarnessTransport.supports(id));
        }
    }

    /**
     * 每种 harness 的 compact 归属必须明确：要么本地管，要么 harness 自己管。
     *
     * <p>两个都 false 意味着「谁都不管」—— 上下文会一直涨到爆。
     * 表里 Hermes / CodeBuddy / DeepSeek Harness / Pi / 通用 Harness 都是
     * 两个 false，它们靠用户手填 compact 命令（note 里写了「需自定义 compact 命令」）。
     * 所以这条只断言 note 里说清了这个事实，不强制两种 compact 之一为 true。
     */
    @Test
    public void compactOwnershipIsDocumented() {
        for (String id : ALL) {
            OxHarnessAdapter.Capabilities c = OxHarnessAdapter.capabilities(id);
            if (!c.localCompact && !c.harnessCompact) {
                String note = c.note;
                assertTrue(
                        id + " 两边都不管 compact，note 必须说明要用户自己配，实际：" + note,
                        note.contains("compact") || note.contains("压缩"));
            }
        }
    }

    /** API 直连必须是唯一「本地 compact」的形态；harness 形态不能同时占两边的语义。 */
    @Test
    public void onlyDirectApiAndLanUseLocalCompact() {
        // 局域网服务跟 API 直连一样：请求走 OpenAI 兼容端点，没有自己的
        // compact 命令，所以压缩也只能在本地做。
        java.util.Set<String> allowed = new java.util.HashSet<>();
        allowed.add(OxHarnessAdapter.API);
        allowed.add(OxHarnessAdapter.LAN);
        for (String id : ALL) {
            OxHarnessAdapter.Capabilities c = OxHarnessAdapter.capabilities(id);
            if (c.localCompact) {
                assertTrue("只有 API 直连与局域网服务该走本地 compact，实际还有：" + id,
                        allowed.contains(id));
            }
        }
    }
}
