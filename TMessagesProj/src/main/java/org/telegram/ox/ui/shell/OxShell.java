package org.telegram.ox.ui.shell;

import android.content.Context;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.LinearLayout;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.SkinEngine;

/**
 * OxUI 根容器：内容区 + 导航，按 {@link NavConfig} 摆位置。
 *
 * <p>五种位置：
 * <ul>
 *   <li>{@link NavConfig.Position#TOP} — 导航在内容上方</li>
 *   <li>{@link NavConfig.Position#ABOVE_INPUT} — 导航在内容下方（输入区之上，由内容区自己处理输入区）</li>
 *   <li>{@link NavConfig.Position#BELOW_INPUT} — 导航在内容下方（输入区之下）</li>
 *   <li>{@link NavConfig.Position#BOTTOM} — 导航贴屏幕底</li>
 *   <li>{@link NavConfig.Position#FLOATING} — 导航悬浮在内容之上</li>
 * </ul>
 *
 * <p>内容区由 C2–C5 各自的 fragment 提供，这里只给挂载点。
 */
public class OxShell extends FrameLayout {

    /** 内容区。C2–C5 往这里塞。 */
    @NonNull private final FrameLayout content;
    /** 导航。 */
    @NonNull private final OxNavBar nav;

    @Nullable private Runnable onNavChanged;

    public OxShell(@NonNull Context context) {
        super(context);

        content = new FrameLayout(context);
        content.setTag(org.telegram.ox.R.id.ox_component, "shell.content");
        addView(content, new LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));

        nav = new OxNavBar(context);
        addView(nav, new LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        applyConfig(NavConfig.current());
    }

    /** 内容区挂载点。 */
    @NonNull
    public FrameLayout content() {
        return content;
    }

    /** 导航。 */
    @NonNull
    public OxNavBar nav() {
        return nav;
    }

    /** 导航切换回调。 */
    public void setOnNavChanged(@Nullable Runnable r) {
        this.onNavChanged = r;
    }

    /** 换配置，即时生效，不重启不闪烁。 */
    public void applyConfig(@NonNull NavConfig cfg) {
        nav.applyConfig(cfg);
        layoutChildren(cfg);
        if (onNavChanged != null) onNavChanged.run();
    }

    /** 从当前皮肤重读配置并应用。 */
    public void refreshFromSkin() {
        applyConfig(NavConfig.current());
    }

    // ---------- 布局 ----------

    private void layoutChildren(@NonNull NavConfig cfg) {
        // 内容区先铺满
        LayoutParams contentLp = (LayoutParams) content.getLayoutParams();
        contentLp.width = ViewGroup.LayoutParams.MATCH_PARENT;
        contentLp.height = ViewGroup.LayoutParams.MATCH_PARENT;
        contentLp.gravity = Gravity.TOP | Gravity.START;
        contentLp.leftMargin = 0;
        contentLp.topMargin = 0;
        contentLp.rightMargin = 0;
        contentLp.bottomMargin = 0;
        content.setLayoutParams(contentLp);

        if (!cfg.shouldShow()) {
            nav.setVisibility(GONE);
            return;
        }
        nav.setVisibility(VISIBLE);

        LayoutParams navLp = (LayoutParams) nav.getLayoutParams();
        // 悬浮形态宽度跟着内容走，撑满就没有悬浮观感
        navLp.width = cfg.form == NavConfig.Form.FLOATING
                ? ViewGroup.LayoutParams.WRAP_CONTENT
                : ViewGroup.LayoutParams.MATCH_PARENT;
        navLp.height = ViewGroup.LayoutParams.WRAP_CONTENT;

        int margin = dp(12);

        switch (cfg.position) {
            case TOP:
                navLp.gravity = Gravity.TOP | Gravity.CENTER_HORIZONTAL;
                navLp.topMargin = margin;
                navLp.bottomMargin = 0;
                break;

            case ABOVE_INPUT:
            case BELOW_INPUT:
                // 内容区自己管输入区，导航贴内容底部
                navLp.gravity = Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL;
                navLp.bottomMargin = margin;
                navLp.topMargin = 0;
                break;

            case FLOATING:
                navLp.gravity = Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL;
                navLp.bottomMargin = margin;
                navLp.topMargin = 0;
                break;

            case BOTTOM:
            default:
                navLp.gravity = Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL;
                navLp.bottomMargin = cfg.isDocked() ? 0 : margin;
                navLp.topMargin = 0;
                break;
        }

        // 侧轨：靠左，竖排
        if (cfg.isVertical()) {
            navLp.width = ViewGroup.LayoutParams.WRAP_CONTENT;
            navLp.height = ViewGroup.LayoutParams.MATCH_PARENT;
            navLp.gravity = Gravity.START | Gravity.CENTER_VERTICAL;
            navLp.leftMargin = margin;
            navLp.bottomMargin = 0;
            navLp.topMargin = 0;

            // 内容区给侧轨让出宽度
            contentLp.leftMargin = dp(72);
            content.setLayoutParams(contentLp);
        }

        nav.setLayoutParams(navLp);

        // 内容区底部给导航留空间（非悬浮、非侧轨时）
        if (!cfg.isVertical() && cfg.isDocked()) {
            contentLp.bottomMargin = dp(64);
            content.setLayoutParams(contentLp);
        }
    }

    private int dp(float v) {
        return Math.round(TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, v, getResources().getDisplayMetrics()));
    }
}
