package org.telegram.ox.ui.home;

import android.app.Activity;
import android.app.Dialog;
import android.graphics.drawable.GradientDrawable;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.motion.OxMotion;
import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.SkinEngine;

/**
 * 卡片尺寸选择器。
 *
 * <p>居中弹窗，四个选项排成 2×2：1×1 / 2×1 / 1×2 / 2×2。
 * 每个选项画出该尺寸占几格，当前尺寸高亮。
 *
 * <p>点选项立刻生效并关窗。点遮罩或返回键取消。
 */
public final class OxCardSizePicker {

    /** 弹窗圆角。 */
    private static final float RADIUS = 16f;
    /** 弹窗内边距。 */
    private static final float PAD = 16f;
    /** 标题字号。 */
    private static final float TITLE_SP = 13f;
    /** 选项宽。 */
    private static final float OPT_W = 76f;
    /** 选项高。 */
    private static final float OPT_H = 62f;
    /** 选项圆角。 */
    private static final float OPT_RADIUS = 10f;
    /** 选项间距。 */
    private static final float OPT_GAP = 8f;
    /** 选项标签字号。 */
    private static final float OPT_SP = 11f;

    /** 选中回调。 */
    public interface OnPick {
        void onPick(@NonNull OxCardSize size);
    }

    private OxCardSizePicker() {
    }

    /**
     * 弹出选择器。
     *
     * @param activity 宿主
     * @param current  当前尺寸，用来高亮
     * @param onPick   选中回调
     */
    public static void show(@NonNull Activity activity,
                            @NonNull OxCardSize current,
                            @NonNull OnPick onPick) {
        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
        int raised = page.color("raised", 0xFFFFFCF3);
        int surface = page.color("surface", 0xFFF1EEE5);
        int sunken = page.color("surfaceSunken", 0xFFECE8DF);
        int fg = page.color("foreground", 0xFF0A251F);
        int text2 = page.color("secondary", 0xFF4C5C4F);
        int text3 = page.color("muted", 0xFF666D60);
        int accent = page.color("accent", 0xFFC8EF6A);
        int accentText = page.color("accentText", 0xFF567500);
        int accentSoft = page.color("accentSoft", 0xFFF6F0DC);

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
        title.setText("\u5361\u7247\u5927\u5c0f");
        title.setTextSize(TypedValue.COMPLEX_UNIT_SP, TITLE_SP);
        title.setTypeface(OxFonts.medium(activity));
        title.setIncludeFontPadding(false);
        title.setGravity(Gravity.CENTER);
        title.setTextColor(text2);
        LinearLayout.LayoutParams tLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        tLp.bottomMargin = dp(activity, 14);
        col.addView(title, tLp);

        // 四个选项，2×2 排
        LinearLayout row1 = new LinearLayout(activity);
        row1.setOrientation(LinearLayout.HORIZONTAL);
        LinearLayout row2 = new LinearLayout(activity);
        row2.setOrientation(LinearLayout.HORIZONTAL);

        OxCardSize[] all = OxCardSize.values();
        for (int i = 0; i < all.length; i++) {
            OxCardSize size = all[i];
            boolean on = size == current;
            View opt = option(activity, size, on,
                    surface, sunken, text3, accentText, accentSoft);
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                    dp(activity, OPT_W), dp(activity, OPT_H));
            if (i % 2 == 0) lp.rightMargin = dp(activity, OPT_GAP);
            if (i >= 2) lp.topMargin = dp(activity, OPT_GAP);
            View target = i < 2 ? row1 : row2;
            ((LinearLayout) target).addView(opt, lp);

            opt.setOnClickListener(v -> {
                onPick.onPick(size);
                OxMotion.dialogOut(col, dialog::dismiss);
            });
        }

        col.addView(row1, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(row2, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        if (org.telegram.ox.ui.shell.OxMaterial.enabled())
            org.telegram.ox.ui.shell.OxPopupSurface.apply(col,activity.getWindow().getDecorView(),28,SkinEngine.isDark());
        dialog.setContentView(col);
        Window w = dialog.getWindow();
        if (w != null) {
            w.setBackgroundDrawableResource(android.R.color.transparent);
            w.setLayout(ViewGroup.LayoutParams.WRAP_CONTENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT);
        }
        dialog.show();
        OxMotion.dialogIn(col);
    }

    /**
     * 建一个尺寸选项。
     *
     * <p>上半部分画出这个尺寸占几格，下半部分是名字。
     */
    @NonNull
    private static View option(@NonNull Activity a, @NonNull OxCardSize size, boolean on,
                               int surface, int sunken, int text3,
                               int accentText, int accentSoft) {
        LinearLayout box = new LinearLayout(a);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setGravity(Gravity.CENTER);
        box.setClickable(true);
        box.setContentDescription("勾选框");
        box.setFocusable(true);

        GradientDrawable bg = new GradientDrawable();
        bg.setShape(GradientDrawable.RECTANGLE);
        bg.setCornerRadius(dp(a, OPT_RADIUS));
        bg.setColor(on ? accentSoft : surface);
        if (on) bg.setStroke(dp(a, 1.5f), accentText);
        box.setBackground(bg);

        // 格子示意：2 列网格里占几格
        FrameLayout grid = new FrameLayout(a);
        int cell = Math.round(12 * a.getResources().getDisplayMetrics().density);
        int gap = Math.round(2 * a.getResources().getDisplayMetrics().density);
        int w = size.cols * cell + (size.cols - 1) * gap;
        int h = size.rows * cell + (size.rows - 1) * gap;

        for (int r = 0; r < size.rows; r++) {
            for (int c = 0; c < size.cols; c++) {
                View dot = new View(a);
                GradientDrawable d = new GradientDrawable();
                d.setShape(GradientDrawable.RECTANGLE);
                d.setCornerRadius(Math.round(2 * a.getResources().getDisplayMetrics().density));
                d.setColor(on ? accentText : text3);
                dot.setBackground(d);
                FrameLayout.LayoutParams dlp = new FrameLayout.LayoutParams(cell, cell);
                dlp.leftMargin = c * (cell + gap);
                dlp.topMargin = r * (cell + gap);
                grid.addView(dot, dlp);
            }
        }

        LinearLayout.LayoutParams gLp = new LinearLayout.LayoutParams(w, h);
        gLp.bottomMargin = dp(a, 5);
        box.addView(grid, gLp);

        // 名字
        TextView name = new TextView(a);
        name.setText(size.key.replace("x", "\u00d7"));
        name.setTextSize(TypedValue.COMPLEX_UNIT_SP, OPT_SP);
        name.setTypeface(on ? OxFonts.medium(a) : OxFonts.regular(a));
        name.setIncludeFontPadding(false);
        name.setGravity(Gravity.CENTER);
        name.setTextColor(on ? accentText : text3);
        box.addView(name, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        OxMotion.press(box);
        return box;
    }

    private static int dp(@NonNull Activity a, float v) {
        return Math.round(v * a.getResources().getDisplayMetrics().density);
    }
}
