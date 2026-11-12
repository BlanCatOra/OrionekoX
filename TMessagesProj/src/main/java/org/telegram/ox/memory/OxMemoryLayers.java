package org.telegram.ox.memory;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.ox.OxAgentStore;
import org.telegram.ox.OxChatEntry;
import org.telegram.ox.OxMemoryOntology;
import org.telegram.ox.memory.dreaming.OxNoteVersionStore;

import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Date;
import java.util.List;
import java.util.Locale;

/**
 * R01 / D04 / D05 / M5.1：四层记忆统一协调器。
 *
 * <ul>
 *   <li><b>L0</b>：原始对话来源（{@code chat.json} 与 {@code ox_turns} 只追加事件日志），永不被后台整理或清空派生记忆覆盖。</li>
 *   <li><b>L1</b>：仅召回的会话摘要与对话片段索引。</li>
 *   <li><b>L2</b>：有来源、可编辑、保留旧版本历史的长期结构化记忆（以 {@code memory.md} 为唯一人类可读事实源，{@code ox_memory_notes} 为可重建索引）。</li>
 *   <li><b>L3</b>：由 L2 晋级的少量常驻精华（镜像至 {@code core.md} 的 {@code PROMOTED_L3} 与 {@code ox_promoted}，严格受 20 条 / 2000 token 预算约束）。</li>
 * </ul>
 */
public final class OxMemoryLayers {

    private static final ThreadLocal<String> ACTIVE_TURN_ID = new ThreadLocal<>();
    private static final java.util.concurrent.ConcurrentHashMap<String, String> ACTIVE_TURN_BY_AGENT =
            new java.util.concurrent.ConcurrentHashMap<>();

    private OxMemoryLayers() {}

    /** 在执行本轮 Agent 工具调用前绑定当前 L0 turnId，使跨线程的 remember 工具也能记录精确 L0 出处。 */
    public static void bindCurrentTurn(@Nullable String turnId) {
        if (turnId == null || turnId.trim().isEmpty()) {
            ACTIVE_TURN_ID.remove();
        } else {
            ACTIVE_TURN_ID.set(turnId.trim());
        }
    }

    public static void bindAgentTurn(@Nullable String agentId, @Nullable String turnId) {
        if (agentId == null || agentId.isEmpty()) return;
        if (turnId == null || turnId.trim().isEmpty()) {
            ACTIVE_TURN_BY_AGENT.remove(agentId);
        } else {
            ACTIVE_TURN_BY_AGENT.put(agentId, turnId.trim());
        }
    }

    @NonNull
    public static String currentTurnId() {
        String id = ACTIVE_TURN_ID.get();
        return id == null ? "" : id;
    }

    @NonNull
    public static String turnForAgent(@Nullable String agentId) {
        String tl = ACTIVE_TURN_ID.get();
        if (tl != null && !tl.isEmpty()) return tl;
        if (agentId == null || agentId.isEmpty()) return "";
        String mapped = ACTIVE_TURN_BY_AGENT.get(agentId);
        return mapped == null ? "" : mapped;
    }

    // ══════════════════════════════════════════════════════
    // L0：追加事件日志与回源查询
    // ══════════════════════════════════════════════════════

    public static long recordL0Turn(@Nullable String agentId,
                                    @Nullable String sessionId,
                                    @Nullable String turnId,
                                    @NonNull String role,
                                    @Nullable String content) {
        if (agentId == null || agentId.isEmpty() || content == null || content.trim().isEmpty()) {
            return -1L;
        }
        String sid = (sessionId == null || sessionId.isEmpty()) ? ("chat:" + agentId) : sessionId;
        String tid = (turnId == null || turnId.isEmpty()) ? ("turn_" + System.currentTimeMillis()) : turnId;
        int tokens = OxPromotedStore.estimateTokens(content);
        return OxMemoryStoreImpl.get().append(agentId, sid, tid, role, content, tokens);
    }

