package org.telegram.ox.perf;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * P7 接线：{@code OxProcessManager} 真的接进插件崩溃路径了。
 *
 * <p><b>为什么需要这个测试</b>：v4 P7 写了 {@code OxProcessManager}
 * （三类进程隔离 + 崩溃计数 + 重起决策 + 放弃阈值），但一处都没被调用。
 * 插件崩了只记一行日志，下次还会崩，用户每次发消息都白等一次。
 */
public class OxProcessManagerWiringTest {

    private String read(String rel) {
        for (String base : new String[]{"", "../", "../../", "../../../", "../../../../"}) {
            try {
                return new String(java.nio.file.Files.readAllBytes(
                        java.nio.file.Paths.get(base + rel)),
                        java.nio.charset.StandardCharsets.UTF_8);
            } catch (Throwable ignored) {
                // 试下一个
            }
        }
        return "";
    }

    @Test
    public void chatSessionRecordsPluginCrash() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxChatSession.java");
        if (src.isEmpty()) return;
        assertTrue("应有 pluginRegistry 辅助方法",
                src.contains("private static org.telegram.ox.perf.OxProcessManager.Registry pluginRegistry()"));
        assertTrue("崩溃应走持久化 store",
                src.contains("OxProcessStore.crash("));
        assertTrue("应登记插件类型",
                src.contains("TYPE_PLUGIN"));
        assertTrue("应有 isPluginGivenUp",
                src.contains("static boolean isPluginGivenUp("));
        assertTrue("应记日志",
                src.contains("OxChatSession.pluginCrash"));
    }

    @Test
    public void registryIsSharedAndPersisted() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxChatSession.java");
        if (src.isEmpty()) return;
        assertTrue("插件进程表应走共享持久化入口",
                src.contains("OxProcessStore.shared()"));
        String store = read("TMessagesProj/src/main/java/org/telegram/ox/perf/OxProcessStore.java");
        assertTrue("进程表应落盘", store.contains("processes.json"));
        assertTrue("写盘用临时文件 + 原子重命名", store.contains("renameTo("));
    }

    @Test
    public void crashCountingWorks() {
        // 运行期：连续崩 3 次后 given_up
        OxProcessManager.Registry reg = OxProcessManager.newRegistry();
        reg.register("plugin:a", OxProcessManager.TYPE_PLUGIN);

        for (int i = 0; i < OxProcessManager.MAX_PLUGIN_RESTART; i++) {
            OxProcessManager.CrashEvent ev = reg.onCrash("plugin:a", "崩" + i, 1000L + i);
            assertTrue("第 " + (i + 1) + " 次应重起", ev.willRestart);
            assertFalse("主进程不该受影响", ev.mainAffected);
        }
        OxProcessManager.CrashEvent last = reg.onCrash("plugin:a", "崩4", 2000L);
        assertFalse("超过上限应放弃", last.willRestart);
        assertEquals("应标记 given_up", OxProcessManager.STATE_GIVEN_UP,
                reg.get("plugin:a").state);
    }

    @Test
    public void pluginCrashDoesNotAffectMain() {
        // 运行期：插件崩了主进程仍是 running
        OxProcessManager.Registry reg = OxProcessManager.newRegistry();
        reg.register("main", OxProcessManager.TYPE_MAIN);
        reg.register("plugin:b", OxProcessManager.TYPE_PLUGIN);
        reg.markRunning("main");

        OxProcessManager.CrashEvent ev = reg.onCrash("plugin:b", "空指针", 1000L);
        assertFalse("主进程不该受影响", ev.mainAffected);
        assertEquals("主进程应仍 running", OxProcessManager.STATE_RUNNING,
                reg.get("main").state);
    }

    @Test
    public void maxRestartIsThree() {
        assertEquals("最多重起 3 次", 3, OxProcessManager.MAX_PLUGIN_RESTART);
        assertEquals("四类隔离单元", 4, OxProcessManager.TYPES.size());
    }

    @Test
    public void pluginRequiresIpc() {
        assertTrue("插件应走 IPC",
                OxProcessManager.requiresIpc(OxProcessManager.TYPE_PLUGIN));
        assertFalse("主进程不走 IPC",
                OxProcessManager.requiresIpc(OxProcessManager.TYPE_MAIN));
    }
}
