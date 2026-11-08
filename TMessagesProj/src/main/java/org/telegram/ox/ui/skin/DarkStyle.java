package org.telegram.ox.ui.skin;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/**
 * 深色风格。
 *
 * <p>深色不是只有一种。大厂都分几档：
 * <ul>
 *   <li>X：Dim（深蓝灰）/ Lights out（纯黑）</li>
 *   <li>Telegram：深色 / AMOLED</li>
 *   <li>YouTube：深色 / 使用系统设置</li>
 *   <li>Discord：Dark / Midnight / Light</li>
 * </ul>
 *
 * <p>这里分七档。风格只改颜色令牌，不改布局和字号。
 */
public enum DarkStyle {

    /** 默认深色。基础皮肤的原始深色值，带一点色相。 */
    DEFAULT("default", "\u9ed8\u8ba4"),

    /**
     * 纯黑 AMOLED。
     *
     * <p>背景纯 #000000，OLED 屏上像素真正熄灭，省电且对比最强。
     * 代价是纯黑和深灰之间没有过渡，卡片边界要靠描边。
     */
    AMOLED("amoled", "\u7eaf\u9ed1"),

    /**
     * 深灰 Dim。
     *
     * <p>像 X 的 Dim：深蓝灰底，不是纯黑。
     * 长时间看不刺眼，卡片层级靠底色差就能分出来。
     */
    DIM("dim", "\u6df1\u7070"),

    /**
     * 高对比。
     *
     * <p>纯黑底 + 纯白字 + 亮边框。
     * 给强光环境或视力不好的用户。
     */
    CONTRAST("contrast", "\u9ad8\u5bf9\u6bd4"),

    /**
     * 暖夜。
     *
     * <p>深棕底，像纸质书在暗光下的颜色。
     * 蓝光少，睡前看不刺眼。
     */
    WARM("warm", "\u6696\u591c"),

    /**
     * 冷夜。
     *
     * <p>深蓝底，像 Discord 的 Midnight。
     * 冷色调，白天在暗环境里看更清醒。
     */
    COOL("cool", "\u51b7\u591c"),

    /**
     * 灰调。
     *
     * <p>中性灰，不带色相。
     * 适合配任何强调色，不会跟品牌色打架。
     */
    NEUTRAL("neutral", "\u7070\u8c03");

    /** 存本地用的 key。 */
    @NonNull public final String key;
    /** 显示名。 */
    @NonNull public final String label;

    DarkStyle(@NonNull String key, @NonNull String label) {
        this.key = key;
        this.label = label;
    }

    /** 从 key 还原。认不出返回默认。 */
    @NonNull
    public static DarkStyle fromKey(@Nullable String key) {
        if (key != null) {
            for (DarkStyle s : values()) {
                if (s.key.equals(key)) return s;
            }
        }
        return DEFAULT;
    }

    /** 所有显示名，给选择器用。 */
    @NonNull
    public static String[] labels() {
        DarkStyle[] all = values();
        String[] out = new String[all.length];
        for (int i = 0; i < all.length; i++) out[i] = all[i].label;
        return out;
    }

    /**
     * 预览用的三个色：背景 / 卡片 / 文字。
     *
     * <p>选择器里画小预览块用，跟实际应用的色值一致。
     */
    @NonNull
    public String[] previewColors() {
        switch (this) {
            case AMOLED:   return new String[]{"#000000", "#0A0A0A", "#F7F3E8"};
            case DIM:      return new String[]{"#15202B", "#1E2732", "#E7ECF0"};
            case CONTRAST: return new String[]{"#000000", "#0D0D0D", "#FFFFFF"};
            case WARM:     return new String[]{"#14100C", "#1E1813", "#F0E6D8"};
            case COOL:     return new String[]{"#0B1220", "#141D2E", "#E4EAF2"};
            case NEUTRAL:  return new String[]{"#0E0E0E", "#1A1A1A", "#EDEDED"};
            default:       return new String[]{"#010302", "#020605", "#F7F3E8"};
        }
    }
}
