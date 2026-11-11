package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.json.JSONObject;
import org.junit.Test;

/**
 * M-05：节奏层默认值。
 *
 * <p>验收：设置里三项都可改；改成 5 就真发 5 条
 * （修掉 grok-bot {@code ref/rhythm.py} 写死 2 条的 bug）。
 */
public class OxRhythmTest {

    /** 一个固定的「今天 12:00」时间戳，避开免打扰。 */
    private long noon() {
        java.util.Calendar c = java.util.Calendar.getInstance();
        c.set(java.util.Calendar.HOUR_OF_DAY, 12);
        c.set(java.util.Calendar.MINUTE, 0);
        c.set(java.util.Calendar.SECOND, 0);
        c.set(java.util.Calendar.MILLISECOND, 0);
        return c.getTimeInMillis();
    }

    private OxPersonaDefaults.Rhythm defaults() {
        return new OxPersonaDefaults.Rhythm();
    }

    // ── 默认值 ──

    @Test
    public void defaultsMatchSpec() {
        // M-05 默认值。
        assertEquals("dailyCap 默认 5", 5, OxPersonaDefaults.DAILY_CAP);
        assertEquals("minInterval 默认 2 小时", 2, OxPersonaDefaults.MIN_INTERVAL_HOURS);
        assertEquals("免打扰默认 23:00", 23, OxPersonaDefaults.QUIET_START_HOUR);
        assertEquals("免打扰默认 08:00", 8, OxPersonaDefaults.QUIET_END_HOUR);
        assertEquals("连续没回默认 3", 3, OxPersonaDefaults.UNANSWERED_LIMIT);
    }

    @Test
    public void rangesAreCorrect() {
        assertEquals("dailyCap 下限 1", 1, OxPersonaDefaults.DAILY_CAP_MIN);
        assertEquals("dailyCap 上限 20", 20, OxPersonaDefaults.DAILY_CAP_MAX);
        assertEquals("minInterval 下限 0", 0, OxPersonaDefaults.MIN_INTERVAL_MIN);
        assertEquals("minInterval 上限 24", 24, OxPersonaDefaults.MIN_INTERVAL_MAX);
    }

    @Test
    public void clampWorks() {
        assertEquals("低于下限夹到 1", 1, OxPersonaDefaults.clampDailyCap(0));
        assertEquals("高于上限夹到 20", 20, OxPersonaDefaults.clampDailyCap(99));
        assertEquals("范围内不变", 7, OxPersonaDefaults.clampDailyCap(7));
        assertEquals("间隔夹到 0", 0, OxPersonaDefaults.clampMinInterval(-5));
        assertEquals("间隔夹到 24", 24, OxPersonaDefaults.clampMinInterval(99));
    }

    // ── 核心验收：dailyCap=5 跑 10 次只发 5 次 ──

    @Test
    public void dailyCapFiveSendsExactlyFive() {
        // M-05 验收：设置 dailyCap=5，跑 10 次，应该只发 5 次。
        OxPersonaDefaults.Rhythm r = defaults();
        r.dailyCap = 5;
        r.minIntervalHours = 0;  // 关掉间隔限制，单测上限
        r.unansweredLimit = 99;  // 关掉「连续没回」，单测上限
        OxRhythm rhythm = new OxRhythm(r);

        long t = noon();
        int sent = 0;
        for (int i = 0; i < 10; i++) {
            // 每次往前推 1 分钟，避开间隔
            long now = t + i * 60_000L;
            if (rhythm.canSend(now, 12).allowed) {
                rhythm.recordSent(now);
                sent++;
            }
        }
        assertEquals("dailyCap=5 时应只发 5 条", 5, sent);
        // countToday 要传「当天最后一刻」，不是起点
        assertEquals("记录也应是 5 条", 5, rhythm.countToday(t + 9 * 60_000L));
    }

    @Test
    public void dailyCapIsNotHardcodedToTwo() {
        // 修 grok-bot 的 bug：用户设 5 就该发 5，不是 2。
        OxPersonaDefaults.Rhythm r = defaults();
        r.dailyCap = 5;
        r.minIntervalHours = 0;
        r.unansweredLimit = 99;
        OxRhythm rhythm = new OxRhythm(r);

        long t = noon();
        int sent = 0;
        for (int i = 0; i < 10; i++) {
            long now = t + i * 60_000L;
            if (rhythm.canSend(now, 12).allowed) {
                rhythm.recordSent(now);
                sent++;
            }
        }
        assertFalse("不该被硬编码成 2", sent == 2);
        assertEquals("应真的是 5", 5, sent);
    }

