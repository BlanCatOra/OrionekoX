package org.telegram.ox.ui.component;

import android.content.Context;
import android.graphics.drawable.GradientDrawable;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.annotation.ColorInt;
import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.skin.ColorParser;
import org.telegram.ox.ui.skin.ResolvedStyle;

/**
 * 取色器。{@code D1-组件规范.md} §8：色板 + 当前色 + 对比度提示。
 *
 * <p>色板是预设的常用色，点一下切换。对比度低于门槛时标红提示，但允许保存。
 */
public class OxColorPicker extends OxComponent {

    public static final String ID = "colorPicker";

    /** 预设色板。 */
    @NonNull
    public static final String[] SWATCHES = {
            "#F7F3E8", "#ECE6D6", "#0E2A24", "#56655E",
            "#C8EF6A", "#4D6C3B", "#D97757", "#CE6549",
            "#0B0C0B", "#151815", "#EDE9DC", "#8A9287",
            "#F8FAF6", "#EFE8DA", "#1F1D19", "#5D5748",
    };

    @NonNull private final LinearLayout swatchRow;
    @NonNull private final TextView current;
    @NonNull private final TextView contrast;

    @ColorInt private int selected = 0xFF000000;
    @Nullable private OnPick onPick;
    @ColorInt private int against = 0xFFFFFFFF;

    public interface OnPick {
        void onPick(@ColorInt int color);
    }

    public OxColorPicker(@NonNull Context context) {
        super(context, buildRoot(context));
        LinearLayout root = (LinearLayout) view;
        this.swatchRow = (LinearLayout) root.getChildAt(0);
        LinearLayout bottom = (LinearLayout) root.getChildAt(1);
        this.current = (TextView) bottom.getChildAt(0);
        this.contrast = (TextView) bottom.getChildAt(1);

        buildSwatches(context);
        applyCurrentStyle();
    }

    @NonNull
    private static LinearLayout buildRoot(@NonNull Context context) {
        LinearLayout root = new LinearLayout(context);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(0, dp(context, 8), 0, dp(context, 8));

        LinearLayout row = new LinearLayout(context);
        row.setOrientation(LinearLayout.HORIZONTAL);
        root.addView(row, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        LinearLayout bottom = new LinearLayout(context);
        bottom.setOrientation(LinearLayout.HORIZONTAL);
        bottom.setGravity(Gravity.CENTER_VERTICAL);
        bottom.setPadding(0, dp(context, 8), 0, 0);

        TextView cur = new TextView(context);
        cur.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12);
        bottom.addView(cur, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        TextView con = new TextView(context);
        con.setTextSize(TypedValue.COMPLEX_UNIT_SP, 11);
        bottom.addView(con);

        root.addView(bottom, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        return root;
    }

    private void buildSwatches(@NonNull Context context) {
        swatchRow.removeAllViews();
        for (String hex : SWATCHES) {
            View sw = new View(context);
            GradientDrawable d = new GradientDrawable();
            d.setShape(GradientDrawable.OVAL);
            d.setColor(ColorParser.parse(hex, 0xFFCCCCCC));
            sw.setBackground(d);
            sw.setClickable(true);
            sw.setContentDescription("开关");

            final String h = hex;
            sw.setOnClickListener(v -> {
                selected = ColorParser.parse(h, 0xFF000000);
                updateCurrent();
                if (onPick != null) onPick.onPick(selected);
            });
            org.telegram.ox.ui.motion.OxMotion.press(sw);

            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                    dp(context, 28), dp(context, 28));
            lp.rightMargin = dp(context, 6);
            swatchRow.addView(sw, lp);
        }
    }

    @NonNull
    @Override
    public String componentId() {
        return ID;
    }

    public void setColor(@ColorInt int color) {
        selected = color;
        updateCurrent();
    }

    /** 设置对比基准色（通常是背景色）。 */
    public void setAgainst(@ColorInt int color) {
        against = color;
        updateCurrent();
    }

    public void setOnPick(@Nullable OnPick l) {
        onPick = l;
    }

    private void updateCurrent() {
        current.setText(ColorParser.toHex(selected));
        double ratio = contrastRatio(selected, against);
        boolean pass = ratio >= 4.5;
        contrast.setText(String.format("%.2f:1 %s", ratio, pass ? "✓" : "⚠ 低于 4.5"));
        contrast.setTextColor(pass ? 0xFF3F7A4A : 0xFFCE6549);
    }

    /** WCAG 2.x 对比度。 */
    public static double contrastRatio(@ColorInt int a, @ColorInt int b) {
        double la = luminance(a);
        double lb = luminance(b);
        double hi = Math.max(la, lb);
        double lo = Math.min(la, lb);
        return (hi + 0.05) / (lo + 0.05);
    }

    private static double luminance(@ColorInt int c) {
        double r = ((c >> 16) & 0xFF) / 255.0;
        double g = ((c >> 8) & 0xFF) / 255.0;
        double b = (c & 0xFF) / 255.0;
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b);
    }

    private static double lin(double v) {
        return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
    }

    @Override
    protected void applyStyle(@NonNull ResolvedStyle s) {
        ResolvedStyle page = org.telegram.ox.ui.skin.SkinEngine.resolve(
                "page", null, org.telegram.ox.ui.skin.SkinEngine.STATE_DEFAULT, null);
        current.setTextColor(page.color("secondary", 0xFF888888));
        updateCurrent();
    }

    private static int dp(@NonNull Context context, float v) {
        return Math.round(TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, v, context.getResources().getDisplayMetrics()));
    }
}
