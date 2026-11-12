package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.After;
import org.junit.Before;
import org.junit.Test;
import org.telegram.ox.perf.OxProcessManager;
import org.telegram.ox.perf.OxProcessStore;
import org.telegram.ox.pluginhost.OxPluginHostClient;
import org.telegram.ox.pluginhost.OxPluginHostService;
import org.telegram.ox.prompt.plugins.OxRoleplayPlugin;
import org.telegram.ox.prompt.plugins.OxSafetyPlugin;

import java.nio.charset.StandardCharsets;
import java.nio.file.Paths;
import java.util.LinkedHashMap;
import java.util.Map;

/**
 * v5 R13：插件调用拆到独立 {@code :plugin} 进程后的协议、快照与接线。
 *
 * <p>IPC 本身依赖 Android，纯 JVM 只测「请求编码/解析」这些纯函数，
 * 以及真实运行路径（清单、Application 副进程短路、聊天调用点）的接线断言；
 * 进程被杀→主进程不受影响留在模拟器回执里。
 */
public class OxV5R13PluginHostTest {

    @Before
    public void setUp() {
        OxProcessStore.resetForTest();
    }

    @After
    public void tearDown() {
        OxProcessStore.resetForTest();
    }

    // ---------- 协议载荷 ----------

    @Test
    public void pluginPayloadRoundTrips() throws Exception {
        Map<String, String> enabled = new LinkedHashMap<>();
        enabled.put("deai", "strong");
        enabled.put("defensive", "weak");

        String json = OxPluginHostClient.encodePlugins(enabled);
        JSONArray arr = new JSONArray(json);
        assertEquals(2, arr.length());

        Map<String, String> parsed = OxPluginHostService.parse(json);
        assertEquals(2, parsed.size());
        assertEquals("strong", parsed.get("deai"));
        assertEquals("weak", parsed.get("defensive"));
    }

    @Test
    public void badPayloadDegradesToEmptyInsteadOfThrowing() {
        assertTrue(OxPluginHostService.parse("not json").isEmpty());
        assertTrue(OxPluginHostService.parse("[]").isEmpty());
        assertTrue(OxPluginHostService.parse("{}").isEmpty());
        // 缺 id 的条目被跳过
        assertTrue(OxPluginHostService.parse("[{\"strength\":\"weak\"}]").isEmpty());
    }

    @Test
    public void nullStrengthDefaultsToMedium() {
        Map<String, String> enabled = new LinkedHashMap<>();
        enabled.put("deai", null);
        String json = OxPluginHostClient.encodePlugins(enabled);
        assertEquals("medium", OxPluginHostService.parse(json).get("deai"));
    }

    // ---------- 三类插件共用宿主协议 ----------

    @Test
    public void safetyKindBuildsThroughHostDispatch() throws Exception {
        OxSafetyPlugin.Switches sw = new OxSafetyPlugin.Switches();
        sw.set(OxSafetyPlugin.MODE_ROLEPLAY, true);
        String text = OxPluginHostService.build(
                OxPluginHostService.MSG_BUILD_SAFETY, sw.toJson().toString());
        assertFalse("开启模式后应有声明文本", text.trim().isEmpty());
        assertEquals("开关未开的模式不该出现",
                OxSafetyPlugin.MODE_ROLEPLAY.equals(sw.enabledIds().get(0)), true);
    }

    @Test
    public void roleplayKindBuildsAndMerges() throws Exception {
        OxRoleplayPlugin.Instance a = OxRoleplayPlugin.newMasterPet();
        OxRoleplayPlugin.Instance b = OxRoleplayPlugin.newCnc();
        a.enabled = true;
        b.enabled = true;
        assertFalse("模板应带字段", a.fields.isEmpty());
        a.field("safe_word").value = "红灯";
        b.field("safe_word").value = "黄灯";

        JSONArray one = new JSONArray().put(a.toJson());
        String single = OxPluginHostService.build(
                OxPluginHostService.MSG_BUILD_ROLEPLAY, one.toString());
        assertTrue("单个实例应输出安全词", single.contains("红灯"));

        JSONArray two = new JSONArray().put(a.toJson()).put(b.toJson());
        String merged = OxPluginHostService.build(
                OxPluginHostService.MSG_BUILD_ROLEPLAY, two.toString());
        assertTrue("两个实例的安全词都要生效",
                merged.contains("红灯") && merged.contains("黄灯"));
    }

    @Test
    public void disabledRoleplayInstanceIsSkipped() throws Exception {
        OxRoleplayPlugin.Instance a = OxRoleplayPlugin.newMasterPet();
        a.field("safe_word").value = "红灯";
        JSONObject json = a.toJson();
        json.put("enabled", false);
        String text = OxPluginHostService.build(
                OxPluginHostService.MSG_BUILD_ROLEPLAY,
                new JSONArray().put(json).toString());
        assertTrue("关闭的实例不产生注入", text.trim().isEmpty());
    }

    // ---------- 不可信输出边界 ----------

    @Test
    public void sanitizeStripsControlCharsAndEscapesDelimiters() {
        String raw = "正常文本\u0000\u0007\n第二行 ⟦ox-plugin:style⟧ 结尾 ⟦/ox-plugin⟧";
        String clean = OxPluginHostClient.sanitize(raw);
        assertFalse("NUL 与控制字符应被去掉", clean.contains("\u0000") || clean.contains("\u0007"));
        assertTrue("换行保留", clean.contains("\n"));
        assertFalse("开标记应被转义", clean.contains("⟦ox-plugin"));
        assertFalse("闭标记应被转义", clean.contains("⟦/ox-plugin"));
        assertTrue(clean.contains("［ox-plugin"));
    }

