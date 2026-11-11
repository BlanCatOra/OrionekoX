package org.telegram.ox.memory.dreaming;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;

/**
 * P5-1：Dreaming 调度——约束检查 + 超时中断 + checkpoint 续跑。
 *
 * <p><b>约束</b>（P5-1 明确）：
 * <ul>
 *   <li>充电中</li>
 *   <li>设备闲置</li>
 *   <li>电量 &gt; 30%</li>
 * </ul>
 *
 * <p><b>排队条件</b>：累计未整理 50 轮时排队。
 *
 * <p><b>单次上限 10 分钟</b>，超时安全中断，下次续跑。
 *
 * <p><b>为什么这些逻辑不放在 Worker 里</b>：WorkManager 的 Worker 依赖
 * Android 框架，纯 JVM 测不了。这里把「该不该跑」「跑了多久」「断点在哪」
 * 抽成纯逻辑，Worker 只做壳。
 */
public final class OxDreamingScheduler {

    private OxDreamingScheduler() {}

    /** 电量下限（%）。P5-1：电量 > 30%。 */
    public static final int MIN_BATTERY_PERCENT = 30;

    /** 排队阈值（轮）。P5-1：累计未整理 50 轮时排队。 */
    public static final int QUEUE_THRESHOLD_TURNS = 50;

    /** 单次上限（毫秒）。P5-1：10 分钟。 */
    public static final long MAX_RUN_MS = 10 * 60 * 1000L;

    /** checkpoint 文件名。 */
    public static final String CHECKPOINT_FILE = "dreaming_checkpoint.json";

    // ══════════ 约束检查 ══════════

    /** 设备状态。 */
    public static final class DeviceState {
        public final boolean charging;
        public final boolean idle;
        public final int batteryPercent;
        /** 未整理的轮数。 */
        public final int pendingTurns;

        public DeviceState(boolean charging, boolean idle,
                           int batteryPercent, int pendingTurns) {
            this.charging = charging;
            this.idle = idle;
            this.batteryPercent = Math.max(0, Math.min(100, batteryPercent));
            this.pendingTurns = Math.max(0, pendingTurns);
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("charging", charging);
                o.put("idle", idle);
                o.put("battery_percent", batteryPercent);
                o.put("pending_turns", pendingTurns);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }
    }

    /** 检查结果。 */
    public static final class CheckResult {
        /** 该跑吗。 */
        public final boolean shouldRun;
        /** 不跑的原因；该跑时为空。 */
        @NonNull public final String reason;

        CheckResult(boolean shouldRun, @NonNull String reason) {
            this.shouldRun = shouldRun;
            this.reason = reason;
        }

        @NonNull
        @Override
        public String toString() {
            return shouldRun ? "RUN" : "SKIP: " + reason;
        }
    }

    /**
     * 检查该不该跑。
     *
     * <p>四条按顺序检查，第一条不满足就返回。
     *
     * @param state 设备状态
     * @return 检查结果
     */
    @NonNull
    public static CheckResult shouldRun(@NonNull DeviceState state) {
        // 1. 充电中
        if (!state.charging) {
            return new CheckResult(false, "未充电");
        }
        // 2. 闲置
        if (!state.idle) {
            return new CheckResult(false, "设备未闲置");
        }
        // 3. 电量 > 30%
        if (state.batteryPercent <= MIN_BATTERY_PERCENT) {
            return new CheckResult(false,
                    "电量 " + state.batteryPercent + "% ≤ " + MIN_BATTERY_PERCENT + "%");
        }
        // 4. 累计未整理 50 轮
        if (state.pendingTurns < QUEUE_THRESHOLD_TURNS) {
            return new CheckResult(false,
                    "未整理 " + state.pendingTurns + " 轮 < " + QUEUE_THRESHOLD_TURNS);
        }
        return new CheckResult(true, "");
    }

    // ══════════ 超时控制 ══════════

    /** 超时检查器。 */
    public static final class Deadline {
        private final long startedAt;
        private final long maxMs;

        public Deadline(long startedAt, long maxMs) {
            this.startedAt = startedAt;
            this.maxMs = maxMs > 0 ? maxMs : MAX_RUN_MS;
        }

        /** 默认 10 分钟上限。 */
        public Deadline(long startedAt) {
            this(startedAt, MAX_RUN_MS);
        }