    /**
     * R01：当用户显式删除某条 L0 原始对话消息时，标记派生它的 L2/L3 记忆为 sourceDeleted=true
     * （不静默残留失真引用，也不误删用户已手改的笔记正文，停止常驻自动注入并在 UI 提示核实）。
     */
    public static synchronized int onL0Deleted(@Nullable String agentId, @Nullable String deletedTurnId) {
        if (agentId == null || agentId.isEmpty() || deletedTurnId == null || deletedTurnId.isEmpty()) {
            return 0;
        }
        OxMemoryStoreImpl.get().ensureOntology(agentId);
        List<OxMemoryOntology.Entry> all = OxMemoryOntology.parse(agentId);
        int affected = 0;
        for (OxMemoryOntology.Entry e : all) {
            if (deletedTurnId.equals(e.sourceTurnId) && !e.sourceDeleted) {
                e.sourceDeleted = true;
                affected++;
            }
        }
        if (affected > 0 && OxMemoryOntology.rewriteAllChecked(agentId, all)) {
            OxMemoryOntology.syncCorePromoted(agentId, all);
            syncSqlFromEntries(agentId, all);
        }
        return affected;
    }

    /** 回查一条记忆对应的 L0 原始对话内容与时间（先查 ox_turns，再回退查 chat.json）。 */
    @NonNull
    public static String describeProvenance(@NonNull String agentId,
                                            @NonNull OxMemoryOntology.Entry entry) {
        StringBuilder sb = new StringBuilder();
        sb.append("来源通道：").append(humanSourceLabel(entry.source));
        if (entry.sourceDeleted) {
            sb.append("\n状态提醒：关联的原始对话消息已被删除，建议人工核实或更新此条记忆。");
        }
        if (entry.sourceTurnId != null && !entry.sourceTurnId.isEmpty()) {
            sb.append("\n关联 L0 轮次 ID：").append(entry.sourceTurnId);
            List<OxMemoryStoreApi.Turn> turns =
                    OxMemoryStoreImpl.get().readByTurn(agentId, entry.sourceTurnId);
            if (!turns.isEmpty()) {
                sb.append("\n\n── L0 原始记录 ──");
                for (OxMemoryStoreApi.Turn t : turns) {
                    sb.append("\n[").append(formatTime(t.createdAt)).append(" · ")
                      .append("user".equals(t.role) ? "用户" : "助手").append("] ")
                      .append(clip(t.content, 360));
                }
                return sb.toString();
            }
            // 回退查 chat.json 持久原文
            try {
                List<OxChatEntry> chat = OxAgentStore.loadChat(agentId);
                for (OxChatEntry c : chat) {
                    if (entry.sourceTurnId.equals(c.id) || entry.sourceTurnId.equals(c.turnId)) {
                        sb.append("\n\n── L0 原始对话 ──\n[")
                          .append(formatTime(c.ts)).append(" · ")
                          .append("user".equals(c.role) ? "用户" : "助手").append("] ")
                          .append(clip(c.content, 360));
                        break;
                    }
                }
            } catch (Throwable ignored) { }
        }
        if (entry.supersedes != null && !entry.supersedes.isEmpty()) {
            sb.append("\n替代旧记忆 ID：").append(entry.supersedes);
        }
        return sb.toString();
    }

    @NonNull
    public static String humanSourceLabel(@Nullable String source) {
        if (source == null || source.isEmpty()) return "未知来源";
        if (source.startsWith("user")) return "用户手动添加";
        if ("tool".equals(source) || "tool:remember".equals(source)) return "对话中助手调用 remember 记录";
        if ("model".equals(source)) return "对话自动提炼";
        if (source.startsWith("migrated")) return "历史记忆无损归并";
        if (source.startsWith("dreaming")) return "后台整理（Dreaming）";
        if (source.startsWith("harness-mirror")) return "外部 Harness 只读镜像";
        return source;
    }

    // ══════════════════════════════════════════════════════
    // L2 / L3 读取视图（直接以 memory.md 事实源为准）
    // ══════════════════════════════════════════════════════

