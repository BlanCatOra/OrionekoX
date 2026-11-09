package org.telegram.ox.ui.component;

import android.content.Context;
import android.graphics.drawable.GradientDrawable;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.LinearLayout;
import android.widget.SeekBar;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.skin.ResolvedStyle;

/**
 * 滑块。{@code D1-组件规范.md} §8.2：轨道高 4dp、滑块 20dp、带数值显示。
 */
public class OxSlider extends OxComponent {

    public static final String ID = "slider";

    @NonNull private final TextView label;
    @NonNull private final TextView value;
    @NonNull private final SeekBar bar;

    private float min = 0f;
    private float max = 100f;
    private float step = 1f;
    @Nullable private OnChange onChange;

    public interface OnChange {
        void onChange(float value);
    }

    public OxSlider(@NonNull Context context) {
        super(context, buildRoot(context));
        LinearLayout root = (LinearLayout) view;
        LinearLayout head = (LinearLayout) root.getChildAt(0);
        this.label = (TextView) head.getChildAt(0);
        this.value = (TextView) head.getChildAt(1);
        this.bar = (SeekBar) root.getChildAt(1);

        bar.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override public void onProgressChanged(SeekBar sb, int progress, boolean fromUser) {
                if (!fromUser) return;
                float v = min + progress * step;
                value.setText(fmt(v));
                // 步进触感（Q02）。
                //
                // 原来滑块完全没触感——用户拖的时候只能靠看数字确认到了哪一档。
                // OxHaptic 的 STEP 自带 60ms 节流，连续滑动不会震成一片；
                // 关闭或跟随系统时由 OxHaptic.enabled() 统一判断。
                org.telegram.ox.ui.motion.OxHaptic.play(sb,
                        org.telegram.ox.ui.motion.OxHaptic.Kind.STEP);
                if (onChange != null) onChange.onChange(v);
            }
            @Override public void onStartTrackingTouch(SeekBar sb) {}
            @Override public void onStopTrackingTouch(SeekBar sb) {}
        });

        applyCurrentStyle();
    }

    @NonNull
    private static LinearLayout buildRoot(@NonNull Context context) {
        LinearLayout root = new LinearLayout(context);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(0, dp(context, 8), 0, dp(context, 8));

        LinearLayout head = new LinearLayout(context);
        head.setOrientation(LinearLayout.HORIZONTAL);
        head.setGravity(Gravity.CENTER_VERTICAL);

        TextView l = new TextView(context);
        l.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
        head.addView(l, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        TextView v = new TextView(context);
        v.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13);
        head.addView(v);

        root.addView(head, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        SeekBar sb = new SeekBar(context);
        sb.setMax(100);
        root.addView(sb, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        return root;
    }

    @NonNull
    @Override
    public String componentId() {
        return ID;
    }

    public void setLabel(@Nullable CharSequence text) {
        label.setText(text);
    }

    public void setRange(float min, float max, float step) {
        this.min = min;
        this.max = max;
        this.step = step <= 0 ? 1f : step;
        int steps = Math.max(1, Math.round((max - min) / this.step));
        bar.setMax(steps);
    }

    public void setValue(float v) {
        int progress = Math.round((v - min) / step);
        bar.setProgress(Math.max(0, Math.min(bar.getMax(), progress)));
        value.setText(fmt(v));
    }

    public void setOnChange(@Nullable OnChange l) {
        onChange = l;
    }

    @NonNull
    private static String fmt(float v) {
        if (v == Math.round(v)) return String.valueOf((int) v);
        return String.format("%.2f", v);
    }

    @Override
    protected void applyStyle(@NonNull ResolvedStyle s) {
        ResolvedStyle page = org.telegram.ox.ui.skin.SkinEngine.resolve(
                "page", null, org.telegram.ox.ui.skin.SkinEngine.STATE_DEFAULT, null);
        int text = page.color("foreground", 0xFF000000);
        int secondary = page.color("secondary", 0xFF888888);
        int accent = page.color("accent", 0xFF4CAF50);

        label.setTextColor(text);
        value.setTextColor(secondary);

        // SeekBar 着色
        bar.getProgressDrawable().setTint(accent);
        bar.getThumb().setTint(accent);
    }

    private static int dp(@NonNull Context context, float v) {
        return Math.round(TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, v, context.getResources().getDisplayMetrics()));
    }
}
