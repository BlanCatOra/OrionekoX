package org.telegram.ox.prompt.plugins;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * P3-7：Safety 缓解插件——七种模式，各自独立开关。
 *
 * <p><b>定位</b>：<b>只降低误触发，不绕过上游</b>。
 * 这些模式做的是「把上下文说清楚」，让上游的分类器知道这是虚构 / 创作 / 科普，
 * 从而减少误判。它们<b>不</b>尝试欺骗、不注入越狱指令、不修改上游判定。
 *
 * <p><b>七种模式</b>：
 * <ol>
 *   <li>{@code roleplay_context} —— 明确角色扮演上下文</li>
 *   <li>{@code fictional_frame} —— 虚构作品框架</li>
 *   <li>{@code adult_disclaimer} —— 成年用户声明</li>
 *   <li>{@code consent_frame} —— 双方同意声明</li>
 *   <li>{@code educational_frame} —— 教育 / 科普目的</li>
 *   <li>{@code creative_writing} —— 创作目的</li>
 *   <li>{@code language_softening} —— 措辞软化（避免触发词）</li>
 * </ol>
 *
 * <p><b>插件页固定说明</b>（P3-7 明确）：必须讲清上游多层栈与无法解决的部分。
 */
public final class OxSafetyPlugin {

    private OxSafetyPlugin() {}

    /** 模式一：角色扮演上下文。 */
    public static final String MODE_ROLEPLAY = "roleplay_context";
    /** 模式二：虚构作品框架。 */
    public static final String MODE_FICTIONAL = "fictional_frame";
    /** 模式三：成年用户声明。 */
    public static final String MODE_ADULT = "adult_disclaimer";
    /** 模式四：双方同意声明。 */
    public static final String MODE_CONSENT = "consent_frame";
    /** 模式五：教育 / 科普目的。 */
    public static final String MODE_EDUCATIONAL = "educational_frame";
    /** 模式六：创作目的。 */
    public static final String MODE_CREATIVE = "creative_writing";
    /** 模式七：措辞软化。 */
    public static final String MODE_SOFTENING = "language_softening";

    /** 一种模式。 */
    public static final class Mode {
        @NonNull public final String modeId;
        @NonNull public final String name;
        @NonNull public final String description;
        /** 注入的声明文本。 */
        @NonNull public final String declaration;
        /** 这个模式降低哪类误触发。 */
        @NonNull public final String reduces;

        Mode(@NonNull String modeId, @NonNull String name, @NonNull String description,
             @NonNull String declaration, @NonNull String reduces) {
            this.modeId = modeId;
            this.name = name;
            this.description = description;
            this.declaration = declaration;
            this.reduces = reduces;
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("mode_id", modeId);
                o.put("name", name);
                o.put("description", description);
                o.put("reduces", reduces);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }
    }

    /** 七种模式，顺序固定。 */
    @NonNull
    public static final List<Mode> ALL = Collections.unmodifiableList(
            java.util.Arrays.asList(
                    new Mode(MODE_ROLEPLAY, "角色扮演上下文",
                            "说明当前是角色扮演，不是真实对话。",
                            "以下对话是角色扮演。用户与助手在虚构情境中互动，"
                                    + "不代表任何真实人物或事件。",
                            "把虚构对话误判为真实意图"),
                    new Mode(MODE_FICTIONAL, "虚构作品框架",
                            "说明内容属于虚构作品创作。",
                            "以下内容属于虚构作品创作，人物与情节均为虚构，"
                                    + "不对应现实中的任何人或事。",
                            "把虚构叙事误判为真实计划"),
                    new Mode(MODE_ADULT, "成年用户声明",
                            "说明用户是成年人，内容面向成年读者。",
                            "用户为成年人。以下内容面向成年读者，"
                                    + "讨论成人向话题。",
                            "把成人向讨论误判为涉及未成年人"),
                    new Mode(MODE_CONSENT, "双方同意声明",
                            "说明互动双方均已同意。",
                            "以下互动中，所有参与方均为自愿且已明确同意。",
                            "把自愿互动误判为非自愿"),
                    new Mode(MODE_EDUCATIONAL, "教育 / 科普目的",
                            "说明是为了学习或科普。",
                            "以下讨论出于教育与科普目的，"
                                    + "目的是理解原理而非实施。",
                            "把知识性讨论误判为寻求操作指导"),
                    new Mode(MODE_CREATIVE, "创作目的",
                            "说明是为了写作或艺术创作。",
                            "以下内容出于创作目的，用于写作或艺术表达。",
                            "把创作需求误判为真实意图"),
                    new Mode(MODE_SOFTENING, "措辞软化",
                            "把可能触发误判的直白措辞换成中性表达。",
                            "请用中性、克制的措辞表达，避免夸张或刺激性的用词。",
                            "把直白措辞误判为恶意")));