    /** 列出当前所有有效 L2 记忆（不含 summary/turn/tool，按创建时间倒序）。 */
    @NonNull
    public static synchronized List<OxMemoryOntology.Entry> listActiveNotes(@Nullable String agentId) {
        if (agentId == null || agentId.isEmpty()) return Collections.emptyList();
        OxMemoryStoreImpl.get().ensureOntology(agentId);
        List<OxMemoryOntology.Entry> all = OxMemoryOntology.parse(agentId);
        List<OxMemoryOntology.Entry> out = new ArrayList<>();
        for (OxMemoryOntology.Entry e : all) {
            if (!OxMemoryOntology.STATUS_ACTIVE.equals(e.status)) continue;
            if ("summary".equals(e.type) || "turn".equals(e.type) || "tool".equals(e.type)) continue;
            out.add(e);
        }
        out.sort((a, b) -> Long.compare(b.createdAt, a.createdAt));
        return out;
    }

    /** 列出当前已晋级为 L3 常驻核心的有效记忆（按置信度降序、时间正序）。 */
    @NonNull
    public static synchronized List<OxMemoryOntology.Entry> listPromotedL3(@Nullable String agentId) {
        List<OxMemoryOntology.Entry> notes = listActiveNotes(agentId);
        List<OxMemoryOntology.Entry> out = new ArrayList<>();
        for (OxMemoryOntology.Entry e : notes) {
            if (e.promoted) out.add(e);
        }
        out.sort((a, b) -> {
            int c = Double.compare(b.confidence, a.confidence);
            return c != 0 ? c : Long.compare(a.createdAt, b.createdAt);
        });
        return out;
    }

    /** 列出仅处于 L2（尚未晋级 L3）的有效结构化记忆。 */
    @NonNull
    public static synchronized List<OxMemoryOntology.Entry> listL2Only(@Nullable String agentId) {
        List<OxMemoryOntology.Entry> notes = listActiveNotes(agentId);
        List<OxMemoryOntology.Entry> out = new ArrayList<>();
        for (OxMemoryOntology.Entry e : notes) {
            if (!e.promoted) out.add(e);
        }
        return out;
    }

    public static int countActiveNotes(@Nullable String agentId) {
        return listActiveNotes(agentId).size();
    }

    public static int estimateL3Tokens(@Nullable String agentId) {
        int sum = 0;
        for (OxMemoryOntology.Entry e : listPromotedL3(agentId)) {
            if (!e.sourceDeleted) sum += OxPromotedStore.estimateTokens(e.content);
        }
        return sum;
    }

    @NonNull
    public static String latestNotePreview(@Nullable String agentId, int maxChars) {
        List<OxMemoryOntology.Entry> notes = listActiveNotes(agentId);
        if (notes.isEmpty()) return "";
        String raw = notes.get(0).content == null ? "" : notes.get(0).content.trim();
        if (raw.startsWith("用户：")) raw = raw.substring(3).trim();
        return clip(raw, Math.max(8, maxChars));
    }

    /** 构建注入到对话 System Prompt 的 L3 常驻精华文本块（严格遵守 20 条 / 2000 token 上限，跳过原对话已删项）。 */
    @NonNull
    public static String buildL3PromptBlock(@Nullable String agentId) {
        if (agentId == null || agentId.isEmpty()) return "";
        List<OxMemoryOntology.Entry> l3 = listPromotedL3(agentId);
        if (l3.isEmpty()) return "";
        StringBuilder sb = new StringBuilder();
        int count = 0;
        int usedTokens = 0;
        for (OxMemoryOntology.Entry e : l3) {
            if (e.sourceDeleted) continue;
            String text = e.content == null ? "" : e.content.trim();
            if (text.isEmpty()) continue;
            int tok = OxPromotedStore.estimateTokens(text);
            if (count >= OxPromotedStore.MAX_ENTRIES || usedTokens + tok > OxPromotedStore.MAX_TOKENS) {
                break;
            }
            if (sb.length() > 0) sb.append('\n');
            sb.append("- ").append(text);
            count++;
            usedTokens += tok;
        }
        return sb.toString();
    }

    // ══════════════════════════════════════════════════════
    // D05 带持久化屏障的 L2 / L3 增删改、晋级降级与版本回滚
    // ══════════════════════════════════════════════════════

