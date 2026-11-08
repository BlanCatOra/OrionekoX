package org.telegram.ox.ui.component;

import android.content.Context;
import android.text.TextUtils;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.ViewGroup;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.annotation.ColorInt;
import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.skin.ResolvedStyle;

/**
 * 消息气泡。五种变体：
 * <ul>
 *   <li>{@code bubble.out} — 出向（用户自己）</li>
 *   <li>{@code bubble.in} — 入向（Agent）</li>
 *   <li>{@code bubble.system} — 系统消息，居中无底</li>
 *   <li>{@code bubble.tool} — 工具调用，扁平行</li>
 *   <li>{@code bubble.working} — 处理中，带省略号</li>
 * </ul>
 *
 * <p>尺寸取自 {@code D1-组件规范.md} §3：圆角 {@code radius.lg}（20dp）、
 * 最大宽度 78%、内边距水平 14dp 垂直 10dp。
 *
 * <p>这个类只画气泡本身，不含头像和名字。头像由 C2 的 message cell 负责。
 */
public class OxBubble extends OxComponent {

    public static final String ID_OUT = "bubble.out";
    public static final String ID_IN = "bubble.in";
    public static final String ID_SYSTEM = "bubble.system";
    public static final String ID_TOOL = "bubble.tool";
    public static final String ID_WORKING = "bubble.working";

    @NonNull private String id;
    @NonNull private final TextView body;

    public OxBubble(@NonNull Context context, @NonNull String componentId) {
        super(context, buildRoot(context));
        this.id = componentId;
        this.body = (TextView) ((LinearLayout) view).getChildAt(0);
        applyCurrentStyle();
    }

    /**
     * 切换气泡类型。
     *
     * <p>列表里一行可能在不同消息类型间复用（RecyclerView 回收），
     * 所以 id 必须可换。换完立刻重新取样式。
     */
    public void setBubbleId(@NonNull String newId) {
        if (id.equals(newId)) return;
        this.id = newId;
        view.setTag(org.telegram.ox.R.id.ox_component, newId);
        applyCurrentStyle();
    }

    @NonNull
    private static LinearLayout buildRoot(@NonNull Context context) {
        LinearLayout root = new LinearLayout(context);
        root.setOrientation(LinearLayout.VERTICAL);

        TextView tv = new TextView(context);
        // 不开 setTextIsSelectable：那会让系统文本选择菜单拦截长按，
        // 我们的长按菜单就出不来了。复制走 OxChatMenu 的「复制」项。
        root.addView(tv, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        return root;
    }

    @NonNull
    @Override
    public String componentId() {
        return id;
    }

    public void setText(@Nullable CharSequence text) {
        body.setText(text);
    }

    @NonNull
    public TextView body() {
        return body;
    }

    /** 最大宽度，按屏幕宽度的比例算。默认 78%。 */
    public void setMaxWidthRatio(float ratio) {
        maxWidthRatio = ratio;
        applyCurrentStyle();
    }

    private float maxWidthRatio = 0.78f;
    private int maxWidthPx = 0;

    /** 当前最大宽度像素值，C2 的 message cell 用它算布局。 */
    public int maxWidthPx() {
        return maxWidthPx;
    }

    @Override
    protected void applyStyle(@NonNull ResolvedStyle s) {
        float radiusDp = dimen(s, "radius", defaultRadiusDp());
        float padH = dimen(s, "paddingH", defaultPadH());
        float padV = dimen(s, "paddingV", defaultPadV());

        view.setPadding(dp(padH), dp(padV), dp(padH), dp(padV));

        // 最大宽度：给内部 TextView 设 maxWidth，让它换行而不是撑满父容器
        int screenW = context.getResources().getDisplayMetrics().widthPixels;
        int maxW = Math.round(screenW * dimen(s, "maxWidth", maxWidthRatio));
        ViewGroup.LayoutParams lp = view.getLayoutParams();
        if (lp != null) {
            lp.width = ViewGroup.LayoutParams.WRAP_CONTENT;
            view.setLayoutParams(lp);
        }
        // 减去左右内边距，否则气泡会比预期宽
        int innerMax = Math.max(0, maxW - view.getPaddingLeft() - view.getPaddingRight());
        body.setMaxWidth(innerMax);
        view.setTag(org.telegram.ox.R.id.ox_component, componentId());
        maxWidthPx = maxW;

        // 背景
        if (ID_SYSTEM.equals(id)) {
            view.setBackground(null);
            ((LinearLayout) view).setGravity(Gravity.CENTER);
        } else {
            int bg = color(s, "background", defaultBackground());
            int border = color(s, "borderColor", 0);
            float borderW = dimen(s, "borderWidth", 0);
            view.setBackground(roundedBackground(bg, radiusDp, border, borderW));
        }

        // 文字
        applyText(body, s, defaultForeground(), defaultFontSizeSp());
        float lineHeight = dimen(s, "lineHeight", OxDefaults.LINE_HEIGHT);
        body.setLineSpacing(0, lineHeight);
    }

    // ---------- 默认值 ----------

    private float defaultRadiusDp() {
        return ID_TOOL.equals(id) ? 8f : 20f;
    }

    private float defaultPadH() {
        return ID_TOOL.equals(id) ? 12f : 14f;
    }

    private float defaultPadV() {
        return ID_TOOL.equals(id) ? 8f : 10f;
    }

    @ColorInt
    private int defaultBackground() {
        if (ID_SYSTEM.equals(id)) return OxDefaults.TRANSPARENT;
        return OxDefaults.SURFACE;
    }

    @ColorInt
    private int defaultForeground() {
        return OxDefaults.TEXT;
    }

    private float defaultFontSizeSp() {
        return 16f;
    }
}
