package org.telegram.ox.ui.icon;

import android.content.Context;
import android.graphics.drawable.Drawable;
import android.util.TypedValue;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.OxProviderPreset;

import java.util.Arrays;
import java.util.HashSet;
import java.util.Locale;
import java.util.Set;

/**
 * Q5=A / M3.9 / M3.11：内置 Provider 与模型菜单矢量图标统一加载与深浅色可见性适配。
 *
 * <ul>
 *   <li>全部复用已打包的 {@code ox_provider_*.xml} 矢量资源，不捏造未核验商标，也不留空占位洞。</li>
 *   <li>针对填色为近黑单色的图标（moonshot / xai / opencode / ollama / novita / yi / generic），在深色表面自动着色为高对比亮色。</li>
 *   <li>模型 ID 仅按明确厂商前缀或斜杠命名空间映射，未知模型统一回退 {@link OxProviderPreset#CUSTOM} 中性星标。</li>
 * </ul>
 */
public final class OxProviderIcons {

    /** 矢量原图使用近黑单色填充，在深色面板上必须反色提亮才能看清的 preset id。 */
    private static final Set<String> DARK_MONOCHROME_IDS = new HashSet<>(Arrays.asList(
            "moonshot", "xai", "opencode", "opencode-local",
            "ollama", "novita", "yi", "opendesign", "custom"
    ));

    private OxProviderIcons() {}

    /** 判断某 preset 是否属于深色表面需反色提亮的单色矢量。 */
    public static boolean needsLightTintOnDark(@Nullable String presetId) {
        return presetId != null && DARK_MONOCHROME_IDS.contains(presetId);
    }

    /**
     * 按模型 ID（及可选的回退 providerId）精确解析对应 Provider 预设；未知时不猜测相似词，回退通用预设。
     */
    @NonNull
    public static OxProviderPreset presetForModel(@Nullable String modelId,
                                                  @Nullable String fallbackProviderId) {
        if (modelId != null && !modelId.trim().isEmpty()) {
            String m = modelId.trim().toLowerCase(Locale.ROOT);
            int slash = m.indexOf('/');
            String ns = slash > 0 ? m.substring(0, slash) : "";
            String leaf = slash >= 0 ? m.substring(slash + 1) : m;

            if ("anthropic".equals(ns) || leaf.startsWith("claude-") || leaf.equals("claude")) {
                return OxProviderPreset.byId("anthropic");
            }
            if ("deepseek".equals(ns) || leaf.startsWith("deepseek-") || leaf.equals("deepseek")) {
                return OxProviderPreset.byId("deepseek");
            }
            if ("openai".equals(ns) || leaf.startsWith("gpt-")
                    || leaf.startsWith("o1-") || leaf.equals("o1")
                    || leaf.startsWith("o3-") || leaf.equals("o3")
                    || leaf.startsWith("o4-") || leaf.equals("o4")
                    || leaf.startsWith("chatgpt-")) {
                return OxProviderPreset.byId("openai");
            }
            if ("google".equals(ns) || leaf.startsWith("gemini-") || leaf.equals("gemini")) {
                return OxProviderPreset.byId("gemini");
            }
            if ("qwen".equals(ns) || leaf.startsWith("qwen-") || leaf.startsWith("qwen2")
                    || leaf.startsWith("qwen3") || leaf.startsWith("qwq-")) {
                return OxProviderPreset.byId("qwen");
            }
            if ("moonshotai".equals(ns) || leaf.startsWith("kimi-") || leaf.startsWith("moonshot-")) {
                return OxProviderPreset.byId("moonshot");
            }
            if ("z-ai".equals(ns) || leaf.startsWith("glm-")) {
                return OxProviderPreset.byId("zhipu");
            }
            if ("x-ai".equals(ns) || leaf.startsWith("grok-")) {
                return OxProviderPreset.byId("xai");
            }
            if ("mistralai".equals(ns) || leaf.startsWith("mistral-")
                    || leaf.startsWith("codestral-") || leaf.startsWith("ministral-")) {
                return OxProviderPreset.byId("mistral");
            }
            if (leaf.startsWith("step-")) {
                return OxProviderPreset.byId("stepfun");
            }
            if (leaf.startsWith("yi-")) {
                return OxProviderPreset.byId("yi");
            }
            if (leaf.startsWith("abab") || leaf.startsWith("minimax-")) {
                return OxProviderPreset.byId("minimax");
            }
            if ("cohere".equals(ns) || leaf.startsWith("command-r")) {
                return OxProviderPreset.byId("cohere");
            }
        }
        if (fallbackProviderId != null && !fallbackProviderId.trim().isEmpty()) {
            return OxProviderPreset.byId(fallbackProviderId.trim());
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
