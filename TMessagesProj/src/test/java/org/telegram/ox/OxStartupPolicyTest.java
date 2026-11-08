package org.telegram.ox;

import org.junit.Test;
import java.util.Calendar;
import java.util.GregorianCalendar;
import java.util.Locale;
import java.util.TimeZone;
import static org.junit.Assert.*;

public class OxStartupPolicyTest {
    private static long utc(int year, int month, int day, int hour, int minute) {
        Calendar calendar = new GregorianCalendar(TimeZone.getTimeZone("UTC"), Locale.US);
        calendar.clear();
        calendar.set(year, month - 1, day, hour, minute);
        return calendar.getTimeInMillis();
    }

    @Test public void choiceExpiresAtLocalMidnightAcrossProcessRestarts() {
        TimeZone zone = TimeZone.getTimeZone("Asia/Shanghai");
        String saved = OxStartupPolicy.localDate(utc(2026, 11, 6, 1, 0), zone);
        assertTrue(OxStartupPolicy.suppressedToday(saved, utc(2026, 11, 6, 15, 59), zone));
        assertFalse(OxStartupPolicy.suppressedToday(new String(saved), utc(2026, 11, 6, 16, 0), zone));
    }

    @Test public void springDstDayIsTwentyThreeHours() {
        TimeZone zone = TimeZone.getTimeZone("America/New_York");
        String saved = OxStartupPolicy.localDate(utc(2026, 3, 8, 5, 0), zone);
        assertTrue(OxStartupPolicy.suppressedToday(saved, utc(2026, 3, 9, 3, 59), zone));
        assertFalse(OxStartupPolicy.suppressedToday(saved, utc(2026, 3, 9, 4, 0), zone));
    }

    @Test public void autumnDstDayIsTwentyFiveHours() {
        TimeZone zone = TimeZone.getTimeZone("America/New_York");
        String saved = OxStartupPolicy.localDate(utc(2026, 11, 1, 4, 0), zone);
        assertTrue(OxStartupPolicy.suppressedToday(saved, utc(2026, 11, 2, 4, 59), zone));
        assertFalse(OxStartupPolicy.suppressedToday(saved, utc(2026, 11, 2, 5, 0), zone));
    }

    @Test public void leapDayExpiresAtFollowingMonth() {
        TimeZone zone = TimeZone.getTimeZone("UTC");
        assertTrue(OxStartupPolicy.suppressedToday("2028-02-29", utc(2028, 2, 29, 23, 59), zone));
        assertFalse(OxStartupPolicy.suppressedToday("2028-02-29", utc(2028, 3, 1, 0, 0), zone));
    }

    @Test public void followsDeviceTimeZoneInsteadOfUtcOrElapsedHours() {
        long now = utc(2026, 11, 6, 11, 0);
        assertEquals("2026-11-07", OxStartupPolicy.localDate(now, TimeZone.getTimeZone("Pacific/Kiritimati")));
        assertEquals("2026-11-06", OxStartupPolicy.localDate(now, TimeZone.getTimeZone("Pacific/Honolulu")));
        assertFalse(OxStartupPolicy.suppressedToday("2026-11-06", now, TimeZone.getTimeZone("Pacific/Kiritimati")));
    }

    @Test public void rejectsInvalidPersistedDatesAndAcceptsExplicitReset() {
        assertTrue(OxStartupPolicy.validDateOrEmpty(""));
        assertTrue(OxStartupPolicy.validDateOrEmpty(null));
        assertTrue(OxStartupPolicy.validDateOrEmpty("2028-02-29"));
        for (String invalid : new String[]{"2026-02-29", "2026-04-31", "2026-13-01", "2026-00-01",
                "2026/11/06", "26-11-06", "2026-11-6", "2026-11-06extra", "0000-01-01"}) {
            assertFalse(invalid, OxStartupPolicy.validDateOrEmpty(invalid));
        }
    }

    @Test public void staleFutureAndAbsentChoicesNeverSuppressToday() {
        TimeZone zone = TimeZone.getTimeZone("UTC");
        long now = utc(2026, 11, 6, 12, 0);
        for (String saved : new String[]{null, "", "2026-11-05", "2026-11-07", "2026-11-06extra"}) {
            assertFalse(OxStartupPolicy.suppressedToday(saved, now, zone));
        }
    }
}
