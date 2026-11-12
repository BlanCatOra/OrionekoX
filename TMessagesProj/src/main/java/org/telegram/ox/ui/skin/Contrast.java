package org.telegram.ox.ui.skin;

import androidx.annotation.ColorInt;
import androidx.annotation.NonNull;

/**
 * 对比度计算与自适应前景色。
 *
 * <p>参考 Material Design 3 的 on-color 配对和 WCAG 2.1 对比度标准：
 * 每个背景色都算法配一个合格的前景色，不靠人工挑。
 *
 * <p>为什么需要：用户会自定义卡片背景色，写死的文字色在亮底上会看不见。
 * 日间亮绿卡（#C8EF6A）配米白字只有 1.17:1，远低于 WCAG 的 4.5:1。
 *
 * <p>算法：
 * <ol>
 *   <li>算背景色的相对亮度（WCAG 公式，含 sRGB 线性化）
 *   <li>按亮度分档：亮底配深字，暗底配浅字
 *   <li>在候选色里挑第一个过门槛的；都不过就用纯黑或纯白
 *   <li>还不过就在背景上叠一层半透明来拉开（极端自定义色）
 * </ol>
 */
public final class Contrast {

    /** WCAG 正文门槛。 */
    public static final double AA_NORMAL = 4.5;
    /** WCAG 大字门槛（18pt+ 或 14pt+粗体）。 */
    public static final double AA_LARGE = 3.0;
    /** WCAG AAA 正文门槛。 */
    public static final double AAA_NORMAL = 7.0;

    private Contrast() {
    }

    /**
     * 两个颜色的对比度。
     *
     * @return 1.0 到 21.0，越大越清楚
     */
    public static double ratio(@ColorInt int a, @ColorInt int b) {
        double la = luminance(a);
        double lb = luminance(b);
        double hi = Math.max(la, lb);
        double lo = Math.min(la, lb);
        return (hi + 0.05) / (lo + 0.05);
    }

    /**
     * 相对亮度。WCAG 2.1 定义。
     *
     * <p>sRGB 先做 gamma 线性化，再加权求和。
     */
    public static double luminance(@ColorInt int c) {
        double r = ((c >> 16) & 0xFF) / 255.0;
        double g = ((c >> 8) & 0xFF) / 255.0;
        double b = (c & 0xFF) / 255.0;
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b);
    }

    /**
     * 系统栏图标/手势条该用深色还是浅色。
     *
     * <p>M3.2：按**实际背景色**判定，而不是只看皮肤开关。亮底需要深色图标
     * （{@code APPEARANCE_LIGHT_*_BARS}），暗底保留白色手势条。
     *
     * @return true 表示应该用深色图标（浅色系统栏）
     */
    public static boolean needsDarkSystemBars(@ColorInt int background) {
        return luminance(background) >= 0.5;
    }

    private static double lin(double v) {
        return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
    }

    /**
     * 给背景色配一个合格的前景色。
     *
     * <p>按顺序试：
     * <ol>
     *   <li>候选色里第一个过 AA_NORMAL 的
     *   <li>纯黑或纯白里更清楚的那个
     * </ol>
     *
     * @param bg        背景色
     * @param preferred 优先候选，按顺序试。可空
     * @return 前景色
     */
    @ColorInt
    public static int onColor(@ColorInt int bg, @ColorInt int... preferred) {
        if (preferred != null) {
            for (int c : preferred) {
                if (ratio(c, bg) >= AA_NORMAL) return c;
            }
        }
        // 候选都不合格，用纯黑或纯白里更清楚的
        return ratio(0xFF000000, bg) >= ratio(0xFFFFFFFF, bg)
                ? 0xFF000000 : 0xFFFFFFFF;
    }

    /**
     * 给背景色配前景色，可以指定门槛。
     *
     * <p>大字用 {@link #AA_LARGE}，正文用 {@link #AA_NORMAL}。
     */
    @ColorInt
    public static int onColor(@ColorInt int bg, double minRatio,
                              @ColorInt int... preferred) {
        if (preferred != null) {
            for (int c : preferred) {
                if (ratio(c, bg) >= minRatio) return c;
            }
        }
        return ratio(0xFF000000, bg) >= ratio(0xFFFFFFFF, bg)
                ? 0xFF000000 : 0xFFFFFFFF;
    }

    /**
     * 背景是亮色还是暗色。
     *
     * <p>阈值 0.5 是 WCAG 常用的分界。
     */
    public static boolean isLight(@ColorInt int bg) {
        return luminance(bg) > 0.5;
    }

    /**
     * 把颜色往黑或往白调，直到跟背景拉开到门槛。
     *
     * <p>用于「候选色都不过，但又不想用纯黑纯白」的场景，
     * 比如品牌色做文字，调深一点还能保住色相。
     *
     * @param fg       原始前景色
     * @param bg       背景色
     * @param minRatio 目标对比度
     * @return 调整后的前景色；调到底还不过就返回纯黑或纯白
     */
    @ColorInt
    public static int ensureRatio(@ColorInt int fg, @ColorInt int bg, double minRatio) {
        if (ratio(fg, bg) >= minRatio) return fg;

        // 背景亮就往黑调，背景暗就往白调
        boolean toBlack = isLight(bg);
        int target = toBlack ? 0xFF000000 : 0xFFFFFFFF;

        // 二分找最接近原色又过门槛的混合比例
        int lo = 0, hi = 100;
        int best = target;
        while (lo <= hi) {
            int mid = (lo + hi) / 2;
            int mixed = blend(fg, target, mid / 100f);
            if (ratio(mixed, bg) >= minRatio) {
                best = mixed;
                hi = mid - 1;
            } else {
                lo = mid + 1;
            }
        }
        return best;
    }

    /**
     * 按比例混合两个颜色。
     *
     * @param t 0 返回 a，1 返回 b
     */
    @ColorInt
    public static int blend(@ColorInt int a, @ColorInt int b, float t) {
        float k = Math.max(0f, Math.min(1f, t));
        int ar = (a >> 16) & 0xFF, ag = (a >> 8) & 0xFF, ab = a & 0xFF;
        int br = (b >> 16) & 0xFF, bg = (b >> 8) & 0xFF, bb = b & 0xFF;
        int r = Math.round(ar + (br - ar) * k);
        int g = Math.round(ag + (bg - ag) * k);
        int bl = Math.round(ab + (bb - ab) * k);
        return 0xFF000000 | (r << 16) | (g << 8) | bl;
    }

    /**
     * 给文字配一个「次要」色：比主文字淡，但仍过门槛。
     *
     * <p>用于标签、脚注这类次要信息。
     */
    @ColorInt
    public static int secondaryOn(@ColorInt int bg, @ColorInt int primary) {
        // 往背景方向淡 30%，但保证还过 AA_LARGE
        int faded = blend(primary, bg, 0.3f);
        if (ratio(faded, bg) >= AA_LARGE) return faded;
        return primary;
    }

    /** 转成 #RRGGBB 字符串，调试用。 */
    @NonNull
    public static String hex(@ColorInt int c) {
        return String.format("#%06X", 0xFFFFFF & c);
    }
}
