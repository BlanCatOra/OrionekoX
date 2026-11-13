package org.telegram.ox.ui.icon;

import android.content.Context;
import android.graphics.drawable.Drawable;
import android.util.TypedValue;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.OxProviderPreset;

import java.util.Arrays;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.Locale;
import java.util.Map;
import java.util.Set;

/**
 * Q5=A / M3.9 / M3.11：内置 Provider 与模型菜单矢量图标统一加载与深浅色可见性适配。
 *
 * <ul>
 *   <li>全部复用已打包的 {@code ox_provider_*.xml} 矢量资源，不捏造未核验商标，也不留空占位洞。</li>
 *   <li>针对填色为近黑单色的图标（moonshot / xai / opencode / ollama / novita / yi / generic），
 *       在深色表面自动着色为高对比亮色。</li>
 *   <li>模型 ID 只按**厂商自己的孩子前缀**或斜杠命名空间映射；托管平台（Groq、Together、
 *       Fireworks、SiliconFlow）上的别人的模型不会因为「服务器像」就被贴上厂商图标。</li>
 *   <li>未知模型、未知 provider 一律回退 {@link OxProviderPreset#CUSTOM} 的中性星标，
 *       既不空着也不猜。</li>
 * </ul>
 *
 * <p>M3.9 验收点：大小/对齐/主题一致、没有图标不留洞、不把名称相似当同一提供商。
 * 关键词表按「能被模型 ID 前缀唯一确定厂商」收录，含少量官方别名（chatglm→智谱、
 * 百川→baichuan、sonar→perplexity 等）。
 */
public final class OxProviderIcons {

    /** 矢量原图使用近黑单色填充，在深色面板上必须反色提亮才能看清的 preset id。 */
    private static final Set<String> DARK_MONOCHROME_IDS = new HashSet<>(Arrays.asList(
            "moonshot", "xai", "opencode", "opencode-local",
            "ollama", "novita", "yi", "opendesign", "custom"));

    /**
     * 模型 ID 前缀 → provider 预设 id。
     *
     * <p>只收录厂商自有前缀。刻意<b>不</b>收录 {@code llama-} / {@code mixtral-} 之外的
     * 平台托管模型：同一个 llama 模型可能挂在 Groq、Together、本地 Ollama 上，
     * 用厂商图标会指错地方。链接顺序有意义（前面的先匹配），因此更长的前缀要排在短前缀前面。
     */
    private static final Map<String, String> MODEL_PREFIXES = new LinkedHashMap<>();

    static {
        // Anthropic
        put("anthropic", "claude-");
        // DeepSeek
        put("deepseek", "deepseek-");
        // OpenAI
        put("openai", "gpt-");
        put("openai", "chatgpt-");
        put("openai", "o1-");
        put("openai", "o3-");
        put("openai", "o4-");
        put("openai", "gpt-oss-");
        // Google
        put("gemini", "gemini-");
        put("gemini", "gemma-");
        // 阿里通义
        put("qwen", "qwen-");
        put("qwen", "qwen2");
        put("qwen", "qwen3");
        put("qwen", "qwq-");
        // 月之暗面
        put("moonshot", "kimi-");
        put("moonshot", "moonshot-");
        // 智谱
        put("zhipu", "glm-");
        put("zhipu", "chatglm");
        // MiniMax
        put("minimax", "minimax-");
        put("minimax", "abab");
        // 阶跃星辰
        put("stepfun", "step-");
        // 零一万物
        put("yi", "yi-");
        // 百川
        put("baichuan", "baichuan");
        // xAI
        put("xai", "grok-");
        // Mistral 系
        put("mistral", "mistral-");
        put("mistral", "codestral-");
        put("mistral", "ministral-");
        put("mistral", "magistral-");
        put("mistral", "pixtral-");
        // Perplexity
        put("perplexity", "sonar");
        // Cohere
        put("cohere", "command-");
        put("cohere", "embed-english");
        put("cohere", "embed-multilingual");
    }

    private static void put(String presetId, String prefix) {
        MODEL_PREFIXES.put(prefix, presetId);
    }

    /** providerId 的官方别名 → 预设 id（配置里历史遗留写法按此归并）。 */
    private static final Map<String, String> PROVIDER_ALIASES = new LinkedHashMap<>();

