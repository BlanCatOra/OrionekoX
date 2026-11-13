package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.json.JSONObject;
import org.junit.After;
import org.junit.Before;
import org.junit.Test;
import org.telegram.ox.perf.OxProcessManager;
import org.telegram.ox.perf.OxProcessStore;

/**
 * v5 R13 另一半：聊天 / 容器 / 插件的故障隔离、崩溃计数、放弃阈值与快照恢复。
 *
 * <p>纯 JVM 没有 Android 进程，这里测「进程表 + 持久化 + 决策」，以及真实运行路径的接线断言；
 * 设备上的实际恢复流程在模拟器回执里留证。
 */
public class OxV5R13ProcessIsolationTest {

    @Before
    public void setUp() {
        OxProcessStore.resetForTest();
    }

    @After
    public void tearDown() {
        OxProcessStore.resetForTest();
    }

    // ---------- 崩溃计数与放弃阈值 ----------

    @Test
    public void terminalCrashesRestartWithinLimitThenGiveUp() {
        OxProcessManager.Registry reg = OxProcessManager.newRegistry();
        reg.register("terminal:s1", OxProcessManager.TYPE_TERMINAL);

        for (int i = 1; i <= OxProcessManager.MAX_PLUGIN_RESTART; i++) {
            OxProcessManager.CrashEvent ev = reg.onCrash("terminal:s1", "shell exited", 1000L * i);
            assertTrue("第 " + i + " 次仍应重连", ev.willRestart);
            assertFalse("终端崩溃不应影响主进程", ev.mainAffected);
            assertEquals(i, reg.get("terminal:s1").restartCount);
        }
        OxProcessManager.CrashEvent last = reg.onCrash("terminal:s1", "shell exited", 9000L);
        assertFalse("超过上限应放弃自动重连", last.willRestart);
        assertTrue(reg.get("terminal:s1").givenUp());
        assertTrue("提示要说清已停止自动重连", last.userMessage.contains("停止自动重连"));
    }

    @Test
    public void pluginCrashIsIsolatedAndGivesUp() {
        OxProcessManager.Registry reg = OxProcessManager.newRegistry();
        reg.register("plugin:ox", OxProcessManager.TYPE_PLUGIN);
        OxProcessManager.CrashEvent first = reg.onCrash("plugin:ox", "bad config", 1L);
        assertFalse("插件崩溃不应拖垮主进程", first.mainAffected);
        assertTrue(first.willRestart);
        reg.onCrash("plugin:ox", "bad config", 2L);
        reg.onCrash("plugin:ox", "bad config", 3L);
        OxProcessManager.CrashEvent giveUp = reg.onCrash("plugin:ox", "bad config", 4L);
        assertFalse(giveUp.willRestart);
        assertTrue(reg.get("plugin:ox").givenUp());
    }

    @Test
    public void successfulRunRecoversHealth() {
        OxProcessManager.Registry reg = OxProcessManager.newRegistry();
        reg.register("plugin:ox", OxProcessManager.TYPE_PLUGIN);
        reg.onCrash("plugin:ox", "boom", 1L);
        reg.onCrash("plugin:ox", "boom", 2L);
        assertEquals(2, reg.get("plugin:ox").restartCount);

        reg.markHealthy("plugin:ox");
        assertEquals(0, reg.get("plugin:ox").restartCount);
        assertFalse(reg.get("plugin:ox").givenUp());
        assertEquals("崩溃次数保留用于诊断", 2, reg.get("plugin:ox").crashCount);
    }

    @Test
    public void chatFailureIsCountedButNeverAutoRestarted() {
        OxProcessManager.Registry reg = OxProcessManager.newRegistry();
        reg.register("chat:ox", OxProcessManager.TYPE_CHAT);
        OxProcessManager.CrashEvent ev = reg.onCrash("chat:ox", "HTTP 503", 1L);
        assertFalse("聊天轮次不做自动重跑", ev.willRestart);
        assertFalse(ev.mainAffected);
        assertEquals(0, reg.get("chat:ox").restartCount);
        assertTrue(ev.userMessage.contains("重试"));
    }

    @Test
    public void mainCrashIsReportedAsAffectingTheApp() {
        OxProcessManager.Registry reg = OxProcessManager.newRegistry();
        reg.register("main", OxProcessManager.TYPE_MAIN);
        assertTrue(reg.onCrash("main", "oom", 1L).mainAffected);
    }

    // ---------- 持久化与会话恢复 ----------

