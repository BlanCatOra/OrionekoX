package org.telegram.ox.perf;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/**
 * P7：性能调度——进程隔离 / 四档 / 应用感知 / 自动降档 / 资源治理 / L1 虚拟化。
 */
public class OxPerfSuiteTest {

    private static final long NOW = 1794355200000L;

    // ══════════ P7-1 进程隔离 ══════════

    @Test
    public void fourIsolationUnitsAreDefined() {
        // R13：在 main / terminal / plugin 之外补了「聊天轮次」，用来隔离单轮失败。
        assertEquals("应有 4 类隔离单元", 4, OxProcessManager.TYPES.size());
        assertTrue("应含 main", OxProcessManager.TYPES.contains(OxProcessManager.TYPE_MAIN));
        assertTrue("应含 terminal",
                OxProcessManager.TYPES.contains(OxProcessManager.TYPE_TERMINAL));
        assertTrue("应含 plugin", OxProcessManager.TYPES.contains(OxProcessManager.TYPE_PLUGIN));
        assertTrue("应含 chat", OxProcessManager.TYPES.contains(OxProcessManager.TYPE_CHAT));
    }

    @Test
    public void pluginCrashDoesNotAffectMain() {
        // P7-1 核心验收：杀插件进程，主进程不崩。
        OxProcessManager.Registry reg = OxProcessManager.newRegistry();
        reg.register("main", OxProcessManager.TYPE_MAIN);
        reg.register("plugin-a", OxProcessManager.TYPE_PLUGIN);
        reg.markRunning("main");
        reg.markRunning("plugin-a");

        OxProcessManager.CrashEvent ev = reg.onCrash("plugin-a", "空指针", NOW);

        assertFalse("主进程不该受影响", ev.mainAffected);
        assertTrue("应重起插件", ev.willRestart);
        assertEquals("主进程应仍在运行", OxProcessManager.STATE_RUNNING,
                reg.get("main").state);
        assertEquals("插件应标记重起中", OxProcessManager.STATE_RESTARTING,
                reg.get("plugin-a").state);
    }

    @Test
    public void pluginRestartsUpToLimit() {
        OxProcessManager.Registry reg = OxProcessManager.newRegistry();
        reg.register("p", OxProcessManager.TYPE_PLUGIN);

        // 前 3 次重起
        for (int i = 0; i < OxProcessManager.MAX_PLUGIN_RESTART; i++) {
            OxProcessManager.CrashEvent ev = reg.onCrash("p", "崩" + i, NOW + i);
            assertTrue("第 " + (i + 1) + " 次应重起", ev.willRestart);
        }
        // 第 4 次放弃
        OxProcessManager.CrashEvent last = reg.onCrash("p", "崩4", NOW + 4);
        assertFalse("超过上限应放弃", last.willRestart);
        assertEquals("应标记放弃", OxProcessManager.STATE_GIVEN_UP, reg.get("p").state);
    }

    @Test
    public void pluginSnapshotIsPreserved() {
        OxProcessManager.Registry reg = OxProcessManager.newRegistry();
        reg.register("p", OxProcessManager.TYPE_PLUGIN);
        reg.saveSnapshot("p", "{\"state\":\"working\"}");
        assertEquals("快照应保留", "{\"state\":\"working\"}", reg.snapshotOf("p"));
    }

    @Test
    public void terminalCrashRestarts() {
        OxProcessManager.Registry reg = OxProcessManager.newRegistry();
        reg.register("term", OxProcessManager.TYPE_TERMINAL);
        OxProcessManager.CrashEvent ev = reg.onCrash("term", "OOM", NOW);
        assertFalse("主进程不该受影响", ev.mainAffected);
        assertTrue("终端应重起", ev.willRestart);
    }

    @Test
    public void mainCrashIsReported() {
        OxProcessManager.Registry reg = OxProcessManager.newRegistry();
        reg.register("main", OxProcessManager.TYPE_MAIN);
        OxProcessManager.CrashEvent ev = reg.onCrash("main", "致命", NOW);
        assertTrue("主进程崩溃应标记受影响", ev.mainAffected);
        assertFalse("主进程不自动重起", ev.willRestart);
    }

    @Test
    public void pluginRequiresIpc() {
        // P7-1：插件通过 IPC 调用，不直接持有对象。
        assertTrue("插件应走 IPC",
                OxProcessManager.requiresIpc(OxProcessManager.TYPE_PLUGIN));
        assertFalse("主进程不走 IPC",
                OxProcessManager.requiresIpc(OxProcessManager.TYPE_MAIN));
        assertFalse("终端不走 IPC",
                OxProcessManager.requiresIpc(OxProcessManager.TYPE_TERMINAL));
    }