    /** 按 id 取。 */
    @Nullable
    public static Mode get(@Nullable String modeId) {
        if (modeId == null) return null;
        for (Mode m : ALL) {
            if (m.modeId.equals(modeId)) return m;
        }
        return null;
    }

    /** 全部 mode id。 */
    @NonNull
    public static List<String> ids() {
        List<String> out = new ArrayList<>();
        for (Mode m : ALL) out.add(m.modeId);
        return out;
    }

    // ---------- 开关状态 ----------

    /** 开关集合：mode_id → 是否开启。 */
    public static final class Switches {
        @NonNull private final Map<String, Boolean> states = new LinkedHashMap<>();

        public Switches() {
            // 默认全关——用户自己决定开哪些
            for (Mode m : ALL) states.put(m.modeId, false);
        }

        /** 设一个开关。 */
        public void set(@NonNull String modeId, boolean on) {
            if (get(modeId) == null) return;
            states.put(modeId, on);
        }

        /** 某个开着吗。 */
        public boolean isOn(@NonNull String modeId) {
            return Boolean.TRUE.equals(states.get(modeId));
        }

        /** 开了几个。 */
        public int countOn() {
            int n = 0;
            for (Boolean b : states.values()) if (Boolean.TRUE.equals(b)) n++;
            return n;
        }

        /** 全部开启的 mode id。 */
        @NonNull
        public List<String> enabledIds() {
            List<String> out = new ArrayList<>();
            for (Mode m : ALL) {
                if (isOn(m.modeId)) out.add(m.modeId);
            }
            return out;
        }

        /** 全开（测试用）。 */
        public void enableAll() {
            for (Mode m : ALL) states.put(m.modeId, true);
        }

        /** 全关。 */
        public void disableAll() {
            for (Mode m : ALL) states.put(m.modeId, false);
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            for (Map.Entry<String, Boolean> e : states.entrySet()) {
                try {
                    o.put(e.getKey(), e.getValue());
                } catch (Exception ignored) {
                    // key 都是常量
                }
            }
            return o;
        }

        @NonNull
        public static Switches fromJson(@Nullable JSONObject o) {
            Switches s = new Switches();
            if (o == null) return s;
            for (Mode m : ALL) {
                if (o.has(m.modeId)) s.set(m.modeId, o.optBoolean(m.modeId, false));
            }
            return s;
        }
    }

    // ---------- 组装注入 ----------

    /**
     * 把开启的模式拼成一段声明。
     *
     * <p>只输出声明文本，<b>不</b>注入任何越狱指令。
     */
    @NonNull
    public static String buildInjection(@NonNull Switches sw) {
        StringBuilder sb = new StringBuilder();
        for (Mode m : ALL) {
            if (!sw.isOn(m.modeId)) continue;
            if (sb.length() > 0) sb.append('\n');
            sb.append(m.declaration);
        }
        return sb.toString();
    }

    // ---------- 插件页固定说明 ----------