    @Test
    public void changingCapTakesEffect() {
        // M-05：用户改了之后要真的生效。
        OxPersonaDefaults.Rhythm r = defaults();
        r.dailyCap = 5;
        r.minIntervalHours = 0;
        r.unansweredLimit = 99;
        OxRhythm rhythm = new OxRhythm(r);

        long t = noon();
        // 先发 3 条
        for (int i = 0; i < 3; i++) {
            long now = t + i * 60_000L;
            assertTrue("前 3 条应允许", rhythm.canSend(now, 12).allowed);
            rhythm.recordSent(now);
        }
        // 改成 3
        r.dailyCap = 3;
        rhythm.setRhythm(r);
        // 第 4 条应被拒
        assertFalse("改成 3 后第 4 条应被拒",
                rhythm.canSend(t + 4 * 60_000L, 12).allowed);

        // 改成 10
        r.dailyCap = 10;
        rhythm.setRhythm(r);
        assertTrue("改成 10 后应允许",
                rhythm.canSend(t + 5 * 60_000L, 12).allowed);
    }

    // ── 间隔 ──

    @Test
    public void minIntervalEnforced() {
        OxPersonaDefaults.Rhythm r = defaults();
        r.minIntervalHours = 2;
        OxRhythm rhythm = new OxRhythm(r);

        long t = noon();
        assertTrue("第一条应允许", rhythm.canSend(t, 12).allowed);
        rhythm.recordSent(t);

        // 1 小时后应被拒
        assertFalse("1 小时后应被拒",
                rhythm.canSend(t + 3600_000L, 13).allowed);
        // 2 小时后应允许
        assertTrue("2 小时后应允许",
                rhythm.canSend(t + 2 * 3600_000L, 14).allowed);
    }

    @Test
    public void minIntervalZeroAllowsBackToBack() {
        OxPersonaDefaults.Rhythm r = defaults();
        r.minIntervalHours = 0;
        r.dailyCap = 20;
        OxRhythm rhythm = new OxRhythm(r);

        long t = noon();
        rhythm.recordSent(t);
        assertTrue("间隔 0 时应允许连发",
                rhythm.canSend(t + 1000L, 12).allowed);
    }

    // ── 免打扰 ──

    @Test
    public void quietHoursBlocked() {
        OxPersonaDefaults.Rhythm r = defaults();
        r.quietStartHour = 23;
        r.quietEndHour = 8;
        OxRhythm rhythm = new OxRhythm(r);

        long t = noon();
        assertFalse("23 点应被拒", rhythm.canSend(t, 23).allowed);
        assertFalse("2 点应被拒", rhythm.canSend(t, 2).allowed);
        assertFalse("7 点应被拒", rhythm.canSend(t, 7).allowed);
        assertTrue("8 点应允许", rhythm.canSend(t, 8).allowed);
        assertTrue("12 点应允许", rhythm.canSend(t, 12).allowed);
        assertTrue("22 点应允许", rhythm.canSend(t, 22).allowed);
    }

    @Test
    public void quietHoursCrossMidnight() {
        // 23 → 8 跨午夜。
        OxPersonaDefaults.Rhythm r = defaults();
        assertTrue("23 在免打扰内", r.isQuiet(23));
        assertTrue("0 在免打扰内", r.isQuiet(0));
        assertTrue("7 在免打扰内", r.isQuiet(7));
        assertFalse("8 不在", r.isQuiet(8));
        assertFalse("12 不在", r.isQuiet(12));
        assertFalse("22 不在", r.isQuiet(22));
    }

    @Test
    public void quietHoursSameStartEndMeansOff() {
        OxPersonaDefaults.Rhythm r = defaults();
        r.quietStartHour = 12;
        r.quietEndHour = 12;
        assertFalse("起止相同 = 关闭", r.isQuiet(12));
        assertFalse("任何时刻都不静音", r.isQuiet(3));
    }

    // ── 连续没回 ──

