package org.telegram.ox.ui.skin;

import android.app.Activity;
import android.app.Dialog;
import android.graphics.Color;
import android.graphics.drawable.GradientDrawable;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.annotation.NonNull;

import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.motion.OxMotion;

/**
 * 深色风格选择器。
 *
 * <p>跟预设主题一样带预览：每格画一个小卡片，
 * 用该风格的背景 / 卡片 / 文字三色，能直接看出层次。
 *
 * <p>当前风格高亮，点一下立刻生效。
 */
public final class DarkStylePicker {

    /** 弹窗圆角。 */
    private static final float RADIUS = 18f;
    /** 弹窗内边距。 */
    private static final float PAD = 16f;
    /** 标题字号。 */
    private static final float TITLE_SP = 16f;
    /** 副标题字号。 */
    private static final float SUB_SP = 12f;
    /** 格子高度。 */
    private static final float CELL_H = 88f;
    /** 格子间距。 */
    private static final float CELL_GAP = 10f;
    /** 预览块圆角。 */
    private static final float SWATCH_RADIUS = 10f;
    /** 预览块高度。 */
    private static final float SWATCH_H = 62f;
    /** 名字字号。 */
    private static final float NAME_SP = 11f;
    /** 名字高度。 */
    private static final float NAME_H = 22f;

    /** 选中回调。 */
    public interface OnPick {
        void onPick(@NonNull DarkStyle style);
    }

    private DarkStylePicker() {
    }

    /**
     * 弹出选择器。
     *
     * @param activity 宿主
     * @param current  当前风格，用来高亮
     * @param onPick   选中回调
     */
    public static void show(@NonNull Activity activity,
                            @NonNull DarkStyle current,
                            @NonNull OnPick onPick) {
        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
        int raised = page.color("raised", 0xFFFFFCF3);
        int fg = page.color("foreground", 0xFF0A251F);
        int muted = page.color("muted", 0xFF666D60);
        int accent = page.color("accent", 0xFFC8EF6A);
        int accentText = page.color("accentText", 0xFF567500);
        int surface = page.color("surface", 0xFFF1EEE5);
        int border = page.color("borderColor", 0xFFDAD9CD);

        Dialog dialog = new Dialog(activity);
        org.telegram.ox.ui.shell.OxPresentation.own(dialog,activity);
        dialog.requestWindowFeature(Window.FEATURE_NO_TITLE);

        LinearLayout col = new LinearLayout(activity);
        col.setOrientation(LinearLayout.VERTICAL);
        col.setPadding(dp(activity, PAD), dp(activity, PAD),
                dp(activity, PAD), dp(activity, PAD));

        GradientDrawable bg = new GradientDrawable();
        bg.setShape(GradientDrawable.RECTANGLE);
        bg.setCornerRadius(dp(activity, RADIUS));
        bg.setColor(raised);
        col.setBackground(bg);

        // 标题
        TextView title = new TextView(activity);
        title.setText("\u6df1\u8272\u98ce\u683c");
        title.setTextSize(TypedValue.COMPLEX_UNIT_SP, TITLE_SP);
        title.setTypeface(OxFonts.medium(activity));
        title.setIncludeFontPadding(false);
        title.setTextColor(fg);
        col.addView(title, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // 副标题
        TextView sub = new TextView(activity);
        sub.setText("\u70b9\u4e00\u4e0b\u7acb\u523b\u751f\u6548");
        sub.setTextSize(TypedValue.COMPLEX_UNIT_SP, SUB_SP);
        sub.setTypeface(OxFonts.regular(activity));
        sub.setIncludeFontPadding(false);
        sub.setTextColor(muted);
        LinearLayout.LayoutParams subLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        subLp.topMargin = dp(activity, 4);
        subLp.bottomMargin = dp(activity, 14);
        col.addView(sub, subLp);

        // 七格，两列
        DarkStyle[] all = DarkStyle.values();
        int rows = (all.length + 1) / 2;
        int idx = 0;
        for (int r = 0; r < rows; r++) {
            LinearLayout row = new LinearLayout(activity);
            row.setOrientation(LinearLayout.HORIZONTAL);
            LinearLayout.LayoutParams rowLp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, dp(activity, CELL_H));
            if (r > 0) rowLp.topMargin = dp(activity, CELL_GAP);

            for (int c = 0; c < 2; c++) {
                if (idx >= all.length) {
                    // 奇数个，最后补个空位
                    View filler = new View(activity);
                    LinearLayout.LayoutParams flp = new LinearLayout.LayoutParams(
                            0, dp(activity, CELL_H), 1f);
                    if (c > 0) flp.leftMargin = dp(activity, CELL_GAP);
                    row.addView(filler, flp);
                    continue;
                }
                DarkStyle style = all[idx];
                boolean on = style == current;
                View cell = cell(activity, style, on,
                        fg, muted, accentText, border);
                LinearLayout.LayoutParams clp = new LinearLayout.LayoutParams(
                        0, dp(activity, CELL_H), 1f);
                if (c > 0) clp.leftMargin = dp(activity, CELL_GAP);
                row.addView(cell, clp);

                final DarkStyle picked = style;
                cell.setOnClickListener(v -> {
                    onPick.onPick(picked);
                    OxMotion.dialogOut(col, dialog::dismiss);
                });
                idx++;
            }
            col.addView(row, rowLp);
        }

        if (org.telegram.ox.ui.shell.OxMaterial.enabled())
            org.telegram.ox.ui.shell.OxPopupSurface.apply(col,activity.getWindow().getDecorView(),28,SkinEngine.isDark());
        dialog.setContentView(col);
        Window w = dialog.getWindow();
        if (w != null) {
            w.setBackgroundDrawableResource(android.R.color.transparent);
            w.setLayout(dp(activity, 320), ViewGroup.LayoutParams.WRAP_CONTENT);
        }
        dialog.show();
        OxMotion.dialogIn(col);
    }