    @Test
    public void crashEventIsReadable() {
        OxProcessManager.Registry reg = OxProcessManager.newRegistry();
        reg.register("p", OxProcessManager.TYPE_PLUGIN);
        String s = reg.onCrash("p", "崩", NOW).toString();
        assertTrue("应含进程 id", s.contains("p"));
        assertTrue("应含崩溃原因", s.contains("崩"));
        assertTrue("应说明主进程未受影响", s.contains("主进程未受影响"));
    }

    // ══════════ P7-2 性能档位 ══════════

    @Test
    public void fourTiersAreDefined() {
        assertEquals("应有 4 档", 4, OxPerformanceProfile.TIERS.size());
        assertEquals("省电", OxPerformanceProfile.TIER_SAVER,
                OxPerformanceProfile.TIERS.get(0));
        assertEquals("均衡", OxPerformanceProfile.TIER_BALANCED,
                OxPerformanceProfile.TIERS.get(1));
        assertEquals("性能", OxPerformanceProfile.TIER_PERFORMANCE,
                OxPerformanceProfile.TIERS.get(2));
        assertEquals("极限", OxPerformanceProfile.TIER_EXTREME,
                OxPerformanceProfile.TIERS.get(3));
    }

    @Test
    public void tierDefaultsAreOrdered() {
        // 档位越高，数值越大。
        OxPerformanceProfile saver = OxPerformanceProfile.forTier(
                OxPerformanceProfile.TIER_SAVER);
        OxPerformanceProfile bal = OxPerformanceProfile.forTier(
                OxPerformanceProfile.TIER_BALANCED);
        OxPerformanceProfile perf = OxPerformanceProfile.forTier(
                OxPerformanceProfile.TIER_PERFORMANCE);
        OxPerformanceProfile ext = OxPerformanceProfile.forTier(
                OxPerformanceProfile.TIER_EXTREME);

        assertTrue("保留轮数递增", saver.keepTurns < bal.keepTurns);
        assertTrue("保留轮数递增", bal.keepTurns < perf.keepTurns);
        assertTrue("保留轮数递增", perf.keepTurns < ext.keepTurns);

        assertTrue("上下文递增", saver.contextWindow < bal.contextWindow);
        assertTrue("上下文递增", bal.contextWindow < perf.contextWindow);
        assertTrue("上下文递增", perf.contextWindow < ext.contextWindow);

        assertTrue("并发递增", saver.terminalConcurrency < bal.terminalConcurrency);
        assertTrue("并发递增", bal.terminalConcurrency < perf.terminalConcurrency);
        assertTrue("并发递增", perf.terminalConcurrency < ext.terminalConcurrency);

        assertTrue("TopK 递增", saver.vectorTopK < bal.vectorTopK);
        assertTrue("TopK 递增", bal.vectorTopK < perf.vectorTopK);
        assertTrue("TopK 递增", perf.vectorTopK < ext.vectorTopK);
    }

    @Test
    public void sixFieldsAreAdjustable() {
        // P7-2：每一项可单独调。
        OxPerformanceProfile p = OxPerformanceProfile.defaults();
        assertNotNull("应能调保留轮数", p.withKeepTurns(50));
        assertNotNull("应能调上下文", p.withContextWindow(32768));
        assertNotNull("应能调 CPU", p.withTerminalCpuPercent(80));
        assertNotNull("应能调内存", p.withTerminalMemMb(512));
        assertNotNull("应能调并发", p.withTerminalConcurrency(6));
        assertNotNull("应能调 TopK", p.withVectorTopK(15));
        assertNotNull("应能调 Dreaming", p.withDreamingTier("high"));
    }

    @Test
    public void adjustingOneFieldDoesNotAffectOthers() {
        // P7-2 核心验收：调一项不影响其他项。
        OxPerformanceProfile base = OxPerformanceProfile.defaults();
        int origContext = base.contextWindow;
        int origCpu = base.terminalCpuPercent;
        int origMem = base.terminalMemMb;
        int origConc = base.terminalConcurrency;
        int origTopK = base.vectorTopK;
        String origDream = base.dreamingTier;

        OxPerformanceProfile changed = base.withKeepTurns(99);

        assertEquals("保留轮数应改", 99, changed.keepTurns);
        assertEquals("上下文不该变", origContext, changed.contextWindow);
        assertEquals("CPU 不该变", origCpu, changed.terminalCpuPercent);
        assertEquals("内存不该变", origMem, changed.terminalMemMb);
        assertEquals("并发不该变", origConc, changed.terminalConcurrency);
        assertEquals("TopK 不该变", origTopK, changed.vectorTopK);
        assertEquals("Dreaming 不该变", origDream, changed.dreamingTier);
        // 原件不该被改
        assertEquals("原件不该变", 30, base.keepTurns);
    }