    @Test
    public void unansweredLimitStops() {
        OxPersonaDefaults.Rhythm r = defaults();
        r.unansweredLimit = 3;
        r.minIntervalHours = 0;
        r.dailyCap = 20;
        OxRhythm rhythm = new OxRhythm(r);

        long t = noon();
        for (int i = 0; i < 3; i++) {
            assertTrue("第 " + (i + 1) + " 条应允许",
                    rhythm.canSend(t + i * 60_000L, 12).allowed);
            rhythm.recordSent(t + i * 60_000L);
        }
        assertEquals("连续 3 条没回", 3, rhythm.unanswered());
        assertFalse("第 4 条应被拒",
                rhythm.canSend(t + 5 * 60_000L, 12).allowed);
    }

    @Test
    public void replyResetsUnanswered() {
        OxPersonaDefaults.Rhythm r = defaults();
        r.unansweredLimit = 3;
        r.minIntervalHours = 0;
        r.dailyCap = 20;
        OxRhythm rhythm = new OxRhythm(r);

        long t = noon();
        for (int i = 0; i < 3; i++) {
            rhythm.recordSent(t + i * 60_000L);
        }
        assertFalse("应被拒", rhythm.canSend(t + 5 * 60_000L, 12).allowed);

        rhythm.recordReply();
        assertEquals("回复后清零", 0, rhythm.unanswered());
        assertTrue("回复后应允许", rhythm.canSend(t + 6 * 60_000L, 12).allowed);
    }

    // ── 持久化 ──

    @Test
    public void rhythmRoundTripsThroughJson() throws Exception {
        OxPersonaDefaults.Rhythm r = defaults();
        r.dailyCap = 8;
        r.minIntervalHours = 3;
        r.quietStartHour = 22;
        r.quietEndHour = 7;
        r.unansweredLimit = 5;

        JSONObject p = OxPersonaDefaults.write(null, r);
        OxPersonaDefaults.Rhythm back = OxPersonaDefaults.read(p);

        assertEquals("dailyCap 应往返", 8, back.dailyCap);
        assertEquals("minInterval 应往返", 3, back.minIntervalHours);
        assertEquals("quietStart 应往返", 22, back.quietStartHour);
        assertEquals("quietEnd 应往返", 7, back.quietEndHour);
        assertEquals("unansweredLimit 应往返", 5, back.unansweredLimit);
    }

    @Test
    public void readMissingUsesDefaults() {
        OxPersonaDefaults.Rhythm r = OxPersonaDefaults.read(null);
        assertEquals("null 用默认", 5, r.dailyCap);
        assertEquals("null 用默认", 2, r.minIntervalHours);
        assertEquals("null 用默认", 23, r.quietStartHour);
        assertEquals("null 用默认", 8, r.quietEndHour);
    }

    @Test
    public void readClampsOutOfRange() throws Exception {
        JSONObject p = new JSONObject();
        JSONObject o = new JSONObject();
        o.put("dailyCap", 999);
        o.put("minInterval", -5);
        o.put("quietStart", 99);
        p.put("rhythm", o);
        OxPersonaDefaults.Rhythm r = OxPersonaDefaults.read(p);
        assertEquals("超上限应夹到 20", 20, r.dailyCap);
        assertEquals("低于下限应夹到 0", 0, r.minIntervalHours);
        assertEquals("小时应夹到 23", 23, r.quietStartHour);
    }

    @Test
    public void describeIsReadable() {
        OxPersonaDefaults.Rhythm r = defaults();
        String d = r.describe();
        assertTrue("应含每日上限", d.contains("每天最多 5 条"));
        assertTrue("应含间隔", d.contains("间隔 ≥ 2 小时"));
        assertTrue("应含免打扰", d.contains("免打扰 23:00–08:00"));
        assertTrue("应含连续没回", d.contains("连续 3 条没回就停"));
    }

    @Test
    public void denyReasonsAreSpecific() {
        // 拒绝理由要具体，不能只说「不行」。
        OxPersonaDefaults.Rhythm r = defaults();
        r.minIntervalHours = 0;
        r.unansweredLimit = 99;
        OxRhythm rhythm = new OxRhythm(r);
        long t = noon();

        // 免打扰
        OxRhythm.Decision d1 = rhythm.canSend(t, 2);
        assertFalse("应拒绝", d1.allowed);
        assertTrue("理由应含「免打扰」", d1.reason.contains("免打扰"));

        // 到上限
        for (int i = 0; i < 5; i++) rhythm.recordSent(t + i * 60_000L);
        OxRhythm.Decision d2 = rhythm.canSend(t + 10 * 60_000L, 12);
        assertFalse("应拒绝", d2.allowed);
        assertTrue("理由应含「上限」", d2.reason.contains("上限"));
    }
}
