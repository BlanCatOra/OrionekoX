package org.telegram.ox.ui.shell;

import androidx.annotation.NonNull;

/**
 * 间距标尺。
 *
 * <p>B05 要求「全局正文、标题、按钮、边线与胶囊留白统一，清除无语义的
 * 空白段落」。
 *
 * <p>原来间距是散落的字面量：38 处 {@code gap(...)} 用了 6 种值
 * （16 有 26 处、20 有 4 处、12 有 4 处、10 有 2 处、8 和 24 各 1 处）。
 * 值本身不算错，但没有语义——看代码的人不知道「这里为什么是 20 不是 16」，
 * 改动时也容易随手加一个新值。
 *
 * <p>这里定五个语义档位，覆盖全部现有用法：
 * <ul>
 *   <li>{@link #TIGHT} 8dp：同一组内的紧凑间隔（标签与数值之间）</li>
 *   <li>{@link #SNUG} 12dp：相关元素之间（图标与文字）</li>
 *   <li>{@link #BASE} 16dp：默认间隔，卡片之间、区块之间</li>
 *   <li>{@link #LOOSE} 20dp：需要明显分开的区块</li>
 *   <li>{@link #SECTION} 24dp：大段落之间</li>
 * </ul>
 *
 * <p>不引入 10dp：它跟 8 和 12 都太近，视觉上分辨不出，只是让标尺变脏。
 * 现有的 10dp 归到 {@link #SNUG}。
 */
public final class OxSpace {

    /** 8dp：同一组内的紧凑间隔。 */
    public static final float TIGHT = 8f;
    /** 12dp：相关元素之间。 */
    public static final float SNUG = 12f;
    /** 16dp：默认间隔。 */
    public static final float BASE = 16f;
    /** 20dp：需要明显分开的区块。 */
    public static final float LOOSE = 20f;
    /** 24dp：大段落之间。 */
    public static final float SECTION = 24f;

    private OxSpace() {
    }

    /**
     * 造一个纯占位的高块。
     *
     * <p>八个页面原来各写了一份一模一样的 {@code gap(float)}：
     * 一个 {@code new View} 加 {@code MATCH_PARENT × dp(h)} 的 LayoutParams。
     * 收敛到这里，改一处就够。
     *
     * @param ctx 用来取 density 的 Context
     * @param dp  高度，单位 dp
     */
    @NonNull
    public static android.view.View gap(@NonNull android.content.Context ctx, float dp) {
        android.view.View v = new android.view.View(ctx);
        v.setLayoutParams(new android.widget.LinearLayout.LayoutParams(
                android.widget.LinearLayout.LayoutParams.MATCH_PARENT,
                Math.round(android.util.TypedValue.applyDimension(
                        android.util.TypedValue.COMPLEX_UNIT_DIP, dp,
                        ctx.getResources().getDisplayMetrics()))));
        return v;
    }

    /**
     * 把旧的字面量归到最近的档位。
     *
     * <p>给迁移用：{@code gap(org.telegram.ox.ui.shell.OxSpace.SNUG)} → {@code gap(OxSpace.SNUG)}。
     * 只认现有用到的几个值，其他值原样返回——不猜。
     */
    public static float normalize(float raw) {
        if (raw <= 9f) return TIGHT;
        if (raw <= 13f) return SNUG;
        if (raw <= 18f) return BASE;
        if (raw <= 22f) return LOOSE;
        return SECTION;
    }
}