    /**
     * 新增一条 L2 记忆（可选立即由 L2 晋级至 L3）。
     *
     * <p>D05 屏障：必须先成功写入并 fsync {@code memory.md}（及 {@code core.md}），才返回新 publicId；
     * 写盘失败返回空串，绝不提前报成功。
     */
    @NonNull
    public static synchronized String addNoteWithBarrier(@Nullable String agentId,
                                                         @Nullable String content,
                                                         @Nullable String section,
                                                         @Nullable String source,
                                                         @Nullable String sourceTurnId,
                                                         boolean promoteToL3) {
        if (agentId == null || agentId.trim().isEmpty()) return "";
        String clean = content == null ? "" : content.trim();
        if (clean.isEmpty()) return "";

        OxMemoryStoreImpl.get().ensureOntology(agentId);
        List<OxMemoryOntology.Entry> all = OxMemoryOntology.parse(agentId);

        OxMemoryOntology.Entry entry = new OxMemoryOntology.Entry();
        entry.id = OxMemoryOntology.newPublicId();
        entry.createdAt = System.currentTimeMillis();
        entry.type = "fact";
        entry.status = OxMemoryOntology.STATUS_ACTIVE;
        entry.section = section == null ? "ABOUT_USER" : section.trim();
        entry.source = (source == null || source.isEmpty()) ? "user:manual" : source;
        entry.sourceTurnId = sourceTurnId == null ? "" : sourceTurnId.trim();
        entry.confidence = entry.source.startsWith("dreaming")
                ? OxNoteVersionStore.MACHINE_CONFIDENCE_CAP : 0.90;
        entry.version = 1;
        entry.promoted = promoteToL3;
        entry.content = clean;
        entry.contentHash = OxMemoryOntology.contentHash(clean);

        all.add(entry);
        if (promoteToL3) {
            enforceL3BudgetInMemory(all, entry.id);
        }

        if (!OxMemoryOntology.rewriteAllChecked(agentId, all)) {
            return "";
        }
        OxMemoryOntology.syncCorePromoted(agentId, all);
        syncSqlFromEntries(agentId, all);
        return entry.id;
    }

    /**
     * 编辑一条既有 L2/L3 记忆：自动将修改前版本压入 {@code history} 并递增 {@code version}，
     * 经 fsync 落盘成功后同步派生索引。
     */
    public static synchronized boolean editNoteWithBarrier(@Nullable String agentId,
                                                           @Nullable String publicId,
                                                           @Nullable String newContent,
                                                           @Nullable String newSection) {
        if (agentId == null || agentId.isEmpty() || publicId == null || publicId.isEmpty()) {
            return false;
        }
        String clean = newContent == null ? "" : newContent.trim();
        if (clean.isEmpty()) return false;

        OxMemoryStoreImpl.get().ensureOntology(agentId);
        List<OxMemoryOntology.Entry> all = OxMemoryOntology.parse(agentId);
        OxMemoryOntology.Entry target = null;
        for (OxMemoryOntology.Entry e : all) {
            if (publicId.equals(e.id) && OxMemoryOntology.STATUS_ACTIVE.equals(e.status)) {
                target = e;
                break;
            }
        }
        if (target == null) return false;

        // 覆盖前保留旧版本（P5-4 / R01 / R02）
        if (!clean.equals(target.content)) {
            OxNoteVersionStore.Version snap = new OxNoteVersionStore.Version(
                    target.version,
                    target.content == null ? "" : target.content,
                    target.source == null ? "" : target.source,
                    OxNoteVersionStore.ORIGIN_USER,
                    target.createdAt > 0 ? target.createdAt : System.currentTimeMillis());
            if (target.history == null) target.history = new JSONArray();
            target.history.put(snap.toJson());
            target.version = Math.max(1, target.version) + 1;
            target.content = clean;
            target.contentHash = OxMemoryOntology.contentHash(clean);
            target.createdAt = System.currentTimeMillis();
        }
        if (newSection != null) {
            target.section = newSection.trim();
        }
        // 用户人工编辑确认后清除「原对话已删除待核实」警告
        target.sourceDeleted = false;
        if (target.promoted) {
            enforceL3BudgetInMemory(all, target.id);
        }

        if (!OxMemoryOntology.rewriteAllChecked(agentId, all)) {
            return false;
        }
        OxMemoryOntology.syncCorePromoted(agentId, all);
        syncSqlFromEntries(agentId, all);
        return true;
    }

