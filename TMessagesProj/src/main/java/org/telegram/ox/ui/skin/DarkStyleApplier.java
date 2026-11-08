package org.telegram.ox.ui.skin;

import androidx.annotation.NonNull;

import org.json.JSONObject;

/**
 * 把深色风格套到皮肤上。
 *
 * <p>风格只改颜色令牌，不动布局和字号。每档覆盖的令牌不一样：
 * 纯黑和高对比要改背景和表面，深灰要改整套底色，高对比还要改文字和边框。
 *
 * <p>强调色（accent）不动：那是品牌色，换风格不该变。
 */
public final class DarkStyleApplier {

    private DarkStyleApplier() {
    }

    /**
     * 把风格套到皮肤文档上。
     *
     * <p>直接改 doc.tokens 里的 color 块，改完由调用方 setDocument。
     *
     * @param doc   皮肤文档
     * @param style 深色风格
     */
    public static void apply(@NonNull SkinDocument doc, @NonNull DarkStyle style) {
        if (style == DarkStyle.DEFAULT) return;

        JSONObject tokens = doc.tokens.optJSONObject("tokens");
        if (tokens == null) tokens = doc.tokens;
        JSONObject color = tokens.optJSONObject("color");
        if (color == null) return;

        try {
            switch (style) {
                case AMOLED:
                    applyAmoled(color);
                    break;
                case DIM:
                    applyDim(color);
                    break;
                case CONTRAST:
                    applyContrast(color);
                    break;
                case WARM:
                    applyWarm(color);
                    break;
                case COOL:
                    applyCool(color);
                    break;
                case NEUTRAL:
                    applyNeutral(color);
                    break;
                default:
                    break;
            }
        } catch (Throwable t) {
        org.telegram.ox.OxLog.w("DarkStyleApplier", "操作失败", t);
        }
    }

    /**
     * 纯黑 AMOLED。
     *
     * <p>背景纯 #000000，OLED 屏上像素真正熄灭。
     * 表面用极深灰拉开层级，不然卡片和背景糊在一起。
     */
    private static void applyAmoled(@NonNull JSONObject c) throws Exception {
        c.put("bg", "#000000");
        c.put("surface", "#0A0A0A");
        c.put("surfaceRaised", "#141414");
        c.put("surfaceSunken", "#000000");
        c.put("bubbleIn", "#0A0A0A");
        c.put("bubbleOut", "#1A2410");
        c.put("divider", "#1A1A1A");
        c.put("border", "#2A2A2A");
        c.put("borderStrong", "#4A4A4A");
        c.put("accentSoft", "#1E2A10");
    }

    /**
     * 深灰 Dim。
     *
     * <p>像 X 的 Dim：深蓝灰底，不是纯黑。
     * 长时间看不刺眼，卡片层级靠底色差就能分出来，不用描边。
     */
    private static void applyDim(@NonNull JSONObject c) throws Exception {
        c.put("bg", "#15202B");
        c.put("surface", "#1E2732");
        c.put("surfaceRaised", "#283340");
        c.put("surfaceSunken", "#101820");
        c.put("bubbleIn", "#1E2732");
        c.put("bubbleOut", "#2C3A1A");
        c.put("divider", "#2C3844");
        c.put("border", "#3A4552");
        c.put("borderStrong", "#5A6672");
        c.put("text", "#E7ECF0");
        c.put("textSecondary", "#A8B4C0");
        c.put("textTertiary", "#7A8794");
        c.put("accentSoft", "#2A3A18");
    }

    /**
     * 高对比。
     *
     * <p>纯黑底 + 纯白字 + 亮边框。
     * 给强光环境或视力不好的用户。边框 3:1 过 WCAG 图形元素门槛。
     */
    private static void applyContrast(@NonNull JSONObject c) throws Exception {
        c.put("bg", "#000000");
        c.put("surface", "#0D0D0D");
        c.put("surfaceRaised", "#1A1A1A");
        c.put("surfaceSunken", "#000000");
        c.put("bubbleIn", "#0D0D0D");
        c.put("bubbleOut", "#1F2E10");
        c.put("divider", "#3A3A3A");
        c.put("border", "#5A5A5A");
        c.put("borderStrong", "#8A8A8A");
        c.put("text", "#FFFFFF");
        c.put("textSecondary", "#D0D0D0");
        c.put("textTertiary", "#A0A0A0");
        c.put("accentSoft", "#243010");
    }

    /**
     * 暖夜。
     *
     * <p>深棕底，像纸质书在暗光下的颜色。蓝光少，睡前看不刺眼。
     */
    private static void applyWarm(@NonNull JSONObject c) throws Exception {
        c.put("bg", "#14100C");
        c.put("surface", "#1E1813");
        c.put("surfaceRaised", "#28201A");
        c.put("surfaceSunken", "#0E0B08");
        c.put("bubbleIn", "#1E1813");
        c.put("bubbleOut", "#2E2614");
        c.put("divider", "#2E2620");
        c.put("border", "#3E342C");
        c.put("borderStrong", "#5E5248");
        c.put("text", "#F0E6D8");
        c.put("textSecondary", "#B8AA98");
        c.put("textTertiary", "#8A7E70");
        c.put("accentSoft", "#2E2614");
    }

    /**
     * 冷夜。
     *
     * <p>深蓝底，像 Discord 的 Midnight。冷色调，白天在暗环境里看更清醒。
     */
    private static void applyCool(@NonNull JSONObject c) throws Exception {
        c.put("bg", "#0B1220");
        c.put("surface", "#141D2E");
        c.put("surfaceRaised", "#1E2A3E");
        c.put("surfaceSunken", "#070C16");
        c.put("bubbleIn", "#141D2E");
        c.put("bubbleOut", "#1E2E18");
        c.put("divider", "#243044");
        c.put("border", "#2E3C52");
        c.put("borderStrong", "#4A5C76");
        c.put("text", "#E4EAF2");
        c.put("textSecondary", "#A0AEC0");
        c.put("textTertiary", "#74849A");
        c.put("accentSoft", "#1E2E18");
    }

    /**
     * 灰调。
     *
     * <p>中性灰，不带色相。适合配任何强调色，不会跟品牌色打架。
     */
    private static void applyNeutral(@NonNull JSONObject c) throws Exception {
        c.put("bg", "#0E0E0E");
        c.put("surface", "#1A1A1A");
        c.put("surfaceRaised", "#262626");
        c.put("surfaceSunken", "#080808");
        c.put("bubbleIn", "#1A1A1A");
        c.put("bubbleOut", "#26261A");
        c.put("divider", "#2A2A2A");
        c.put("border", "#3A3A3A");
        c.put("borderStrong", "#5A5A5A");
        c.put("text", "#EDEDED");
        c.put("textSecondary", "#B0B0B0");
        c.put("textTertiary", "#808080");
        c.put("accentSoft", "#26261A");
    }
}
