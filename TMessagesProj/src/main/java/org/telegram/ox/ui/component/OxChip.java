package org.telegram.ox.ui.component;

import android.content.Context;
import android.view.Gravity;
import android.view.ViewGroup;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.annotation.ColorInt;
import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.skin.ResolvedStyle;

/**
 * 标签（chip）。{@code D1-组件规范.md} §8.5：高 32dp、圆角全圆、
 * 内边距水平 12dp、字号 {@code caption}。
 */
public class OxChip extends OxComponent {

    public static final String ID = "chip";

    @NonNull private final TextView label;

    public OxChip(@NonNull Context context) {
        super(context, buildRoot(context));
        this.label = (TextView) ((LinearLayout) view).getChildAt(0);
        applyCurrentStyle();
    }

    @NonNull
    private static LinearLayout buildRoot(@NonNull Context context) {
        LinearLayout root = new LinearLayout(context);
        root.setOrientation(LinearLayout.HORIZONTAL);
        root.setGravity(Gravity.CENTER);
        root.setClickable(true);
        root.setContentDescription("选项");

        TextView tv = new TextView(context);
        tv.setGravity(Gravity.CENTER);
        tv.setSingleLine(true);
        root.addView(tv, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        return root;
    }

    @NonNull
    @Override
    public String componentId() {
        return ID;
    }

    public void setText(@Nullable CharSequence text) {
        label.setText(text);
    }

    @Override
    protected void applyStyle(@NonNull ResolvedStyle s) {
        float heightDp = dimen(s, "height", OxDefaults.CHIP_HEIGHT);
        float padH = dimen(s, "paddingH", OxDefaults.CHIP_PAD_H);
        float radiusDp = dimen(s, "radius", OxDefaults.CHIP_RADIUS);

        ViewGroup.LayoutParams lp = view.getLayoutParams();
        if (lp != null) {
            lp.height = dp(heightDp);
            view.setLayoutParams(lp);
        } else {
            view.setMinimumHeight(dp(heightDp));
        }
        view.setPadding(dp(padH), 0, dp(padH), 0);

        int bg = color(s, "background", OxDefaults.SURFACE);
        int border = color(s, "borderColor", 0);
        float borderW = dimen(s, "borderWidth", 0);
        view.setBackground(roundedBackground(bg, radiusDp, border, borderW));

        applyText(label, s, OxDefaults.TEXT, OxDefaults.FONT_CAPTION);
    }
}
