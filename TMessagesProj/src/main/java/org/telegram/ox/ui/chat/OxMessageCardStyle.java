package org.telegram.ox.ui.chat;

import android.graphics.drawable.GradientDrawable;

import androidx.annotation.ColorInt;
import androidx.annotation.NonNull;

public final class OxMessageCardStyle {

    private OxMessageCardStyle() {}

    // ---------- 用户气泡（出向）----------

    /** 用户气泡填充 alpha（深色皮肤）。 */
    private static final int BUBBLE_FILL_DARK = 0x14;
    /** 用户气泡填充 alpha（浅色皮肤）。 */
    private static final int BUBBLE_FILL_LIGHT = 0x0A;
    /** 用户气泡描边 alpha（深色皮肤）。 */
    private static final int BUBBLE_STROKE_DARK = 0x30;
    /** 用户气泡描边 alpha（浅色皮肤）。 */
    private static final int BUBBLE_STROKE_LIGHT = 0x24;
    /** 气泡圆角。 */
    public static final float BUBBLE_RADIUS = 16f;
    /** 气泡描边宽度。 */
    public static final float BUBBLE_STROKE_W = 1f;

    // ---------- 附件卡（出向和入向都用）----------

    /** 附件卡填充 alpha（深色皮肤）。 */
    private static final int CARD_FILL_DARK = 0x0C;
    /** 附件卡填充 alpha（浅色皮肤）。 */
    private static final int CARD_FILL_LIGHT = 0x08;
    /** 附件卡描边 alpha（深色皮肤）。 */
    private static final int CARD_STROKE_DARK = 0x30;
    /** 附件卡描边 alpha（浅色皮肤）。 */
    private static final int CARD_STROKE_LIGHT = 0x24;
    /** 附件卡圆角。 */
    public static final float CARD_RADIUS = 16f;

    // ---------- 折叠块（工具调用 / 思考）----------

    /** 折叠块填充 alpha（深色皮肤）。 */
    private static final int FLAT_FILL_DARK = 0x14;
    /** 折叠块填充 alpha（浅色皮肤）。 */
    private static final int FLAT_FILL_LIGHT = 0x0A;
    /** 折叠块内层 alpha（深色皮肤）。 */
    private static final int FLAT_INNER_DARK = 0x28;
    /** 折叠块内层 alpha（浅色皮肤）。 */
    private static final int FLAT_INNER_LIGHT = 0x12;
    /** 折叠块圆角。 */
    public static final float FLAT_RADIUS = 14f;
    /** 折叠块内层圆角。 */
    public static final float FLAT_INNER_RADIUS = 12f;

    /**
     * 用户气泡背景。入向返回 {@code null}——助手消息不要背景。
     *
     * @param out     是否出向（用户自己说的）
     * @param dark    是否深色皮肤
     * @param tint    气泡色调（通常是 accentText），只取 RGB
     * @param density 屏幕密度，用于 dp→px
     */
    @androidx.annotation.Nullable
    public static GradientDrawable bubbleFor(boolean out, boolean dark,
                                             @ColorInt int tint, float density) {
        if (!out) return null;
        GradientDrawable d = new GradientDrawable();
        d.setShape(GradientDrawable.RECTANGLE);
        d.setCornerRadius(BUBBLE_RADIUS * density);
        d.setColor((dark ? BUBBLE_FILL_DARK : BUBBLE_FILL_LIGHT) << 24 | tint & 0xFFFFFF);
        d.setStroke(Math.max(1, Math.round(BUBBLE_STROKE_W * density)),
                (dark ? BUBBLE_STROKE_DARK : BUBBLE_STROKE_LIGHT) << 24 | tint & 0xFFFFFF);
        return d;
    }

    /** 附件卡背景。出入向一致——附件是内容，不是气泡。 */
    @NonNull
    public static GradientDrawable cardBackground(boolean dark, float density) {
        GradientDrawable d = new GradientDrawable();
        d.setShape(GradientDrawable.RECTANGLE);
        d.setCornerRadius(CARD_RADIUS * density);
        d.setColor(dark ? CARD_FILL_DARK << 24 | 0xFFFFFF : CARD_FILL_LIGHT << 24);
        d.setStroke(Math.max(1, Math.round(BUBBLE_STROKE_W * density)),
                dark ? CARD_STROKE_DARK << 24 | 0xFFFFFF : CARD_STROKE_LIGHT << 24);
        return d;
    }

    /** 折叠块背景（工具调用 / 思考卡片的外层）。 */
    @NonNull
    public static GradientDrawable flatBackground(boolean dark, @ColorInt int tint,
                                                  float density) {
        GradientDrawable d = new GradientDrawable();
        d.setShape(GradientDrawable.RECTANGLE);
        d.setCornerRadius(FLAT_RADIUS * density);
        d.setColor((dark ? FLAT_FILL_DARK : FLAT_FILL_LIGHT) << 24 | tint & 0xFFFFFF);
        d.setStroke(Math.max(1, Math.round(BUBBLE_STROKE_W * density)),
                (dark ? BUBBLE_STROKE_DARK : BUBBLE_STROKE_LIGHT) << 24 | tint & 0xFFFFFF);
        return d;
    }

    /** 折叠块内层背景。 */
    @NonNull
    public static GradientDrawable flatInnerBackground(boolean dark, @ColorInt int bg,
                                                       float density) {
        GradientDrawable d = new GradientDrawable();
        d.setShape(GradientDrawable.RECTANGLE);
        d.setCornerRadius(FLAT_INNER_RADIUS * density);
        d.setColor((dark ? FLAT_INNER_DARK : FLAT_INNER_LIGHT) << 24 | bg & 0xFFFFFF);
        return d;
    }
}