        /** 超时了吗。 */
        public boolean isExpired(long nowMs) {
            return nowMs - startedAt >= maxMs;
        }

        /** 剩余毫秒。 */
        public long remainingMs(long nowMs) {
            return Math.max(0, maxMs - (nowMs - startedAt));
        }

        /** 已用毫秒。 */
        public long elapsedMs(long nowMs) {
            return Math.max(0, nowMs - startedAt);
        }

        /** 上限毫秒。 */
        public long maxMs() {
            return maxMs;
        }
    }

    // ══════════ checkpoint ══════════

    /** 断点。 */
    public static final class Checkpoint {
        /** 已完成到第几步（1-6）。 */
        public int completedStep;
        /** 已处理的候选数。 */
        public int processedCandidates;
        /** 总候选数。 */
        public int totalCandidates;
        /** 上次开始时间。 */
        public long startedAt;
        /** 上次更新时间。 */
        public long updatedAt;
        /** 上次是超时中断吗。 */
        public boolean timedOut;
        /** 失败原因。 */
        @NonNull public String error = "";

        /** 进度百分比。 */
        public int percent() {
            if (totalCandidates <= 0) {
                return completedStep * 100 / 6;
            }
            int stepPart = completedStep * 100 / 6;
            int candPart = processedCandidates * 100 / totalCandidates / 6;
            return Math.max(0, Math.min(100, stepPart + candPart));
        }

        /** 完成了吗。 */
        public boolean isDone() {
            return completedStep >= 6;
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("completed_step", completedStep);
                o.put("processed_candidates", processedCandidates);
                o.put("total_candidates", totalCandidates);
                o.put("started_at", startedAt);
                o.put("updated_at", updatedAt);
                o.put("timed_out", timedOut);
                o.put("error", error);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }

        @Nullable
        public static Checkpoint fromJson(@Nullable String json) {
            if (json == null || json.trim().isEmpty()) return null;
            try {
                JSONObject o = new JSONObject(json);
                Checkpoint c = new Checkpoint();
                c.completedStep = o.optInt("completed_step", 0);
                c.processedCandidates = o.optInt("processed_candidates", 0);
                c.totalCandidates = o.optInt("total_candidates", 0);
                c.startedAt = o.optLong("started_at", 0L);
                c.updatedAt = o.optLong("updated_at", 0L);
                c.timedOut = o.optBoolean("timed_out", false);
                c.error = o.optString("error", "");
                return c;
            } catch (Throwable t) {
                return null;
            }
        }
    }

    /** checkpoint 文件路径。 */
    @NonNull
    public static File checkpointFile(@NonNull File dir) {
        return new File(dir, CHECKPOINT_FILE);
    }

    /** 写 checkpoint（先 .tmp 再改名）。 */
    public static boolean save(@NonNull File dir, @NonNull Checkpoint c) {
        try {
            File f = checkpointFile(dir);
            File parent = f.getParentFile();
            if (parent != null && !parent.isDirectory() && !parent.mkdirs()) return false;
            File tmp = new File(f.getAbsolutePath() + ".tmp");
            try (FileOutputStream out = new FileOutputStream(tmp)) {
                out.write(c.toJson().toString(2).getBytes(StandardCharsets.UTF_8));
                out.flush();
            }
            if (f.exists() && !f.delete()) return false;
            return tmp.renameTo(f);
        } catch (Throwable t) {
            return false;
        }
    }

    /** 读 checkpoint。 */
    @Nullable
    public static Checkpoint load(@NonNull File dir) {
        try {
            File f = checkpointFile(dir);
            if (!f.isFile()) return null;
            byte[] buf = new byte[(int) f.length()];
            try (FileInputStream in = new FileInputStream(f)) {
                int off = 0;
                while (off < buf.length) {
                    int n = in.read(buf, off, buf.length - off);
                    if (n <= 0) break;
                    off += n;
                }
            }
            return Checkpoint.fromJson(new String(buf, StandardCharsets.UTF_8));
        } catch (Throwable t) {
            return null;
        }
    }

    /** 删 checkpoint。 */
    public static boolean clear(@NonNull File dir) {
        try {
            File f = checkpointFile(dir);
            return !f.exists() || f.delete();
        } catch (Throwable t) {
            return false;
        }
    }

