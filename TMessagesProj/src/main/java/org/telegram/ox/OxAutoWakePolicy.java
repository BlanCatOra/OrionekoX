package org.telegram.ox;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.util.Calendar;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

/**
 * M6.6 / M6.7 / Q10=A / D07：自动唤醒调度政策与 {@link OxRhythm} 持久化门控。
 *
 * <ul>
 *   <li>总开关默认关闭（{@link OxMode#isAutoWakeEnabled()} == false 时所有后台定时唤醒均跳过）。</li>
 *   <li>正式接线 {@link OxRhythm}：安静时段（默认 23:00–08:00）、单 Agent 每日上限（默认 5 次）、
 *       最小间隔（默认 2 小时）、连续未读未回复上限（默认 3 次自动暂停）。</li>
 *   <li>与用户手动打开的 {@code TerminalSessionService} 完全解耦（D07），绝不误杀用户终端任务。</li>
 * </ul>
 */
public final class OxAutoWakePolicy {

    private static final Map<String, OxRhythm> RHYTHMS = new ConcurrentHashMap<>();

    private OxAutoWakePolicy() {}

    @NonNull
    public static OxPersonaDefaults.Rhythm currentRhythmConfig() {
        OxPersonaDefaults.Rhythm r = new OxPersonaDefaults.Rhythm();
        r.dailyCap = OxPersonaDefaults.clampDailyCap(OxMode.getAutoWakeDailyCap());
        r.minIntervalHours = OxPersonaDefaults.clampMinInterval(OxMode.getAutoWakeMinIntervalHours());
        r.quietStartHour = OxPersonaDefaults.clampHour(OxMode.getAutoWakeQuietStart());
        r.quietEndHour = OxPersonaDefaults.clampHour(OxMode.getAutoWakeQuietEnd());
        r.unansweredLimit = Math.max(1, OxMode.getAutoWakeUnansweredLimit());
        return r;
    }

    @NonNull
    public static synchronized OxRhythm rhythmFor(@NonNull String agentId) {
        OxPersonaDefaults.Rhythm cfg = currentRhythmConfig();
        OxRhythm r = RHYTHMS.get(agentId);
        if (r == null) {
            r = new OxRhythm(cfg);
            restorePersistedState(agentId, r);
            RHYTHMS.put(agentId, r);
        } else {
            r.setRhythm(cfg);
        }
        return r;
    }

    /**
     * 判断当前是否允许执行一次后台自动唤醒。
     *
     * @param manualTrigger 用户在工作流页面点击「立即运行一次」时为 true（允许跳过总开关与安静时段）
     */
    @NonNull
    public static synchronized OxRhythm.Decision evaluate(@Nullable String agentId,
                                                          long nowMillis,
                                                          boolean manualTrigger) {
        if (agentId == null || agentId.trim().isEmpty()) {
            return OxRhythm.Decision.deny("未指定有效的目标 Agent");
        }
        if (manualTrigger) {
            return OxRhythm.Decision.allow();
        }
        if (!OxMode.isAutoWakeEnabled()) {
            return OxRhythm.Decision.deny("自动唤醒总开关处于关闭状态");
        }
        if (!OxMode.isAutoWakeAllowChatMessage() && !OxMode.isAutoWakeAllowDrafts()) {
            return OxRhythm.Decision.deny("自动唤醒未开启任何允许的输出动作（会话通知/信件草稿均关闭）");
        }
        Calendar cal = Calendar.getInstance();
        cal.setTimeInMillis(nowMillis);
        int hour = cal.get(Calendar.HOUR_OF_DAY);
        OxRhythm rhythm = rhythmFor(agentId.trim());
        return rhythm.canSend(nowMillis, hour);
    }

    /** 记录某 Agent 完成了一次后台主动唤醒发送。 */
    public static synchronized void recordAutoWakeSent(@Nullable String agentId, long nowMillis) {
        if (agentId == null || agentId.trim().isEmpty()) return;
        String id = agentId.trim();
        OxRhythm r = rhythmFor(id);
        r.recordSent(nowMillis);
        persistState(id, r, nowMillis);
    }

    /** 当用户主动给某 Agent 发送消息时重置「连续未回复」计数。 */
    public static synchronized void onUserReplied(@Nullable String agentId) {
        if (agentId == null || agentId.trim().isEmpty()) return;
        String id = agentId.trim();
        OxRhythm r = rhythmFor(id);
        r.recordReply();
        OxMode.setAutoWakeState(id, OxMode.getAutoWakeSentTimestampsCsv(id), 0);
    }

    /** 计算安静时段结束后的最近可运行时间点（避免在安静时段内反复空转唤醒）。 */
    public static long nextTimeAfterQuietHours(long nowMillis) {
        OxPersonaDefaults.Rhythm cfg = currentRhythmConfig();
        Calendar c = Calendar.getInstance();
        c.setTimeInMillis(nowMillis);
        int hour = c.get(Calendar.HOUR_OF_DAY);
        if (!cfg.isQuiet(hour)) {
            return nowMillis + Math.max(1, cfg.minIntervalHours) * 3600_000L;
        }
        c.set(Calendar.HOUR_OF_DAY, cfg.quietEndHour);
        c.set(Calendar.MINUTE, 5);
        c.set(Calendar.SECOND, 0);
        c.set(Calendar.MILLISECOND, 0);
        if (c.getTimeInMillis() <= nowMillis) {
            c.add(Calendar.DAY_OF_YEAR, 1);
        }
        return c.getTimeInMillis();
    }

    public static synchronized void resetAllForTest() {
        RHYTHMS.clear();
    }

    private static void restorePersistedState(@NonNull String agentId, @NonNull OxRhythm r) {
        String csv = OxMode.getAutoWakeSentTimestampsCsv(agentId);
        int savedUnanswered = OxMode.getAutoWakeUnanswered(agentId);
        if (!csv.isEmpty()) {
            for (String part : csv.split(",")) {
                try {
                    long ts = Long.parseLong(part.trim());
                    if (ts > 0) r.recordSent(ts);
                } catch (NumberFormatException ignored) { }
            }
        }
        // recordSent 会自增 unanswered，最后对齐到真实未回条数
        if (savedUnanswered == 0) {
            r.recordReply();
        }
    }

    private static void persistState(@NonNull String agentId, @NonNull OxRhythm r, long latestTs) {
        String prev = OxMode.getAutoWakeSentTimestampsCsv(agentId);
        long cutoff = latestTs - 48L * 3600_000L;
        StringBuilder sb = new StringBuilder();
        if (!prev.isEmpty()) {
            for (String p : prev.split(",")) {
                try {
                    long t = Long.parseLong(p.trim());
                    if (t >= cutoff) {
                        if (sb.length() > 0) sb.append(',');
                        sb.append(t);
                    }
                } catch (NumberFormatException ignored) { }
            }
        }
        if (sb.length() > 0) sb.append(',');
        sb.append(latestTs);
        OxMode.setAutoWakeState(agentId, sb.toString(), r.unanswered());
    }
}
