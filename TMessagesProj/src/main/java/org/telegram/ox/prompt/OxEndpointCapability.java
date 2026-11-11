package org.telegram.ox.prompt;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

/**
 * P3-4：端点能力表。
 *
 * <p>记录：是否支持 {@code system} / {@code developer} / {@code tools} / 流式 /
 * 最大上下文。
 *
 * <p><b>能力未知时用最保守组合</b>（P3-4 明确）：
 * 不支持 system、不支持 developer、不支持 tools、不支持流式、上下文 4096。
 * 降级决定写日志。
 */
public final class OxEndpointCapability {

    private OxEndpointCapability() {}

    /** 保守默认上下文（能力未知时）。 */
    public static final int CONSERVATIVE_CONTEXT = 4096;

    /** 一个端点的能力。 */
    public static final class Capability {
        public final boolean supportsSystem;
        public final boolean supportsDeveloper;
        public final boolean supportsTools;
        public final boolean supportsStreaming;
        /** 最大上下文（token）；≤0 表示未知。 */
        public final int maxContext;
        /** 能力是探测出来的还是猜的。 */
        public final boolean probed;

        public Capability(boolean supportsSystem, boolean supportsDeveloper,
                          boolean supportsTools, boolean supportsStreaming,
                          int maxContext, boolean probed) {
            this.supportsSystem = supportsSystem;
            this.supportsDeveloper = supportsDeveloper;
            this.supportsTools = supportsTools;
            this.supportsStreaming = supportsStreaming;
            this.maxContext = maxContext > 0 ? maxContext : CONSERVATIVE_CONTEXT;
            this.probed = probed;
        }

        /** 保守组合（能力未知）。 */
        @NonNull
        public static Capability conservative() {
            return new Capability(false, false, false, false,
                    CONSERVATIVE_CONTEXT, false);
        }

        /** 全能力（OpenAI 兼容端点）。 */
        @NonNull
        public static Capability full() {
            return new Capability(true, false, true, true, 128000, true);
        }

        /** 只有 user role（最简端点）。 */
        @NonNull
        public static Capability userOnly() {
            return new Capability(false, false, false, false, 8192, true);
        }

        /** 支持 developer role（OpenAI o1 系列）。 */
        @NonNull
        public static Capability developer() {
            return new Capability(true, true, true, true, 200000, true);
        }

        /** 实际生效的 system role 是什么。 */
        @NonNull
        public String effectiveSystemRole() {
            if (supportsSystem) return "system";
            if (supportsDeveloper) return "developer";
            return "user";
        }

        /** 降级说明（给日志）。 */
        @NonNull
        public String degradeNote() {
            if (supportsSystem && supportsDeveloper && supportsTools && supportsStreaming) {
                return "";
            }
            StringBuilder sb = new StringBuilder();
            if (!supportsSystem) sb.append("无 system role，降级为 ")
                    .append(effectiveSystemRole()).append("；");
            if (!supportsDeveloper && supportsSystem) {
                // 有 system 没 developer 不算降级
            }
            if (!supportsTools) sb.append("无 tools；");
            if (!supportsStreaming) sb.append("无流式；");
            if (!probed) sb.append("能力未探测，用保守组合；");
            return sb.toString();
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("supports_system", supportsSystem);
                o.put("supports_developer", supportsDeveloper);
                o.put("supports_tools", supportsTools);
                o.put("supports_streaming", supportsStreaming);
                o.put("max_context", maxContext);
                o.put("probed", probed);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }

        @Nullable
        public static Capability fromJson(@Nullable JSONObject o) {
            if (o == null) return null;
            return new Capability(
                    o.optBoolean("supports_system", false),
                    o.optBoolean("supports_developer", false),
                    o.optBoolean("supports_tools", false),
                    o.optBoolean("supports_streaming", false),
                    o.optInt("max_context", CONSERVATIVE_CONTEXT),
                    o.optBoolean("probed", false));
        }
    }

    /**
     * 按 provider id 猜能力（探测前的初值）。
     *
     * <p>猜的结果 {@code probed=false}，真探测后要更新。
     */
    @NonNull
    public static Capability guessFor(@Nullable String providerId) {
        if (providerId == null) return Capability.conservative();
        String p = providerId.trim().toLowerCase(java.util.Locale.US);
        switch (p) {
            case "openai":
            case "openai-responses":
                return new Capability(true, true, true, true, 128000, false);
            case "anthropic":
                return new Capability(true, false, true, true, 200000, false);
            case "gemini":
                return new Capability(true, false, true, true, 1000000, false);
            case "custom":
            default:
                return Capability.conservative();
        }
    }

    /**
     * 三种能力组合（P3-4 验收：单测覆盖三种能力组合）。
     *
     * <ol>
     *   <li>{@code full} —— 全支持（system + tools + 流式）</li>
     *   <li>{@code userOnly} —— 只有 user role</li>
     *   <li>{@code conservative} —— 能力未知</li>
     * </ol>
     */
    @NonNull
    public static Capability[] threeCombinations() {
        return new Capability[]{
                Capability.full(),
                Capability.userOnly(),
                Capability.conservative(),
        };
    }

    /** 组合的名字（给测试和日志）。 */
    @NonNull
    public static String nameOf(@NonNull Capability c) {
        if (c.supportsSystem && c.supportsTools && c.supportsStreaming) return "full";
        if (!c.supportsSystem && !c.supportsTools && !c.supportsStreaming
                && c.maxContext == 8192) return "userOnly";
        if (!c.probed && !c.supportsSystem) return "conservative";
        return "custom";
    }
}