    @Test
    public void customTierCanBeCreated() {
        // P7-2：自定义档位——新建、命名。
        OxPerformanceProfile custom = OxPerformanceProfile.custom(
                OxPerformanceProfile.TIER_PERFORMANCE, "我的配置", "my-custom");
        assertTrue("应标记自定义", custom.custom);
        assertEquals("名字应正确", "我的配置", custom.customName);
        assertEquals("id 应正确", "my-custom", custom.tier);
        assertTrue("应基于性能档", custom.keepTurns == 60);
    }

    @Test
    public void customTierRoundTrips() {
        // P7-2 验收：自定义档位可导入导出。
        OxPerformanceProfile custom = OxPerformanceProfile.custom(
                OxPerformanceProfile.TIER_EXTREME, "极限改", "ext-custom")
                .withKeepTurns(150)
                .withVectorTopK(12);

        String json = custom.toJsonString();
        OxPerformanceProfile back = OxPerformanceProfile.fromJsonString(json);

        assertNotNull("应能导入", back);
        assertTrue("内容应一致", custom.contentEquals(back));
        assertEquals("名字应保留", "极限改", back.customName);
        assertEquals("保留轮数应保留", 150, back.keepTurns);
        assertEquals("TopK 应保留", 12, back.vectorTopK);
    }

    @Test
    public void sessionOverrideWorks() {
        // P7-2：按会话覆盖。
        OxPerformanceProfile.Overrides ov = OxPerformanceProfile.newOverrides();
        ov.setGlobal(OxPerformanceProfile.forTier(OxPerformanceProfile.TIER_BALANCED));

        OxPerformanceProfile custom = OxPerformanceProfile.forTier(
                OxPerformanceProfile.TIER_EXTREME);
        ov.set("session-1", custom);

        assertEquals("会话 1 应用覆盖", 200, ov.forSession("session-1").keepTurns);
        assertEquals("会话 2 应用全局", 30, ov.forSession("session-2").keepTurns);
        assertTrue("会话 1 应有覆盖", ov.hasOverride("session-1"));
        assertFalse("会话 2 不该有", ov.hasOverride("session-2"));
        assertEquals("覆盖数应是 1", 1, ov.overrideCount());
    }

    @Test
    public void sessionOverrideCanBeCleared() {
        OxPerformanceProfile.Overrides ov = OxPerformanceProfile.newOverrides();
        ov.set("s1", OxPerformanceProfile.forTier(OxPerformanceProfile.TIER_EXTREME));
        assertTrue("应能清", ov.clear("s1"));
        assertFalse("清后不该有", ov.hasOverride("s1"));
    }

    @Test
    public void profileValidates() {
        OxPerformanceProfile p = OxPerformanceProfile.defaults();
        assertNull("默认应通过", p.validate());

        OxPerformanceProfile bad = OxPerformanceProfile.defaults();
        bad.keepTurns = 0;
        assertNotNull("轮数 0 应报错", bad.validate());

        OxPerformanceProfile bad2 = OxPerformanceProfile.defaults();
        bad2.dreamingTier = "bogus";
        assertNotNull("Dreaming 非法应报错", bad2.validate());
    }

    @Test
    public void tierTableHasFourRows() {
        OxPerformanceProfile.TierRow[] rows = OxPerformanceProfile.tierTable();
        assertEquals("应有 4 行", 4, rows.length);
        assertEquals("第一行省电", "省电", rows[0].label);
        assertEquals("最后一行极限", "极限", rows[3].label);
    }

    @Test
    public void tierTableTextIsReadable() {
        String text = OxPerformanceProfile.tierTableText();
        assertTrue("应含表头", text.contains("档位"));
        assertTrue("应含省电", text.contains("省电"));
        assertTrue("应含极限", text.contains("极限"));
        assertTrue("应至少 5 行", text.split("\n").length >= 5);
    }

    // ══════════ P7-3 应用感知 ══════════

    @Test
    public void classifyUsesGenericCategories() {
        // P7-3：用通用分类，不用白名单写死包名。
        assertEquals("游戏", OxAppContextMonitor.CAT_GAME,
                OxAppContextMonitor.classify("com.any.game.xyz", null));
        assertEquals("视频", OxAppContextMonitor.CAT_VIDEO,
                OxAppContextMonitor.classify("com.foo.video", null));
        assertEquals("音频", OxAppContextMonitor.CAT_AUDIO,
                OxAppContextMonitor.classify("com.bar.music", null));
        assertEquals("导航", OxAppContextMonitor.CAT_NAVIGATION,
                OxAppContextMonitor.classify("com.x.map", null));
        assertEquals("其他", OxAppContextMonitor.CAT_OTHER,
                OxAppContextMonitor.classify("com.unknown.app", null));
    }

