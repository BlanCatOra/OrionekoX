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

    // ---------- M2.9：显示政策（每次 / 仅今日 / 7 天 / 30 天 / 永久） ----------

    @Test public void policyOnNeverSuppresses() {
        TimeZone zone = TimeZone.getTimeZone("UTC");
        long now = utc(2026, 11, 6, 12, 0);
        assertFalse(OxStartupPolicy.suppressed(
                OxStartupPolicy.POLICY_ON, "2026-11-06", "2026-11-30", now, zone));
        assertFalse(OxStartupPolicy.suppressed(null, "2026-11-06", "2026-11-30", now, zone));
    }

    @Test public void policyTodayUsesLocalCalendarDay() {
        TimeZone zone = TimeZone.getTimeZone("Asia/Shanghai");
        long now = utc(2026, 11, 6, 12, 0);
        assertTrue(OxStartupPolicy.suppressed(
                OxStartupPolicy.POLICY_TODAY, "2026-11-06", "", now, zone));
        assertFalse(OxStartupPolicy.suppressed(
                OxStartupPolicy.POLICY_TODAY, "2026-11-05", "", now, zone));
    }

    @Test public void policyDaysIsInclusiveUntilDate() {
        TimeZone zone = TimeZone.getTimeZone("UTC");
        long start = utc(2026, 11, 6, 9, 0);
        String until = OxStartupPolicy.untilDate(7, start, zone);
        assertEquals("2026-11-13", until);
        assertTrue(OxStartupPolicy.suppressed(
                OxStartupPolicy.POLICY_7D, "", until, utc(2026, 11, 13, 23, 0), zone));
        assertFalse(OxStartupPolicy.suppressed(
                OxStartupPolicy.POLICY_7D, "", until, utc(2026, 11, 14, 0, 1), zone));
        assertEquals("2026-12-06",
                OxStartupPolicy.untilDate(30, start, zone));
    }

    @Test public void policyForeverAlwaysSuppresses() {
        TimeZone zone = TimeZone.getTimeZone("UTC");
        assertTrue(OxStartupPolicy.suppressed(
                OxStartupPolicy.POLICY_FOREVER, "", "", utc(2036, 1, 1, 0, 0), zone));
    }

    @Test public void invalidUntilNeverSuppresses() {
        TimeZone zone = TimeZone.getTimeZone("UTC");
        long now = utc(2026, 11, 6, 12, 0);
        assertFalse(OxStartupPolicy.suppressed(
                OxStartupPolicy.POLICY_7D, "", "2026-02-31", now, zone));
        assertFalse(OxStartupPolicy.suppressed(
                OxStartupPolicy.POLICY_30D, "", "", now, zone));
    }

    @Test public void policyLabelsAndValidity() {
        assertEquals("每次都显示", OxStartupPolicy.policyLabel(OxStartupPolicy.POLICY_ON));
        assertEquals("仅今日", OxStartupPolicy.policyLabel(OxStartupPolicy.POLICY_TODAY));
        assertEquals("7 天", OxStartupPolicy.policyLabel(OxStartupPolicy.POLICY_7D));
        assertEquals("30 天", OxStartupPolicy.policyLabel(OxStartupPolicy.POLICY_30D));
        assertEquals("永久", OxStartupPolicy.policyLabel(OxStartupPolicy.POLICY_FOREVER));
        assertEquals(5, OxStartupPolicy.POLICIES.size());
        assertFalse(OxStartupPolicy.isValidPolicy("bogus"));
        assertFalse(OxStartupPolicy.isValidPolicy(null));
        assertTrue(OxStartupPolicy.isValidPolicy(OxStartupPolicy.POLICY_30D));
    }

    @Test public void legacySkipDateMigratesWithoutRecursion() {
        // 回归：没有 splash_policy 时，getSplashPolicy() 曾与 isSplashSuppressedToday()
        // 互相调用导致 StackOverflowError。
        OxMode.clearSplashPolicyForTest();
        OxMode.saveSplashSkipDate(OxMode.todayYmd());
        assertEquals(OxStartupPolicy.POLICY_TODAY, OxMode.getSplashPolicy());
        assertTrue(OxMode.shouldSkipSplash());

        OxMode.saveSplashSkipDate("");
        assertEquals(OxStartupPolicy.POLICY_ON, OxMode.getSplashPolicy());
        assertFalse(OxMode.shouldSkipSplash());
    }

    @Test public void savedPolicyDrivesSkipFlag() {
        // JVM 下 OxMode 用内存 prefs：保存后应能立刻读到并改变跳过判定。
        OxMode.saveSplashEnabled(true);
        assertTrue(OxMode.saveSplashPolicy(OxStartupPolicy.POLICY_FOREVER));
        assertEquals(OxStartupPolicy.POLICY_FOREVER, OxMode.getSplashPolicy());
        assertTrue(OxMode.shouldSkipSplash());

        assertTrue(OxMode.saveSplashPolicy(OxStartupPolicy.POLICY_ON));
        assertEquals(OxStartupPolicy.POLICY_ON, OxMode.getSplashPolicy());
        assertFalse(OxMode.shouldSkipSplash());

        assertTrue(OxMode.saveSplashPolicy(OxStartupPolicy.POLICY_7D));
        assertEquals(OxStartupPolicy.POLICY_7D, OxMode.getSplashPolicy());
        assertFalse("7 天的截止日期不能为空",
                OxMode.getSplashSkipUntil().isEmpty());
        assertTrue(OxMode.shouldSkipSplash());

        assertTrue(OxMode.saveSplashPolicy(OxStartupPolicy.POLICY_TODAY));
        assertEquals(OxMode.todayYmd(), OxMode.getSplashSkipDate());
        assertTrue(OxMode.shouldSkipSplash());

        // 关闭欢迎页与政策相互独立：关闭时一律跳过。
        OxMode.saveSplashEnabled(false);
        assertTrue(OxMode.shouldSkipSplash());
        OxMode.saveSplashEnabled(true);
        assertFalse(OxMode.saveSplashPolicy("bogus"));
    }

    @Test public void staleFutureAndAbsentChoicesNeverSuppressToday() {
        TimeZone zone = TimeZone.getTimeZone("UTC");
        long now = utc(2026, 11, 6, 12, 0);
        for (String saved : new String[]{null, "", "2026-11-05", "2026-11-07", "2026-11-06extra"}) {
            assertFalse(OxStartupPolicy.suppressedToday(saved, now, zone));
        }
    }
}
