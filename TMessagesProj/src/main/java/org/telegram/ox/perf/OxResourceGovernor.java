package org.telegram.ox.perf;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * P7-5：资源治理——按档位下发上限 + onTrimMemory 释放 + 终端环形缓冲。
 *
 * <p><b>三件事</b>：
 * <ol>
 *   <li>按档位下发 CPU / 内存 / 并发上限</li>
 *   <li>监听 {@code onTrimMemory}，立即释放图片 / 向量 / 非活跃会话缓存</li>
 *   <li>终端输出<b>环形缓冲，只留最后 2000 行</b></li>
 * </ol>
 *
 * <p><b>为什么 onTrimMemory 要分级</b>：Android 给的 level 不同，能释放的
 * 东西也不同。UI_HIDDEN 只该放图片；COMPLETE 该全放。
 */
public final class OxResourceGovernor {

    private OxResourceGovernor() {}

    /** 终端输出保留行数。P7-5：2000 行。 */
    public static final int TERMINAL_BUFFER_LINES = 2000;

    // ---------- 按档位下发上限 ----------

    /** 资源上限。 */
    public static final class Limits {
        public final int cpuPercent;
        public final int memMb;
        public final int concurrency;

        public Limits(int cpuPercent, int memMb, int concurrency) {
            this.cpuPercent = cpuPercent;
            this.memMb = memMb;
            this.concurrency = concurrency;
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("cpu_percent", cpuPercent);
                o.put("mem_mb", memMb);
                o.put("concurrency", concurrency);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }

        @NonNull
        @Override
        public String toString() {
            return "CPU " + cpuPercent + "% / 内存 " + memMb + "MB / 并发 " + concurrency;
        }
    }

    /** 按档位取上限。R13：并发按设备档位与核数收敛（可强制），CPU/内存是目标值。 */
    @NonNull
    public static Limits limitsFor(@Nullable OxPerformanceProfile profile) {
        OxPerformanceProfile p = profile == null
                ? OxPerformanceProfile.defaults() : profile;
        OxPerfBudget.Values v = OxPerfBudget.forTier(
                p.tier,
                OxPerfBudget.detectDeviceTier(org.telegram.ox.OxRuntime.appOrNull()),
                Runtime.getRuntime().availableProcessors());
        return new Limits(p.terminalCpuPercent, p.terminalMemMb, v.terminalConcurrency);
    }

    // ---------- onTrimMemory ----------

    /** 缓存类型：图片。 */
    public static final String CACHE_IMAGES = "images";
    /** 缓存类型：向量。 */
    public static final String CACHE_VECTORS = "vectors";
    /** 缓存类型：非活跃会话。 */
    public static final String CACHE_IDLE_SESSIONS = "idle_sessions";
    /** 缓存类型：全部。 */
    public static final String CACHE_ALL = "all";

    /** 一次释放的结果。 */
    public static final class TrimResult {
        /** 释放了哪些缓存。 */
        @NonNull public final List<String> released;
        /** 释放了多少 MB（估算）。 */
        public final int freedMb;
        /** 触发的 level。 */
        public final int level;
        @NonNull public final String levelName;

        TrimResult(@NonNull List<String> released, int freedMb,
                   int level, @NonNull String levelName) {
            this.released = Collections.unmodifiableList(new ArrayList<>(released));
            this.freedMb = freedMb;
            this.level = level;
            this.levelName = levelName;
        }

        @NonNull
        public String toLogLine() {
            return "onTrimMemory(" + levelName + ") 释放 "
                    + (released.isEmpty() ? "无" : String.join(",", released))
                    + " / " + freedMb + "MB";
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("level", level);
                o.put("level_name", levelName);
                o.put("freed_mb", freedMb);
                org.json.JSONArray arr = new org.json.JSONArray();
                for (String r : released) arr.put(r);
                o.put("released", arr);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }
    }

    /** 缓存管理器（调用方注入实际释放逻辑）。 */
    public interface CacheStore {
        /** 释放某类缓存，返回释放的 MB。 */
        int release(@NonNull String cacheType);
    }

    /**
     * 处理 onTrimMemory。
     *
     * <p>按 level 分级释放：
     * <ul>
     *   <li>{@code TRIM_MEMORY_UI_HIDDEN}（20）→ 只放图片</li>
     *   <li>{@code TRIM_MEMORY_RUNNING_LOW}（10）→ 图片 + 向量</li>
     *   <li>{@code TRIM_MEMORY_COMPLETE}（80）/ {@code RUNNING_CRITICAL}（15）→ 全放</li>
     * </ul>
     *
     * @param level  Android 的 level
     * @param store  缓存管理器
     * @return 结果
     */
    @NonNull
    public static TrimResult onTrimMemory(int level, @Nullable CacheStore store) {
        List<String> released = new ArrayList<>();
        int freed = 0;

        List<String> targets = targetsFor(level);
        if (store != null) {
            for (String t : targets) {
                try {
                    int mb = store.release(t);
                    if (mb > 0) {
                        released.add(t);
                        freed += mb;
                    }
                } catch (Throwable ignored) {
                    // 释放失败继续下一个
                }
            }
        }
        return new TrimResult(released, freed, level, levelName(level));
    }