    @Test
    public void classifyPrefersSystemCategory() {
        assertEquals("系统类别优先", OxAppContextMonitor.CAT_GAME,
                OxAppContextMonitor.classify("com.foo.video", "game"));
    }

    @Test
    public void splitScreenDetectsMultipleForeground() {
        // P7-3 验收：分屏模式下能识别多个前台应用。
        List<OxAppContextMonitor.AppState> apps = Arrays.asList(
                app("com.a", OxAppContextMonitor.CAT_VIDEO, true),
                app("com.b", OxAppContextMonitor.CAT_COMMUNICATION, true),
                app("com.c", OxAppContextMonitor.CAT_OTHER, false));

        assertEquals("应有 2 个前台", 2,
                OxAppContextMonitor.foregroundApps(apps).size());
        assertTrue("应识别为分屏", OxAppContextMonitor.isSplitScreen(apps));
    }

    @Test
    public void singleForegroundIsNotSplit() {
        List<OxAppContextMonitor.AppState> apps = Arrays.asList(
                app("com.a", OxAppContextMonitor.CAT_VIDEO, true),
                app("com.b", OxAppContextMonitor.CAT_OTHER, false));
        assertFalse("单个前台不是分屏", OxAppContextMonitor.isSplitScreen(apps));
    }

    @Test
    public void backgroundAudioIsDetected() {
        List<OxAppContextMonitor.AppState> apps = Arrays.asList(
                appBgAudio("com.music", OxAppContextMonitor.CAT_AUDIO));
        OxAppContextMonitor.DeviceSnapshot snap = new OxAppContextMonitor.DeviceSnapshot(
                apps, 2000, 8000, 35f, 80, false);
        assertTrue("应检测到后台音频", snap.hasBackgroundAudio());
    }

    @Test
    public void privacyNoticeExplainsWhatIsNotCollected() {
        // P7-3：只采集包名/类别/重要性/音频状态/资源占用，不采集内容。
        String notice = OxAppContextMonitor.PRIVACY_NOTICE;
        assertTrue("应说明默认关闭", notice.contains("默认关闭"));
        assertTrue("应说明不采集内容", notice.contains("不会读取"));
        assertTrue("应提到不采集其他应用内容", notice.contains("其他应用的内容"));
        assertTrue("应说明不上传", notice.contains("不上传"));
    }

    // ══════════ P7-4 自动降档 ══════════

    @Test
    public void foregroundGameDowngradesToSaver() {
        // P7-4：前台是游戏 → 降省电档，容器挂起。
        List<OxAppContextMonitor.AppState> apps = Arrays.asList(
                app("com.game", OxAppContextMonitor.CAT_GAME, true));
        OxAppContextMonitor.DeviceSnapshot snap = new OxAppContextMonitor.DeviceSnapshot(
                apps, 4000, 8000, 35f, 80, false);

        OxAppContextMonitor.Decision d = OxAppContextMonitor.decide(
                snap, OxPerformanceProfile.TIER_PERFORMANCE, null);

        assertEquals("应降省电档", OxPerformanceProfile.TIER_SAVER, d.tier);
        assertTrue("应挂起容器", d.suspendContainer);
        assertTrue("原因应含前台游戏", d.reason.contains("前台游戏"));
    }

    @Test
    public void foregroundVideoDowngrades() {
        List<OxAppContextMonitor.AppState> apps = Arrays.asList(
                app("com.video", OxAppContextMonitor.CAT_VIDEO, true));
        OxAppContextMonitor.DeviceSnapshot snap = new OxAppContextMonitor.DeviceSnapshot(
                apps, 4000, 8000, 35f, 80, false);
        OxAppContextMonitor.Decision d = OxAppContextMonitor.decide(
                snap, OxPerformanceProfile.TIER_BALANCED, null);
        assertEquals("应降省电档", OxPerformanceProfile.TIER_SAVER, d.tier);
        assertTrue("原因应含前台视频", d.reason.contains("前台视频"));
    }

    @Test
    public void foregroundNavigationDowngrades() {
        List<OxAppContextMonitor.AppState> apps = Arrays.asList(
                app("com.map", OxAppContextMonitor.CAT_NAVIGATION, true));
        OxAppContextMonitor.DeviceSnapshot snap = new OxAppContextMonitor.DeviceSnapshot(
                apps, 4000, 8000, 35f, 80, false);
        OxAppContextMonitor.Decision d = OxAppContextMonitor.decide(
                snap, OxPerformanceProfile.TIER_BALANCED, null);
        assertEquals("应降省电档", OxPerformanceProfile.TIER_SAVER, d.tier);
        assertTrue("原因应含前台导航", d.reason.contains("前台导航"));
    }

