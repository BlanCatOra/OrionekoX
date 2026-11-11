package org.telegram.ox;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.util.ArrayList;
import java.util.List;

/**
 * M-05：节奏层执行器。
 *
 * <p>负责判断「现在能不能发主动消息」，并记录已发条数。
 *
 * <p><b>关键</b>：所有限制都从 {@link OxPersonaDefaults.Rhythm} 读，
 * <b>不硬编码</b>。竞品 grok-bot 的 {@code ref/rhythm.py} 把 cap 写死成 2，
 * 用户设 5 只发 2——那是 bug，这里用注入的 Rhythm，改了就生效。
 *
 * <p>三条限制：
 * <ol>
 *   <li>每日上限（{@code dailyCap}）</li>
 *   <li>最小间隔（{@code minIntervalHours}）</li>
 *   <li>连续没回就停（{@code unansweredLimit}）</li>
 * </ol>
 * 外加免打扰时段（{@code quietStart}–{@code quietEnd}）。
 */
public final class OxRhythm {

    /** 一次判断的结果。 */
    public static final class Decision {
        public final boolean allowed;
        @NonNull public final String reason;

        Decision(boolean allowed, @NonNull String reason) {
            this.allowed = allowed;
            this.reason = reason;
        }

        @NonNull
        public static Decision allow() {
            return new Decision(true, "可以发");
        }

        @NonNull
        public static Decision deny(@NonNull String why) {
            return new Decision(false, why);
        }
    }

    /** 已发记录：时间戳（毫秒）。 */
    @NonNull
    private final List<Long> sentAt = new ArrayList<>();

    /** 连续没回的条数。 */
    private int unanswered = 0;

    /** 节奏设置（外部注入，改了就生效）。 */
    @NonNull
    private OxPersonaDefaults.Rhythm rhythm;

    public OxRhythm(@NonNull OxPersonaDefaults.Rhythm rhythm) {
        this.rhythm = rhythm;
    }

    /** 换一套设置——改了就生效，不用重建对象。 */
    public void setRhythm(@NonNull OxPersonaDefaults.Rhythm r) {
        this.rhythm = r;
    }

    @NonNull
    public OxPersonaDefaults.Rhythm rhythm() {
        return rhythm;
    }

    /**
     * 判断现在（给定时间）能不能发。
     *
     * @param nowMillis 当前时间戳
     * @param hour      当前小时（0-23），由调用方从 Calendar 取
     */
    @NonNull
    public Decision canSend(long nowMillis, int hour) {
        // 1. 免打扰
        if (rhythm.isQuiet(hour)) {
            return Decision.deny("免打扰时段（" + rhythm.quietStartHour
                    + ":00–" + rhythm.quietEndHour + ":00）");
        }
        // 2. 连续没回
        if (unanswered >= rhythm.unansweredLimit) {
            return Decision.deny("连续 " + unanswered + " 条没回，先停");
        }
        // 3. 今日上限
        int today = countToday(nowMillis);
        if (today >= rhythm.dailyCap) {
            return Decision.deny("今天已发 " + today + " 条，到上限 " + rhythm.dailyCap);
        }
        // 4. 最小间隔
        if (!sentAt.isEmpty()) {
            long last = sentAt.get(sentAt.size() - 1);
            long gapMs = nowMillis - last;
            long needMs = rhythm.minIntervalHours * 3600_000L;
            if (gapMs < needMs) {
                long leftMin = (needMs - gapMs) / 60_000L;
                return Decision.deny("距上次不到 " + rhythm.minIntervalHours
                        + " 小时，还差 " + leftMin + " 分钟");
            }
        }
        return Decision.allow();
    }

    /** 记一条已发。 */
    public void recordSent(long nowMillis) {
        sentAt.add(nowMillis);
        unanswered++;
    }

    /** 用户回了一条——连续计数清零。 */
    public void recordReply() {
        unanswered = 0;
    }

    /** 今天已发几条。 */
    public int countToday(long nowMillis) {
        long dayStart = startOfDay(nowMillis);
        int n = 0;
        for (long t : sentAt) {
            if (t >= dayStart && t <= nowMillis) n++;
        }
        return n;
    }

    /** 连续没回几条。 */
    public int unanswered() {
        return unanswered;
    }

    /** 清空记录（测试用）。 */
    public void reset() {
        sentAt.clear();
        unanswered = 0;
    }

    /** 某时间戳当天的 0 点。 */
    private static long startOfDay(long millis) {
        java.util.Calendar c = java.util.Calendar.getInstance();
        c.setTimeInMillis(millis);
        c.set(java.util.Calendar.HOUR_OF_DAY, 0);
        c.set(java.util.Calendar.MINUTE, 0);
        c.set(java.util.Calendar.SECOND, 0);
        c.set(java.util.Calendar.MILLISECOND, 0);
        return c.getTimeInMillis();
    }
}
