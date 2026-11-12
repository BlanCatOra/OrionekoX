package org.telegram.ox.perf;

import android.app.ActivityManager;
import android.content.Context;
import android.os.Build;
import android.os.StatFs;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.OxMode;
import org.telegram.ox.OxRuntime;
import org.telegram.ox.memory.OxDeviceProfiler;

import java.util.Locale;

/**
 * R13 / Q4：把性能四档的数值按设备能力收敛成「实际生效值」。
 *
 * <p>四档预设是通用值，但不能直接照搬到所有机器：低端机上 200k 上下文和 20 条向量召回
 * 会把内存和 CPU 吃满。这里做两件事：
 * <ol>
 *   <li><b>设备上限</b>：按 {@link OxDeviceProfiler.Tier}（低/中/高端）压住上下文、召回条数、
 *       终端缓冲与并发；并发再按 CPU 核数收敛（核数/2，至少 1）。</li>
 *   <li><b>与用户显式设置分开</b>：这里只给「没显式设置」的默认值；Agent 级与全局设置优先，
 *       见 {@link #forAgentRecall(int)} 与 {@link #forTerminalRows(int)}。</li>
 * </ol>
 *
 * <p><b>权限边界</b>：Android 不提供 CPU/内存的硬限额 API，{@code terminalCpuPercent} 与
 * {@code terminalMemMb} 只能作为「目标值」用于调度与提示，不能承诺强制。可强制的只有我们自己
 * 控制的并发数与缓冲行数——界面文案也按这个口径写，不假装拿到了系统硬限额。
 *
 * <p><b>不触碰 L0</b>：本类只读档位与设备信息、只返回数值，不删除任何对话或记忆数据。
 */
public final class OxPerfBudget {

    private OxPerfBudget() {}

    /** 设备上限（低端 / 中端 / 高端）。 */
    private static final int[] CAP_CONTEXT = {16384, 65536, 2_000_000};
    private static final int[] CAP_TOPK = {5, 10, 100};
    private static final int[] CAP_ROWS = {5_000, 10_000, 20_000};
    private static final int[] CAP_CONCURRENCY = {2, 4, 8};
    private static final int[] CAP_KEEP_TURNS = {30, 60, 1000};

    /** 一次解析后的实际生效值。 */
    public static final class Values {
        public final int contextTokens;
        public final int keepTurns;
        public final int vectorTopK;
        public final int terminalRows;
        public final int terminalConcurrency;
        /** 设备档位。 */
        @NonNull public final OxDeviceProfiler.Tier deviceTier;
        /** 设备核数（用于并发收敛）。 */
        public final int cores;
        /** 是否被设备上限压低过。 */
        public final boolean contextClamped;
        public final boolean topKClamped;
        public final boolean rowsClamped;
        public final boolean concurrencyClamped;
        public final boolean keepTurnsClamped;

        Values(int contextTokens, int keepTurns, int vectorTopK, int terminalRows,
               int terminalConcurrency, @NonNull OxDeviceProfiler.Tier deviceTier, int cores,
               boolean contextClamped, boolean topKClamped, boolean rowsClamped,
               boolean concurrencyClamped, boolean keepTurnsClamped) {
            this.contextTokens = contextTokens;
            this.keepTurns = keepTurns;
            this.vectorTopK = vectorTopK;
            this.terminalRows = terminalRows;
            this.terminalConcurrency = terminalConcurrency;
            this.deviceTier = deviceTier;
            this.cores = cores;
            this.contextClamped = contextClamped;
            this.topKClamped = topKClamped;
            this.rowsClamped = rowsClamped;
            this.concurrencyClamped = concurrencyClamped;
            this.keepTurnsClamped = keepTurnsClamped;
        }

        /** 有任何一项被设备上限压低吗。 */
        public boolean anyClamped() {
            return contextClamped || topKClamped || rowsClamped || concurrencyClamped || keepTurnsClamped;
        }

        /** 人话摘要（设置页 / 诊断用）。 */
        @NonNull
        public String summary() {
            StringBuilder sb = new StringBuilder();
            sb.append("设备：").append(OxDeviceProfiler.tierLabel(deviceTier))
                    .append(" · ").append(cores).append(" 核\n");
            sb.append("上下文预算：").append(contextTokens).append(" token");
            if (contextClamped) sb.append("（受设备上限约束）");
            sb.append("\n保留轮数：").append(keepTurns);
            if (keepTurnsClamped) sb.append("（受设备上限约束）");
            sb.append("\n向量 Top-K：").append(vectorTopK);
            if (topKClamped) sb.append("（受设备上限约束）");
            sb.append("\n终端缓冲：").append(terminalRows).append(" 行");
            if (rowsClamped) sb.append("（受设备上限约束）");
            sb.append("\n终端并发：").append(terminalConcurrency);
            if (concurrencyClamped) sb.append("（受设备/核数约束）");
            return sb.toString();
        }
    }

    /**
     * 纯计算：给定档位、设备档位与核数，返回实际生效值。
     *
     * <p>不读 SharedPreferences、不读系统——便于单元测试与诊断复现。
     */
    @NonNull
    public static Values forTier(@Nullable String tier,
                                 @NonNull OxDeviceProfiler.Tier deviceTier,
                                 int cores) {
        OxPerformanceProfile p = OxPerformanceProfile.forTier(tier);
        int idx = capIndex(deviceTier);
        int safeCores = Math.max(1, cores);
        int coreCap = Math.max(1, safeCores / 2);

        int context = Math.min(p.contextWindow, CAP_CONTEXT[idx]);
        int topK = Math.min(p.vectorTopK, CAP_TOPK[idx]);
        int rows = Math.min(contextRows(p.tier), CAP_ROWS[idx]);
        int concurrency = Math.min(Math.min(p.terminalConcurrency, CAP_CONCURRENCY[idx]), coreCap);
        int keepTurns = Math.min(p.keepTurns, CAP_KEEP_TURNS[idx]);

        return new Values(context, keepTurns, topK, rows, concurrency, deviceTier, safeCores,
                context < p.contextWindow,
                topK < p.vectorTopK,
                rows < contextRows(p.tier),
                concurrency < p.terminalConcurrency,
                keepTurns < p.keepTurns);
    }

