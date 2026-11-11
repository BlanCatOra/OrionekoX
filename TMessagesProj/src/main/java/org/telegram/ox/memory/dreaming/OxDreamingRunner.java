package org.telegram.ox.memory.dreaming;

import android.content.Context;
import android.os.BatteryManager;
import android.os.PowerManager;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;
import org.telegram.ox.OxMode;
import org.telegram.ox.OxRuntime;

import java.io.File;

/**
 * P5 接线：把 Dreaming 调度接进真实设备状态。
 *
 * <p><b>为什么需要这个类</b>：v4 P5 写了 1,643 行 Dreaming 代码
 * （{@code OxDreamingSteps} 803 / {@code OxDreamingScheduler} 424 /
 * {@code OxNoteVersionStore} 416），但三个类一处都没被调用。
 * 调度约束、六步整理、版本安全全都不会发生。
 *
 * <p><b>这个类做什么</b>：
 * <ol>
 *   <li>从 {@code BatteryManager} / {@code PowerManager} 读真实设备状态</li>
 *   <li>调 {@link OxDreamingScheduler#shouldRun} 判该不该跑</li>
 *   <li>该跑就写 checkpoint（记录「这次开始了」）</li>
 *   <li>把判定结果写日志，方便排查「为什么没跑」</li>
 * </ol>
 *
 * <p><b>不做什么</b>：不真跑六步。六步需要真实的对话轮次、笔记、向量，
 * 还要接 LLM（中高端档）。那是下一步。这一步先把**调度判定**接活——
 * 否则连「该不该跑」都不知道。
 */
public final class OxDreamingRunner {

    private OxDreamingRunner() {}

    /** checkpoint 目录名（在 filesDir 下）。 */
    @NonNull
    public static final String DIR_NAME = "oxdreaming";

    /**
     * 设备状态快照（可注入，测试用假实现）。
     */
    public static final class Snapshot {
        public final boolean charging;
        public final boolean idle;
        public final int batteryPercent;
        public final int pendingTurns;

        public Snapshot(boolean charging, boolean idle,
                        int batteryPercent, int pendingTurns) {
            this.charging = charging;
            this.idle = idle;
            this.batteryPercent = Math.max(0, Math.min(100, batteryPercent));
            this.pendingTurns = Math.max(0, pendingTurns);
        }

        @NonNull
        public OxDreamingScheduler.DeviceState toDeviceState() {
            return new OxDreamingScheduler.DeviceState(
                    charging, idle, batteryPercent, pendingTurns);
        }
    }

    /**
     * 读真实设备状态。
     *
     * @param ctx 上下文
     * @return 快照；读不到时返回保守值（不充电 / 不闲置 / 电量 0 / 0 轮）
     */
    @NonNull
    public static Snapshot readDeviceState(@NonNull Context ctx) {
        boolean charging = false;
        int battery = 0;
        boolean idle = false;
        try {
            BatteryManager bm = (BatteryManager) ctx.getSystemService(Context.BATTERY_SERVICE);
            if (bm != null) {
                charging = bm.isCharging();
                battery = bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY);
            }
        } catch (Throwable ignored) {
            // 读不到就用保守值
        }
        try {
            PowerManager pm = (PowerManager) ctx.getSystemService(Context.POWER_SERVICE);
            if (pm != null) {
                // isDeviceIdleMode 要 API 23+，minSdk 23 满足
                idle = pm.isDeviceIdleMode();
            }
        } catch (Throwable ignored) {
            // 同上
        }
        return new Snapshot(charging, idle, battery, 0);
    }

    /**
     * 一次调度检查。
     *
     * @param ctx     上下文
     * @param pending 未整理轮数（调用方给；拿不到传 0）
     * @return 检查结果；没开 Dreaming 时返回 null
     */
    @Nullable
    public static OxDreamingScheduler.CheckResult check(@NonNull Context ctx, int pending) {
        if (!OxMode.isDreamingEnabled()) {
            return null;
        }
        Snapshot snap = readDeviceState(ctx);
        OxDreamingScheduler.DeviceState state = new OxDreamingScheduler.DeviceState(
                snap.charging, snap.idle, snap.batteryPercent, Math.max(0, pending));
        return OxDreamingScheduler.shouldRun(state);
    }

    /**
     * 该跑就跑：写 checkpoint + 记日志。
     *
     * <p>这是 {@code OxApp} 调的唯一入口。
     *
     * @param ctx     上下文
     * @param pending 未整理轮数
     * @return 真跑了吗（写了 checkpoint）
     */
    public static boolean maybeRun(@NonNull Context ctx, int pending) {
        try {
            OxDreamingScheduler.CheckResult r = check(ctx, pending);
            if (r == null) {
                // 没开 Dreaming，静默返回
                return false;
            }
            if (!r.shouldRun) {
                OxRuntime.d("OxDreaming skip: " + r.reason);
                return false;
            }
            // 该跑：写 checkpoint 记录本次开始
            File dir = dir(ctx);
            OxDreamingScheduler.Checkpoint c = new OxDreamingScheduler.Checkpoint();
            c.completedStep = 0;
            c.processedCandidates = 0;
            c.totalCandidates = 0;
            c.startedAt = System.currentTimeMillis();
            c.updatedAt = c.startedAt;
            c.timedOut = false;
            c.error = "";
            boolean saved = OxDreamingScheduler.save(dir, c);
            OxRuntime.d("OxDreaming start: " + (saved ? "checkpoint written" : "checkpoint failed"));
            return saved;
        } catch (Throwable t) {
            OxRuntime.e("OxDreamingRunner.maybeRun failed", t);
            return false;
        }
    }

    /** checkpoint 目录。 */
    @NonNull
    public static File dir(@NonNull Context ctx) {
        return new File(ctx.getFilesDir(), DIR_NAME);
    }

    /** 读上次 checkpoint；没有返回 null。 */
    @Nullable
    public static OxDreamingScheduler.Checkpoint lastCheckpoint(@NonNull Context ctx) {
        try {
            return OxDreamingScheduler.load(dir(ctx));
        } catch (Throwable t) {
            return null;
        }
    }

    /** 上次 checkpoint 的 JSON（诊断用）。 */
    @NonNull
    public static JSONObject lastCheckpointJson(@NonNull Context ctx) {
        OxDreamingScheduler.Checkpoint c = lastCheckpoint(ctx);
        return c == null ? new JSONObject() : c.toJson();
    }

    /** 说明文案。 */
    @NonNull
    public static String noticeText() {
        return "Dreaming 默认关闭。开启后满足以下条件才跑："
                + "充电中 / 设备闲置 / 电量 > " + OxDreamingScheduler.MIN_BATTERY_PERCENT + "% / "
                + "未整理 ≥ " + OxDreamingScheduler.QUEUE_THRESHOLD_TURNS + " 轮。"
                + "单次上限 " + (OxDreamingScheduler.MAX_RUN_MS / 60000) + " 分钟。";
    }
}