    static {
        PROVIDER_ALIASES.put("google", "gemini");
        PROVIDER_ALIASES.put("googleai", "gemini");
        PROVIDER_ALIASES.put("google-ai", "gemini");
        PROVIDER_ALIASES.put("z-ai", "zhipu");
        PROVIDER_ALIASES.put("zai", "zhipu");
        PROVIDER_ALIASES.put("zhipuai", "zhipu");
        PROVIDER_ALIASES.put("bigmodel", "zhipu");
        PROVIDER_ALIASES.put("moonshotai", "moonshot");
        PROVIDER_ALIASES.put("x-ai", "xai");
        PROVIDER_ALIASES.put("minimaxai", "minimax");
        PROVIDER_ALIASES.put("command-code", "commandcode");
        PROVIDER_ALIASES.put("open-code", "opencode");
        PROVIDER_ALIASES.put("together-ai", "together");
        PROVIDER_ALIASES.put("fireworks-ai", "fireworks");
        PROVIDER_ALIASES.put("perplexity-ai", "perplexity");
        PROVIDER_ALIASES.put("silicon-flow", "siliconflow");
    }

    private OxProviderIcons() {}

    /** 判断某 preset 是否属于深色表面需反色提亮的单色矢量。 */
    public static boolean needsLightTintOnDark(@Nullable String presetId) {
        return presetId != null && DARK_MONOCHROME_IDS.contains(presetId);
    }

    /** providerId（含历史别名）→ 预设；未知回退自定义星标。 */
    @NonNull
    public static OxProviderPreset presetForProviderId(@Nullable String providerId) {
        if (providerId == null || providerId.trim().isEmpty()) return OxProviderPreset.CUSTOM;
        String id = providerId.trim().toLowerCase(Locale.ROOT);
        String alias = PROVIDER_ALIASES.get(id);
        if (alias != null) {
            OxProviderPreset aliased = OxProviderPreset.byId(alias);
            if (aliased != OxProviderPreset.CUSTOM) return aliased;
        }
        return OxProviderPreset.byId(id);
    }

    /**
     * 按模型 ID（及可选的回退 providerId）精确解析对应 Provider 预设；
     * 未知时不猜测相似词，回退通用预设。
     */
    @NonNull
    public static OxProviderPreset presetForModel(@Nullable String modelId,
                                                  @Nullable String fallbackProviderId) {
        if (modelId != null && !modelId.trim().isEmpty()) {
            String m = modelId.trim().toLowerCase(Locale.ROOT);
            int slash = m.indexOf('/');
            String ns = slash > 0 ? m.substring(0, slash) : "";
            String leaf = slash >= 0 ? m.substring(slash + 1) : m;

            // 命名空间优先：deepseek/deepseek-v4、anthropic/claude-…、zai-org/GLM-…
            OxProviderPreset byNamespace = presetForProviderId(ns);
            if (byNamespace != OxProviderPreset.CUSTOM) return byNamespace;

            for (Map.Entry<String, String> e : MODEL_PREFIXES.entrySet()) {
                if (leaf.startsWith(e.getKey())) {
                    OxProviderPreset preset = presetForProviderId(e.getValue());
                    if (preset != OxProviderPreset.CUSTOM) return preset;
                }
            }
            // 精确的纯厂商名（模型字段里直接写 "deepseek" / "claude" / "gemini"）
            OxProviderPreset exact = presetForProviderId(leaf);
            if (exact != OxProviderPreset.CUSTOM) return exact;
        }
        if (fallbackProviderId != null && !fallbackProviderId.trim().isEmpty()) {
            return presetForProviderId(fallbackProviderId.trim());
        }
        return OxProviderPreset.CUSTOM;
    }

    /** 加载指定预设图标并按面板深浅色做可读着色与固定 dp 边界。 */
    @Nullable
    public static Drawable loadPresetIcon(@NonNull Context context,
                                          @NonNull OxProviderPreset preset,
                                          boolean darkSurface,
                                          float sizeDp) {
        try {
            if (preset.iconRes == 0) return null;
            Drawable raw = context.getDrawable(preset.iconRes);
            if (raw == null) return null;
            Drawable d = raw.mutate();
            if (darkSurface && needsLightTintOnDark(preset.id)) {
                d.setTint("custom".equals(preset.id) ? 0xFFA6B0AC : 0xFFF2F5F4);
            } else if (!darkSurface && "custom".equals(preset.id)) {
                d.setTint(0xFF5A645E);
            }
            int px = Math.round(TypedValue.applyDimension(
                    TypedValue.COMPLEX_UNIT_DIP, sizeDp,
                    context.getResources().getDisplayMetrics()));
            d.setBounds(0, 0, px, px);
            return d;
        } catch (Throwable ignored) {
            return null;
        }
    }

    @Nullable
    public static Drawable loadModelIcon(@NonNull Context context,
                                         @Nullable String modelId,
                                         @Nullable String fallbackProviderId,
                                         boolean darkSurface,
                                         float sizeDp) {
        OxProviderPreset preset = presetForModel(modelId, fallbackProviderId);
        return loadPresetIcon(context, preset, darkSurface, sizeDp);
    }
}