    /** 档位对应的终端缓冲行数。均衡沿用历史默认 5000 行，避免升级后行为突变。 */
    public static int contextRows(@NonNull String tier) {
        switch (tier) {
            case OxPerformanceProfile.TIER_SAVER: return 2000;
            case OxPerformanceProfile.TIER_PERFORMANCE: return 10000;
            case OxPerformanceProfile.TIER_EXTREME: return 20000;
            case OxPerformanceProfile.TIER_BALANCED:
            default: return 5000;
        }
    }

    private static int capIndex(@NonNull OxDeviceProfiler.Tier tier) {
        switch (tier) {
            case LOW: return 0;
            case HIGH: return 2;
            case MID:
            default: return 1;
        }
    }

    /** 当前档位（锁档优先）与当前设备的实际生效值。 */
    @NonNull
    public static Values current() {
        String tier = org.telegram.ox.ui.shell.OxOpticsPolicy.effectiveTier();
        int cores = Runtime.getRuntime().availableProcessors();
        long now = System.nanoTime() / 1_000_000L;
        synchronized (CACHE) {
            if (CACHE.values != null && tier.equals(CACHE.tier) && CACHE.cores == cores
                    && now - CACHE.at < CACHE_TTL_MS) {
                return CACHE.values;
            }
            Values v = forTier(tier, detectDeviceTier(OxRuntime.appOrNull()), cores);
            CACHE.tier = tier;
            CACHE.cores = cores;
            CACHE.at = now;
            CACHE.values = v;
            return v;
        }
    }

    /** 设备信息探测有 IO，缓存 60 秒；档位或核数变化立即失效。 */
    private static final long CACHE_TTL_MS = 60_000L;
    private static final Cache CACHE = new Cache();

    private static final class Cache {
        @Nullable String tier;
        int cores;
        long at;
        @Nullable Values values;
    }

    /**
     * 召回条数：Agent 级显式值 > 全局显式设置 > 档位/设备预算。
     *
     * @param agentRecall Agent 上的 {@code memoryRecall}；≤0 表示继承
     */
    public static int forAgentRecall(int agentRecall) {
        if (agentRecall > 0) return Math.max(1, Math.min(12, agentRecall));
        if (OxMode.hasMemoryRecallOverride()) {
            return Math.max(1, Math.min(12, OxMode.getMemoryRecall()));
        }
        return current().vectorTopK;
    }

    /**
     * 终端缓冲行数：用户显式设置优先，否则用档位/设备预算。
     *
     * @param requested 用户设置值；仅在 {@link OxMode#hasTermBufferOverride()} 为真时生效
     */
    public static int forTerminalRows(int requested) {
        if (OxMode.hasTermBufferOverride()) {
            return Math.max(500, Math.min(50_000, requested));
        }
        return current().terminalRows;
    }

    /** 检测设备档位；无 Context 或读取失败时按中端处理（保守但不激进）。 */
    @NonNull
    public static OxDeviceProfiler.Tier detectDeviceTier(@Nullable Context context) {
        if (context == null) return OxDeviceProfiler.Tier.MID;
        try {
            long total = 0L;
            ActivityManager am = (ActivityManager) context.getSystemService(Context.ACTIVITY_SERVICE);
            if (am != null) {
                ActivityManager.MemoryInfo mi = new ActivityManager.MemoryInfo();
                am.getMemoryInfo(mi);
                total = mi.totalMem;
            }
            int ramGb = (int) Math.round(total / 1024.0 / 1024.0 / 1024.0);
            int storageGb;
            try {
                StatFs sf = new StatFs(context.getFilesDir().getAbsolutePath());
                storageGb = (int) Math.round(sf.getAvailableBytes() / 1024.0 / 1024.0 / 1024.0);
            } catch (Throwable t) {
                storageGb = 32;
            }
            boolean accel = Build.SUPPORTED_ABIS.length > 0 && Build.SUPPORTED_ABIS[0].contains("arm64");
            String abi = Build.SUPPORTED_ABIS.length > 0 ? Build.SUPPORTED_ABIS[0] : "unknown";
            String soc = Build.HARDWARE;
            if (Build.VERSION.SDK_INT >= 31 && Build.SOC_MODEL != null && !Build.SOC_MODEL.isEmpty()) {
                soc = Build.SOC_MODEL;
            }
            return OxDeviceProfiler.classify(
                    new OxDeviceProfiler.Hardware(soc == null ? "unknown" : soc, ramGb, storageGb, accel, abi));
        } catch (Throwable ignored) {
            return OxDeviceProfiler.Tier.MID;
        }
    }

    /** 一行摘要（日志/诊断）。 */
    @NonNull
    public static String oneLine() {
        Values v = current();
        return String.format(Locale.US,
                "tier=%s device=%s ctx=%d topK=%d rows=%d conc=%d cores=%d%s",
                OxMode.perfTier(), v.deviceTier.name(), v.contextTokens, v.vectorTopK,
                v.terminalRows, v.terminalConcurrency, v.cores, v.anyClamped() ? " (clamped)" : "");
    }
}
