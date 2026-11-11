package org.telegram.ox;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.util.Calendar;
import java.util.Locale;

/**
 * M-05：节奏层默认值。
 *
 * <p>所有默认值集中在这里，不散落各处。
 *
 * <p><b>用户已定</b>：三项都由用户自己调，<b>不暗中压低</b>。
 * 竞品 grok-bot 的 {@code ref/rhythm.py} 把 daily cap 硬编码成 2
 * （用户设 5 只发 2）——那是 bug，这里不能重复。
 */
public final class OxPersonaDefaults {

    private OxPersonaDefaults() {}

    /** 每日主动消息上限。默认 5，范围 1-20。 */
    public static final int DAILY_CAP = 5;
    public static final int DAILY_CAP_MIN = 1;
    public static final int DAILY_CAP_MAX = 20;

    /** 最小间隔（小时）。默认 2，范围 0-24。 */
    public static final int MIN_INTERVAL_HOURS = 2;
    public static final int MIN_INTERVAL_MIN = 0;
    public static final int MIN_INTERVAL_MAX = 24;

    /** 免打扰开始小时。默认 23（23:00）。 */
    public static final int QUIET_START_HOUR = 23;
    /** 免打扰结束小时。默认 8（08:00）。 */
    public static final int QUIET_END_HOUR = 8;

    /** 连续多少条没回就停。默认 3。 */
    public static final int UNANSWERED_LIMIT = 3;

    /** 把一个值夹到合法范围。 */
    public static int clampDailyCap(int v) {
        return Math.max(DAILY_CAP_MIN, Math.min(DAILY_CAP_MAX, v));
    }

    public static int clampMinInterval(int v) {
        return Math.max(MIN_INTERVAL_MIN, Math.min(MIN_INTERVAL_MAX, v));
    }

    public static int clampHour(int v) {
        if (v < 0) return 0;
        if (v > 23) return 23;
        return v;
    }

    /**
     * 从 persona JSON 读节奏设置，缺省用默认值。
     *
     * <p>结构：{@code persona.rhythm.{dailyCap,minInterval,quietStart,quietEnd,unansweredLimit}}
     */
    @NonNull
    public static Rhythm read(@Nullable JSONObject persona) {
        Rhythm r = new Rhythm();
        if (persona == null) return r;
        JSONObject o = persona.optJSONObject("rhythm");
        if (o == null) return r;
        r.dailyCap = clampDailyCap(o.optInt("dailyCap", DAILY_CAP));
        r.minIntervalHours = clampMinInterval(o.optInt("minInterval", MIN_INTERVAL_HOURS));
        r.quietStartHour = clampHour(o.optInt("quietStart", QUIET_START_HOUR));
        r.quietEndHour = clampHour(o.optInt("quietEnd", QUIET_END_HOUR));
        r.unansweredLimit = Math.max(1, o.optInt("unansweredLimit", UNANSWERED_LIMIT));
        return r;
    }

    /** 把节奏设置写回 persona JSON（返回新的 persona，不改入参）。 */
    @NonNull
    public static JSONObject write(@Nullable JSONObject persona, @NonNull Rhythm r) {
        JSONObject p;
        try {
            p = persona == null ? new JSONObject() : new JSONObject(persona.toString());
            JSONObject o = new JSONObject();
            o.put("dailyCap", clampDailyCap(r.dailyCap));
            o.put("minInterval", clampMinInterval(r.minIntervalHours));
            o.put("quietStart", clampHour(r.quietStartHour));
            o.put("quietEnd", clampHour(r.quietEndHour));
            o.put("unansweredLimit", Math.max(1, r.unansweredLimit));
            p.put("rhythm", o);
        } catch (Exception e) {
            p = new JSONObject();
        }
        return p;
    }

    /** 一份节奏设置。 */
    public static final class Rhythm {
        public int dailyCap = DAILY_CAP;
        public int minIntervalHours = MIN_INTERVAL_HOURS;
        public int quietStartHour = QUIET_START_HOUR;
        public int quietEndHour = QUIET_END_HOUR;
        public int unansweredLimit = UNANSWERED_LIMIT;

        /** 人类可读描述。 */
        @NonNull
        public String describe() {
            return String.format(Locale.US,
                    "每天最多 %d 条 · 间隔 ≥ %d 小时 · 免打扰 %02d:00–%02d:00 · 连续 %d 条没回就停",
                    dailyCap, minIntervalHours, quietStartHour, quietEndHour, unansweredLimit);
        }

        /** 某一小时是否在免打扰时段（支持跨午夜）。 */
        public boolean isQuiet(int hour) {
            if (quietStartHour == quietEndHour) return false;
            if (quietStartHour < quietEndHour) {
                return hour >= quietStartHour && hour < quietEndHour;
            }
            // 跨午夜，比如 23 → 8
            return hour >= quietStartHour || hour < quietEndHour;
        }
    }
}
