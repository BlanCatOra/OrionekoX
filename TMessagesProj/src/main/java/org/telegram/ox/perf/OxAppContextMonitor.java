package org.telegram.ox.perf;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Locale;

/**
 * P7-3 应用感知 + P7-4 自动降档。
 *
 * <p><b>P7-3 要求</b>：
 * <ul>
 *   <li>检测前台（含分屏 / 画中画 / 小窗）、后台（含音频 / 下载 / 同步 / 定位）、小众应用</li>
 *   <li><b>用通用分类，不用白名单写死包名</b></li>
 *   <li>默认关闭，开启前明示权限与用途</li>
 *   <li>只采集包名 / 类别 / 重要性 / 音频状态 / 资源占用，<b>不采集内容</b></li>
 * </ul>
 *
 * <p><b>P7-4 要求</b>：
 * <ul>
 *   <li>前台是游戏 / 视频 / 导航 → 降省电档，容器挂起</li>
 *   <li>后台有音频 → 不抢音频焦点</li>
 *   <li>内存紧张 / 温度高 / 电量 &lt; 20% → 降一档，重活暂停</li>
 *   <li><b>30 秒防抖</b>，原因写进性能面板</li>
 *   <li>用户可锁定档位，自动调度不覆盖手动选择</li>
 * </ul>
 */
public final class OxAppContextMonitor {

    private OxAppContextMonitor() {}

    /** 应用类别：游戏。 */
    public static final String CAT_GAME = "game";
    /** 应用类别：视频。 */
    public static final String CAT_VIDEO = "video";
    /** 应用类别：导航。 */
    public static final String CAT_NAVIGATION = "navigation";
    /** 应用类别：音频。 */
    public static final String CAT_AUDIO = "audio";
    /** 应用类别：通讯。 */
    public static final String CAT_COMMUNICATION = "communication";
    /** 应用类别：办公。 */
    public static final String CAT_PRODUCTIVITY = "productivity";
    /** 应用类别：下载。 */
    public static final String CAT_DOWNLOAD = "download";
    /** 应用类别：其他。 */
    public static final String CAT_OTHER = "other";

    /** 全部类别。 */
    @NonNull
    public static final List<String> CATEGORIES = Collections.unmodifiableList(
            java.util.Arrays.asList(CAT_GAME, CAT_VIDEO, CAT_NAVIGATION, CAT_AUDIO,
                    CAT_COMMUNICATION, CAT_PRODUCTIVITY, CAT_DOWNLOAD, CAT_OTHER));

    /** 防抖窗口（毫秒）。P7-4：30 秒。 */
    public static final long DEBOUNCE_MS = 30_000L;

    /** 电量阈值（%）。P7-4：< 20% 降档。 */
    public static final int LOW_BATTERY_PERCENT = 20;

    /** 一个应用的状态。 */
    public static final class AppState {
        /** 包名（只用于分类，不采集内容）。 */
        @NonNull public final String packageName;
        /** 类别（通用分类）。 */
        @NonNull public final String category;
        /** 在前台吗（含分屏 / 画中画 / 小窗）。 */
        public final boolean foreground;
        /** 在后台但有音频吗。 */
        public final boolean backgroundAudio;
        /** 在后台下载 / 同步 / 定位吗。 */
        public final boolean backgroundWork;
        /** 重要性（0-100，越高越重要）。 */
        public final int importance;
        /** CPU 占用（%）。 */
        public final int cpuPercent;
        /** 内存占用（MB）。 */
        public final int memMb;

        public AppState(@NonNull String packageName, @NonNull String category,
                        boolean foreground, boolean backgroundAudio,
                        boolean backgroundWork, int importance,
                        int cpuPercent, int memMb) {
            this.packageName = packageName;
            this.category = CATEGORIES.contains(category) ? category : CAT_OTHER;
            this.foreground = foreground;
            this.backgroundAudio = backgroundAudio;
            this.backgroundWork = backgroundWork;
            this.importance = Math.max(0, Math.min(100, importance));
            this.cpuPercent = Math.max(0, Math.min(100, cpuPercent));
            this.memMb = Math.max(0, memMb);
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("package", packageName);
                o.put("category", category);
                o.put("foreground", foreground);
                o.put("background_audio", backgroundAudio);
                o.put("background_work", backgroundWork);
                o.put("importance", importance);
                o.put("cpu_percent", cpuPercent);
                o.put("mem_mb", memMb);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }
    }

