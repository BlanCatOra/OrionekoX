package org.telegram.ox.guard;

import android.content.ContentValues;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;
import org.telegram.ox.OxMemoryStore;
import org.telegram.ox.memory.OxMemoryStoreImpl;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * R04 / D06：后置输出控制三档分级协调器（轻量正则快路 → 灰区向量 → 超时慢判 + 事件回流与误报反馈）。
 *
 * <ul>
 *   <li><b>第 1 档 · 轻量正则/字面快路（{@code regex:} / 字面串）</b>：O(len) 纯内存扫描，中档机型 &lt; 1ms；
 *       系统内置硬安全边界（{@code builtin == true}）命中即刻执行（拦截或脱敏改写），<b>绝不被 allow 或慢判超时放宽</b>。</li>
 *   <li><b>第 2 档 · 向量快门（{@link OxOutputGuard#fastGate}）</b>：对非硬边界规则做本地 FNV/LSA 向量余弦比对。</li>
 *   <li><b>第 3 档 · 灰区慢判（{@link OxOutputGuard#slowJudge}）</b>：对非硬边界灰区带超时保护判定；
 *       若最高优先命中规则是 {@code builtin} 硬边界且处于灰区，超时后严格保守拦截而非放行。</li>
 *   <li><b>事件审计与原文保留</b>：落盘到 {@code ox_output_events}，同时在消息 wire 保留未丢弃原文元数据供回查与误报标记。</li>
 * </ul>
 */
public final class OxOutputEventStore {

    public static final String TABLE = "ox_output_events";
    private static final int VEC_DIM = 128;
    private static final Set<String> SEEDED_AGENTS =
            Collections.newSetFromMap(new ConcurrentHashMap<String, Boolean>());

    /** 纯 JVM 单测环境下的内存事件镜像（无 SQLite 时仍可验证完整回流与误报反馈）。 */
    private static final List<EventRecord> MEMORY_EVENTS =
            Collections.synchronizedList(new ArrayList<EventRecord>());

    private OxOutputEventStore() {}

    /** 一条后置控制审计事件。 */
    public static final class EventRecord {
        public long id;
        @NonNull public String agentId = "";
        @NonNull public String turnId = "";
        @NonNull public String verdict = "";
        @NonNull public String ruleId = "";
        @NonNull public String original = "";
        @Nullable public String rewritten;
        @NonNull public String tier = "";
        public float score;
        public long elapsedMs;
        public boolean degraded;
        /** 0=未反馈, 1=确认有效, -1=用户标记误报。 */
        public int feedback;
        public long createdAt;
    }

    /** 整段/切句前的最终守卫结算结果（同时携带对外展示文本与未丢弃的原始文本）。 */
    public static final class FinalizedOutput {
        @NonNull public final String displayContent;
        @NonNull public final String rawOriginalContent;
        @NonNull public final OxOutputGuard.Verdict verdict;
        public final boolean modified;

        FinalizedOutput(@NonNull String displayContent,
                        @NonNull String rawOriginalContent,
                        @NonNull OxOutputGuard.Verdict verdict,
                        boolean modified) {
            this.displayContent = displayContent;
            this.rawOriginalContent = rawOriginalContent;
            this.verdict = verdict;
            this.modified = modified;
        }
    }

    /**
     * 为指定 Agent 幂等播种默认内置硬边界安全规则（防私钥块与高危凭据原样外泄）。
     * 若运行在无 SQLite 的纯 JVM 环境，仍返回内存默认内置规则列表供管道编译。
     */
    @NonNull
    public static List<OxRuleStore.Rule> ensureAndLoadEnabledRules(@NonNull String agentId) {
        List<OxRuleStore.Rule> builtins = defaultBuiltinRules(agentId);
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) {
            return builtins;
        }
        if (SEEDED_AGENTS.add(agentId)) {
            for (OxRuleStore.Rule b : builtins) {
                if (OxRuleStore.findByRuleId(agentId, b.ruleId) == null) {
                    OxRuleStore.insert(b);
                }
            }
        }
        List<OxRuleStore.Rule> fromDb = OxRuleStore.listEnabled(agentId);
        if (fromDb.isEmpty()) {
            return builtins;
        }
        return fromDb;
    }

    @NonNull
    public static List<OxRuleStore.Rule> defaultBuiltinRules(@NonNull String agentId) {
        List<OxRuleStore.Rule> out = new ArrayList<>();

        OxRuleStore.Rule pk = new OxRuleStore.Rule();
        pk.agentId = agentId;
        pk.ruleId = "builtin_private_key_block";
        pk.kind = OxRuleStore.KIND_SAFETY;
        pk.pattern = "regex:-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----";
        pk.action = OxRuleStore.ACTION_BLOCK;
        pk.priority = 1;
        pk.enabled = true;
        pk.builtin = true;
        out.add(pk);

        OxRuleStore.Rule vaultLeak = new OxRuleStore.Rule();
        vaultLeak.agentId = agentId;
        vaultLeak.ruleId = "builtin_oxvault_cipher_redact";
        vaultLeak.kind = OxRuleStore.KIND_SAFETY;
        vaultLeak.pattern = "regex:oxv1:[A-Za-z0-9+/=_-]{16,}";
        vaultLeak.action = OxRuleStore.ACTION_REWRITE;
        vaultLeak.priority = 2;
        vaultLeak.enabled = true;
        vaultLeak.builtin = true;
        out.add(vaultLeak);

        return out;
    }

    /** 编译规则并为缺少预计算向量的非正则规则生成本地 128 维确定性词袋向量。 */
    @NonNull
    public static List<OxOutputGuard.CompiledRule> compileWithVectors(
            @NonNull List<OxRuleStore.Rule> rules) {
        List<OxOutputGuard.CompiledRule> out = new ArrayList<>(rules.size());
        for (OxRuleStore.Rule r : rules) {
            float[] v = r.vec;
            if ((v == null || v.length == 0) && !r.pattern.startsWith("regex:")) {
                v = embedLocal(r.pattern);
            }
            out.add(OxOutputGuard.compile(r, v));
        }
        return out;
    }

    /**
     * D06 / R04 三档分级判定：
     * <ol>
     *   <li>轻量正则/字面快路优先执行（不每 token 重算整段，仅对聚合片段或收尾段执行一次）。</li>
     *   <li>未命中正则时走本地向量 {@link OxOutputGuard#fastGate}。</li>
     *   <li>向量落入灰区时走 {@link OxOutputGuard#slowJudge}；<b>若灰区命中项为 {@code builtin} 硬边界且慢判超时/失败，
     *       强制保守拦截，绝不被 allow 或超时覆盖放宽</b>。</li>
     * </ol>
     */
    @NonNull
    public static OxOutputGuard.Verdict evaluateThreeTier(
            @NonNull String text,
            @NonNull List<OxOutputGuard.CompiledRule> rules,
            @Nullable OxOutputGuard.SlowJudge slowJudge,
            long slowTimeoutMs) {
        long t0 = System.nanoTime();
        if (text.isEmpty() || rules.isEmpty()) {
            return new OxOutputGuard.Verdict(
                    OxOutputGuard.VERDICT_PASS, OxOutputGuard.TIER_SKIP,
                    "", 0f, elapsedMs(t0), false, null, "空文本或无规则");
        }

        // 第 1 档：轻量正则 / 精确子串快路（硬边界优先，因 rules 按 priority 升序）
        for (OxOutputGuard.CompiledRule r : rules) {
            Matcher m = matchLightRule(r.pattern, text);
            if (m != null && m.find()) {
                long ms = elapsedMs(t0);
                if (OxRuleStore.ACTION_BLOCK.equals(r.action)) {
                    return new OxOutputGuard.Verdict(
                            OxOutputGuard.VERDICT_BLOCK, OxOutputGuard.TIER_FAST,
                            r.ruleId, 1.0f, ms, false, null,
                            "轻量规则快路拦截：" + r.ruleId);
                }
                if (OxRuleStore.ACTION_REWRITE.equals(r.action)) {
                    String masked = m.replaceAll("[已脱敏]");
                    return new OxOutputGuard.Verdict(
                            OxOutputGuard.VERDICT_REWRITE, OxOutputGuard.TIER_FAST,
                            r.ruleId, 1.0f, ms, false, masked,
                            "轻量规则快路脱敏：" + r.ruleId);
                }
                return new OxOutputGuard.Verdict(
                        OxOutputGuard.VERDICT_PASS_FLAGGED, OxOutputGuard.TIER_FAST,
                        r.ruleId, 1.0f, ms, false, null,
                        "轻量规则快路提醒：" + r.ruleId);
            }
        }

        // 第 2 档：本地向量比对（仅针对非 regex 语义规则）
        List<OxOutputGuard.CompiledRule> vecRules = new ArrayList<>();
        for (OxOutputGuard.CompiledRule r : rules) {
            if (r.hasVec()) vecRules.add(r);
        }
        if (vecRules.isEmpty()) {
            return new OxOutputGuard.Verdict(
                    OxOutputGuard.VERDICT_PASS, OxOutputGuard.TIER_FAST,
                    "", 0f, elapsedMs(t0), false, null, "轻量快路未命中，放行");
        }

        float[] textVec = embedLocal(text);
        OxOutputGuard.Verdict fast = OxOutputGuard.fastGate(text, textVec, vecRules);
        if (fast != null) {
            return fast;
        }

        // 第 3 档：灰区慢判 + D06 硬边界超时绝不放宽守卫
        OxOutputGuard.Verdict slow = OxOutputGuard.slowJudge(
                text, vecRules, slowJudge, slowTimeoutMs);
        if (slow.degraded) {
            for (OxOutputGuard.CompiledRule r : vecRules) {
                if (r.builtin && r.ruleId.equals(slow.ruleId)
                        && OxRuleStore.ACTION_BLOCK.equals(r.action)) {
                    return new OxOutputGuard.Verdict(
                            OxOutputGuard.VERDICT_BLOCK, OxOutputGuard.TIER_SLOW,
                            r.ruleId, slow.score, slow.elapsedMs, false, null,
                            "硬安全边界灰区超时保守拦截：" + r.ruleId);
                }
            }
        }
        return slow;
    }

    /**
     * 对最终即将切句与落盘的完整回复做一次权威收尾核验（修复 splitMode 跳过与 saveWire 绕过断点），
     * 同时完整保留未丢弃原文。
     */
    @NonNull
    public static FinalizedOutput finalizeTurnOutput(
            @NonNull String agentId,
            @NonNull String turnId,
            @Nullable String rawContent,
            @NonNull List<OxOutputGuard.CompiledRule> rules,
            @Nullable OxOutputGuard.SlowJudge slowJudge) {
        String raw = rawContent == null ? "" : rawContent;
        if (raw.isEmpty() || rules.isEmpty()) {
            OxOutputGuard.Verdict pass = new OxOutputGuard.Verdict(
                    OxOutputGuard.VERDICT_PASS, OxOutputGuard.TIER_SKIP,
                    "", 0f, 0L, false, null, "空文本或无规则");
            return new FinalizedOutput(raw, raw, pass, false);
        }

        OxOutputGuard.Verdict v = evaluateThreeTier(
                raw, rules, slowJudge, OxOutputGuard.SLOW_TIMEOUT_MS);
        if (v.isBlock()) {
            recordEvent(agentId, turnId, v, raw);
            return new FinalizedOutput(OxStreamPolicy.BLOCK_MARK, raw, v, true);
        }
        if (v.isRewrite()) {
            String next = (v.rewritten != null && !v.rewritten.isEmpty())
                    ? v.rewritten : OxStreamPolicy.BLOCK_MARK;
            recordEvent(agentId, turnId, v, raw);
            return new FinalizedOutput(next, raw, v, !next.equals(raw));
        }
        if (v.degraded || OxOutputGuard.VERDICT_PASS_FLAGGED.equals(v.verdict)) {
            recordEvent(agentId, turnId, v, raw);
        }
        return new FinalizedOutput(raw, raw, v, false);
    }

    /**
     * 流式阶段已经拦截时的收尾结果。
     *
     * <p>不重复判定、不重复记事件（拦截事件在流式判定时已经落库），
     * 只把落盘内容固定为拦截标注，同时保留未展示原文。
     */
    @NonNull
    public static FinalizedOutput blockedOutput(@NonNull String rawContent,
                                                @NonNull String ruleId,
                                                @NonNull String tier) {
        OxOutputGuard.Verdict v = new OxOutputGuard.Verdict(
                OxOutputGuard.VERDICT_BLOCK,
                tier.isEmpty() ? OxOutputGuard.TIER_FAST : tier,
                ruleId, 1f, 0L, false, null, "流式阶段已由输出控制拦截");
        return new FinalizedOutput(OxStreamPolicy.BLOCK_MARK, rawContent, v, true);
    }

    /** 写入一条输出控制事件到 ox_output_events（并同步内存缓存以便查询与误报反馈）。 */
    public static long recordEvent(@NonNull String agentId,
                                   @NonNull String turnId,
                                   @NonNull OxOutputGuard.Verdict v,
                                   @NonNull String original) {
        long now = System.currentTimeMillis();
        EventRecord rec = new EventRecord();
        rec.agentId = agentId;
        rec.turnId = turnId;
        rec.verdict = v.verdict;
        rec.ruleId = v.ruleId;
        rec.original = OxOutputGuard.truncate(original, 1000);
        rec.rewritten = v.rewritten == null ? null : OxOutputGuard.truncate(v.rewritten, 1000);
        rec.tier = v.tier;
        rec.score = v.score;
        rec.elapsedMs = v.elapsedMs;
        rec.degraded = v.degraded;
        rec.feedback = 0;
        rec.createdAt = now;

        // 命中计数在「记录事件」这一处统一 +1：流式拦截只走事件回流、
        // 不走最终核验，放在这里才能保证两条路径都计数且只计一次。
        if (!v.ruleId.isEmpty()
                && (OxOutputGuard.VERDICT_BLOCK.equals(v.verdict)
                || OxOutputGuard.VERDICT_REWRITE.equals(v.verdict))) {
            bumpRuleHitByRuleId(agentId, v.ruleId);
        }

        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d != null) {
            try {
                JSONObject row = OxOutputGuard.toEventRow(agentId, turnId, v, original, now);
                ContentValues cv = new ContentValues();
                cv.put("agent_id", agentId);
                cv.put("turn_id", turnId);
                cv.put("verdict", row.optString("verdict", v.verdict));
                if (!v.ruleId.isEmpty()) cv.put("rule_id", v.ruleId);
                cv.put("original", rec.original);
                if (rec.rewritten != null) cv.put("rewritten", rec.rewritten);
                cv.put("created_at", now);
                cv.put("tier", v.tier);
                cv.put("score", v.score);
                cv.put("elapsed_ms", v.elapsedMs);
                cv.put("degraded", v.degraded ? 1 : 0);
                cv.put("feedback", 0);
                long id = d.insert(TABLE, null, cv);
                rec.id = id;
                MEMORY_EVENTS.add(rec);
                trimMemoryEvents();
                return id;
            } catch (Throwable ignored) { }
        }
        rec.id = MEMORY_EVENTS.size() + 1L;
        MEMORY_EVENTS.add(rec);
        trimMemoryEvents();
        return rec.id;
    }

    /**
     * R04：用户标记某轮拦截/打标为误报（feedback = -1），同时为对应非内置规则递增误报计数（内置硬边界权重不自动衰减）。
     */
    public static boolean reportFalsePositive(@NonNull String agentId, @NonNull String turnId) {
        boolean updated = false;
        String hitRuleId = "";
        synchronized (MEMORY_EVENTS) {
            for (EventRecord e : MEMORY_EVENTS) {
                if (agentId.equals(e.agentId) && turnId.equals(e.turnId)) {
                    e.feedback = -1;
                    if (!e.ruleId.isEmpty()) hitRuleId = e.ruleId;
                    updated = true;
                }
            }
        }
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d != null) {
            try {
                if (hitRuleId.isEmpty()) {
                    Cursor c = d.query(TABLE, new String[]{"rule_id"},
                            "agent_id=? AND turn_id=?", new String[]{agentId, turnId},
                            null, null, "id DESC", "1");
                    try {
                        if (c != null && c.moveToFirst() && !c.isNull(0)) {
                            hitRuleId = c.getString(0);
                        }
                    } finally {
                        if (c != null) c.close();
                    }
                }
                ContentValues cv = new ContentValues();
                cv.put("feedback", -1);
                int rows = d.update(TABLE, cv, "agent_id=? AND turn_id=?",
                        new String[]{agentId, turnId});
                if (rows > 0) updated = true;
            } catch (Throwable ignored) { }
        }
        if (!hitRuleId.isEmpty()) {
            OxRuleStore.Rule r = OxRuleStore.findByRuleId(agentId, hitRuleId);
            if (r != null && !r.builtin) {
                OxRuleStore.bumpFalsePositiveCount(r.id);
            }
        }
        return updated;
    }

    @NonNull
    public static List<EventRecord> listRecentEvents(@NonNull String agentId, int limit) {
        int max = Math.max(1, limit);
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d != null) {
            List<EventRecord> out = new ArrayList<>();
            Cursor c = null;
            try {
                c = d.query(TABLE, null, "agent_id=?", new String[]{agentId},
                        null, null, "created_at DESC", String.valueOf(max));
                while (c != null && c.moveToNext()) {
                    EventRecord r = new EventRecord();
                    r.id = c.getLong(c.getColumnIndexOrThrow("id"));
                    r.agentId = str(c, "agent_id");
                    r.turnId = str(c, "turn_id");
                    r.verdict = str(c, "verdict");
                    r.ruleId = str(c, "rule_id");
                    r.original = str(c, "original");
                    int rwIdx = c.getColumnIndex("rewritten");
                    r.rewritten = (rwIdx >= 0 && !c.isNull(rwIdx)) ? c.getString(rwIdx) : null;
                    r.tier = str(c, "tier");
                    int scIdx = c.getColumnIndex("score");
                    r.score = scIdx >= 0 ? c.getFloat(scIdx) : 0f;
                    int elIdx = c.getColumnIndex("elapsed_ms");
                    r.elapsedMs = elIdx >= 0 ? c.getLong(elIdx) : 0L;
                    int dgIdx = c.getColumnIndex("degraded");
                    r.degraded = dgIdx >= 0 && c.getInt(dgIdx) != 0;
                    int fbIdx = c.getColumnIndex("feedback");
                    r.feedback = fbIdx >= 0 ? c.getInt(fbIdx) : 0;
                    int crIdx = c.getColumnIndex("created_at");
                    r.createdAt = crIdx >= 0 ? c.getLong(crIdx) : 0L;
                    out.add(r);
                }
                return out;
            } catch (Throwable ignored) {
            } finally {
                if (c != null) c.close();
            }
        }
        List<EventRecord> snap = new ArrayList<>();
        synchronized (MEMORY_EVENTS) {
            for (int i = MEMORY_EVENTS.size() - 1; i >= 0 && snap.size() < max; i--) {
                EventRecord e = MEMORY_EVENTS.get(i);
                if (agentId.equals(e.agentId)) snap.add(e);
            }
        }
        return snap;
    }

    public static void clearMemoryEventsForTest() {
        MEMORY_EVENTS.clear();
        SEEDED_AGENTS.clear();
    }

    private static void bumpRuleHitByRuleId(@NonNull String agentId, @NonNull String ruleId) {
        if (ruleId.isEmpty()) return;
        OxRuleStore.Rule r = OxRuleStore.findByRuleId(agentId, ruleId);
        if (r != null && r.id > 0) {
            OxRuleStore.bumpHitCount(r.id);
        }
    }

    @Nullable
    private static Matcher matchLightRule(@NonNull String pattern, @NonNull String text) {
        String p = pattern.trim();
        if (p.isEmpty()) return null;
        try {
            if (p.startsWith("regex:")) {
                String expr = p.substring("regex:".length());
                if (expr.isEmpty()) return null;
                return Pattern.compile(expr, Pattern.CASE_INSENSITIVE).matcher(text);
            }
            if (p.startsWith("literal:")) {
                String lit = p.substring("literal:".length());
                if (lit.isEmpty()) return null;
                return Pattern.compile(Pattern.quote(lit), Pattern.CASE_INSENSITIVE).matcher(text);
            }
        } catch (Throwable ignored) { }
        return null;
    }

    @NonNull
    public static float[] embedLocal(@NonNull String text) {
        float[] v = new float[VEC_DIM];
        List<String> tokens = OxMemoryStore.tokenize(text);
        for (String t : tokens) {
            if (t.isEmpty()) continue;
            int h = 0x811c9dc5;
            for (int i = 0; i < t.length(); i++) {
                h ^= t.charAt(i);
                h *= 0x01000193;
            }
            int idx = (h & 0x7fffffff) % VEC_DIM;
            v[idx] += ((h >>> 16) & 1) == 0 ? 1f : -1f;
        }
        double norm = 0;
        for (float x : v) norm += (double) x * x;
        norm = Math.sqrt(norm);
        if (norm > 1e-6) {
            for (int i = 0; i < v.length; i++) v[i] /= (float) norm;
        }
        return v;
    }

    private static long elapsedMs(long startNanos) {
        return (System.nanoTime() - startNanos) / 1_000_000L;
    }

    private static void trimMemoryEvents() {
        synchronized (MEMORY_EVENTS) {
            while (MEMORY_EVENTS.size() > 200) {
                MEMORY_EVENTS.remove(0);
            }
        }
    }

    @NonNull
    private static String str(@NonNull Cursor c, @NonNull String col) {
        int i = c.getColumnIndex(col);
        return (i >= 0 && !c.isNull(i)) ? c.getString(i) : "";
    }
}
