package org.telegram.ox.ui.message;

import android.content.Context;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.icon.OxIconDrawable;
import org.telegram.ox.ui.icon.OxIcons;
import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.SkinEngine;

/**
 * 折叠卡片：思考和工具调用共用。设计稿 D1 定稿 3-1 / 3-2。
 *
 * <p>结构是「头部 + 展开区」两段：
 * <ul>
 *   <li>头部：标记（✓ / ✗ / 无）+ 标题 + 副行 + 展开箭头</li>
 *   <li>展开区：等宽文字，底色比卡片深一点</li>
 * </ul>
 *
 * <p>两种卡片的差别只在配色：思考用 surface 底 + 暖灰展开区，
 * 工具成功用浅绿底 + 半透明白展开区，工具失败用浅红底。
 */
public class OxCollapseCard extends LinearLayout {

    // ---------- 规格（dp / sp）----------

    /** 卡片圆角。 */
    private static final float RADIUS = 16f;
    /** 卡片左右外边距。 */
    private static final float MARGIN_H = 20f;
    /** 卡片内左边距。 */
    private static final float PAD_L = 16f;
    /** 卡片内右边距。 */
    private static final float PAD_R = 16f;
    /** 头部上下内边距。 */
    private static final float HEAD_PAD_V = 14f;
    /** 标记宽度。 */
    private static final float MARK_W = 17f;
    /** 标记到标题的间距。 */
    private static final float MARK_GAP = 8f;
    /** 标记字号。 */
    private static final float MARK_SP = 13f;
    /** 标题字号。 */
    private static final float TITLE_SP = 15f;
    /** 标题行高。 */
    private static final float TITLE_H = 22f;
    /** 副行字号。 */
    private static final float SUB_SP = 12f;
    /** 副行行高。 */
    private static final float SUB_H = 16f;
    /** 标题到副行的间距。 */
    private static final float TITLE_GAP = 3f;
    /** 展开箭头尺寸。 */
    private static final float ARROW = 15f;
    /** 展开区左右内边距。 */
    private static final float BODY_PAD_H = 16f;
    /** 展开区上下内边距。 */
    private static final float BODY_PAD_V = 14f;
    /** 展开区字号。 */
    private static final float BODY_SP = 11f;
    /** 展开区行高倍数。 */
    private static final float BODY_LINE_MULT = 1.7f;

    /** 卡片类型。 */
    public enum Kind {
        /** 思考：surface 底，暖灰展开区。 */
        THINKING,
        /** 工具成功：浅绿底，半透明白展开区。 */
        TOOL_OK,
        /** 工具失败：浅红底。 */
        TOOL_FAIL
    }

    /** 展开状态变化回调。 */
    public interface OnExpand {
        void onExpand(boolean expanded);
    }

    @NonNull private final LinearLayout head;
    @NonNull private final TextView mark;
    @NonNull private final TextView title;
    @NonNull private final TextView sub;
    @NonNull private final ImageView arrow;
    @NonNull private final LinearLayout body;
    @NonNull private final TextView bodyText;

    @NonNull private Kind kind = Kind.THINKING;
    private boolean expanded;

    @Nullable private OnExpand onExpand;

    public OxCollapseCard(@NonNull Context context) {
        super(context);

        setOrientation(VERTICAL);
        setClickable(true);
        setFocusable(true);

        // ---------- 头部 ----------
        head = new LinearLayout(context);
        head.setOrientation(HORIZONTAL);
        head.setGravity(Gravity.TOP);
        head.setPadding(dp(PAD_L), dp(HEAD_PAD_V), dp(PAD_R), dp(HEAD_PAD_V));

        mark = new TextView(context);
        mark.setTextSize(TypedValue.COMPLEX_UNIT_SP, MARK_SP);
        mark.setTypeface(OxFonts.regular(context));
        mark.setIncludeFontPadding(false);
        mark.setGravity(Gravity.CENTER);
        LinearLayout.LayoutParams markLp = new LinearLayout.LayoutParams(
                dp(MARK_W), ViewGroup.LayoutParams.WRAP_CONTENT);
        markLp.rightMargin = dp(MARK_GAP);
        markLp.topMargin = dp(2);
        head.addView(mark, markLp);

        LinearLayout col = new LinearLayout(context);
        col.setOrientation(VERTICAL);

        title = new TextView(context);
        title.setTextSize(TypedValue.COMPLEX_UNIT_SP, TITLE_SP);
        title.setTypeface(OxFonts.medium(context));
        title.setIncludeFontPadding(false);
        title.setSingleLine(true);
        col.addView(title, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(TITLE_H)));