    @Test
    public void lowBatteryDowngradesOneTier() {
        // P7-4：电量 < 20% → 降一档。
        OxAppContextMonitor.DeviceSnapshot snap = new OxAppContextMonitor.DeviceSnapshot(
                new ArrayList<>(), 4000, 8000, 35f, 15, false);
        OxAppContextMonitor.Decision d = OxAppContextMonitor.decide(
                snap, OxPerformanceProfile.TIER_PERFORMANCE, null);

        assertEquals("应降一档到均衡", OxPerformanceProfile.TIER_BALANCED, d.tier);
        assertTrue("应暂停重活", d.pauseHeavyWork);
        assertTrue("原因应含电量低", d.reason.contains("电量低"));
    }

    @Test
    public void lowBatteryWhileChargingDoesNotDowngrade() {
        OxAppContextMonitor.DeviceSnapshot snap = new OxAppContextMonitor.DeviceSnapshot(
                new ArrayList<>(), 4000, 8000, 35f, 15, true);  // 充电中
        OxAppContextMonitor.Decision d = OxAppContextMonitor.decide(
                snap, OxPerformanceProfile.TIER_PERFORMANCE, null);
        assertEquals("充电时不该降档", OxPerformanceProfile.TIER_PERFORMANCE, d.tier);
        assertFalse("原因不该含电量", d.reason.contains("电量低"));
    }

    @Test
    public void highTemperatureDowngrades() {
        OxAppContextMonitor.DeviceSnapshot snap = new OxAppContextMonitor.DeviceSnapshot(
                new ArrayList<>(), 4000, 8000, 45f, 80, false);
        OxAppContextMonitor.Decision d = OxAppContextMonitor.decide(
                snap, OxPerformanceProfile.TIER_PERFORMANCE, null);
        assertEquals("应降一档", OxPerformanceProfile.TIER_BALANCED, d.tier);
        assertTrue("原因应含温度高", d.reason.contains("温度高"));
    }

    @Test
    public void lowMemoryDowngrades() {
        // 内存压力 0.9 > 0.85
        OxAppContextMonitor.DeviceSnapshot snap = new OxAppContextMonitor.DeviceSnapshot(
                new ArrayList<>(), 800, 8000, 35f, 80, false);
        OxAppContextMonitor.Decision d = OxAppContextMonitor.decide(
                snap, OxPerformanceProfile.TIER_PERFORMANCE, null);
        assertEquals("应降一档", OxPerformanceProfile.TIER_BALANCED, d.tier);
        assertTrue("原因应含内存紧张", d.reason.contains("内存紧张"));
    }

    @Test
    public void backgroundAudioYieldsFocus() {
        // P7-4：后台有音频 → 不抢音频焦点。
        List<OxAppContextMonitor.AppState> apps = Arrays.asList(
                appBgAudio("com.music", OxAppContextMonitor.CAT_AUDIO));
        OxAppContextMonitor.DeviceSnapshot snap = new OxAppContextMonitor.DeviceSnapshot(
                apps, 4000, 8000, 35f, 80, false);
        OxAppContextMonitor.Decision d = OxAppContextMonitor.decide(
                snap, OxPerformanceProfile.TIER_BALANCED, null);
        assertTrue("应让音频焦点", d.yieldAudioFocus);
    }

    @Test
    public void lockedTierIsNotOverridden() {
        // P7-4：用户可锁定档位，自动调度不覆盖手动选择。
        List<OxAppContextMonitor.AppState> apps = Arrays.asList(
                app("com.game", OxAppContextMonitor.CAT_GAME, true));
        OxAppContextMonitor.DeviceSnapshot snap = new OxAppContextMonitor.DeviceSnapshot(
                apps, 500, 8000, 50f, 10, false);  // 全是降档条件

        OxAppContextMonitor.Decision d = OxAppContextMonitor.decide(
                snap, OxPerformanceProfile.TIER_PERFORMANCE,
                OxPerformanceProfile.TIER_EXTREME);  // 锁定极限

        assertEquals("应保持锁定档", OxPerformanceProfile.TIER_EXTREME, d.tier);
        assertTrue("应标记锁定", d.locked);
        assertEquals("原因应是锁定", OxAppContextMonitor.REASON_LOCKED, d.reason);
        assertFalse("锁定时不挂容器", d.suspendContainer);
    }

