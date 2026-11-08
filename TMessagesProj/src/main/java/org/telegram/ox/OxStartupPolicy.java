package org.telegram.ox;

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
