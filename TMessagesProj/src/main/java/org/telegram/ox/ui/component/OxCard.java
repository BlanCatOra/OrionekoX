package org.telegram.ox.ui.component;

import android.content.Context;
import android.view.ViewGroup;
import android.widget.FrameLayout;

import androidx.annotation.NonNull;

import org.telegram.ox.ui.skin.ResolvedStyle;

/**
 * 卡片。{@code D1-组件规范.md} §9.1：圆角 {@code radius.md}（12dp）、
 * 内边距 16dp、层次 {@code elevation.1}。
 */
public class OxCard extends OxComponent {

    public static final String ID = "card";

    @NonNull private final FrameLayout container;

    public OxCard(@NonNull Context context) {
        super(context, new FrameLayout(context));
        this.container = (FrameLayout) view;
        applyCurrentStyle();
    }

    @NonNull
    @Override
    public String componentId() {
        return ID;
    }

    @NonNull
    public FrameLayout container() {
        return container;
    }

    @Override
    protected void applyStyle(@NonNull ResolvedStyle s) {
        float radiusDp = dimen(s, "radius", OxDefaults.CARD_RADIUS);
        float pad = dimen(s, "padding", OxDefaults.CARD_PAD);

        view.setPadding(dp(pad), dp(pad), dp(pad), dp(pad));

        int bg = color(s, "background", OxDefaults.WHITE);
        int border = color(s, "borderColor", 0);
        float borderW = dimen(s, "borderWidth", 0);
        view.setBackground(roundedBackground(bg, radiusDp, border, borderW));

        float elevation = dimen(s, "elevation", 1f);
        view.setElevation(dp(elevation));
    }
}