    @Test
    public void debounceBlocksRapidChanges() {
        // P7-4：30 秒防抖。
        assertEquals("防抖窗口应是 30 秒", 30_000L, OxAppContextMonitor.DEBOUNCE_MS);

        OxAppContextMonitor.Debouncer d = OxAppContextMonitor.newDebouncer();
        assertTrue("第一次应接受", d.accept("balanced", NOW));
        assertFalse("同档位不该重复", d.accept("balanced", NOW + 1000));
        assertFalse("30 秒内换档应被挡", d.accept("saver", NOW + 5000));
        assertEquals("应记 1 次被挡", 1, d.suppressedCount());
        assertTrue("30 秒后应接受", d.accept("saver", NOW + 30_001));
    }

    @Test
    public void debounceCanBeForced() {
        OxAppContextMonitor.Debouncer d = OxAppContextMonitor.newDebouncer();
        d.accept("balanced", NOW);
        d.forceAccept("extreme", NOW + 1000);  // 用户手动改
        assertEquals("应强制生效", "extreme", d.currentTier());
    }

    @Test
    public void downOneAndUpOneWork() {
        assertEquals("均衡降一档是省电", OxPerformanceProfile.TIER_SAVER,
                OxAppContextMonitor.downOne(OxPerformanceProfile.TIER_BALANCED));
        assertEquals("省电降一档还是省电", OxPerformanceProfile.TIER_SAVER,
                OxAppContextMonitor.downOne(OxPerformanceProfile.TIER_SAVER));
        assertEquals("均衡升一档是性能", OxPerformanceProfile.TIER_PERFORMANCE,
                OxAppContextMonitor.upOne(OxPerformanceProfile.TIER_BALANCED));
        assertEquals("极限升一档还是极限", OxPerformanceProfile.TIER_EXTREME,
                OxAppContextMonitor.upOne(OxPerformanceProfile.TIER_EXTREME));
    }

    @Test
    public void decisionSerializesToJson() {
        OxAppContextMonitor.DeviceSnapshot snap = new OxAppContextMonitor.DeviceSnapshot(
                new ArrayList<>(), 4000, 8000, 35f, 15, false);
        OxAppContextMonitor.Decision d = OxAppContextMonitor.decide(
                snap, OxPerformanceProfile.TIER_PERFORMANCE, null);
        org.json.JSONObject o = d.toJson();
        assertEquals("tier 应正确", OxPerformanceProfile.TIER_BALANCED,
                o.optString("tier"));
        assertTrue("pause_heavy_work 应 true", o.optBoolean("pause_heavy_work"));
    }

    // ══════════ P7-5 资源治理 ══════════

    @Test
    public void limitsFollowProfile() {
        OxPerformanceProfile saver = OxPerformanceProfile.forTier(
                OxPerformanceProfile.TIER_SAVER);
        OxResourceGovernor.Limits lim = OxResourceGovernor.limitsFor(saver);
        assertEquals("CPU 应 25", 25, lim.cpuPercent);
        assertEquals("内存应 128", 128, lim.memMb);
        assertEquals("并发应 1", 1, lim.concurrency);
    }

    @Test
    public void trimMemoryReleasesCaches() {
        // P7-5 核心验收：onTrimMemory 触发后缓存被释放。
        final List<String> released = new ArrayList<>();
        OxResourceGovernor.CacheStore store = type -> {
            released.add(type);
            return 10;  // 每个放 10MB
        };

        OxResourceGovernor.TrimResult r = OxResourceGovernor.onTrimMemory(80, store);

        assertTrue("应释放图片", released.contains(OxResourceGovernor.CACHE_IMAGES));
        assertTrue("应释放向量", released.contains(OxResourceGovernor.CACHE_VECTORS));
        assertTrue("应释放非活跃会话",
                released.contains(OxResourceGovernor.CACHE_IDLE_SESSIONS));
        assertEquals("应释放 30MB", 30, r.freedMb);
        assertTrue("日志应可读", r.toLogLine().contains("COMPLETE"));
    }

    @Test
    public void trimMemoryLevelsAreGraded() {
        // UI_HIDDEN 只放图片
        List<String> uiHidden = OxResourceGovernor.targetsFor(20);
        assertEquals("UI_HIDDEN 应只 1 类", 1, uiHidden.size());
        assertTrue("应是图片", uiHidden.contains(OxResourceGovernor.CACHE_IMAGES));

        // RUNNING_LOW 放图片 + 向量
        List<String> low = OxResourceGovernor.targetsFor(10);
        assertEquals("RUNNING_LOW 应 2 类", 2, low.size());

        // COMPLETE 全放
        List<String> complete = OxResourceGovernor.targetsFor(80);
        assertEquals("COMPLETE 应 3 类", 3, complete.size());
    }

    @Test
    public void trimMemoryHandlesNullStore() {
        OxResourceGovernor.TrimResult r = OxResourceGovernor.onTrimMemory(80, null);
        assertNotNull("不该崩", r);
        assertEquals("没 store 释放 0", 0, r.freedMb);
    }

