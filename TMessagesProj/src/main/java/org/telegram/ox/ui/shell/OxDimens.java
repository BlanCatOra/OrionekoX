package org.telegram.ox.ui.shell;

import androidx.annotation.NonNull;

/**
 * G-14：全局圆角阶梯。
 *
 * <p>全 app 只用这五档，不再硬编码。取值依据竞品实测：
 * <ul>
 *   <li>Chatbox：气泡 4/16、代码块 4、输入卡 16、会话项 8</li>
 *   <li>RikkaHub：卡片 16、列表项 8、按钮 8</li>
 *   <li>DSH Go：主按钮 28（全圆角）</li>
 * </ul>
 */
public final class OxDimens {

    private OxDimens() {}

    /** 4dp：代码块、小标签、气泡尖角。 */
    public static final float R_HAIR = 4f;
    /** 8dp：列表项、小卡片、按钮。 */
    public static final float R_SMALL = 8f;
    /** 16dp：大卡片、输入框、弹窗。 */
    public static final float R_CARD = 16f;
    /** 28dp：胶囊按钮、FAB。 */
    public static final float R_PILL = 28f;
    /** 圆形：头像、图标按钮。传这个值给 setCornerRadius 会得到圆。 */
    public static final float R_CIRCLE = 999f;

    /**
     * 用户气泡的四个角：左上 4dp（尖角指向头像），其余 16dp。
     *
     * <p>顺序照 {@code GradientDrawable.setCornerRadii}：
     * 左上、右上、右下、左下。
     */
    @NonNull
    public static float[] bubbleRadii(float density) {
        return new float[]{
                R_HAIR * density, R_HAIR * density,
                R_CARD * density, R_CARD * density,
                R_CARD * density, R_CARD * density,
                R_CARD * density, R_CARD * density,
        };
    }

    /** 四角同值，返回 8 个 float 给 {@code setCornerRadii}。 */
    @NonNull
    public static float[] allCorners(float radiusDp, float density) {
        float r = radiusDp * density;
        return new float[]{r, r, r, r, r, r, r, r};
    }

    /**
     * 把任意历史圆角值收敛到最近的 token。
     *
     * <p>用于迁移旧代码：原来散落的 3/6/12/14/18/20 都映射到最近的档。
     */
    public static float snap(float dp) {
        if (dp <= 6f) return R_HAIR;
        if (dp <= 12f) return R_SMALL;
        if (dp <= 20f) return R_CARD;
        if (dp <= 40f) return R_PILL;
        return R_CIRCLE;
    }
}
