package org.telegram.ox.provider;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.Map;

/**
 * L-06：provider 注册表。
 *
 * <p>加新 provider 只需两步：写一个 {@link Provider} 实现，在
 * {@link #REGISTRY} 里注册一行。调用方通过 {@link #create(String)} 拿实例，
 * 不用改任何 switch。
 *
 * <p>{@code apiStyle} 的取值和 Chatbox 对齐：
 * {@code openai} / {@code openai-responses} / {@code claude} / {@code gemini}。
 * 额外支持 {@code custom}（等同 openai，但语义上表示用户自建端点）。
 */
public final class ProviderRegistry {

    private ProviderRegistry() {}

    /** 默认 provider（未知 apiStyle 时用）。 */
    public static final String DEFAULT_ID = "openai";

    /** 全部注册的 provider，顺序固定。 */
    @NonNull
    public static final Map<String, Provider> REGISTRY = build();

    @NonNull
    private static Map<String, Provider> build() {
        Map<String, Provider> m = new LinkedHashMap<>();
        m.put("openai", new OpenAIProvider());
        m.put("openai-responses", new OpenAIResponsesProvider());
        m.put("claude", new AnthropicProvider());
        m.put("gemini", new GeminiProvider());
        // custom 等同 openai 协议，但语义上表示用户自建端点
        m.put("custom", new OpenAIProvider());
        return Collections.unmodifiableMap(m);
    }

    /**
     * 按 apiStyle 取 provider。
     *
     * <p>未知 apiStyle 回退到 {@link #DEFAULT_ID}，不抛异常——用户从旧版本
     * 导入的配置可能带未知值，不该因此崩掉。
     */
    @NonNull
    public static Provider create(@Nullable String apiStyle) {
        if (apiStyle == null || apiStyle.trim().isEmpty()) {
            return REGISTRY.get(DEFAULT_ID);
        }
        Provider p = REGISTRY.get(apiStyle.trim().toLowerCase(java.util.Locale.US));
        return p != null ? p : REGISTRY.get(DEFAULT_ID);
    }

    /**
     * 从 agent 的 providerId / apiStyle 推断。
     *
     * <p>{@code OxProviderPreset} 的 id 是 {@code anthropic} / {@code gemini} /
     * {@code openrouter} 这类厂商名，而 apiStyle 是协议名。这里做映射。
     */
    @NonNull
    public static Provider forProviderId(@Nullable String providerId) {
        if (providerId == null) return REGISTRY.get(DEFAULT_ID);
        switch (providerId.trim().toLowerCase(java.util.Locale.US)) {
            case "anthropic":
                return REGISTRY.get("claude");
            case "gemini":
            case "google":
                return REGISTRY.get("gemini");
            case "openai":
                return REGISTRY.get("openai");
            default:
                // openrouter / deepseek / 自建 —— 都走 OpenAI 兼容协议
                return REGISTRY.get("openai");
        }
    }

    /** 全部 apiStyle（给 UI 用）。 */
    @NonNull
    public static String[] allStyles() {
        return REGISTRY.keySet().toArray(new String[0]);
    }

    /** 某个 apiStyle 的显示名。 */
    @NonNull
    public static String displayNameOf(@Nullable String apiStyle) {
        return create(apiStyle).displayName();
    }
}
