package org.telegram.ox.perf;

import android.app.ActivityManager;
import android.content.Context;
import android.os.BatteryManager;
import android.os.PowerManager;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;
import org.telegram.ox.OxMode;
import org.telegram.ox.OxRuntime;

import java.util.ArrayList;
import java.util.List;

/**
 * P7 接线：把自动降档接进真实设备状态。
 *
 * <p><b>为什么需要这个类</b>：v4 P7 写了 {@code OxAppContextMonitor}
 * （应用感知 + 自动降档 + 30 秒防抖），但一处都没被调用。
 * 前台是游戏 / 内存紧张 / 温度高 / 电量低时，档位不会自动降——
 * 用户手动设的「性能」档会一直跑，直到系统杀进程。
 *
 * <p><b>这个类做什么</b>：
 * <ol>
 *   <li>从 {@code ActivityManager} / {@code BatteryManager} / {@code PowerManager}
 *       读真实设备状态</li>
 *   <li>调 {@link OxAppContextMonitor#decide} 算建议档位</li>
 *   <li>30 秒防抖后应用到 {@code OxMode.perfTier()}</li>
 *   <li>把决策写日志，方便排查「为什么降档了」</li>
 * </ol>
 *
 * <p><b>不做什么</b>：不读前台应用包名。那需要
 * {@code PACKAGE_USAGE_STATS} 权限（用户要去系统设置手动开），
 * 默认关闭的应用感知不该偷偷申请。所以 {@code apps} 传空列表——
 * 只按内存 / 温度 / 电量降档，不按前台应用。
 */
public final class OxPerfRunner {

    private OxPerfRunner() {}

    /** 防抖窗口（毫秒）。P7：30 秒。 */
    public static final long DEBOUNCE_MS = OxAppContextMonitor.DEBOUNCE_MS;

    /** 上次决策时间（进程内，不落盘）。 */
    private static long lastDecisionAt;
    /** 上次应用的档位。 */
    @NonNull private static String lastAppliedTier = "";

    /**
     * 读真实设备状态。
     *
     * <p>拿不到的项用保守值（不降档）。
     *
     * @param ctx 上下文
     * @return 快照
     */
    @NonNull
    public static OxAppContextMonitor.DeviceSnapshot readSnapshot(@NonNull Context ctx) {
        int freeMemMb = 0;
        int totalMemMb = 1;
        try {
            ActivityManager am = (ActivityManager)
                    ctx.getSystemService(Context.ACTIVITY_SERVICE);
            if (am != null) {
                ActivityManager.MemoryInfo info = new ActivityManager.MemoryInfo();
                am.getMemoryInfo(info);
                freeMemMb = (int) (info.availMem / (1024L * 1024L));
                totalMemMb = (int) (info.totalMem / (1024L * 1024L));
            }
        } catch (Throwable ignored) {
            // 拿不到用保守值
        }

        int battery = 100;
        boolean charging = true;
        try {
            BatteryManager bm = (BatteryManager)
                    ctx.getSystemService(Context.BATTERY_SERVICE);
            if (bm != null) {
                charging = bm.isCharging();
                int cap = bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY);
                if (cap > 0) battery = cap;
            }
        } catch (Throwable ignored) {
            // 同上
        }

        // 温度：BatteryManager 没有直接 API，用 PowerManager 的 thermal status 近似。
        // 拿不到就传 0（不触发高温降档）。
        float tempC = 0f;
        try {
            PowerManager pm = (PowerManager) ctx.getSystemService(Context.POWER_SERVICE);
            if (pm != null && android.os.Build.VERSION.SDK_INT >= 29) {
                int status = pm.getCurrentThermalStatus();
                // THERMAL_STATUS_NONE=0 / LIGHT=1 / MODERATE=2 / SEVERE=3 ...
                // 映射成温度：MODERATE 以上算高温（>=42）
                if (status >= 2) tempC = 42f + (status - 2) * 3f;
            }
        } catch (Throwable ignored) {
            // 同上
        }

        // apps 传空：不读前台应用（要 PACKAGE_USAGE_STATS 权限）
        List<OxAppContextMonitor.AppState> apps = new ArrayList<>();
        return new OxAppContextMonitor.DeviceSnapshot(
                apps, freeMemMb, totalMemMb, tempC, battery, charging);
    }

    /**
     * 一次降档检查。
     *
     * <p>30 秒防抖：窗口内不重复决策。
     *
     * @param ctx 上下文
     * @param now 当前时间（毫秒）
     * @return 决策；被防抖挡掉返回 null
     */
    @Nullable
    public static OxAppContextMonitor.Decision check(@NonNull Context ctx, long now) {
        if (lastDecisionAt > 0 && now - lastDecisionAt < DEBOUNCE_MS) {
            return null;  // 防抖窗口内
        }
        lastDecisionAt = now;
        OxAppContextMonitor.DeviceSnapshot snap = readSnapshot(ctx);
        return OxAppContextMonitor.decide(snap, OxMode.perfTier(), OxMode.perfTierLocked());
    }

    /**
     * 该降就降：应用档位 + 记日志。
     *
     * <p>这是 {@code OxApp} 调的唯一入口。
     *
     * @param ctx 上下文
     * @return 应用了吗（档位真的变了）
     */
    public static boolean maybeDowngrade(@NonNull Context ctx) {
        try {
            long now = System.currentTimeMillis();
            OxAppContextMonitor.Decision d = check(ctx, now);
            if (d == null) {
                return false;  // 防抖
            }
            if (d.locked) {
                OxRuntime.d("OxPerf locked: " + d.tier);
                return false;
            }
            String current = OxMode.perfTier();
            if (d.tier.equals(current)) {
                return false;  // 没变
            }
            OxMode.setPerfTier(d.tier);
            lastAppliedTier = d.tier;
            OxRuntime.d("OxPerf downgrade: " + current + " -> " + d.tier
                    + " (" + d.reason + ")"
                    + (d.suspendContainer ? " +挂起容器" : "")
                    + (d.yieldAudioFocus ? " +让音频" : "")
                    + (d.pauseHeavyWork ? " +暂停重活" : ""));
            org.telegram.ox.ui.shell.OxMaterialActivity.refreshAllLiveScenes(
                    true, d.tier, d.reason);
            return true;
        } catch (Throwable t) {
            OxRuntime.e("OxPerfRunner.maybeDowngrade failed", t);
            return false;
        }
    }

    /** 上次应用的档位（诊断用）。 */
    @NonNull
    public static String lastAppliedTier() {
        return lastAppliedTier;
    }

    /** 当前档位的完整配置（诊断用）。 */
    @NonNull
    public static JSONObject currentProfileJson() {
        OxPerformanceProfile p = OxPerformanceProfile.forTier(OxMode.perfTier());
        return p.toJson();
    }

    /** 重置防抖（测试用）。 */
    public static void resetDebounce() {
        lastDecisionAt = 0;
        lastAppliedTier = "";
    }

    /** 说明文案。 */
    @NonNull
    public static String noticeText() {
        return "自动降档：内存紧张 / 温度高 / 电量 < "
                + OxAppContextMonitor.LOW_BATTERY_PERCENT + "% 时降一档，"
                + OxAppContextMonitor.DEBOUNCE_MS / 1000 + " 秒防抖。"
                + "锁定档位后自动调度不覆盖。";
    }
}
