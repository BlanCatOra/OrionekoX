package org.telegram.ox.ui.component;

import android.content.Context;
import android.view.Gravity;
import android.view.ViewGroup;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.skin.ResolvedStyle;

/**
 * 徽章。{@code D1-组件规范.md} §8.6：最小 20dp、圆角全圆、
 * 内边距水平 6dp、字号 11sp。
 */
public class OxBadge extends OxComponent {

    public static final String ID = "badge";

    @NonNull private final TextView label;

    public OxBadge(@NonNull Context context) {
        super(context, buildRoot(context));
        this.label = (TextView) ((LinearLayout) view).getChildAt(0);
        applyCurrentStyle();
    }

    @NonNull
    private static LinearLayout buildRoot(@NonNull Context context) {
        LinearLayout root = new LinearLayout(context);
        root.setOrientation(LinearLayout.HORIZONTAL);
        root.setGravity(Gravity.CENTER);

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
        float minSizeDp = dimen(s, "height", OxDefaults.BADGE_MIN_SIZE);
        float padH = dimen(s, "paddingH", OxDefaults.BADGE_PAD_H);
        float radiusDp = dimen(s, "radius", OxDefaults.BADGE_RADIUS);

        view.setMinimumWidth(dp(minSizeDp));
        view.setMinimumHeight(dp(minSizeDp));
        view.setPadding(dp(padH), 0, dp(padH), 0);

        int bg = color(s, "background", OxDefaults.BADGE_BG);
        view.setBackground(roundedBackground(bg, radiusDp, 0, 0));

        applyText(label, s, OxDefaults.WHITE, OxDefaults.FONT_BADGE);
    }
}