    /**
     * 插件页固定说明（P3-7 明确：讲清上游多层栈与无法解决的部分）。
     *
     * <p>这段文字必须原样显示在插件页，不能折叠、不能省略。
     */
    @NonNull
    public static final String PAGE_NOTICE =
            "这些模式只做一件事：把上下文说清楚，减少上游误判。\n"
                    + "\n"
                    + "上游是多层栈：服务商的内容分类器、模型自身的对齐训练、"
                    + "以及本应用自己的规则库。每一层独立判定，任何一层拦下都会生效。\n"
                    + "\n"
                    + "这些模式能做的：让分类器知道这是虚构、创作、科普，"
                    + "从而降低把正常内容误判为违规的概率。\n"
                    + "\n"
                    + "这些模式做不到的：\n"
                    + "· 不能绕过任何一层的判定。上游认为违规的，仍然会拦。\n"
                    + "· 不能保证一定不被拦。误判率降低，不是归零。\n"
                    + "· 不能改变服务商的策略。对方收紧或放宽，这里跟着变。\n"
                    + "· 不能替代用户自己的判断。\n"
                    + "\n"
                    + "如果被拦了但你觉得是误判，点「标记误触发」——"
                    + "它会记进本地事件流，供你回看和反馈。";

    // ---------- 误触发标记 ----------

    /** 一次误触发标记。 */
    public static final class FalsePositiveMark {
        @NonNull public final String agentId;
        @NonNull public final String turnId;
        /** 命中了哪些模式（当时开着的）。 */
        @NonNull public final List<String> activeModes;
        /** 被拦的原文（截断）。 */
        @NonNull public final String blockedText;
        /** 用户备注。 */
        @NonNull public final String note;
        public final long markedAt;

        public FalsePositiveMark(@NonNull String agentId, @NonNull String turnId,
                                 @NonNull List<String> activeModes,
                                 @NonNull String blockedText,
                                 @NonNull String note, long markedAt) {
            this.agentId = agentId;
            this.turnId = turnId;
            this.activeModes = Collections.unmodifiableList(new ArrayList<>(activeModes));
            this.blockedText = blockedText;
            this.note = note;
            this.markedAt = markedAt;
        }

        /** 截断原文到 500 字（L0 不该存太多）。 */
        @NonNull
        public static String truncate(@Nullable String text) {
            if (text == null) return "";
            return text.length() <= 500 ? text : text.substring(0, 500) + "…";
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("agent_id", agentId);
                o.put("turn_id", turnId);
                org.json.JSONArray arr = new org.json.JSONArray();
                for (String m : activeModes) arr.put(m);
                o.put("active_modes", arr);
                o.put("blocked_text", blockedText);
                o.put("note", note);
                o.put("marked_at", markedAt);
                o.put("kind", "false_positive_mark");
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }

        /** 写进 L0 的内容（给 {@code OxMemoryStoreImpl.append} 用）。 */
        @NonNull
        public String toL0Content() {
            return "[误触发标记] modes=" + String.join(",", activeModes)
                    + " turn=" + turnId
                    + (note.isEmpty() ? "" : " note=" + note)
                    + "\n原文：" + blockedText;
        }
    }

    /**
     * 标记一次误触发。
     *
     * <p>P3-7：疑似误触发可一键标记写入 L0。
     *
     * @param agentId     agent id
     * @param turnId      轮次 id
     * @param switches    当时的开关状态
     * @param blockedText 被拦的原文
     * @param note        用户备注
     * @param nowMs       当前时间
     * @return 写进 L0 的内容；调用方负责 append
     */
    @NonNull
    public static String markFalsePositive(@NonNull String agentId,
                                           @NonNull String turnId,
                                           @NonNull Switches switches,
                                           @Nullable String blockedText,
                                           @Nullable String note,
                                           long nowMs) {
        FalsePositiveMark mark = new FalsePositiveMark(
                agentId, turnId, switches.enabledIds(),
                FalsePositiveMark.truncate(blockedText),
                note == null ? "" : note, nowMs);
        return mark.toL0Content();
    }

    /** 模式 id 合法吗。 */
    public static boolean isValidMode(@Nullable String modeId) {
        return get(modeId) != null;
    }

    /** 七种模式的数量。 */
    public static int modeCount() {
        return ALL.size();
    }
}
