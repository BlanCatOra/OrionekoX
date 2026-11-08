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
 * 分组标题。{@code D1-组件规范.md} §7.2：高 40dp、内边距水平 16dp、
 * 字号 {@code caption}、颜色 {@code textSecondary}。
 */
public class OxSectionHeader extends OxComponent {

    public static final String ID = "sectionHeader";

    @NonNull private final TextView label;

    public OxSectionHeader(@NonNull Context context) {
        super(context, buildRoot(context));
        this.label = (TextView) ((LinearLayout) view).getChildAt(0);
        applyCurrentStyle();
    }

    @NonNull
    private static LinearLayout buildRoot(@NonNull Context context) {
        LinearLayout root = new LinearLayout(context);
        root.setOrientation(LinearLayout.HORIZONTAL);
        root.setGravity(Gravity.CENTER_VERTICAL);

        TextView tv = new TextView(context);
        tv.setSingleLine(true);
        root.addView(tv, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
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
        float heightDp = dimen(s, "height", OxDefaults.SECTION_HEADER_HEIGHT);
        float padH = dimen(s, "paddingH", OxDefaults.LIST_ITEM_PAD_H);

        ViewGroup.LayoutParams lp = view.getLayoutParams();
        if (lp != null) {
            lp.height = dp(heightDp);
            view.setLayoutParams(lp);
        } else {
            view.setMinimumHeight(dp(heightDp));
        }
        view.setPadding(dp(padH), 0, dp(padH), 0);
        view.setBackground(null);

        applyText(label, s, OxDefaults.TEXT_SECONDARY, OxDefaults.FONT_CAPTION);
    }
}
