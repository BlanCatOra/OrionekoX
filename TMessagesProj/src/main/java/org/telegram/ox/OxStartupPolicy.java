package org.telegram.ox;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.util.Calendar;
import java.util.GregorianCalendar;
import java.util.Locale;
import java.util.TimeZone;

/** Welcome-page suppression follows the device's local calendar day, not a 24-hour timer. */
public final class OxStartupPolicy {
    private OxStartupPolicy() { }

    public static String localDate(long nowMillis, TimeZone timeZone) {
        Calendar day = new GregorianCalendar(timeZone, Locale.US);
        day.setTimeInMillis(nowMillis);
        return String.format(Locale.US, "%04d-%02d-%02d", day.get(Calendar.YEAR),
                day.get(Calendar.MONTH) + 1, day.get(Calendar.DAY_OF_MONTH));
    }

    public static boolean suppressedToday(String savedDate, long nowMillis, TimeZone timeZone) {
        return savedDate != null && !savedDate.isEmpty()
                && savedDate.equals(localDate(nowMillis, timeZone));
    }

    /** 显示政策：每次都显示。 */
    public static final String POLICY_ON = "on";
    /** 显示政策：仅今天不再展示。 */
    public static final String POLICY_TODAY = "today";
    /** 显示政策：7 天内不再展示。 */
    public static final String POLICY_7D = "7d";
    /** 显示政策：30 天内不再展示。 */
    public static final String POLICY_30D = "30d";
    /** 显示政策：永久不再展示。 */
    public static final String POLICY_FOREVER = "forever";

    /** 全部政策，顺序即设置页展示顺序。 */
    @NonNull
    public static final java.util.List<String> POLICIES = java.util.Collections.unmodifiableList(
            java.util.Arrays.asList(POLICY_ON, POLICY_TODAY, POLICY_7D,
                    POLICY_30D, POLICY_FOREVER));

    /** 政策的中文名。 */
    @NonNull
    public static String policyLabel(@Nullable String policy) {
        if (POLICY_TODAY.equals(policy)) return "仅今日";
        if (POLICY_7D.equals(policy)) return "7 天";
        if (POLICY_30D.equals(policy)) return "30 天";
        if (POLICY_FOREVER.equals(policy)) return "永久";
        return "每次都显示";
    }

    public static boolean isValidPolicy(@Nullable String policy) {
        return policy != null && POLICIES.contains(policy);
    }

    /**
     * 按政策判断现在是否该跳过欢迎页。
     *
     * <p>日期一律按设备本地日历日比较：跨日、重启、时区变化后重新判定，
     * 不是一个「24 小时计时器」。
     *
     * @param policy    显示政策；null/未知按「每次都显示」
     * @param skipDate  仅今日模式下记录的日期（yyyy-MM-dd）
     * @param untilDate 7/30 天模式下的截止日期（含当天）
     */
    public static boolean suppressed(@Nullable String policy,
                                     @Nullable String skipDate,
                                     @Nullable String untilDate,
                                     long nowMillis, @NonNull TimeZone timeZone) {
        String p = policy == null ? POLICY_ON : policy;
        String today = localDate(nowMillis, timeZone);
        switch (p) {
            case POLICY_TODAY:
                return skipDate != null && !skipDate.isEmpty() && skipDate.equals(today);
            case POLICY_7D:
            case POLICY_30D:
                return untilDate != null && !untilDate.isEmpty()
                        && validDateOrEmpty(untilDate) && today.compareTo(untilDate) <= 0;
            case POLICY_FOREVER:
                return true;
            case POLICY_ON:
            default:
                return false;
        }
    }

    /** 从今天起 N 天后的本地日期（含当天为第 N 天）。 */
    @NonNull
    public static String untilDate(int days, long nowMillis, @NonNull TimeZone timeZone) {
        Calendar day = new GregorianCalendar(timeZone, Locale.US);
        day.setTimeInMillis(nowMillis);
        day.add(Calendar.DAY_OF_MONTH, Math.max(0, days));
        return String.format(Locale.US, "%04d-%02d-%02d", day.get(Calendar.YEAR),
                day.get(Calendar.MONTH) + 1, day.get(Calendar.DAY_OF_MONTH));
    }

    public static boolean validDateOrEmpty(String date) {
        if (date == null || date.isEmpty()) return true;
        if (!date.matches("[0-9]{4}-[0-9]{2}-[0-9]{2}")) return false;
        Calendar day = new GregorianCalendar(TimeZone.getTimeZone("UTC"), Locale.US);
        day.clear();
        day.setLenient(false);
        day.set(Integer.parseInt(date.substring(0, 4)), Integer.parseInt(date.substring(5, 7)) - 1,
                Integer.parseInt(date.substring(8, 10)));
        try { day.getTimeInMillis(); return true; }
        catch (IllegalArgumentException ignored) { return false; }
    }
}
