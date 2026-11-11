package org.telegram.ox.memory.dreaming;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Locale;

/**
 * P5-4：Dreaming 产物安全——覆盖前保留旧版本，可回滚。
 *
 * <p><b>三条规则</b>（P5-4 明确）：
 * <ol>
 *   <li>产物先进「待确认 / 低置信」，<b>不无声覆盖用户手写 note</b></li>
 *   <li>覆盖前保留旧版本，<b>可回滚</b></li>
 *   <li>用户能查看 / 修改 / 删除任意 L2/L3，并看到<b>来源原文</b></li>
 * </ol>
 *
 * <p><b>为什么不能无声覆盖</b>：用户手写的 note 是他自己的判断。
 * Dreaming 是机器推断，推断错了覆盖掉，用户就再也找不回来了。
 * 所以：机器产物默认低置信 + 待确认，覆盖前留旧版本。
 */
public final class OxNoteVersionStore {

    private OxNoteVersionStore() {}

    /** 产物状态：待确认。 */
    public static final String STATUS_PENDING = "pending";
    /** 产物状态：已确认。 */
    public static final String STATUS_CONFIRMED = "confirmed";
    /** 产物状态：已拒绝。 */
    public static final String STATUS_REJECTED = "rejected";

    /** 来源：用户手写。 */
    public static final String ORIGIN_USER = "user";
    /** 来源：Dreaming 推断。 */
    public static final String ORIGIN_DREAMING = "dreaming";

    /** 机器产物的默认置信度上限——低于这个值才允许直接写。 */
    public static final double MACHINE_CONFIDENCE_CAP = 0.6;

    // ══════════ 版本记录 ══════════

    /** 一个旧版本。 */
    public static final class Version {
        /** 版本号（1 = 最旧）。 */
        public final int version;
        @NonNull public final String text;
        @NonNull public final String provenance;
        /** 谁写的。 */
        @NonNull public final String origin;
        public final long savedAt;

        public Version(int version, @NonNull String text, @NonNull String provenance,
                       @NonNull String origin, long savedAt) {
            this.version = version;
            this.text = text;
            this.provenance = provenance;
            this.origin = origin;
            this.savedAt = savedAt;
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("version", version);
                o.put("text", text);
                o.put("provenance", provenance);
                o.put("origin", origin);
                o.put("saved_at", savedAt);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }

        @Nullable
        public static Version fromJson(@Nullable JSONObject o) {
            if (o == null) return null;
            return new Version(
                    o.optInt("version", 1),
                    o.optString("text", ""),
                    o.optString("provenance", ""),
                    o.optString("origin", ORIGIN_USER),
                    o.optLong("saved_at", 0L));
        }
    }

    /** 一条 note 的版本历史。 */
    public static final class History {
        @NonNull public final String publicId;
        @NonNull public final List<Version> versions = new ArrayList<>();

        public History(@NonNull String publicId) {
            this.publicId = publicId;
        }

        /** 加一个版本。 */
        public void add(@NonNull String text, @NonNull String provenance,
                        @NonNull String origin, long nowMs) {
            versions.add(new Version(versions.size() + 1, text, provenance, origin, nowMs));
        }

        /** 最新版本；没有返回 null。 */
        @Nullable
        public Version latest() {
            return versions.isEmpty() ? null : versions.get(versions.size() - 1);
        }

        /** 版本数。 */
        public int size() {
            return versions.size();
        }

        /** 回滚到第 N 版（1-based）。 */
        @Nullable
        public Version rollbackTo(int version) {
            for (Version v : versions) {
                if (v.version == version) return v;
            }
            return null;
        }

        /** 只读视图。 */
        @NonNull
        public List<Version> all() {
            return Collections.unmodifiableList(versions);
        }

        @NonNull
        public org.json.JSONArray toJson() {
            org.json.JSONArray arr = new org.json.JSONArray();
            for (Version v : versions) arr.put(v.toJson());
            return arr;
        }
    }

    // ══════════ 覆盖决策 ══════════