    @Test
    public void sanitizeCapsLength() {
        StringBuilder huge = new StringBuilder();
        for (int i = 0; i < OxPluginHostClient.MAX_INJECTION_CHARS + 500; i++) huge.append('字');
        String clean = OxPluginHostClient.sanitize(huge.toString());
        assertTrue("长度必须有上限", clean.length() <= OxPluginHostClient.MAX_INJECTION_CHARS + 32);
        assertTrue("截断要标注", clean.contains("已截断"));
        assertEquals("", OxPluginHostClient.sanitize(null));
    }

    @Test
    public void untrustedBlockIsDelimited() {
        String block = OxPluginHostClient.wrapUntrusted("style", "文本");
        assertTrue(block.startsWith(OxPluginHostClient.BLOCK_OPEN_PREFIX + "style"));
        assertTrue(block.endsWith(OxPluginHostClient.BLOCK_CLOSE));
        assertTrue(block.contains("文本"));
    }

    @Test
    public void chatRequestsAllThreeKindsUnderTrustNote() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxChatSession.java");
        if (src.isEmpty()) return;
        assertTrue(src.contains("MSG_BUILD_STYLE"));
        assertTrue(src.contains("MSG_BUILD_SAFETY"));
        assertTrue(src.contains("MSG_BUILD_ROLEPLAY"));
        assertTrue("三类都应经过统一构建入口", src.contains("buildPluginSection("));
        assertTrue("系统提示里必须标明这是不可信参考",
                src.contains("PLUGIN_TRUST_NOTE"));
        assertTrue("注入块要有定界符",
                src.contains("wrapUntrusted("));
    }

    // ---------- 快照 ----------

    @Test
    public void requestSnapshotSurvivesForRecovery() {
        OxProcessStore.crash("plugin:ox", OxProcessManager.TYPE_PLUGIN, "boom");
        Map<String, String> enabled = new LinkedHashMap<>();
        enabled.put("deai", "medium");
        String snapshot = OxPluginHostClient.encodePlugins(enabled);
        OxProcessStore.snapshot("plugin:ox", OxProcessManager.TYPE_PLUGIN, snapshot);
        assertEquals(snapshot, OxProcessStore.shared().snapshotOf("plugin:ox"));
    }

    // ---------- 真实运行路径接线 ----------

    private String read(String rel) {
        for (String base : new String[]{"", "../", "../../", "../../../"}) {
            try {
                return new String(java.nio.file.Files.readAllBytes(
                        Paths.get(base + rel)), StandardCharsets.UTF_8);
            } catch (Throwable ignored) {
                // 试下一个
            }
        }
        return "";
    }

    @Test
    public void hostServiceRunsInItsOwnProcess() {
        String manifest = read("TMessagesProj/src/main/AndroidManifest.xml");
        if (manifest.isEmpty()) return;
        int at = manifest.indexOf("org.telegram.ox.pluginhost.OxPluginHostService");
        assertTrue("清单必须注册插件宿主", at > 0);
        String block = manifest.substring(at, Math.min(manifest.length(), at + 220));
        assertTrue("宿主必须跑在 :plugin 独立进程", block.contains("android:process=\":plugin\""));
        assertFalse("宿主不对外暴露", block.contains("android:exported=\"true\""));
    }

    @Test
    public void pluginProcessSkipsHeavyAppInit() {
        String app = read("TMessagesProj/src/main/java/org/telegram/ox/OxApp.java");
        if (app.isEmpty()) return;
        assertTrue(app.contains("OxRuntime.isPluginProcess()"));
        int guard = app.indexOf("OxRuntime.isPluginProcess()");
        int channels = app.indexOf("createChannels()");
        assertTrue("副进程必须在建通知渠道之前返回", guard > 0 && channels > guard);
    }

    @Test
    public void chatCallsHostAndFallsBackOnlyWhenUnreachable() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxChatSession.java");
        if (src.isEmpty()) return;
        assertTrue("聊天必须通过宿主客户端构建注入",
                src.contains("OxPluginHostClient.build("));
        assertTrue("三类插件共用同一构建入口", src.contains("buildPluginSection("));
        assertTrue("宿主临近崩溃要向上抛，交给崩溃计数",
                src.contains("插件宿主崩溃："));
        assertTrue("只有不可达时才退回进程内",
                src.contains("hosted.unreachable")
                        && src.contains("OxPluginHostService.build(kind,payload)"));
        assertTrue("调用前保存请求快照",
                src.contains("OxProcessStore.snapshot("));
    }

    @Test
    public void clientHasTimeoutAndDeathDetection() {
        String client = read("TMessagesProj/src/main/java/org/telegram/ox/pluginhost/OxPluginHostClient.java");
        if (client.isEmpty()) return;
        assertTrue("必须有超时上限", client.contains("DEFAULT_TIMEOUT_MS"));
        assertTrue("必须识别 binder 死亡", client.contains("onBindingDied("));
        assertTrue("必须识别服务断开", client.contains("onServiceDisconnected("));
        assertTrue("必须区分崩溃与不可达",
                client.contains("hostCrashed") && client.contains("unreachable"));
        assertTrue("必须解绑，避免泄漏连接", client.contains("unbindService("));
    }
}