    /** 设备状态快照。 */
    public static final class DeviceSnapshot {
        /** 前台应用（可能多个——分屏）。 */
        @NonNull public final List<AppState> apps;
        /** 可用内存（MB）。 */
        public final int freeMemMb;
        /** 总内存（MB）。 */
        public final int totalMemMb;
        /** 温度（摄氏度）。 */
        public final float temperatureC;
        /** 电量（%）。 */
        public final int batteryPercent;
        /** 充电中吗。 */
        public final boolean charging;

        public DeviceSnapshot(@NonNull List<AppState> apps, int freeMemMb,
                              int totalMemMb, float temperatureC,
                              int batteryPercent, boolean charging) {
            this.apps = Collections.unmodifiableList(new ArrayList<>(apps));
            this.freeMemMb = Math.max(0, freeMemMb);
            this.totalMemMb = Math.max(1, totalMemMb);
            this.temperatureC = temperatureC;
            this.batteryPercent = Math.max(0, Math.min(100, batteryPercent));
            this.charging = charging;
        }

        /** 内存压力（0-1，越高越紧）。 */
        public double memoryPressure() {
            double used = (double) (totalMemMb - freeMemMb) / totalMemMb;
            return Math.max(0, Math.min(1, used));
        }

        /** 前台应用。 */
        @NonNull
        public List<AppState> foregroundApps() {
            List<AppState> out = new ArrayList<>();
            for (AppState a : apps) if (a.foreground) out.add(a);
            return out;
        }

        /** 有后台音频吗。 */
        public boolean hasBackgroundAudio() {
            for (AppState a : apps) if (a.backgroundAudio) return true;
            return false;
        }
    }

    // ---------- P7-3：分类 ----------

    /**
     * 按包名 + 系统给的类别猜通用类别。
     *
     * <p>P7-3：<b>用通用分类，不用白名单写死包名</b>。
     * 这里只看包名里的关键词和系统提供的 category，不维护任何具体 app 的名单。
     */
    @NonNull
    public static String classify(@Nullable String packageName,
                                  @Nullable String systemCategory) {
        // 优先用系统给的类别
        if (systemCategory != null) {
            String s = systemCategory.trim().toLowerCase(Locale.US);
            if (CATEGORIES.contains(s)) return s;
            // Android 的 CATEGORY_GAME / CATEGORY_AUDIO 等
            if (s.contains("game")) return CAT_GAME;
            if (s.contains("video")) return CAT_VIDEO;
            if (s.contains("audio") || s.contains("music")) return CAT_AUDIO;
            if (s.contains("navi") || s.contains("map")) return CAT_NAVIGATION;
            if (s.contains("social") || s.contains("commun")) return CAT_COMMUNICATION;
            if (s.contains("product") || s.contains("office")) return CAT_PRODUCTIVITY;
        }
        // 包名关键词（通用，不是白名单）
        if (packageName != null) {
            String p = packageName.toLowerCase(Locale.US);
            if (p.contains("game")) return CAT_GAME;
            if (p.contains("video") || p.contains("player")) return CAT_VIDEO;
            if (p.contains("music") || p.contains("audio") || p.contains("podcast")) {
                return CAT_AUDIO;
            }
            if (p.contains("map") || p.contains("navi")) return CAT_NAVIGATION;
            if (p.contains("chat") || p.contains("messag") || p.contains("mail")) {
                return CAT_COMMUNICATION;
            }
            if (p.contains("download")) return CAT_DOWNLOAD;
        }
        return CAT_OTHER;
    }

    /** 分屏识别：多个前台应用。 */
    @NonNull
    public static List<AppState> foregroundApps(@NonNull List<AppState> apps) {
        List<AppState> out = new ArrayList<>();
        for (AppState a : apps) if (a.foreground) out.add(a);
        return out;
    }

    /** 分屏吗（前台 ≥ 2 个）。 */
    public static boolean isSplitScreen(@NonNull List<AppState> apps) {
        return foregroundApps(apps).size() >= 2;
    }

    // ---------- P7-3：隐私说明 ----------

    /** 权限与用途说明（P7-3：开启前明示）。 */
    @NonNull
    public static final String PRIVACY_NOTICE =
            "应用感知默认关闭。开启后本应用会读取以下信息，用于自动调节性能档位：\n"
                    + "\n"
                    + "· 当前在前台的应用包名与系统给出的类别（游戏 / 视频 / 导航 / 音频等）\n"
                    + "· 应用的重要性等级、CPU 与内存占用\n"
                    + "· 是否有后台音频在播放\n"
                    + "· 设备可用内存、温度、电量、是否充电\n"
                    + "\n"
                    + "不会读取的：\n"
                    + "· 其他应用的内容（消息、图片、文件、输入）\n"
                    + "· 其他应用的账号、位置、通讯录\n"
                    + "· 屏幕内容\n"
                    + "\n"
                    + "所有信息只在本机内存中用于当次调度判断，不写入数据库、不上传。\n"
                    + "随时可以在设置里关闭。";

