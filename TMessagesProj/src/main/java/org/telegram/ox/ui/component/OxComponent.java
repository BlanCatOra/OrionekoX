package org.telegram.ox.ui.component;

import android.content.Context;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.util.TypedValue;
import android.view.View;
import android.widget.TextView;

import androidx.annotation.ColorInt;
import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.ScopeKey;
import org.telegram.ox.ui.skin.SkinEngine;

/**
 * 所有 OxUI 组件的基类。
 *
 * <p>三条硬约束（简报 B2）：
 * <ol>
 *   <li>组件只从 {@link SkinEngine#resolve} 拿样式，自己不写死任何颜色、尺寸、圆角</li>
 *   <li>状态变化重新取样式；皮肤变更重绘，不重建</li>
 *   <li>触控区 ≥ 48dp</li>
 * </ol>
 *
 * <p>子类实现 {@link #componentId()} 和 {@link #applyStyle(ResolvedStyle)}，
 * 其余（状态管理、皮肤监听、组件自省）都在这里统一处理。
 */
public abstract class OxComponent {

    /** 最小触控区，dp。 */
    public static final float MIN_TOUCH_DP = 48f;

    @NonNull protected final Context context;
    @NonNull protected final View view;

    @Nullable private String variant;
    @NonNull private ScopeKey scope = ScopeKey.GLOBAL;

    private int stateFlags = SkinEngine.STATE_DEFAULT;
    private int appliedRevision = -1;

    private final SkinEngine.SkinListener listener = new SkinEngine.SkinListener() {
        @Override
        public void onSkinChanged(int newRevision) {
            // 只重绘，不重建
            applyCurrentStyle();
        }
    };

    protected OxComponent(@NonNull Context context, @NonNull View view) {
        this.context = context;
        this.view = view;
        view.setMinimumWidth(dp(MIN_TOUCH_DP));
        view.setMinimumHeight(dp(MIN_TOUCH_DP));
        view.setTag(org.telegram.ox.R.id.ox_component, componentId());
        SkinEngine.addListener(listener);
    }

    // ---------- 子类实现 ----------

    /** 组件 id，必须和 {@code D1-组件规范.md} 的标题名一致，如 {@code button.primary}。 */
    @NonNull
    public abstract String componentId();

    /** 把解析出来的样式应用到 View 上。 */
    protected abstract void applyStyle(@NonNull ResolvedStyle style);

    // ---------- 状态 ----------

    public void setVariant(@Nullable String variant) {
        if (eq(this.variant, variant)) return;
        this.variant = variant;
        applyCurrentStyle();
    }

    @Nullable
    public String variant() {
        return variant;
    }

    public void setScope(@NonNull ScopeKey scope) {
        if (this.scope.equals(scope)) return;
        this.scope = scope;
        applyCurrentStyle();
    }

    @NonNull
    public ScopeKey scope() {
        return scope;
    }

    public void setState(int stateFlags) {
        if (this.stateFlags == stateFlags) return;
        this.stateFlags = stateFlags;
        applyCurrentStyle();
    }

    public int state() {
        return stateFlags;
    }

    /** 按下 / 抬起，复用原生状态逻辑，不额外加动画。 */
    public void setPressedState(boolean pressed) {
        setState(pressed
                ? (stateFlags | SkinEngine.STATE_PRESSED)
                : (stateFlags & ~SkinEngine.STATE_PRESSED));
    }

    public void setEnabledState(boolean enabled) {
        view.setEnabled(enabled);
        setState(enabled
                ? (stateFlags & ~SkinEngine.STATE_DISABLED)
                : (stateFlags | SkinEngine.STATE_DISABLED));
    }

    public void setSelectedState(boolean selected) {
        setState(selected
                ? (stateFlags | SkinEngine.STATE_SELECTED)
                : (stateFlags & ~SkinEngine.STATE_SELECTED));
    }

    // ---------- 解析 ----------

    /** 当前样式。 */
    @NonNull
    public ResolvedStyle style() {
        return SkinEngine.resolve(componentId(), variant, stateFlags, scope);
    }