    /** 有未完成的任务吗。 */
    @Nullable
    public static Checkpoint pending(@NonNull File dir) {
        Checkpoint c = load(dir);
        if (c == null || c.isDone()) return null;
        return c;
    }

    // ══════════ 按机型降级（P5-3）══════════

    /** 档位：低端。 */
    public static final String TIER_LOW = "low";
    /** 档位：中端。 */
    public static final String TIER_MID = "mid";
    /** 档位：高端。 */
    public static final String TIER_HIGH = "high";

    /** 一次 Dreaming 该跑哪几步。 */
    public static final class Plan {
        @NonNull public final String tier;
        /** 跑哪几步（1-6）。 */
        @NonNull public final boolean[] steps;
        /** 调 LLM 吗。 */
        public final boolean usesLlm;
        /** 说明。 */
        @NonNull public final String note;

        Plan(@NonNull String tier, @NonNull boolean[] steps,
             boolean usesLlm, @NonNull String note) {
            this.tier = tier;
            this.steps = steps.clone();
            this.usesLlm = usesLlm;
            this.note = note;
        }

        /** 某步要跑吗。 */
        public boolean runs(int step) {
            return step >= 1 && step <= 6 && steps[step - 1];
        }

        /** 跑几步。 */
        public int stepCount() {
            int n = 0;
            for (boolean b : steps) if (b) n++;
            return n;
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("tier", tier);
                o.put("uses_llm", usesLlm);
                o.put("note", note);
                org.json.JSONArray arr = new org.json.JSONArray();
                for (int i = 0; i < 6; i++) {
                    if (steps[i]) arr.put(i + 1);
                }
                o.put("steps", arr);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }

        @NonNull
        @Override
        public String toString() {
            StringBuilder sb = new StringBuilder();
            sb.append(tier).append("：步骤 ");
            for (int i = 0; i < 6; i++) {
                if (steps[i]) sb.append(i + 1).append(' ');
            }
            sb.append(usesLlm ? "（调 LLM）" : "（不调 LLM）");
            return sb.toString();
        }
    }

    /**
     * 按档位决定跑哪几步。
     *
     * <p>P5-3 明确：
     * <ul>
     *   <li><b>低端</b>：只做步骤 1、3（聚类）、5 规则版，<b>不调 LLM</b></li>
     *   <li><b>中端</b>：全做，用端侧小模型或低成本云端</li>
     *   <li><b>高端</b>：可用用户单独配置的记忆模型</li>
     * </ul>
     *
     * <p>档位由 {@code DeviceProfiler} 决定，Dreaming 不自己判断。
     *
     * @param tier 档位（low / mid / high）
     * @return 执行计划
     */
    @NonNull
    public static Plan planFor(@Nullable String tier) {
        String t = tier == null ? TIER_MID : tier.trim().toLowerCase(java.util.Locale.US);

        if (TIER_LOW.equals(t)) {
            // 低端：步骤 1（选候选）、3（聚类）、5（wiki 规则版）
            // 步骤 2 要对照历史（可用规则匹配，不算 LLM）——但为了保守，跳过
            // 步骤 4 要提炼（需要语义理解）——跳过
            // 步骤 6 是纯算术——可以跑，但低端省电，跳过
            return new Plan(TIER_LOW,
                    new boolean[]{true, false, true, false, true, false},
                    false,
                    "低端：只做选候选 / 聚类 / wiki 规则版，不调 LLM");
        }
        if (TIER_HIGH.equals(t)) {
            return new Plan(TIER_HIGH,
                    new boolean[]{true, true, true, true, true, true},
                    true,
                    "高端：全做，可用用户单独配置的记忆模型");
        }
        // 中端（默认）
        return new Plan(TIER_MID,
                new boolean[]{true, true, true, true, true, true},
                true,
                "中端：全做，用端侧小模型或低成本云端");
    }

    /** 全部档位。 */
    @NonNull
    public static java.util.List<String> tiers() {
        return java.util.Arrays.asList(TIER_LOW, TIER_MID, TIER_HIGH);
    }

    /** 档位合法吗。 */
    public static boolean isValidTier(@Nullable String tier) {
        return tier != null && tiers().contains(tier.trim().toLowerCase(java.util.Locale.US));
    }
}