    // ---------- P7-4：降档决策 ----------

    /** 降档原因。 */
    public static final String REASON_FOREGROUND_GAME = "前台游戏";
    public static final String REASON_FOREGROUND_VIDEO = "前台视频";
    public static final String REASON_FOREGROUND_NAV = "前台导航";
    public static final String REASON_LOW_MEMORY = "内存紧张";
    public static final String REASON_HIGH_TEMP = "温度高";
    public static final String REASON_LOW_BATTERY = "电量低";
    public static final String REASON_LOCKED = "用户锁定档位";

    /** 温度阈值（摄氏度）。 */
    public static final float HIGH_TEMP_C = 42.0f;

    /** 内存压力阈值。 */
    public static final double HIGH_MEMORY_PRESSURE = 0.85;

    /** 一次降档决策。 */
    public static final class Decision {
        /** 建议档位。 */
        @NonNull public final String tier;
        /** 降档原因（多条用「；」分隔）。 */
        @NonNull public final String reason;
        /** 容器要挂起吗。 */
        public final boolean suspendContainer;
        /** 不抢音频焦点吗。 */
        public final boolean yieldAudioFocus;
        /** 重活要暂停吗。 */
        public final boolean pauseHeavyWork;
        /** 被用户锁定覆盖了吗。 */
        public final boolean locked;

        Decision(@NonNull String tier, @NonNull String reason,
                 boolean suspendContainer, boolean yieldAudioFocus,
                 boolean pauseHeavyWork, boolean locked) {
            this.tier = tier;
            this.reason = reason;
            this.suspendContainer = suspendContainer;
            this.yieldAudioFocus = yieldAudioFocus;
            this.pauseHeavyWork = pauseHeavyWork;
            this.locked = locked;
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("tier", tier);
                o.put("reason", reason);
                o.put("suspend_container", suspendContainer);
                o.put("yield_audio_focus", yieldAudioFocus);
                o.put("pause_heavy_work", pauseHeavyWork);
                o.put("locked", locked);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }

        @NonNull
        @Override
        public String toString() {
            return tier + (reason.isEmpty() ? "" : "（" + reason + "）")
                    + (suspendContainer ? " +挂起容器" : "")
                    + (yieldAudioFocus ? " +让音频" : "")
                    + (pauseHeavyWork ? " +暂停重活" : "");
        }
    }

    /**
     * 算建议档位。
     *
     * <p>P7-4 的四条规则，按优先级：
     * <ol>
     *   <li>用户锁定 → 不覆盖，返回锁定档位</li>
     *   <li>前台游戏 / 视频 / 导航 → 省电档 + 挂起容器</li>
     *   <li>内存紧张 / 温度高 / 电量 &lt; 20% → 降一档 + 暂停重活</li>
     *   <li>后台有音频 → 不抢音频焦点（档位不变）</li>
     * </ol>
     *
     * @param snapshot    设备快照
     * @param currentTier 当前档位
     * @param lockedTier  用户锁定的档位；null 表示没锁
     * @return 决策
     */
    @NonNull
    public static Decision decide(@NonNull DeviceSnapshot snapshot,
                                  @Nullable String currentTier,
                                  @Nullable String lockedTier) {
        String current = currentTier == null
                ? OxPerformanceProfile.DEFAULT_TIER : currentTier;

        // 1. 用户锁定 → 不覆盖
        if (lockedTier != null && !lockedTier.isEmpty()) {
            return new Decision(lockedTier, REASON_LOCKED, false, false, false, true);
        }

        List<String> reasons = new ArrayList<>();
        boolean suspend = false;
        boolean yieldAudio = false;
        boolean pauseHeavy = false;
        String target = current;

        // 2. 前台游戏 / 视频 / 导航 → 省电档
        for (AppState a : snapshot.foregroundApps()) {
            if (CAT_GAME.equals(a.category)) {
                reasons.add(REASON_FOREGROUND_GAME);
                target = OxPerformanceProfile.TIER_SAVER;
                suspend = true;
                break;
            }
            if (CAT_VIDEO.equals(a.category)) {
                reasons.add(REASON_FOREGROUND_VIDEO);
                target = OxPerformanceProfile.TIER_SAVER;
                suspend = true;
                break;
            }
            if (CAT_NAVIGATION.equals(a.category)) {
                reasons.add(REASON_FOREGROUND_NAV);
                target = OxPerformanceProfile.TIER_SAVER;
                suspend = true;
                break;
            }
        }

        // 3. 资源压力 → 降一档
        boolean pressure = false;
        if (snapshot.memoryPressure() >= HIGH_MEMORY_PRESSURE) {
            reasons.add(REASON_LOW_MEMORY);
            pressure = true;
        }
        if (snapshot.temperatureC >= HIGH_TEMP_C) {
            reasons.add(REASON_HIGH_TEMP);
            pressure = true;
        }
        if (snapshot.batteryPercent < LOW_BATTERY_PERCENT && !snapshot.charging) {
            reasons.add(REASON_LOW_BATTERY);
            pressure = true;
        }
        if (pressure) {
            target = downOne(target);
            pauseHeavy = true;
        }

        // 4. 后台有音频 → 不抢音频焦点
        if (snapshot.hasBackgroundAudio()) {
            yieldAudio = true;
        }

        String reason = reasons.isEmpty() ? "" : String.join("；", reasons);
        return new Decision(target, reason, suspend, yieldAudio, pauseHeavy, false);
    }