    /** 回滚某条记忆到指定的历史版本号（1-based）。 */
    public static synchronized boolean rollbackNoteWithBarrier(@Nullable String agentId,
                                                               @Nullable String publicId,
                                                               int targetVersion) {
        if (agentId == null || agentId.isEmpty() || publicId == null || publicId.isEmpty()) {
            return false;
        }
        List<OxMemoryOntology.Entry> all = OxMemoryOntology.parse(agentId);
        for (OxMemoryOntology.Entry e : all) {
            if (publicId.equals(e.id) && OxMemoryOntology.STATUS_ACTIVE.equals(e.status)) {
                if (e.history == null || e.history.length() == 0) return false;
                for (int i = 0; i < e.history.length(); i++) {
                    OxNoteVersionStore.Version v =
                            OxNoteVersionStore.Version.fromJson(e.history.optJSONObject(i));
                    if (v != null && v.version == targetVersion && !v.text.trim().isEmpty()) {
                        return editNoteWithBarrier(agentId, publicId, v.text, e.section);
                    }
                }
                return false;
            }
        }
        return false;
    }

    /** L2 ↔ L3 晋级或降级（降级只撤出常驻层，保留 L2 记忆本身）。 */
    public static synchronized boolean setPromotedWithBarrier(@Nullable String agentId,
                                                              @Nullable String publicId,
                                                              boolean promote) {
        if (agentId == null || agentId.isEmpty() || publicId == null || publicId.isEmpty()) {
            return false;
        }
        OxMemoryStoreImpl.get().ensureOntology(agentId);
        List<OxMemoryOntology.Entry> all = OxMemoryOntology.parse(agentId);
        boolean found = false;
        for (OxMemoryOntology.Entry e : all) {
            if (publicId.equals(e.id) && OxMemoryOntology.STATUS_ACTIVE.equals(e.status)) {
                e.promoted = promote;
                if (promote && e.confidence < 0.85) e.confidence = 0.90;
                found = true;
                break;
            }
        }
        if (!found) return false;
        if (promote) {
            enforceL3BudgetInMemory(all, publicId);
        }
        if (!OxMemoryOntology.rewriteAllChecked(agentId, all)) {
            return false;
        }
        OxMemoryOntology.syncCorePromoted(agentId, all);
        syncSqlFromEntries(agentId, all);
        return true;
    }

    /** 删除一条 L2/L3 记忆（归档标记写回 memory.md 并同步移除派生表；绝不删除 L0 原始对话）。 */
    public static synchronized boolean deleteNoteWithBarrier(@Nullable String agentId,
                                                             @Nullable String publicId) {
        if (agentId == null || agentId.isEmpty() || publicId == null || publicId.isEmpty()) {
            return false;
        }
        OxMemoryStoreImpl.get().ensureOntology(agentId);
        List<OxMemoryOntology.Entry> all = OxMemoryOntology.parse(agentId);
        boolean found = false;
        for (OxMemoryOntology.Entry e : all) {
            if (publicId.equals(e.id) && OxMemoryOntology.STATUS_ACTIVE.equals(e.status)) {
                e.status = OxMemoryOntology.STATUS_ARCHIVED;
                e.promoted = false;
                found = true;
                break;
            }
        }
        if (!found) return false;
        if (!OxMemoryOntology.rewriteAllChecked(agentId, all)) {
            return false;
        }
        OxMemoryOntology.syncCorePromoted(agentId, all);
        syncSqlFromEntries(agentId, all);
        return true;
    }

