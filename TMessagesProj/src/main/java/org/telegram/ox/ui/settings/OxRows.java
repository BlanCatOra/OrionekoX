package org.telegram.ox.ui.settings;

import android.animation.ValueAnimator;
import android.content.Context;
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
import org.telegram.ox.ui.motion.OxMotion;
import org.telegram.ox.ui.shell.OxMaterial;
import org.telegram.ox.ui.skin.SkinEngine;

/**
 * 设置类页面的行与卡片构造器。
 *
 * <p>OxSettingsSubActivity 里原本有一份实现，但全是 private，
 * 新增页面复用不了。这里抽成静态工具，让 MCP / 工作流 / Skills /
 * 工作区 / 工具策略五个新页面共用同一套尺寸和配色，
 * 避免每页各写一套、彼此差几个 dp。
 *
 * <p>数值全部对齐 OxSettingsSubActivity：行高 46dp、卡片圆角 16dp、
 * 组外边距 16dp、行内边距 16dp、名称 14sp、值 13sp、箭头 13dp。
 *
 * <p>开关是这里自绘的（不用 OxSwitch），因为 OxSwitch 的点击
 * 已经被它自己占用，外面套不上回调；改它又会动到已验收的组件。
 *
 * <p><b>只用 OxUI 组件，不许出现原生 AlertDialog。</b>
 */
public final class OxRows {

    /** 行高。 */
    public static final float ROW_H = 46f;
    /** 行左右内边距。 */
    public static final float ROW_PAD_H = 16f;
    /** 行名称字号。 */
    public static final float ROW_SP = 14f;
    /** 行当前值字号。 */
    public static final float ROW_VALUE_SP = 13f;
    /** 右箭头尺寸。 */
    public static final float ROW_CHEV = 13f;
    /** 当前值到箭头的间距。 */
    public static final float ROW_CHEV_GAP = 6f;

    /** 卡片圆角。 */
    public static final float CARD_RADIUS = 16f;
    /** 卡片左右外边距。 */
    public static final float GROUP_MARGIN_H = 16f;
    /** 组与组之间。 */
    public static final float GROUP_GAP = 18f;
    /** 组标题左右内边距。 */
    public static final float GROUP_PAD_H = 16f;
    /** 组标题上下内边距。 */
    public static final float GROUP_PAD_V = 14f;
    /** 组标题字号。 */
    public static final float GROUP_SP = 15f;

    /** 说明块左右内边距。 */
    public static final float NOTE_PAD_H = 20f;
    /** 说明块上下内边距。 */
    public static final float NOTE_PAD_V = 10f;
    /** 说明块字号。 */
    public static final float NOTE_SP = 12f;

    /** 自绘开关：轨道宽 52dp、高 32dp、滑块 24dp（D1 §8.1）。 */
    private static final float SW_W = 52f;
    private static final float SW_H = 32f;
    private static final float SW_PAD = 4f;

    private OxRows() {}

    // ══════════════════════════════════════════════════════
    // 卡片与分隔
    // ══════════════════════════════════════════════════════

    /** 一张卡片。 */
    @NonNull
    public static LinearLayout card(@NonNull Context c) {
        LinearLayout box = new LinearLayout(c);
        box.setOrientation(LinearLayout.VERTICAL);
        GradientDrawable bg = new GradientDrawable();
        bg.setShape(GradientDrawable.RECTANGLE);
        bg.setColor(surface(c));
        bg.setCornerRadius(dp(c, CARD_RADIUS));
        box.setBackground(bg);
        if (OxMaterial.enabled()) {
            OxMaterial.apply(box,
                    OxMaterial.settingsGroup(org.telegram.ox.OxMode.getMaterialStudy()),
                    OxMaterial.surface(SkinEngine.isDark()), 0);
        }
        return box;
    }

