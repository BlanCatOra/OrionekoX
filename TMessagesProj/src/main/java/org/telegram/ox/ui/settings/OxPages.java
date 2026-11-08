package org.telegram.ox.ui.settings;

import android.app.Activity;
import android.content.Context;
import android.graphics.drawable.GradientDrawable;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.annotation.NonNull;

import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.icon.OxIconDrawable;
import org.telegram.ox.ui.icon.OxIcons;
import org.telegram.ox.ui.motion.OxMotion;
import org.telegram.ox.ui.shell.OxMaterial;
import org.telegram.ox.ui.skin.SkinEngine;

/**
 * 新增设置子页共用的三个零件：顶栏、系统栏配色、整宽按钮。
 *
 * <p>为什么要单独一个类：OxSettingsSubActivity 的顶栏是 private，
 * OxRows 只管行和卡片。五个新页面（MCP / 工作流 / Skills / 工作区 /
 * 工具策略）都要一模一样的顶栏，抽出来只写一次。
 */
public final class OxPages {

    private OxPages() {}

    /** 顶栏：返回 + 居中标题 + 右侧等宽占位。 */
    @NonNull
    public static View header(@NonNull Context c, @NonNull String title,
                       @NonNull Runnable onBack) {
        LinearLayout h = new LinearLayout(c);
        h.setOrientation(LinearLayout.HORIZONTAL);
        h.setGravity(Gravity.CENTER_VERTICAL);
        h.setPadding(OxRows.dp(c, 8), 0, OxRows.dp(c, 8), 0);

        ImageView back = new ImageView(c);
        back.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        back.setImageDrawable(new OxIconDrawable(OxIcons.get("back")));
        back.setColorFilter(OxRows.foreground(c));
        back.setBackground(null);
        back.setClickable(true);
        back.setFocusable(true);
        back.setContentDescription("返回");
        if (OxMaterial.enabled()) {
            back.setPadding(OxRows.dp(c, 12), OxRows.dp(c, 12),
                    OxRows.dp(c, 12), OxRows.dp(c, 12));
            OxMaterial.apply(back,
                    OxMaterial.resolve(OxMaterial.Layer.CONTROL,
                            org.telegram.ox.OxMode.getMaterialStudy(), 22),
                    OxMaterial.surface(SkinEngine.isDark()), 0);
        }
        back.setOnClickListener(v -> onBack.run());
        OxMotion.press(back);
        h.addView(back, new LinearLayout.LayoutParams(
                OxRows.dp(c, 44), OxRows.dp(c, 44)));

        TextView t = new TextView(c);
        t.setText(title);
        t.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 17);
        t.setTypeface(OxFonts.medium(c));
        t.setIncludeFontPadding(false);
        t.setTextColor(OxRows.foreground(c));
        t.setGravity(Gravity.CENTER);
        t.setSingleLine(true);
        h.addView(t, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        // 右侧占位，让标题真正居中
        View spacer = new View(c);
        h.addView(spacer, new LinearLayout.LayoutParams(
                OxRows.dp(c, 44), OxRows.dp(c, 44)));
        return h;
    }

    /** 状态栏/导航栏底色与图标色。材质开启时交给材质层。 */
    public static void systemBars(@NonNull Activity activity) {
        if (OxMaterial.enabled()) {
            OxMaterialSceneStyle(activity);
            return;
        }
        int bg = OxRows.background(activity);
        activity.getWindow().setStatusBarColor(bg);
        activity.getWindow().setNavigationBarColor(bg);
        activity.getWindow().getDecorView().setBackgroundColor(bg);
        if (android.os.Build.VERSION.SDK_INT < 30) return;
        try {
            android.view.WindowInsetsController ctr = activity.getWindow().getInsetsController();
            if (ctr != null) {
                boolean dark = SkinEngine.isDark();
                int mask = android.view.WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                        | android.view.WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
                ctr.setSystemBarsAppearance(dark ? 0 : mask, mask);
            }
        } catch (Throwable ignore) {
        }
    }

    private static void OxMaterialSceneStyle(@NonNull Activity activity) {
        org.telegram.ox.ui.shell.OxMaterialScene.styleSystemBars(activity, SkinEngine.isDark());
    }

    /**
     * 弹窗里用的输入框，样式对齐 {@code OxDialog.textField}：
     * 14sp、圆角 14、surface 底、内边距 14/12。
     *
     * <p>为什么需要它：OxDialog.prompt 一次只能收一个值。
     * 需要两个值时必须用 {@code OxDialog.form} 把内容自己拼出来 ——
     * 从一个弹窗的回调里再开一个弹窗会丢掉第二个窗。
     */
    @NonNull
    static android.widget.EditText field(@NonNull Context c, @NonNull String hint,
                                         @NonNull String initial, boolean multiline) {
        android.widget.EditText e = new android.widget.EditText(c);
        e.setText(initial);
        e.setHint(hint);
        e.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 14f);
        e.setTypeface(OxFonts.regular(c));
        e.setIncludeFontPadding(false);
        e.setSingleLine(!multiline);
        e.setMinLines(multiline ? 3 : 1);
        e.setMaxLines(multiline ? 6 : 1);
        e.setTextColor(OxRows.foreground(c));
        e.setHintTextColor(OxRows.muted(c));
        e.setPadding(OxRows.dp(c, 14), OxRows.dp(c, 12),
                OxRows.dp(c, 14), OxRows.dp(c, 12));
        GradientDrawable bg = new GradientDrawable();
        bg.setShape(GradientDrawable.RECTANGLE);
        bg.setCornerRadius(OxRows.dp(c, 14));
        bg.setColor(OxRows.surface(c));
        e.setBackground(bg);
        if (OxMaterial.enabled()) OxMaterial.apply(e,
                OxMaterial.resolve(OxMaterial.Layer.CHILD,
                        org.telegram.ox.OxMode.getMaterialStudy(),14),
                OxMaterial.surface(SkinEngine.isDark()),0);
        return e;
    }

    /** 共用主动作，材质与留白由 OxRows / OxAction 统一处理。 */
    @NonNull
    static TextView button(@NonNull Context c, @NonNull String label,
                           @NonNull Runnable onClick) {
        TextView btn = (TextView) OxRows.primaryButton(c,label,onClick);
        return btn;
    }
}