    /** 某个 level 该释放哪些缓存。 */
    @NonNull
    public static List<String> targetsFor(int level) {
        List<String> out = new ArrayList<>();
        // TRIM_MEMORY_COMPLETE = 80 / RUNNING_CRITICAL = 15 → 全放
        if (level >= 80 || level == 15) {
            out.add(CACHE_IMAGES);
            out.add(CACHE_VECTORS);
            out.add(CACHE_IDLE_SESSIONS);
            return out;
        }
        // TRIM_MEMORY_UI_HIDDEN = 20 → 只放图片。
        //
        // 注意顺序：20 必须放在 >= 10 之前判断，否则永远命中不到。
        // 踩过这个坑：trimMemoryLevelsAreGraded 断言 expected 1 but was 2。
        if (level == 20) {
            out.add(CACHE_IMAGES);
            return out;
        }
        // TRIM_MEMORY_RUNNING_LOW = 10 / RUNNING_MODERATE = 5 → 图片 + 向量
        if (level >= 10) {
            out.add(CACHE_IMAGES);
            out.add(CACHE_VECTORS);
            return out;
        }
        // 其他（BACKGROUND = 40 / MODERATE = 60）→ 图片
        out.add(CACHE_IMAGES);
        return out;
    }

    /** level 的名字。 */
    @NonNull
    public static String levelName(int level) {
        switch (level) {
            case 5: return "RUNNING_MODERATE";
            case 10: return "RUNNING_LOW";
            case 15: return "RUNNING_CRITICAL";
            case 20: return "UI_HIDDEN";
            case 40: return "BACKGROUND";
            case 60: return "MODERATE";
            case 80: return "COMPLETE";
            default: return "LEVEL_" + level;
        }
    }

    // ---------- 终端环形缓冲 ----------

    /**
     * 终端输出的环形缓冲。
     *
     * <p>P7-5：只留最后 {@link #TERMINAL_BUFFER_LINES}（2000）行。
     */
    public static final class TerminalBuffer {
        private final int capacity;
        @NonNull private final List<String> lines = new ArrayList<>();
        /** 被丢弃的行数。 */
        private long dropped;

        public TerminalBuffer() {
            this(TERMINAL_BUFFER_LINES);
        }

        public TerminalBuffer(int capacity) {
            this.capacity = Math.max(1, capacity);
        }

        /** 追加一行。 */
        public void append(@Nullable String line) {
            if (line == null) return;
            lines.add(line);
            while (lines.size() > capacity) {
                lines.remove(0);
                dropped++;
            }
        }

        /** 追加多行。 */
        public void appendAll(@Nullable List<String> more) {
            if (more == null) return;
            for (String s : more) append(s);
        }

        /** 当前行数。 */
        public int size() {
            return lines.size();
        }

        /** 容量。 */
        public int capacity() {
            return capacity;
        }

        /** 被丢弃的行数。 */
        public long droppedCount() {
            return dropped;
        }

        /** 全部行（只读）。 */
        @NonNull
        public List<String> lines() {
            return Collections.unmodifiableList(new ArrayList<>(lines));
        }

        /** 最后 N 行。 */
        @NonNull
        public List<String> tail(int n) {
            int from = Math.max(0, lines.size() - Math.max(0, n));
            return Collections.unmodifiableList(new ArrayList<>(
                    lines.subList(from, lines.size())));
        }

        /** 清空。 */
        public void clear() {
            lines.clear();
        }
    }

    /** 新建终端缓冲。 */
    @NonNull
    public static TerminalBuffer newTerminalBuffer() {
        return new TerminalBuffer();
    }

    /** 说明文案。 */
    @NonNull
    public static String noticeText() {
        return String.format(Locale.US,
                "资源治理：按性能档位下发并发上限（按设备档位与核数收敛，可强制）；"
                        + "CPU / 内存为目标值，Android 不提供强制限额；"
                        + "系统内存紧张时立即释放图片、向量、非活跃会话缓存；"
                        + "终端输出只保留最近设置的行数（默认 %d 行，跟随档位预算）。",
                TERMINAL_BUFFER_LINES);
    }

    /** 空 Map（测试辅助）。 */
    @NonNull
    static Map<String, Integer> emptyMap() {
        return new LinkedHashMap<>();
    }
}
