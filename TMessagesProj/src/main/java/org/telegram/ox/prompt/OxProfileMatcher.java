package org.telegram.ox.prompt;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.regex.Pattern;

/**
 * P3-2：Profile 四维匹配。
 *
 * <p>四维（P3-2 明确）：
 * <ol>
 *   <li>{@code provider} —— 服务商（openai / anthropic / gemini / custom）</li>
 *   <li>{@code modelPattern} —— 模型名模式（支持 {@code *} 通配）</li>
 *   <li>{@code reasoningLevel} —— 思考等级（low / medium / high / xhigh / max / auto）</li>
 *   <li>{@code source} —— 来源（chat / workflow / voice / tool）</li>
 * </ol>
 *
 * <p><b>回退链</b>（P3-2 明确）：匹配不到时 服务商默认 → 全局默认。
 *
 * <p><b>匹配规则</b>：四维全部命中才算匹配。空字段视为「任意」。
 * 多个 Profile 都匹配时，按 {@code priority} 升序取第一个（小的优先）。
 */
public final class OxProfileMatcher {

    private OxProfileMatcher() {}

    /** 来源：普通对话。 */
    public static final String SOURCE_CHAT = "chat";
    /** 来源：工作流。 */
    public static final String SOURCE_WORKFLOW = "workflow";
    /** 来源：语音。 */
    public static final String SOURCE_VOICE = "voice";
    /** 来源：工具调用。 */
    public static final String SOURCE_TOOL = "tool";

    /** 通配符（任意）。 */
    public static final String ANY = "*";

    /** 一条匹配规则。 */
    public static final class Rule {
        /** 绑定的 Profile id。 */
        @NonNull public String profileId = "";
        /** 服务商；空或 * = 任意。 */
        @NonNull public String provider = "";
        /** 模型名模式（支持 * 通配）；空或 * = 任意。 */
        @NonNull public String modelPattern = "";
        /** 思考等级；空或 * = 任意。 */
        @NonNull public String reasoningLevel = "";
        /** 来源；空或 * = 任意。 */
        @NonNull public String source = "";
        /** 优先级，小的先匹配。 */
        public int priority = 100;
        /** 这条规则是「服务商默认」吗（回退链第一级）。 */
        public boolean isProviderDefault;

        public Rule() {}

        public Rule(@NonNull String profileId) {
            this.profileId = profileId;
        }

        /** 四维都任意吗（= 全局默认）。 */
        public boolean isGlobalDefault() {
            return isAny(provider) && isAny(modelPattern)
                    && isAny(reasoningLevel) && isAny(source);
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("profile_id", profileId);
                o.put("provider", provider);
                o.put("model_pattern", modelPattern);
                o.put("reasoning_level", reasoningLevel);
                o.put("source", source);
                o.put("priority", priority);
                o.put("provider_default", isProviderDefault);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }

        @Nullable
        public static Rule fromJson(@Nullable JSONObject o) {
            if (o == null) return null;
            Rule r = new Rule();
            r.profileId = o.optString("profile_id", "");
            if (r.profileId.isEmpty()) return null;
            r.provider = o.optString("provider", "");
            r.modelPattern = o.optString("model_pattern", "");
            r.reasoningLevel = o.optString("reasoning_level", "");
            r.source = o.optString("source", "");
            r.priority = o.optInt("priority", 100);
            r.isProviderDefault = o.optBoolean("provider_default", false);
            return r;
        }
    }

    /** 当前上下文（四维的实际值）。 */
    public static final class Context {
        @NonNull public final String provider;
        @NonNull public final String model;
        @NonNull public final String reasoningLevel;
        @NonNull public final String source;

        public Context(@NonNull String provider, @NonNull String model,
                       @NonNull String reasoningLevel, @NonNull String source) {
            this.provider = provider;
            this.model = model;
            this.reasoningLevel = reasoningLevel;
            this.source = source;
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("provider", provider);
                o.put("model", model);
                o.put("reasoning_level", reasoningLevel);
                o.put("source", source);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }
    }

