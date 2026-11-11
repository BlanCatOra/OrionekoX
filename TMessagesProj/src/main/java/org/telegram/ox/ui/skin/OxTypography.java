package org.telegram.ox.ui.skin;

import android.content.Context;
import android.graphics.Typeface;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/**
 * P8-1：排版——等宽数字 + 暗色字重降一档。
 *
 * <p><b>等宽数字</b>（{@code tnum}）：数字在等宽模式下宽度一致，
 * 计数器 / 时间 / 价格不会因为数字变化而抖动。
 *
 * <p><b>暗色字重降一档</b>：暗色背景上同样的字重看起来更粗（光渗效应），
 * 所以暗色主题下 500 → 400。这是视觉补偿，不是「暗色更细」的偏好。
 */
public final class OxTypography {

    private OxTypography() {}

    /** 等宽数字的 fontFeatureSettings。 */
    @NonNull
    public static final String TNUM = "tnum";

    /** 暗色主题的字重降档量。 */
    public static final int DARK_WEIGHT_SHIFT = 100;

    /** 字重：常规。 */
    public static final int W_REGULAR = 400;
    /** 字重：中等。 */
    public static final int W_MEDIUM = 500;
    /** 字重：半粗。 */
    public static final int W_SEMIBOLD = 600;
    /** 字重：粗。 */
    public static final int W_BOLD = 700;

    /**
     * 给 TextView 开等宽数字。
     *
     * <p>P8-1：全局开 {@code fontFeatureSettings="tnum"}。
     *
     * @param tv TextView
     */
    public static void applyTabularNumbers(@Nullable TextView tv) {
        if (tv == null) return;
        String existing = tv.getFontFeatureSettings();
        if (existing == null || existing.isEmpty()) {
            tv.setFontFeatureSettings(TNUM);
        } else if (!existing.contains(TNUM)) {
            tv.setFontFeatureSettings(existing + "," + TNUM);
        }
    }

    /**
     * 按主题算实际字重。
     *
     * <p>P8-1：暗色字重降一档（500→400）。
     *
     * @param baseWeight 设计稿字重
     * @param darkTheme  是暗色主题吗
     * @return 实际字重
     */
    public static int weightFor(int baseWeight, boolean darkTheme) {
        if (!darkTheme) return baseWeight;
        int shifted = baseWeight - DARK_WEIGHT_SHIFT;
        // 不低于 300（再细就糊了）
        return Math.max(300, shifted);
    }

    /**
     * 给 TextView 设字重（含暗色降档）。
     *
     * @param tv          TextView
     * @param baseWeight  设计稿字重
     * @param darkTheme   暗色主题
     */
    public static void applyWeight(@Nullable TextView tv, int baseWeight, boolean darkTheme) {
        if (tv == null) return;
        int w = weightFor(baseWeight, darkTheme);
        Typeface base = tv.getTypeface();
        if (base == null) base = Typeface.DEFAULT;
        tv.setTypeface(Typeface.create(base, weightToStyle(w)));
    }

    /** 字重转 Typeface 的 style（粗体/常规）。 */
    public static int weightToStyle(int weight) {
        return weight >= 600 ? Typeface.BOLD : Typeface.NORMAL;
    }

    /**
     * 一次性给 TextView 应用排版规则。
     *
     * <p>等宽数字 + 暗色字重降档。
     */
    public static void apply(@Nullable TextView tv, int baseWeight, boolean darkTheme) {
        if (tv == null) return;
        applyTabularNumbers(tv);
        applyWeight(tv, baseWeight, darkTheme);
    }

    /** 说明文案。 */
    @NonNull
    public static String noticeText() {
        return "等宽数字（tnum）：数字宽度一致，计数器与时间不抖动。\n"
                + "暗色字重降一档：暗色背景上同样的字重看起来更粗（光渗效应），"
                + "所以 500 → 400 做视觉补偿。";
    }
}