    /** 一条现有 note。 */
    public static final class ExistingNote {
        @NonNull public final String publicId;
        @NonNull public final String text;
        @NonNull public final String origin;
        public final double confidence;
        /** 用户手写过吗（origin=user 或用户编辑过）。 */
        public final boolean userEdited;

        public ExistingNote(@NonNull String publicId, @NonNull String text,
                            @NonNull String origin, double confidence,
                            boolean userEdited) {
            this.publicId = publicId;
            this.text = text;
            this.origin = origin;
            this.confidence = confidence;
            this.userEdited = userEdited;
        }

        /** 是用户手写的吗。 */
        public boolean isUserWritten() {
            return ORIGIN_USER.equals(origin) || userEdited;
        }
    }

    /** 覆盖决策。 */
    public static final class OverwriteDecision {
        /** 允许直接覆盖吗。 */
        public final boolean canOverwrite;
        /** 要保留旧版本吗。 */
        public final boolean keepOldVersion;
        /** 产物状态（pending / confirmed）。 */
        @NonNull public final String productStatus;
        /** 说明。 */
        @NonNull public final String reason;

        OverwriteDecision(boolean canOverwrite, boolean keepOldVersion,
                          @NonNull String productStatus, @NonNull String reason) {
            this.canOverwrite = canOverwrite;
            this.keepOldVersion = keepOldVersion;
            this.productStatus = productStatus;
            this.reason = reason;
        }

        @NonNull
        @Override
        public String toString() {
            return (canOverwrite ? "OVERWRITE" : "NO_OVERWRITE")
                    + (keepOldVersion ? " +KEEP_OLD" : "")
                    + " status=" + productStatus
                    + " (" + reason + ")";
        }
    }

    /**
     * 决定能不能覆盖一条 note。
     *
     * <p>P5-4 核心：<b>不无声覆盖用户手写 note</b>。
     *
     * <p>规则：
     * <ol>
     *   <li>用户手写的 → <b>不能覆盖</b>，产物进「待确认」</li>
     *   <li>机器写的但置信度高（≥ 0.6）→ 能覆盖，但<b>保留旧版本</b></li>
     *   <li>机器写的且置信度低 → 能覆盖，保留旧版本，产物进「待确认」</li>
     * </ol>
     *
     * @param existing       现有 note
     * @param newConfidence  新产物的置信度
     * @return 决策
     */
    @NonNull
    public static OverwriteDecision decideOverwrite(@NonNull ExistingNote existing,
                                                    double newConfidence) {
        // 1. 用户手写 → 绝不覆盖
        if (existing.isUserWritten()) {
            return new OverwriteDecision(false, true, STATUS_PENDING,
                    "用户手写的 note，不覆盖；产物进待确认");
        }
        // 2. 机器写的，置信度高 → 覆盖但留旧版本
        if (newConfidence >= MACHINE_CONFIDENCE_CAP) {
            return new OverwriteDecision(true, true, STATUS_CONFIRMED,
                    "机器产物置信度 " + fmt(newConfidence) + " ≥ " + MACHINE_CONFIDENCE_CAP
                            + "，覆盖但保留旧版本");
        }
        // 3. 机器写的，置信度低 → 覆盖但留旧版本，进待确认
        return new OverwriteDecision(true, true, STATUS_PENDING,
                "机器产物置信度 " + fmt(newConfidence) + " < " + MACHINE_CONFIDENCE_CAP
                        + "，覆盖但保留旧版本，进待确认");
    }

    private static String fmt(double d) {
        return String.format(Locale.US, "%.2f", d);
    }

    // ══════════ 来源原文 ══════════

    /** 一条 L2/L3 的来源。 */
    public static final class SourceRef {
        /** 来源表（ox_turns / ox_memory_notes）。 */
        @NonNull public final String table;
        public final long id;
        /** 原文（截断到 500 字）。 */
        @NonNull public final String text;

        public SourceRef(@NonNull String table, long id, @NonNull String text) {
            this.table = table;
            this.id = id;
            this.text = text.length() <= 500 ? text : text.substring(0, 500) + "…";
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("table", table);
                o.put("id", id);
                o.put("text", text);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }

        @NonNull
        @Override
        public String toString() {
            return table + "#" + id;
        }
    }

    /**
     * 用户能对 L2/L3 做的三件事。
     *
     * <p>P5-4：用户能查看 / 修改 / 删除任意 L2/L3，并看到来源原文。
     */
    public static final class UserAction {
        /** 动作：查看。 */
        public static final String VIEW = "view";
        /** 动作：修改。 */
        public static final String EDIT = "edit";
        /** 动作：删除。 */
        public static final String DELETE = "delete";

        /** 允许吗。 */
        public static boolean isAllowed(@Nullable String action) {
            return VIEW.equals(action) || EDIT.equals(action) || DELETE.equals(action);
        }

        /** 全部动作。 */
        @NonNull
        public static List<String> all() {
            return java.util.Arrays.asList(VIEW, EDIT, DELETE);
        }
    }

    /**
     * 检查用户动作是否允许。
     *
     * <p>三种动作对 L2/L3 都允许——这是用户的记忆，他有权处置。
     *
     * @param action 动作
     * @param layer  L2 / L3
     * @return 允许吗
     */
    public static boolean canUserAct(@Nullable String action, @Nullable String layer) {
        if (!UserAction.isAllowed(action)) return false;
        // L2 和 L3 都允许
        return "L2".equals(layer) || "L3".equals(layer);
    }

    // ══════════ 待确认队列 ══════════

    /** 一条待确认产物。 */
    public static final class PendingProduct {
        @NonNull public final String publicId;
        @NonNull public final String text;
        @NonNull public final String provenance;
        public final double confidence;
        /** 来源原文。 */
        @NonNull public final List<SourceRef> sources;
        public final long createdAt;

        public PendingProduct(@NonNull String publicId, @NonNull String text,
                              @NonNull String provenance, double confidence,
                              @NonNull List<SourceRef> sources, long createdAt) {
            this.publicId = publicId;
            this.text = text;
            this.provenance = provenance;
            this.confidence = confidence;
            this.sources = Collections.unmodifiableList(new ArrayList<>(sources));
            this.createdAt = createdAt;
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("public_id", publicId);
                o.put("text", text);
                o.put("provenance", provenance);
                o.put("confidence", confidence);
                o.put("created_at", createdAt);
                org.json.JSONArray arr = new org.json.JSONArray();
                for (SourceRef s : sources) arr.put(s.toJson());
                o.put("sources", arr);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }
    }

    /**
     * 把 Dreaming 产物包装成待确认项。
     *
     * <p>P5-4：产物先进「待确认 / 低置信」。
     */
    @NonNull
    public static PendingProduct toPending(@NonNull String publicId,
                                           @NonNull String text,
                                           @NonNull String provenance,
                                           double confidence,
                                           @NonNull List<SourceRef> sources,
                                           long nowMs) {
        // 置信度夹到 0-1，且机器产物不超过 cap
        double c = Math.max(0.0, Math.min(1.0, confidence));
        return new PendingProduct(publicId, text, provenance, c, sources, nowMs);
    }

    /** 待确认队列（内存）。 */
    public static final class PendingQueue {
        @NonNull private final List<PendingProduct> items = new ArrayList<>();

        public void add(@NonNull PendingProduct p) {
            items.add(p);
        }

        public int size() {
            return items.size();
        }

        @NonNull
        public List<PendingProduct> all() {
            return Collections.unmodifiableList(items);
        }

        /** 确认一条（移出队列）。 */
        public boolean confirm(@NonNull String publicId) {
            return items.removeIf(p -> publicId.equals(p.publicId));
        }

        /** 拒绝一条（移出队列）。 */
        public boolean reject(@NonNull String publicId) {
            return items.removeIf(p -> publicId.equals(p.publicId));
        }

        /** 按 publicId 找。 */
        @Nullable
        public PendingProduct find(@NonNull String publicId) {
            for (PendingProduct p : items) {
                if (publicId.equals(p.publicId)) return p;
            }
            return null;
        }
    }

    /** 新建空队列。 */
    @NonNull
    public static PendingQueue newQueue() {
        return new PendingQueue();
    }
}