    /** 重新取样式并应用。皮肤变更、状态变更、变体变更都走这里。 */
    public void applyCurrentStyle() {
        ResolvedStyle s = style();
        appliedRevision = s.revision;
        view.setTag(org.telegram.ox.R.id.ox_component, componentId());
        applyStyle(s);
        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) applyMaterialRole();
    }

    /** Global material roles run after skin resolution, preserving explicit editor samples. */
    private void applyMaterialRole() {
        String id=componentId();
        if(id==null)return;
        boolean dark=SkinEngine.isDark();
        org.telegram.ox.ui.shell.OxMaterial.Study study=org.telegram.ox.OxMode.getMaterialStudy();
        if(id.startsWith("button.")) {
            org.telegram.ox.ui.shell.OxAction.apply(view,id.equals("button.danger")
                    ?org.telegram.ox.ui.shell.OxAction.Role.DANGER
                    :id.equals("button.primary")?org.telegram.ox.ui.shell.OxAction.Role.PRIMARY
                    :org.telegram.ox.ui.shell.OxAction.Role.SECONDARY);
        } else if(id.equals("input")) {
            org.telegram.ox.ui.shell.OxMaterial.apply(view,
                    org.telegram.ox.ui.shell.OxMaterial.resolve(org.telegram.ox.ui.shell.OxMaterial.Layer.CONTROL,study,16),
                    org.telegram.ox.ui.shell.OxMaterial.surface(dark),0);
            materialText(view,org.telegram.ox.ui.shell.OxMaterial.foreground(dark));
        } else if(id.equals("card")) {
            org.telegram.ox.ui.shell.OxMaterial.apply(view,
                    org.telegram.ox.ui.shell.OxMaterial.resolve(org.telegram.ox.ui.shell.OxMaterial.Layer.CONTENT,study,20),
                    org.telegram.ox.ui.shell.OxMaterial.surface(dark),0);
        }
        if((stateFlags & SkinEngine.STATE_DISABLED)!=0)view.setAlpha(.45f);
        else view.setAlpha(1f);
    }
    private void materialText(View target,int color) {
        if(target instanceof TextView) {
            ((TextView)target).setTextColor(color);
            if(target instanceof android.widget.EditText)((android.widget.EditText)target).setHintTextColor(
                    org.telegram.ox.ui.shell.OxMaterial.muted(SkinEngine.isDark()));
        } else if(target instanceof android.view.ViewGroup) {
            android.view.ViewGroup group=(android.view.ViewGroup)target;
            for(int i=0;i<group.getChildCount();i++)materialText(group.getChildAt(i),color);
        }
    }

    /** 上次应用的皮肤版本号。 */
    public int appliedRevision() {
        return appliedRevision;
    }

    // ---------- 工具 ----------

    /** dp 转 px。 */
    protected int dp(float value) {
        return Math.round(TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, value, context.getResources().getDisplayMetrics()));
    }

    /** 取颜色，带 fallback。 */
    @ColorInt
    protected int color(@NonNull ResolvedStyle s, @NonNull String prop, @ColorInt int fallback) {
        return s.color(prop, fallback);
    }

    /** 取尺寸，带 fallback。 */
    protected float dimen(@NonNull ResolvedStyle s, @NonNull String prop, float fallback) {
        return s.dimen(prop, fallback);
    }

    /** 取尺寸并转 px。 */
    protected int dimenPx(@NonNull ResolvedStyle s, @NonNull String prop, float fallbackDp) {
        return dp(dimen(s, prop, fallbackDp));
    }

    /** 造一个圆角矩形背景。 */
    @NonNull
    protected GradientDrawable roundedBackground(@ColorInt int fill, float radiusDp,
                                                 @ColorInt int strokeColor, float strokeWidthDp) {
        GradientDrawable d = new GradientDrawable();
        d.setShape(GradientDrawable.RECTANGLE);
        d.setColor(fill);
        d.setCornerRadius(dp(radiusDp));
        if (strokeWidthDp > 0) {
            d.setStroke(dp(strokeWidthDp), strokeColor);
        }
        return d;
    }

    /** 给 TextView 套字号、字重、颜色。 */
    protected void applyText(@NonNull TextView tv, @NonNull ResolvedStyle s,
                             @ColorInt int fallbackColor, float fallbackSizeSp) {
        tv.setTextColor(color(s, "foreground", fallbackColor));
        tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, dimen(s, "fontSize", fallbackSizeSp));
        int weight = Math.round(dimen(s, "fontWeight", 400));
        tv.setTypeface(tv.getTypeface(), weight >= 600
                ? android.graphics.Typeface.BOLD : android.graphics.Typeface.NORMAL);
    }

    /** 组件自省：导出 id、变体、bounds，C3 的「点哪改哪」用。 */
    @NonNull
    public String describe() {
        int[] loc = new int[2];
        view.getLocationOnScreen(loc);
        return "{\"id\":\"" + componentId() + "\""
                + ",\"variant\":" + (variant == null ? "null" : "\"" + variant + "\"")
                + ",\"x\":" + loc[0]
                + ",\"y\":" + loc[1]
                + ",\"w\":" + view.getWidth()
                + ",\"h\":" + view.getHeight() + "}";
    }

    /** 解绑，移除皮肤监听。View 被回收时必须调用。 */
    public void release() {
        SkinEngine.removeListener(listener);
    }

    @NonNull
    public View view() {
        return view;
    }

    private static boolean eq(@Nullable String a, @Nullable String b) {
        return a == null ? b == null : a.equals(b);
    }
}