    /**
     * 建一格：上面画预览，下面写名字。
     *
     * <p>预览用该风格的三色：背景铺满，中间放一个卡片块，卡片上放两行文字条。
     * 这样能看出背景、卡片、文字三层的层次。
     */
    @NonNull
    private static View cell(@NonNull Activity a, @NonNull DarkStyle style, boolean on,
                             int fg, int muted, int accentText, int border) {
        LinearLayout box = new LinearLayout(a);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setClickable(true);
        box.setContentDescription("勾选框");
        box.setFocusable(true);

        String[] colors = style.previewColors();
        int bgColor = Color.parseColor(colors[0]);
        int cardColor = Color.parseColor(colors[1]);
        int textColor = Color.parseColor(colors[2]);

        // 预览块：背景 + 卡片 + 文字条。
        //
        // 用 FrameLayout 不用 LinearLayout：卡片和液体都是 MATCH_PARENT，
        // 在垂直 LinearLayout 里第二个会被挤成 0 高——液体永远看不见。
        // 叠层必须用 FrameLayout。
        android.widget.FrameLayout swatch = new android.widget.FrameLayout(a);
        swatch.setTag("swatch");
        // 内边距小一点，卡片占的比例更大，层次更明显
        swatch.setPadding(dp(a, 5), dp(a, 5), dp(a, 5), dp(a, 5));

        GradientDrawable swBg = new GradientDrawable();
        swBg.setShape(GradientDrawable.RECTANGLE);
        swBg.setCornerRadius(dp(a, SWATCH_RADIUS));
        swBg.setColor(bgColor);
        if (on) {
            swBg.setStroke(dp(a, 2), accentText);
        } else {
            swBg.setStroke(dp(a, 1), border);
        }
        swatch.setBackground(swBg);

        // 卡片块
        LinearLayout card = new LinearLayout(a);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setPadding(dp(a, 8), dp(a, 8), dp(a, 8), dp(a, 8));
        GradientDrawable cardBg = new GradientDrawable();
        cardBg.setShape(GradientDrawable.RECTANGLE);
        cardBg.setCornerRadius(dp(a, 5));
        cardBg.setColor(cardColor);
        card.setBackground(cardBg);

        // 文字条 1
        View line1 = new View(a);
        GradientDrawable l1 = new GradientDrawable();
        l1.setShape(GradientDrawable.RECTANGLE);
        l1.setCornerRadius(dp(a, 1.5f));
        l1.setColor(textColor);
        line1.setBackground(l1);
        LinearLayout.LayoutParams l1Lp = new LinearLayout.LayoutParams(
                dp(a, 34), dp(a, 4));
        card.addView(line1, l1Lp);

        // 文字条 2（短一点，模拟副标题）
        View line2 = new View(a);
        GradientDrawable l2 = new GradientDrawable();
        l2.setShape(GradientDrawable.RECTANGLE);
        l2.setCornerRadius(dp(a, 1.5f));
        l2.setColor(textColor);
        // setAlpha 收 0-255 的整数，不是 0-1 的浮点
        l2.setAlpha(128);
        line2.setBackground(l2);
        LinearLayout.LayoutParams l2Lp = new LinearLayout.LayoutParams(
                dp(a, 22), dp(a, 3));
        l2Lp.topMargin = dp(a, 4);
        card.addView(line2, l2Lp);

        // 卡片块撑满预览区，这样能看到背景和卡片的层次
        swatch.addView(card, new android.widget.FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT));

        // LB06：选中时液体从下往上灌满样本框。
        //
        // 独立开关，不替代背景折射——两者是不同层的效果，可以同时开。
        // 液体层叠在 swatch 之上、卡片之下，只覆盖样本框本身。
        if (on && org.telegram.ox.ui.shell.OxEffect.shouldDraw("liquid_select", true)) {
            org.telegram.ox.ui.shell.OxLiquidSelectView liquid =
                    new org.telegram.ox.ui.shell.OxLiquidSelectView(a);
            liquid.setClickable(false);
            liquid.setFocusable(false);
            liquid.setImportantForAccessibility(
                    android.view.View.IMPORTANT_FOR_ACCESSIBILITY_NO);
            // 加在末尾（卡片之上）。
            //
            // 加在 index 0 会被 MATCH_PARENT 的卡片块完全盖住——用户看不到
            // 液体，只看到选中描边。液体是「选中反馈」，必须盖在最上面。
            swatch.addView(liquid, new android.widget.FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.MATCH_PARENT));
            liquid.setRunning(true);
            // setSelected 要等 attach 之后再调。
            //
            // onDraw 里 shouldDraw 检查 isShown()——View 还没 attach 时它是
            // false，动画直接不画。post 到下一帧，那时已经在窗口里了。
            liquid.post(() -> liquid.setSelected(true));
        }

        box.addView(swatch, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(a, SWATCH_H)));

        // 名字
        TextView name = new TextView(a);
        name.setText(style.label);
        name.setTextSize(TypedValue.COMPLEX_UNIT_SP, NAME_SP);
        name.setTypeface(on ? OxFonts.medium(a) : OxFonts.regular(a));
        name.setIncludeFontPadding(false);
        name.setGravity(Gravity.CENTER);
        name.setTextColor(on ? accentText : muted);
        box.addView(name, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(a, NAME_H)));

        OxMotion.press(box);
        return box;
    }

    private static int dp(@NonNull Activity a, float v) {
        return Math.round(v * a.getResources().getDisplayMetrics().density);
    }
}