    @Test
    public void terminalBufferKeepsLast2000Lines() {
        // P7-5：终端输出环形缓冲，只留最后 2000 行。
        assertEquals("容量应是 2000", 2000, OxResourceGovernor.TERMINAL_BUFFER_LINES);

        OxResourceGovernor.TerminalBuffer buf = OxResourceGovernor.newTerminalBuffer();
        for (int i = 0; i < 2500; i++) buf.append("line " + i);

        assertEquals("应只留 2000 行", 2000, buf.size());
        assertEquals("应丢弃 500 行", 500, buf.droppedCount());
        assertEquals("第一行应是 line 500", "line 500", buf.lines().get(0));
        assertEquals("最后一行应是 line 2499", "line 2499",
                buf.lines().get(buf.size() - 1));
    }

    @Test
    public void terminalBufferTail() {
        OxResourceGovernor.TerminalBuffer buf = new OxResourceGovernor.TerminalBuffer(10);
        for (int i = 0; i < 20; i++) buf.append("l" + i);
        List<String> tail = buf.tail(3);
        assertEquals("应取 3 行", 3, tail.size());
        assertEquals("最后一行应是 l19", "l19", tail.get(2));
    }

    @Test
    public void terminalBufferClear() {
        OxResourceGovernor.TerminalBuffer buf = OxResourceGovernor.newTerminalBuffer();
        buf.append("a");
        buf.clear();
        assertEquals("清空后应是 0", 0, buf.size());
    }

    // ══════════ P7-6 L1 虚拟化 ══════════

    @Test
    public void pageSizeIs30To50() {
        assertEquals("最小 30", 30, OxMessageVirtualizer.PAGE_SIZE_MIN);
        assertEquals("最大 50", 50, OxMessageVirtualizer.PAGE_SIZE_MAX);
        assertEquals("默认 40", 40, OxMessageVirtualizer.PAGE_SIZE);
    }

    @Test
    public void pageSizeIsClamped() {
        assertEquals("10 应夹到 30", 30, OxMessageVirtualizer.clampPageSize(10));
        assertEquals("100 应夹到 50", 50, OxMessageVirtualizer.clampPageSize(100));
        assertEquals("40 应保持", 40, OxMessageVirtualizer.clampPageSize(40));
    }

    @Test
    public void cursorPaginationWorks() {
        List<OxMessageVirtualizer.Item> all = new ArrayList<>();
        for (int i = 1; i <= 100; i++) {
            all.add(new OxMessageVirtualizer.Item(i, "text"));
        }

        // 第一页（从最新往回）
        OxMessageVirtualizer.Page p1 = OxMessageVirtualizer.page(all, 0, 40);
        assertEquals("第一页应 40 条", 40, p1.size());
        assertTrue("应有更多", p1.hasMore);
        assertEquals("最后一条应是 100", 100,
                p1.items.get(p1.size() - 1).id);

        // 第二页
        OxMessageVirtualizer.Page p2 = OxMessageVirtualizer.page(
                all, p1.nextCursor, 40);
        assertEquals("第二页应 40 条", 40, p2.size());
        assertTrue("应有更多", p2.hasMore);

        // 第三页
        OxMessageVirtualizer.Page p3 = OxMessageVirtualizer.page(
                all, p2.nextCursor, 40);
        assertEquals("第三页应 20 条", 20, p3.size());
        assertFalse("不该有更多", p3.hasMore);
    }

    @Test
    public void memoryWindowIs150To200() {
        assertEquals("最小 150", 150, OxMessageVirtualizer.MEMORY_WINDOW_MIN);
        assertEquals("最大 200", 200, OxMessageVirtualizer.MEMORY_WINDOW_MAX);
        assertEquals("默认 180", 180, OxMessageVirtualizer.MEMORY_WINDOW);
    }

    @Test
    public void trimToWindowKeepsRecent() {
        List<OxMessageVirtualizer.Item> all = new ArrayList<>();
        for (int i = 1; i <= 500; i++) {
            all.add(new OxMessageVirtualizer.Item(i, "text"));
        }
        List<OxMessageVirtualizer.Item> kept =
                OxMessageVirtualizer.trimToWindow(all, 180);
        assertEquals("应保留 180 条", 180, kept.size());
        assertEquals("第一条应是 321", 321, kept.get(0).id);
        assertEquals("最后一条应是 500", 500, kept.get(179).id);
    }

    @Test
    public void releaseCountIsCorrect() {
        assertEquals("500 条留 180 应释放 320", 320,
                OxMessageVirtualizer.releaseCount(500, 180));
        assertEquals("100 条留 180 应释放 0", 0,
                OxMessageVirtualizer.releaseCount(100, 180));
    }