    /** 卡片内分隔线。左右缩进和行内边距对齐。 */
    @NonNull
    public static View divider(@NonNull Context c) {
        View v = new View(c);
        v.setBackgroundColor(border(c));
        LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, Math.max(1, dp(c, 0.5f)));
        p.leftMargin = dp(c, ROW_PAD_H);
        p.rightMargin = dp(c, ROW_PAD_H);
        v.setLayoutParams(p);
        return v;
    }

    /** 组标题。 */
    @NonNull
    public static TextView groupTitle(@NonNull Context c, @NonNull String text) {
        TextView t = new TextView(c);
        t.setText(text);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, GROUP_SP);
        t.setTypeface(OxFonts.medium(c));
        t.setIncludeFontPadding(false);
        t.setTextColor(accent(c));
        t.setPadding(dp(c, GROUP_PAD_H), dp(c, GROUP_PAD_V), dp(c, GROUP_PAD_H), dp(c, 6));
        return t;
    }

    /** 纯高度间隔。 */
    @NonNull
    public static View gap(@NonNull Context c, float h) {
        View v = new View(c);
        v.setLayoutParams(new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(c, h)));
        return v;
    }

    /** 卡片/标题的布局参数：左右留组外边距。 */
    @NonNull
    public static LinearLayout.LayoutParams lp(@NonNull Context c) {
        LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        p.leftMargin = dp(c, GROUP_MARGIN_H);
        p.rightMargin = dp(c, GROUP_MARGIN_H);
        return p;
    }

    // ══════════════════════════════════════════════════════
    // 行
    // ══════════════════════════════════════════════════════

    /** 一行：名称 + 当前值 + 右箭头。点击进下一页（null onClick 自动退化为纯状态行防崩溃）。 */
    @NonNull
    public static View row(@NonNull Context c, @NonNull String label,
                           @NonNull String value, @Nullable Runnable onClick) {
        if (onClick == null) {
            return statusRow(c, label, value);
        }
        LinearLayout line = shell(c);
        // F-09：设置行。
        line.setContentDescription("\u8bbe\u7f6e\u884c");

        line.addView(nameView(c, label), new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        if (!value.isEmpty()) {
            line.addView(valueView(c, value), new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        }

        line.addView(chevron(c), chevronLp(c));
        line.setOnClickListener(v -> onClick.run());
        // J-03：整行背景色变化 + 箭头右移，替代缩放。
        hoverHighlight(line);
        return line;
    }

    /** D09=A / M1.4 / M5.10：纯状态展示行（不可点击、无右箭头、无按压高亮、绝不抛 NPE）。 */
    @NonNull
    public static View statusRow(@NonNull Context c, @NonNull String label,
                                 @NonNull String value) {
        LinearLayout line = shell(c);
        line.setClickable(false);
        line.setFocusable(false);
        line.setContentDescription(value.isEmpty() ? label : (label + "：" + value));

        line.addView(nameView(c, label), new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        if (!value.isEmpty()) {
            line.addView(valueView(c, value), new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        }
        return line;
    }

    /** D09=A：本页弹出选择/详情面板行（使用 ▾ 轻指示，与推新子页的 › 区分）。 */
    @NonNull
    public static View pickerRow(@NonNull Context c, @NonNull String label,
                                 @NonNull String value, @NonNull Runnable onClick) {
        String shown = value.isEmpty() ? "\u25be" : (value + "  \u25be");
        return actionRow(c, label, shown, onClick);
    }

    /** 一行：名称 + 值，无箭头，点了直接执行。 */
    @NonNull
    public static View actionRow(@NonNull Context c, @NonNull String label,
                                 @NonNull String value, @NonNull Runnable onClick) {
        LinearLayout line = shell(c);
        line.setContentDescription("操作");
        line.addView(nameView(c, label), new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        if (!value.isEmpty()) {
            line.addView(valueView(c, value), new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        }
        line.setOnClickListener(v -> onClick.run());
        hoverHighlight(line);
        return line;
    }

    /**
     * 一行：名称 + 副标题 + 开关。
     *
     * @param onToggle 开关变新值时回调
     */
    @NonNull
    public static View switchRow(@NonNull Context c, @NonNull String label,
                                 @Nullable String sub, boolean checked,
                                 @NonNull Toggle onToggle) {
        return switchRow(c, label, sub, checked, true, onToggle);
    }

    /**
     * M1.2 / M1.4：统一开关行（共用 OxSwitch 滑块弹性动画与禁用态，整行唯一点击入口无双重触发）。
     */
    @NonNull
    public static View switchRow(@NonNull Context c, @NonNull String label,
                                 @Nullable String sub, boolean checked,
                                 boolean enabled,
                                 @NonNull Toggle onToggle) {
        LinearLayout line = shell(c);
        line.setEnabled(enabled);
        line.setClickable(enabled);
        line.setFocusable(enabled);
        line.setAlpha(enabled ? 1f : 0.52f);
        line.setContentDescription(label + "，" + (checked ? "已开启" : "已关闭")
                + (enabled ? "" : "，当前不可用"));

        LinearLayout texts = new LinearLayout(c);
        texts.setOrientation(LinearLayout.VERTICAL);
        texts.addView(nameView(c, label), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        if (sub != null && !sub.isEmpty()) {
            TextView s = new TextView(c);
            s.setText(sub);
            s.setTextSize(TypedValue.COMPLEX_UNIT_SP, ROW_VALUE_SP - 1);
            s.setTypeface(OxFonts.regular(c));
            s.setIncludeFontPadding(false);
            s.setTextColor(muted(c));
            s.setMaxLines(2);
            s.setLineSpacing(dp(c, 2), 1f);
            LinearLayout.LayoutParams sp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            sp.topMargin = dp(c, 3);
            texts.addView(s, sp);
        }
        line.addView(texts, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        final Switch sw = new Switch(c);
        sw.setEnabled(enabled);
        // 由整行 line 统一承接点击与无障碍焦点，彻底杜绝点开关与点整行双重执行（M1.4）
        sw.setClickable(false);
        sw.setFocusable(false);
        sw.setCheckedInternal(checked, false);
        LinearLayout.LayoutParams swLp = new LinearLayout.LayoutParams(
                dp(c, SW_W), dp(c, SW_H));
        swLp.leftMargin = dp(c, 12);
        line.addView(sw, swLp);

        line.setAccessibilityDelegate(new View.AccessibilityDelegate() {
            @Override
            public void onInitializeAccessibilityNodeInfo(
                    @NonNull View host,
                    @NonNull android.view.accessibility.AccessibilityNodeInfo info) {
                super.onInitializeAccessibilityNodeInfo(host, info);
                info.setCheckable(true);
                info.setChecked(sw.isCheckedInternal());
                info.setEnabled(enabled);
                info.setClassName("android.widget.Switch");
            }
        });

        if (enabled) {
            line.setOnClickListener(v -> {
                boolean next = !sw.isCheckedInternal();
                sw.setCheckedInternal(next, true);
                line.setContentDescription(label + "，" + (next ? "已开启" : "已关闭"));
                org.telegram.ox.ui.motion.OxHaptic.play(line,
                        org.telegram.ox.ui.motion.OxHaptic.Kind.SELECT);
                onToggle.onChanged(next);
            });
            hoverHighlight(line);
        }
        return line;
    }

    /** 一行：名称 + 值，点击就地编辑。 */
    @NonNull
    public static View editRow(@NonNull Context c, @NonNull String label,
                               @NonNull String value, @NonNull Runnable onClick) {
        LinearLayout line = shell(c);
        line.setContentDescription("可编辑项");
        line.addView(nameView(c, label), new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        TextView v = valueView(c, value);
        v.setMaxLines(1);
        v.setEllipsize(android.text.TextUtils.TruncateAt.MIDDLE);
        v.setMaxWidth(dp(c, 180));
        line.addView(v, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        line.setOnClickListener(v2 -> onClick.run());
        OxMotion.press(line);
        return line;
    }

    // ══════════════════════════════════════════════════════
    // 说明块 / 空状态 / 主按钮
    // ══════════════════════════════════════════════════════

    /** 一段灰色说明文字。 */
    @NonNull
    public static TextView note(@NonNull Context c, @NonNull String text) {
        TextView t = new TextView(c);
        t.setText(text);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, NOTE_SP);
        t.setTypeface(OxFonts.regular(c));
        t.setIncludeFontPadding(false);
        t.setTextColor(muted(c));
        t.setLineSpacing(dp(c, 3), 1f);
        t.setPadding(dp(c, NOTE_PAD_H), dp(c, NOTE_PAD_V), dp(c, NOTE_PAD_H), dp(c, NOTE_PAD_V));
        return t;
    }

    /**
     * 空状态：标题 + 一句提示 + 可选动作。
     *
     * <p>只在列表真的没有数据时显示，不拿假数据占位。
     */
    @NonNull
    public static View empty(@NonNull Context c, @NonNull String title,
                             @NonNull String hint, @Nullable Runnable action,
                             @Nullable String actionLabel) {
        LinearLayout box = new LinearLayout(c);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setGravity(Gravity.CENTER);
        box.setPadding(dp(c, 32), dp(c, 56), dp(c, 32), dp(c, 32));

        TextView t = new TextView(c);
        t.setText(title);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15);
        t.setTypeface(OxFonts.medium(c));
        t.setIncludeFontPadding(false);
        t.setTextColor(foreground(c));
        t.setGravity(Gravity.CENTER);
        box.addView(t, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        TextView h = new TextView(c);
        h.setText(hint);
        h.setTextSize(TypedValue.COMPLEX_UNIT_SP, NOTE_SP);
        h.setTypeface(OxFonts.regular(c));
        h.setIncludeFontPadding(false);
        h.setTextColor(muted(c));
        h.setGravity(Gravity.CENTER);
        h.setLineSpacing(dp(c, 3), 1f);
        LinearLayout.LayoutParams hp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        hp.topMargin = dp(c, 8);
        box.addView(h, hp);

        if (action != null && actionLabel != null) {
            TextView btn = new TextView(c);
            btn.setText(actionLabel);
            btn.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
            btn.setTypeface(OxFonts.medium(c));
            btn.setIncludeFontPadding(false);
            btn.setTextColor(accent(c));
            btn.setGravity(Gravity.CENTER);
            btn.setClickable(true);
            btn.setFocusable(true);
            btn.setContentDescription(actionLabel);
            btn.setPadding(dp(c, 20), dp(c, 12), dp(c, 20), dp(c, 12));
            LinearLayout.LayoutParams bp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            bp.topMargin = dp(c, 18);
            box.addView(btn, bp);
            if (OxMaterial.enabled()) org.telegram.ox.ui.shell.OxAction.apply(btn,
                    org.telegram.ox.ui.shell.OxAction.Role.PRIMARY);
            btn.setOnClickListener(v -> action.run());
            OxMotion.press(btn);
        }
        return box;
    }

    /** 页面底部的整宽主按钮。 */
    @NonNull
    public static View primaryButton(@NonNull Context c, @NonNull String label,
                                     @NonNull Runnable onClick) {
        TextView btn = new TextView(c);
        btn.setText(label);
        btn.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15);
        btn.setTypeface(OxFonts.medium(c));
        btn.setIncludeFontPadding(false);
        btn.setGravity(Gravity.CENTER);
        btn.setClickable(true);
        btn.setFocusable(true);
        btn.setContentDescription(label);
        btn.setMinimumHeight(dp(c, 48));
        GradientDrawable bg = new GradientDrawable();
        bg.setShape(GradientDrawable.RECTANGLE);
        bg.setColor(surface(c));
        bg.setCornerRadius(dp(c, CARD_RADIUS));
        bg.setStroke(Math.max(1, dp(c, 0.5f)), border(c));
        btn.setBackground(bg);
        btn.setTextColor(accent(c));
        if (OxMaterial.enabled()) org.telegram.ox.ui.shell.OxAction.apply(btn,
                org.telegram.ox.ui.shell.OxAction.Role.PRIMARY);
        btn.setOnClickListener(v -> onClick.run());
        OxMotion.press(btn);
        return btn;
    }

    // ══════════════════════════════════════════════════════
    // 自绘开关
    // ══════════════════════════════════════════════════════

    /** 开关回调。 */
    public interface Toggle {
        void onChanged(boolean checked);
    }

    /**
     * 自绘开关。
     *
     * <p>为什么不用 {@code OxSwitch}：它的点击监听在构造里就绑给了
     * 自己的 toggle，外面套不上回调；要改它就得动已验收的组件。
     */
    /**
     * M1.2 / D02：复用 {@link org.telegram.ox.ui.component.OxSwitch.TrackView} 同一渲染与动画内核，
     * 彻底收拢两套独立开关实现。
     */
    public static final class Switch extends FrameLayout {
        @NonNull private final org.telegram.ox.ui.component.OxSwitch.TrackView trackView;

        Switch(@NonNull Context c) {
            super(c);
            setClickable(true);
            setFocusable(true);
            setContentDescription("开关");
            trackView = new org.telegram.ox.ui.component.OxSwitch.TrackView(c);
            trackView.applyThemeDefaults();
            addView(trackView, new FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        }

        @Override
        public void setEnabled(boolean enabled) {
            super.setEnabled(enabled);
            trackView.setEnabled(enabled);
        }

        boolean isCheckedInternal() {
            return trackView.isShown() ? (trackView.isEnabled() ? checkedFlag : checkedFlag) : checkedFlag;
        }

        private boolean checkedFlag;

        void setCheckedInternal(boolean v) {
            setCheckedInternal(v, true);
        }

        void setCheckedInternal(boolean v, boolean animate) {
            checkedFlag = v;
            trackView.applyThemeDefaults();
            trackView.setCheckedState(v, animate);
        }
    }

    // ══════════════════════════════════════════════════════
    // 内部零件
    // ══════════════════════════════════════════════════════

    /**
     * J-03：设置项点击动画——整行背景色变化。
     *
     * <p>照 iOS 设置（{@code UITableViewCell.selectionStyle}）：点下去整行
     * 变亮，松开淡回。不用 ripple（与 J-02 的阻尼感冲突）。
     *
     * <p>背景色从 {@code raised} 过渡到 {@code raisedHover}（raised 提亮 8%），
     * 150ms 淡入淡出。右侧箭头同时右移 2dp 再回弹。
     */
    public static void hoverHighlight(@NonNull View line) {
        Context c = line.getContext();
        final int hover = lighten(color(c, "raised", 0xFF2A2E31), 0.10f);

        // J-03：整行背景色变化。
        //
        // 用 setForeground 叠一层，不动行自己的背景——行贴在组卡片的
        // 圆角胶囊里，改背景会把胶囊切成一堆小方块。
        final GradientDrawable fg = new GradientDrawable();
        fg.setColor(hover);
        fg.setAlpha(0);
        line.setForeground(fg);

        final View chevron = findChevron(line);
        final android.animation.ValueAnimator[] anim = new android.animation.ValueAnimator[1];

        line.setOnTouchListener((v, ev) -> {
            switch (ev.getActionMasked()) {
                case android.view.MotionEvent.ACTION_DOWN:
                    if (anim[0] != null) anim[0].cancel();
                    anim[0] = android.animation.ValueAnimator.ofInt(fg.getAlpha(), 40);
                    anim[0].setDuration(OxMotion.MICRO_MS);
                    anim[0].addUpdateListener(a -> fg.setAlpha((int) a.getAnimatedValue()));
                    anim[0].start();
                    if (chevron != null) chevron.animate().translationX(dp(c, 2))
                            .setDuration(OxMotion.MICRO_MS).start();
                    break;
                case android.view.MotionEvent.ACTION_UP:
                case android.view.MotionEvent.ACTION_CANCEL:
                    if (anim[0] != null) anim[0].cancel();
                    anim[0] = android.animation.ValueAnimator.ofInt(fg.getAlpha(), 0);
                    anim[0].setDuration(OxMotion.MICRO_MS);
                    anim[0].addUpdateListener(a -> fg.setAlpha((int) a.getAnimatedValue()));
                    anim[0].start();
                    if (chevron != null) chevron.animate().translationX(0f)
                            .setDuration(OxMotion.MICRO_MS).start();
                    break;
                default:
                    break;
            }
            return false;  // 不消费，让 onClick 照常触发
        });
    }

    /** 找行里的右箭头（tag = "chevron"）。 */
    @Nullable
    private static View findChevron(@NonNull View line) {
        if (!(line instanceof android.view.ViewGroup)) return null;
        android.view.ViewGroup g = (android.view.ViewGroup) line;
        for (int i = 0; i < g.getChildCount(); i++) {
            View child = g.getChildAt(i);
            if ("chevron".equals(child.getTag())) return child;
        }
        return null;
    }

    /** 把颜色提亮指定比例（0-1）。 */
    static int lighten(int color, float amount) {
        int a = android.graphics.Color.alpha(color);
        int r = android.graphics.Color.red(color);
        int g = android.graphics.Color.green(color);
        int b = android.graphics.Color.blue(color);
        r = Math.min(255, Math.round(r + (255 - r) * amount));
        g = Math.min(255, Math.round(g + (255 - g) * amount));
        b = Math.min(255, Math.round(b + (255 - b) * amount));
        return android.graphics.Color.argb(a, r, g, b);
    }

    @NonNull
    private static LinearLayout shell(@NonNull Context c) {
        LinearLayout line = new LinearLayout(c);
        line.setOrientation(LinearLayout.HORIZONTAL);
        line.setGravity(Gravity.CENTER_VERTICAL);
        line.setPadding(dp(c, ROW_PAD_H), dp(c, 8), dp(c, ROW_PAD_H), dp(c, 8));
        line.setMinimumHeight(dp(c, ROW_H));
        line.setClickable(true);
        line.setFocusable(true);
        return line;
    }

    @NonNull
    private static TextView nameView(@NonNull Context c, @NonNull String label) {
        TextView name = new TextView(c);
        name.setText(label);
        name.setTextSize(TypedValue.COMPLEX_UNIT_SP, ROW_SP);
        name.setTypeface(OxFonts.regular(c));
        name.setIncludeFontPadding(false);
        name.setTextColor(foreground(c));
        return name;
    }

    @NonNull
    private static TextView valueView(@NonNull Context c, @NonNull String value) {
        TextView v = new TextView(c);
        v.setText(value);
        v.setTextSize(TypedValue.COMPLEX_UNIT_SP, ROW_VALUE_SP);
        v.setTypeface(OxFonts.regular(c));
        v.setIncludeFontPadding(false);
        v.setTextColor(muted(c));
        return v;
    }

    @NonNull
    private static ImageView chevron(@NonNull Context c) {
        ImageView chev = new ImageView(c);
        chev.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        chev.setImageDrawable(new OxIconDrawable(OxIcons.get("chevron")));
        chev.setColorFilter(muted(c));
        // J-03：点击时箭头右移 2dp 再回弹，需要按 tag 找到它。
        chev.setTag("chevron");
        return chev;
    }

    @NonNull
    private static LinearLayout.LayoutParams chevronLp(@NonNull Context c) {
        LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(
                dp(c, ROW_CHEV), dp(c, ROW_CHEV));
        p.leftMargin = dp(c, ROW_CHEV_GAP);
        return p;
    }

    // ══════════════════════════════════════════════════════
    // 配色
    // ══════════════════════════════════════════════════════

    /** 读皮肤色。材质开启时走材质层，否则走皮肤引擎。 */
    public static int color(@NonNull Context c, @NonNull String key, int fallback) {
        if (OxMaterial.enabled()) {
            boolean dark = SkinEngine.isDark();
            switch (key) {
                case "foreground": return OxMaterial.foreground(dark);
                case "muted": return OxMaterial.muted(dark);
                case "surface": return OxMaterial.surface(dark);
                case "background": return OxMaterial.background(dark);
                default: break;
            }
        }
        try {
            org.telegram.ox.ui.skin.ResolvedStyle page =
                    SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
            return page.color(key, fallback);
        } catch (Throwable t) {
            return fallback;
        }
    }

    public static int foreground(@NonNull Context c) {
        return color(c, "foreground", 0xFF0A251F);
    }

    public static int muted(@NonNull Context c) {
        return color(c, "muted", 0xFF666D60);
    }

    public static int surface(@NonNull Context c) {
        return color(c, "surface", 0xFFFFFDF7);
    }

    public static int background(@NonNull Context c) {
        return color(c, "background", 0xFFF6F2E9);
    }

    public static int border(@NonNull Context c) {
        return color(c, "border", 0xFFDAD9CD);
    }

    /** 强调色。组标题、主按钮、开关打开态用它。 */
    public static int accent(@NonNull Context c) {
        return color(c, "accentText", 0xFF567500);
    }

    /** dp → px。 */
    public static int dp(@NonNull Context c, float v) {
        return Math.round(v * c.getResources().getDisplayMetrics().density);
    }
}