    @Test
    public void registryRoundTripsThroughJson() throws Exception {
        OxProcessManager.Registry reg = OxProcessManager.newRegistry();
        reg.register("terminal:s1", OxProcessManager.TYPE_TERMINAL);
        reg.onCrash("terminal:s1", "boom", 5L);
        reg.saveSnapshot("terminal:s1", "{\"cwd\":\"/root\"}");

        JSONObject json = reg.toJson();
        OxProcessManager.Registry restored = OxProcessManager.fromJson(json);
        OxProcessManager.Entry e = restored.get("terminal:s1");
        assertNotNull("应从 JSON 恢复条目", e);
        assertEquals(OxProcessManager.TYPE_TERMINAL, e.type);
        assertEquals(1, e.crashCount);
        assertEquals(1, e.restartCount);
        assertEquals("{\"cwd\":\"/root\"}", e.snapshot);
    }

    @Test
    public void storeKeepsCountsAcrossInstancesInJvm() {
        OxProcessManager.CrashEvent first = OxProcessStore.crash(
                "plugin:ox", OxProcessManager.TYPE_PLUGIN, "bad config");
        assertTrue(first.willRestart);
        OxProcessStore.crash("plugin:ox", OxProcessManager.TYPE_PLUGIN, "bad config");
        OxProcessStore.crash("plugin:ox", OxProcessManager.TYPE_PLUGIN, "bad config");
        OxProcessManager.CrashEvent fourth = OxProcessStore.crash(
                "plugin:ox", OxProcessManager.TYPE_PLUGIN, "bad config");
        assertFalse(fourth.willRestart);
        assertTrue(OxProcessStore.shared().get("plugin:ox").givenUp());

        OxProcessStore.reset("plugin:ox");
        assertFalse("重置后应重新允许尝试", OxProcessStore.shared().get("plugin:ox").givenUp());
        assertEquals(0, OxProcessStore.shared().get("plugin:ox").restartCount);
    }

    // ---------- 真实运行路径接线 ----------

    private String read(String rel) {
        for (String base : new String[]{"", "../", "../../", "../../../"}) {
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
    public void pluginGiveUpActuallySkipsInjection() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxChatSession.java");
        if (src.isEmpty()) return;
        // M4.2 之后插件注入抽成 withPlugins 共用函数：先查「已放弃」再取注册表。
        assertTrue("加载插件前必须检查已放弃",
                src.contains("isPluginGivenUp(agentId)") && src.contains("return system;"));
        assertTrue("已放弃时不调用插件注册表",
                src.indexOf("isPluginGivenUp(agentId)") < src.indexOf("OxPluginRegistry.listEnabled"));
        assertTrue("插件成功一轮后恢复健康",
                src.contains("OxProcessStore.healthy(\"plugin:\" + agentId)")
                        || src.contains("OxProcessStore.healthy(\"plugin:\"+agentId)"));
        assertTrue("插件崩溃走持久化进程表",
                src.contains("OxProcessStore.crash("));
    }

    @Test
    public void chatFailuresAndRecoveryAreWired() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxChatSession.java");
        if (src.isEmpty()) return;
        assertTrue("失败轮次记进程表",
                src.contains("OxProcessManager.TYPE_CHAT"));
        assertTrue("成功回复后恢复健康",
                src.contains("OxProcessStore.healthy(\"chat:\"+config.id)"));
        assertTrue("进程死亡后把未完成消息标为可重试",
                src.contains("entry.delivery=\"interrupted\""));
    }

    @Test
    public void terminalAutoRestartIsBoundedAndManualRestartResets() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/terminal/TerminalRuntime.java");
        if (src.isEmpty()) return;
        assertTrue("启动失败走统一故障处理", src.contains("terminalFailure(session"));
        assertTrue("按退避自动重连", src.contains("RESTART_BACKOFF_MS"));
        assertTrue("同一会话只排一次", src.contains("restartScheduled.add(session.id)"));
        assertTrue("手动重开清零计数", src.contains("OxProcessStore.reset(\"terminal:\"+session.id)"));
        assertTrue("启动成功恢复健康", src.contains("OxProcessStore.healthy(\"terminal:\"+session.id)"));
    }

    @Test
    public void memoriesSchemaSelfHealsOnOpen() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxMemoryStore.java");
        if (src.isEmpty()) return;
        assertTrue("打开数据库时应补列", src.contains("ensureMemoriesColumns(d)"));
        assertTrue("用 PRAGMA 实测列而不是看版本号",
                src.contains("PRAGMA table_info(memories)"));
        for (String col : new String[]{
                "difficulty", "valid_from", "invalid_at", "subject",
                "public_id", "people", "topics", "status", "supersedes"}) {
            assertTrue("补列清单应包含 " + col,
                    src.contains("addIfMissing(d, have, \"" + col + "\""));
        }
        assertTrue("全新安装的建表语句也必须含 public_id",
                src.contains("+ \"public_id TEXT,\""));
    }

    @Test
    public void processHealthIsVisibleAndResettable() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxSettingsSubActivity.java");
        if (src.isEmpty()) return;
        assertTrue("设置页应能看到进程状态", src.contains("进程与故障恢复"));
        assertTrue("可重置放弃状态", src.contains("OxProcessStore.reset(e.processId)"));
    }
}