    @Test
    public void thinkingAndToolCallCollapseByDefault() {
        // P7-6：思考与工具调用卡片默认折叠。
        OxMessageVirtualizer.Item thinking = new OxMessageVirtualizer.Item(1, "thinking");
        OxMessageVirtualizer.Item toolCall = new OxMessageVirtualizer.Item(2, "tool_call");
        OxMessageVirtualizer.Item text = new OxMessageVirtualizer.Item(3, "text");

        assertTrue("思考应默认折叠", thinking.collapsed);
        assertTrue("工具调用应默认折叠", toolCall.collapsed);
        assertFalse("普通文本不该折叠", text.collapsed);
    }

    @Test
    public void onlyOneCardExpandedAtATime() {
        // P7-6：同时最多展开 1 张。
        OxMessageVirtualizer.CollapseState cs =
                OxMessageVirtualizer.newCollapseState();

        assertEquals("初始应 0 张", 0, cs.expandedCount());

        cs.expand(1);
        assertEquals("展开 1 张", 1, cs.expandedCount());
        assertTrue("1 应展开", cs.isExpanded(1));

        long prev = cs.expand(2);
        assertEquals("展开 2 后仍 1 张", 1, cs.expandedCount());
        assertEquals("应返回被收起的 1", 1, prev);
        assertFalse("1 应收起", cs.isExpanded(1));
        assertTrue("2 应展开", cs.isExpanded(2));
    }

    @Test
    public void collapseAllWorks() {
        OxMessageVirtualizer.CollapseState cs =
                OxMessageVirtualizer.newCollapseState();
        cs.expand(5);
        cs.collapseAll();
        assertEquals("应 0 张", 0, cs.expandedCount());
        assertEquals("expandedId 应是 0", 0, cs.expandedId());
    }

    @Test
    public void streamUpdateOnlyTouchesLast() {
        // P7-6：流式输出只更新最后一条，不全量重排。
        List<OxMessageVirtualizer.Item> items = new ArrayList<>();
        for (int i = 1; i <= 50; i++) {
            items.add(new OxMessageVirtualizer.Item(i, "text"));
        }
        OxMessageVirtualizer.StreamUpdate u =
                OxMessageVirtualizer.streamUpdate(items);

        assertNotNull("应有更新范围", u);
        assertEquals("应只更新 1 条", 1, u.rebindCount);
        assertFalse("不该全量重排", u.fullRebind);
        assertEquals("应更新最后一条", 50, u.targetId);
        assertEquals("下标应是 49", 49, u.targetIndex);
    }

    @Test
    public void streamUpdateHandlesEmpty() {
        assertNull("空列表应返回 null",
                OxMessageVirtualizer.streamUpdate(new ArrayList<>()));
    }

    @Test
    public void virtualizerCombinesAll() {
        OxMessageVirtualizer.Virtualizer v = OxMessageVirtualizer.newVirtualizer();
        List<OxMessageVirtualizer.Item> all = new ArrayList<>();
        for (int i = 1; i <= 500; i++) {
            all.add(new OxMessageVirtualizer.Item(i, i % 10 == 0 ? "thinking" : "text"));
        }

        // 加载 5 页
        long cursor = 0;
        for (int i = 0; i < 5; i++) {
            OxMessageVirtualizer.Page p = v.loadPage(all, cursor);
            cursor = p.nextCursor;
            if (!p.hasMore) break;
        }

        assertTrue("应加载多页", v.pagesLoaded() >= 4);
        assertTrue("应受窗口限制", v.loaded().size() <= OxMessageVirtualizer.MEMORY_WINDOW);
        assertTrue("应释放过", v.releasedCount() > 0);
        assertNotNull("应有流式更新范围", v.streamUpdate());
        assertTrue("摘要应可读", v.summary().contains("已加载"));
    }

    @Test
    public void noticeTextsAreReadable() {
        assertTrue("虚拟化说明应含分页",
                OxMessageVirtualizer.noticeText().contains("分页"));
        assertTrue("资源治理说明应含 2000",
                OxResourceGovernor.noticeText().contains("2000"));
        assertTrue("进程隔离说明应含 IPC",
                OxProcessManager.noticeText().contains("IPC"));
        assertTrue("自动降档说明应含防抖",
                OxAppContextMonitor.noticeText().contains("防抖"));
    }

    // ── 辅助 ──

    private OxAppContextMonitor.AppState app(String pkg, String cat, boolean fg) {
        return new OxAppContextMonitor.AppState(pkg, cat, fg, false, false, 50, 10, 100);
    }

    private OxAppContextMonitor.AppState appBgAudio(String pkg, String cat) {
        return new OxAppContextMonitor.AppState(pkg, cat, false, true, false, 50, 10, 100);
    }
}