        sub = new TextView(context);
        sub.setTextSize(TypedValue.COMPLEX_UNIT_SP, SUB_SP);
        sub.setTypeface(OxFonts.regular(context));
        sub.setIncludeFontPadding(false);
        sub.setSingleLine(true);
        LinearLayout.LayoutParams subLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(SUB_H));
        subLp.topMargin = dp(TITLE_GAP);
        col.addView(sub, subLp);

        head.addView(col, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        arrow = new ImageView(context);
        arrow.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        arrow.setImageDrawable(new OxIconDrawable(OxIcons.get("arrowDown")));
        LinearLayout.LayoutParams arrowLp = new LinearLayout.LayoutParams(
                dp(ARROW), dp(ARROW));
        arrowLp.leftMargin = dp(8);
        arrowLp.topMargin = dp(4);
        head.addView(arrow, arrowLp);

        addView(head, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // ---------- 展开区 ----------
        body = new LinearLayout(context);
        body.setOrientation(VERTICAL);
        body.setPadding(dp(BODY_PAD_H), dp(BODY_PAD_V), dp(BODY_PAD_H), dp(BODY_PAD_V));
        body.setVisibility(GONE);

        bodyText = new TextView(context);
        bodyText.setTextSize(TypedValue.COMPLEX_UNIT_SP, BODY_SP);
        bodyText.setTypeface(OxFonts.mono());
        bodyText.setIncludeFontPadding(false);
        bodyText.setLineSpacing(0, BODY_LINE_MULT);
        body.addView(bodyText, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        addView(body, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        arrow.setRotation(-90f);  // 初始收起，朝右
        setOnClickListener(v -> toggle());
        org.telegram.ox.ui.motion.OxMotion.press(this);
    }

    // ---------- 对外 ----------

    /** 设置类型。 */
    public void setKind(@NonNull Kind k) {
        kind = k;
        mark.setText(k == Kind.THINKING ? "" : (k == Kind.TOOL_OK ? "\u2713" : "\u2717"));
        applyStyle();
    }

    /** 设置标题和副行。 */
    public void setContent(@NonNull CharSequence t, @Nullable CharSequence s) {
        title.setText(t);
        sub.setText(s == null ? "" : s);
        sub.setVisibility(s == null || s.length() == 0 ? GONE : VISIBLE);
    }

    /** 设置展开区内容。 */
    public void setBody(@Nullable CharSequence text) {
        bodyText.setText(text == null ? "" : text);
        body.setVisibility(text == null || text.length() == 0 ? GONE : VISIBLE);
        if (text == null || text.length() == 0) {
            expanded = false;
            arrow.setRotation(0f);
        }
    }

    /** 展开或收起。 */
    public void setExpanded(boolean e) {
        if (bodyText.getText().length() == 0) return;
        expanded = e;
        body.setVisibility(e ? VISIBLE : GONE);
        // 展开时箭头朝下（指向内容），收起时朝右。
        // 依据：设计稿 3-1 / 3-2 里展开卡片的箭头 path 是
        // 竖线 w=0 h=8.8 + 下方横线 w=8.8 h=4.4，即朝下。
        arrow.setRotation(e ? 0f : -90f);
        if (onExpand != null) onExpand.onExpand(e);
    }

    public boolean isExpanded() {
        return expanded;
    }

    public void setOnExpand(@Nullable OnExpand l) {
        this.onExpand = l;
    }

    public void onSkinChanged() {
        applyStyle();
    }

    // ---------- 内部 ----------

    private void toggle() {
        setExpanded(!expanded);
    }

    private void applyStyle() {
        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
        int fg = page.color("foreground", 0xFF0A251F);
        int muted = page.color("muted", 0xFF666D60);
        int surface = page.color("surface", 0xFFFFFCF3);
        int warm = page.color("accentSoft", 0xFFF6F0DC);
        int okBg = page.color("okBg", 0xFFEDF2E8);
        int failBg = page.color("failBg", 0xFFF7EDEA);
        int okFg = page.color("success", 0xFF1F7A4C);
        int failFg = page.color("error", 0xFFA32B22);

        // 卡片底
        int cardBg;
        int markColor;
        int bodyBg;
        switch (kind) {
            case TOOL_OK:
                cardBg = okBg;
                markColor = okFg;
                bodyBg = 0x80FFFFFF;
                break;
            case TOOL_FAIL:
                cardBg = failBg;
                markColor = failFg;
                bodyBg = 0x80FFFFFF;
                break;
            default:
                cardBg = surface;
                markColor = muted;
                bodyBg = 0xFFECE8DF;
                break;
        }

        GradientDrawable cardDraw = new GradientDrawable();
        cardDraw.setShape(GradientDrawable.RECTANGLE);
        cardDraw.setColor(cardBg);
        cardDraw.setCornerRadius(dp(RADIUS));
        setBackground(cardDraw);

        // 展开区：只有底部两个角是圆的
        GradientDrawable bodyDraw = new GradientDrawable();
        bodyDraw.setShape(GradientDrawable.RECTANGLE);
        bodyDraw.setColor(bodyBg);
        bodyDraw.setCornerRadii(new float[]{
                0, 0, 0, 0,
                dp(RADIUS), dp(RADIUS), dp(RADIUS), dp(RADIUS)});
        body.setBackground(bodyDraw);

        mark.setTextColor(markColor);
        title.setTextColor(fg);
        sub.setTextColor(muted);
        bodyText.setTextColor(kind == Kind.THINKING ? muted : fg);
        arrow.setColorFilter(muted);
    }

    private int dp(float v) {
        return Math.round(TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, v, getResources().getDisplayMetrics()));
    }
}