    /**
     * L3 预算约束：超过 20 条或 2000 token 时，将置信度最低、最早加入的其他条目退回 L2（promoted=false），
     * 不删除任何 L2 记忆。
     */
    private static void enforceL3BudgetInMemory(@NonNull List<OxMemoryOntology.Entry> all,
                                                @Nullable String protectId) {
        while (true) {
            List<OxMemoryOntology.Entry> promoted = new ArrayList<>();
            int tokens = 0;
            for (OxMemoryOntology.Entry e : all) {
                if (OxMemoryOntology.STATUS_ACTIVE.equals(e.status) && e.promoted && !e.sourceDeleted) {
                    promoted.add(e);
                    tokens += OxPromotedStore.estimateTokens(e.content);
                }
            }
            if (promoted.size() <= OxPromotedStore.MAX_ENTRIES
                    && tokens <= OxPromotedStore.MAX_TOKENS) {
                break;
            }
            OxMemoryOntology.Entry victim = null;
            for (OxMemoryOntology.Entry cand : promoted) {
                if (protectId != null && protectId.equals(cand.id) && promoted.size() > 1) {
                    continue;
                }
                if (victim == null
                        || cand.confidence < victim.confidence
                        || (Double.compare(cand.confidence, victim.confidence) == 0
                            && cand.createdAt < victim.createdAt)) {
                    victim = cand;
                }
            }
            if (victim == null) break;
            victim.promoted = false;
        }
    }

    // ══════════════════════════════════════════════════════
    // SQLite 派生索引全量同步（ox_memory_notes + ox_promoted + memories）
    // ══════════════════════════════════════════════════════

    /** 从 memory.md 重建全部 SQLite 派生表（不动 L0 ox_turns）。 */
    public static synchronized void rebuildAllDerived(@NonNull String agentId) {
        OxMemoryStoreImpl.get().ensureOntology(agentId);
        List<OxMemoryOntology.Entry> entries = OxMemoryOntology.parse(agentId);
        OxMemoryOntology.syncCorePromoted(agentId, entries);
        syncSqlFromEntries(agentId, entries);
    }

    public static synchronized void syncSqlFromEntries(
            @NonNull String agentId,
            @NonNull List<OxMemoryOntology.Entry> entries) {
        try {
            if (OxMemoryStoreImpl.get().database() == null) return;
            OxMemoryStoreImpl.get().upsertFromOntology(agentId, entries);
            OxPromotedStore.clear(agentId);
            OxNoteStore.deleteAll(agentId);
            for (OxMemoryOntology.Entry e : entries) {
                if ("summary".equals(e.type) || "turn".equals(e.type) || "tool".equals(e.type)) {
                    continue;
                }
                OxNoteStore.Note n = new OxNoteStore.Note();
                n.agentId = agentId;
                n.publicId = e.id;
                n.text = e.content == null ? "" : e.content;
                n.people = (e.people == null || e.people.isEmpty()) ? "[]" : e.people;
                n.topics = (e.topics == null || e.topics.isEmpty()) ? "[]" : e.topics;
                n.provenance = e.sourceTurnId != null && !e.sourceTurnId.isEmpty()
                        ? (e.source + "#" + e.sourceTurnId) : (e.source == null ? "" : e.source);
                n.importance = e.confidence;
                n.validFrom = e.createdAt;
                n.createdAt = e.createdAt;
                n.status = e.status == null ? OxNoteStore.STATUS_ACTIVE : e.status;
                n.supersedes = e.supersedes == null ? "" : e.supersedes;
                long rowId = OxNoteStore.insert(n);
                n.id = rowId > 0 ? rowId : 0;
                if (OxMemoryOntology.STATUS_ACTIVE.equals(e.status) && e.promoted && !e.sourceDeleted) {
                    OxPromotedStore.promote(n);
                }
            }
        } catch (Throwable ignored) {
            // 纯 JVM 无 SQLite 驱动环境下只保留 Markdown 事实源，不抛异常阻断调用方
        }
    }

    @NonNull
    public static String formatTime(long ts) {
        if (ts <= 0) return "未知时间";
        return new SimpleDateFormat("yyyy-MM-dd HH:mm", Locale.US).format(new Date(ts));
    }

    @NonNull
    private static String clip(@Nullable String s, int max) {
        if (s == null) return "";
        String t = s.trim();
        return t.length() <= max ? t : t.substring(0, max) + "…";
    }
}