    /** 匹配结果。 */
    public static final class Match {
        /** 命中的 Profile id；null 表示没有可用 Profile。 */
        @Nullable public final String profileId;
        /** 命中的规则；null 表示用了全局默认。 */
        @Nullable public final Rule rule;
        /** 匹配层级：exact / provider_default / global_default / none。 */
        @NonNull public final String level;
        /** 说明（给 UI 显示）。 */
        @NonNull public final String reason;

        Match(@Nullable String profileId, @Nullable Rule rule,
              @NonNull String level, @NonNull String reason) {
            this.profileId = profileId;
            this.rule = rule;
            this.level = level;
            this.reason = reason;
        }

        /** 匹配到了吗。 */
        public boolean isMatched() {
            return profileId != null;
        }

        /** 是精确匹配吗（四维全命中）。 */
        public boolean isExact() {
            return "exact".equals(level);
        }

        /** 用了回退吗。 */
        public boolean isFallback() {
            return "provider_default".equals(level) || "global_default".equals(level);
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("profile_id", profileId == null ? "" : profileId);
                o.put("level", level);
                o.put("reason", reason);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }
    }

    // ---------- 匹配 ----------

    /** 字段是「任意」吗。 */
    public static boolean isAny(@Nullable String v) {
        return v == null || v.trim().isEmpty() || ANY.equals(v.trim());
    }

    /**
     * 模型名匹配（支持 {@code *} 通配）。
     *
     * <p>{@code gpt-*} 匹配 {@code gpt-4} / {@code gpt-4o}；
     * {@code *-turbo} 匹配 {@code gpt-3.5-turbo}。
     */
    public static boolean matchModel(@Nullable String pattern, @Nullable String model) {
        if (isAny(pattern)) return true;
        if (model == null) return false;
        String p = pattern.trim().toLowerCase(Locale.US);
        String m = model.trim().toLowerCase(Locale.US);
        if (!p.contains("*")) return p.equals(m);
        // 把 * 转成 .* 做正则
        StringBuilder regex = new StringBuilder();
        for (int i = 0; i < p.length(); i++) {
            char c = p.charAt(i);
            if (c == '*') regex.append(".*");
            else if ("\\.[]{}()+-^$|?".indexOf(c) >= 0) regex.append('\\').append(c);
            else regex.append(c);
        }
        try {
            return Pattern.compile("^" + regex + "$").matcher(m).matches();
        } catch (Throwable t) {
            return false;
        }
    }

    /** 一条规则能匹配上下文吗（四维全命中）。 */
    public static boolean matches(@NonNull Rule rule, @NonNull Context ctx) {
        if (!isAny(rule.provider)
                && !rule.provider.trim().equalsIgnoreCase(ctx.provider)) {
            return false;
        }
        if (!matchModel(rule.modelPattern, ctx.model)) return false;
        if (!isAny(rule.reasoningLevel)
                && !rule.reasoningLevel.trim().equalsIgnoreCase(ctx.reasoningLevel)) {
            return false;
        }
        if (!isAny(rule.source)
                && !rule.source.trim().equalsIgnoreCase(ctx.source)) {
            return false;
        }
        return true;
    }