    /** 降一档。 */
    @NonNull
    public static String downOne(@Nullable String tier) {
        int idx = OxPerformanceProfile.TIERS.indexOf(
                tier == null ? OxPerformanceProfile.DEFAULT_TIER : tier);
        if (idx <= 0) return OxPerformanceProfile.TIER_SAVER;
        return OxPerformanceProfile.TIERS.get(idx - 1);
    }

    /** 升一档。 */
    @NonNull
    public static String upOne(@Nullable String tier) {
        int idx = OxPerformanceProfile.TIERS.indexOf(
                tier == null ? OxPerformanceProfile.DEFAULT_TIER : tier);
        if (idx < 0) return OxPerformanceProfile.DEFAULT_TIER;
        if (idx >= OxPerformanceProfile.TIERS.size() - 1) {
            return OxPerformanceProfile.TIER_EXTREME;
        }
        return OxPerformanceProfile.TIERS.get(idx + 1);
    }

    // ---------- P7-4：30 秒防抖 ----------

    /**
     * 防抖器。
     *
     * <p>P7-4：30 秒防抖——档位变化后 30 秒内不再变，
     * 避免来回抖。
     */
    public static final class Debouncer {
        private final long windowMs;
        private long lastChangeAt;
        @NonNull private String lastTier = "";
        /** 被防抖挡掉了几次。 */
        private int suppressed;

        public Debouncer() {
            this(DEBOUNCE_MS);
        }

        public Debouncer(long windowMs) {
            this.windowMs = Math.max(0, windowMs);
        }

        /**
         * 能接受新的档位吗。
         *
         * @param tier  新档位
         * @param nowMs 当前时间
         * @return 接受吗
         */
        public boolean accept(@NonNull String tier, long nowMs) {
            if (tier.equals(lastTier)) return false;  // 没变
            if (lastChangeAt > 0 && nowMs - lastChangeAt < windowMs) {
                suppressed++;
                return false;  // 防抖窗口内
            }
            lastTier = tier;
            lastChangeAt = nowMs;
            return true;
        }

        /** 强制接受（用户手动改档时用）。 */
        public void forceAccept(@NonNull String tier, long nowMs) {
            lastTier = tier;
            lastChangeAt = nowMs;
        }

        /** 当前档位。 */
        @NonNull
        public String currentTier() {
            return lastTier;
        }

        /** 被挡掉几次。 */
        public int suppressedCount() {
            return suppressed;
        }

        /** 重置。 */
        public void reset() {
            lastChangeAt = 0;
            lastTier = "";
            suppressed = 0;
        }
    }

    /** 新建防抖器。 */
    @NonNull
    public static Debouncer newDebouncer() {
        return new Debouncer();
    }

    /** 说明文案。 */
    @NonNull
    public static String noticeText() {
        return "自动降档会在以下情况调整性能档位：\n"
                + "· 前台是游戏 / 视频 / 导航 → 降到省电档，终端容器挂起\n"
                + "· 内存紧张 / 温度高 / 电量低于 " + LOW_BATTERY_PERCENT + "% → 降一档，重活暂停\n"
                + "· 后台有音频在播 → 不抢音频焦点\n"
                + "\n"
                + "档位变化有 " + (DEBOUNCE_MS / 1000) + " 秒防抖，原因会显示在性能面板。\n"
                + "锁定档位后自动调度不再覆盖你的选择。";
    }
}