    /**
     * 在规则列表里找匹配的 Profile。
     *
     * <p>回退链（P3-2）：
     * <ol>
     *   <li><b>exact</b> —— 四维全命中的规则，按 priority 升序取第一个</li>
     *   <li><b>provider_default</b> —— 同服务商的默认规则</li>
     *   <li><b>global_default</b> —— 四维都任意的规则</li>
     *   <li><b>none</b> —— 都没有</li>
     * </ol>
     */
    @NonNull
    public static Match find(@NonNull List<Rule> rules, @NonNull Context ctx) {
        // 1. 精确匹配（排除 provider_default 和 global_default）
        List<Rule> exact = new ArrayList<>();
        for (Rule r : rules) {
            if (r.isProviderDefault || r.isGlobalDefault()) continue;
            if (matches(r, ctx)) exact.add(r);
        }
        if (!exact.isEmpty()) {
            Collections.sort(exact, (a, b) -> Integer.compare(a.priority, b.priority));
            Rule hit = exact.get(0);
            return new Match(hit.profileId, hit, "exact",
                    "四维命中：" + describe(hit));
        }

        // 2. 服务商默认
        List<Rule> providerDefaults = new ArrayList<>();
        for (Rule r : rules) {
            if (!r.isProviderDefault) continue;
            if (!isAny(r.provider)
                    && !r.provider.trim().equalsIgnoreCase(ctx.provider)) continue;
            providerDefaults.add(r);
        }
        if (!providerDefaults.isEmpty()) {
            Collections.sort(providerDefaults,
                    (a, b) -> Integer.compare(a.priority, b.priority));
            Rule hit = providerDefaults.get(0);
            return new Match(hit.profileId, hit, "provider_default",
                    "服务商默认：" + ctx.provider);
        }

        // 3. 全局默认
        for (Rule r : rules) {
            if (r.isGlobalDefault()) {
                return new Match(r.profileId, r, "global_default", "全局默认");
            }
        }

        // 4. 都没有
        return new Match(null, null, "none", "没有可用的 Profile");
    }

    /** 规则的简短描述（给 UI）。 */
    @NonNull
    public static String describe(@NonNull Rule r) {
        StringBuilder sb = new StringBuilder();
        sb.append("provider=").append(isAny(r.provider) ? "任意" : r.provider);
        sb.append(" model=").append(isAny(r.modelPattern) ? "任意" : r.modelPattern);
        sb.append(" reasoning=").append(isAny(r.reasoningLevel) ? "任意" : r.reasoningLevel);
        sb.append(" source=").append(isAny(r.source) ? "任意" : r.source);
        return sb.toString();
    }

    // ---------- 规则集合 ----------

    /** 规则集合（可存可导）。 */
    public static final class RuleSet {
        @NonNull public final List<Rule> rules = new ArrayList<>();

        public void add(@NonNull Rule r) {
            rules.add(r);
        }

        /** 按 priority 排序后返回。 */
        @NonNull
        public List<Rule> sorted() {
            List<Rule> out = new ArrayList<>(rules);
            Collections.sort(out, (a, b) -> Integer.compare(a.priority, b.priority));
            return out;
        }

        /** 按 profileId 找规则。 */
        @Nullable
        public Rule findByProfileId(@NonNull String profileId) {
            for (Rule r : rules) {
                if (profileId.equals(r.profileId)) return r;
            }
            return null;
        }

        /** 删一条。 */
        public boolean remove(@NonNull String profileId) {
            return rules.removeIf(r -> profileId.equals(r.profileId));
        }

        @NonNull
        public org.json.JSONArray toJson() {
            org.json.JSONArray arr = new org.json.JSONArray();
            for (Rule r : sorted()) arr.put(r.toJson());
            return arr;
        }

        @NonNull
        public static RuleSet fromJson(@Nullable org.json.JSONArray arr) {
            RuleSet set = new RuleSet();
            if (arr == null) return set;
            for (int i = 0; i < arr.length(); i++) {
                Rule r = Rule.fromJson(arr.optJSONObject(i));
                if (r != null) set.rules.add(r);
            }
            return set;
        }

        public int size() {
            return rules.size();
        }
    }

    /** 空规则集。 */
    @NonNull
    public static RuleSet emptyRuleSet() {
        return new RuleSet();
    }

    /** 只读 Map 视图（诊断用）。 */
    @NonNull
    public static Map<String, String> describeAll(@NonNull List<Rule> rules) {
        Map<String, String> out = new LinkedHashMap<>();
        for (Rule r : rules) {
            out.put(r.profileId, describe(r) + " priority=" + r.priority);
        }
        return Collections.unmodifiableMap(out);
    }
}
