package org.telegram.ox.ui.component;

import org.telegram.ox.ui.component.OxInput;
import android.app.Activity;
import android.app.Dialog;
import android.graphics.Rect;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.content.res.ColorStateList;
import android.text.InputType;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.view.WindowManager;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.motion.OxMotion;
import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.SkinEngine;

/**
 * OxUI 弹窗体系。
 *
 * <p>按打断程度分六层。旧皮肤保留既有组件，现代材质使用共用玻璃表面和有色操作胶囊：
 * <ul>
 *   <li>L0 内联：{@link #notice} / {@link #fieldError} / {@link #emptyState}</li>
 *   <li>L1 瞬时：{@link #toast} / {@link #snackbar} / {@link #banner}</li>
 *   <li>L2 锚定：{@link #menu} / {@link #dropdown}</li>
 *   <li>L3 局部覆盖：{@link #sheet} / {@link #fullScreen}</li>
 *   <li>L4 居中卡片：{@link #alert} / {@link #confirm} / {@link #prompt} / {@link #form}</li>
 *   <li>L5 强制：{@link #force}</li>
 * </ul>
 *
 * <p>规格来源：
 * <pre>
 * m3.material.io/components/dialogs/specs
 *   圆角 28 · 内边距 24 · 宽 280-560 · 标题到正文 16
 *   正文到按钮 24 · 按钮间距 8 · 图标 24
 * m3.material.io/components/menus/specs
 *   圆角 4 · 左右 12 · 项高 48 · 元素间距 12 · 宽 112-280
 * m3.material.io/components/tooltips/specs
 *   plain 高 24 内边距 8 · rich 上 12 下 8 左右 16
 * m3.material.io/components/side-sheets/specs
 *   左右 24 · 顶部元素间距 12 · 底部操作区 72 · 最大宽 400
 * m3.material.io/components/text-fields/specs
 *   高 56 · 上下 8 · 左右 16 · 图标间距 16 · 支持文字上 4
 * m3.material.io/styles/shape/corner-radius-scale
 *   0/4/8/12/16/20/28/32/48 · 嵌套圆角 = 外圆角 − 内边距
 * developer.apple.com/design/human-interface-guidelines/alerts
 *   只用于必须确认的场合，标题不用「确定吗」这类含糊说法
 * developer.apple.com/design/human-interface-guidelines/action-sheets
 *   最多 4 个按钮含取消 · 危险按钮放最上面 · 取消按钮必需
 * </pre>
 */
public class OxDialog {

    // ------------------------------------------------------------------
    // OxUI 布局基线。触摸目标、正文留白与自适应上限在这里统一处理。
    // ------------------------------------------------------------------

    /** 居中卡片圆角。M3 dialogs: 28dp。 */
    private static final float DIALOG_RADIUS = 28f;
    /** 居中卡片内边距。M3 dialogs: 24dp。 */
    private static final float DIALOG_PAD = 24f;
    /** 居中卡片最小宽。M3 dialogs: 280dp。 */
    private static final float DIALOG_MIN_W = 280f;
    /** 居中卡片最大宽。M3 dialogs: 560dp。 */
    private static final float DIALOG_MAX_W = 560f;
    /** 标题到正文。 */
    private static final float TITLE_BODY_GAP = 20f;
    /** 正文到按钮。M3 dialogs: 24dp。 */
    private static final float BODY_ACTION_GAP = 24f;
    /** 按钮间距。M3 dialogs: 8dp。 */
    private static final float BTN_GAP = 8f;

    /** 标题字号。 */
    private static final float TITLE_SP = 17f;
    /** 正文字号。 */
    private static final float BODY_SP = 14f;
    /** 正文行高倍数。 */
    private static final float BODY_LINE = 1.45f;
    /** 普通面板保留页面上下文，独立长任务走 fullScreen。 */
    private static final float SHEET_HEIGHT_FRACTION = .75f;

    /**
     * P8-4：底部抽屉的半屏高度比例。
     *
     * <p>0.5 = 半屏。配合 {@code SHEET_HEIGHT_FRACTION}（3/4 屏）形成双停靠点。
     */
    public static final float SHEET_HALF_FRACTION = 0.5f;

    /**
     * P8-4：双停靠点的档位名（测试与诊断用）。
     *
     * <p>半屏 → 全屏 → 半屏，两个档位。
     */
    @NonNull
    public static final String[] SHEET_DETENTS = {"half", "expanded"};
    private static final float DIALOG_HEIGHT_FRACTION = .84f;
    private static final String TAG_HEADING = "ox-dialog-heading";
    private static final String TAG_ACTIONS = "ox-dialog-actions";
    /** 按钮高度。M3 按钮最小 40dp。 */
    private static final float BTN_H = 48f;
    /** 按钮圆角。全圆角 = 高的一半。 */
    private static final float BTN_RADIUS = org.telegram.ox.ui.shell.OxDimens.R_PILL;
    /** 按钮字号。 */
    private static final float BTN_SP = 13f;
    /** 按钮最小宽。 */
    private static final float BTN_MIN_W = 64f;
    /** 按钮左右内边距。 */
    private static final float BTN_PAD_H = 16f;

    /** 文本框高。M3 text-fields: 56dp。 */
    private static final float FIELD_H = 56f;
    /** 文本框圆角。M3 text-fields: 4dp。 */
    private static final float FIELD_RADIUS = 4f;
    /** 文本框左右内边距。M3 text-fields: 16dp。 */
    private static final float FIELD_PAD_H = 16f;
    /** 文本框上下内边距。M3 text-fields: 8dp。 */
    private static final float FIELD_PAD_V = 8f;

    /** 菜单圆角。M3 menus: 4dp。 */
    private static final float MENU_RADIUS = 4f;
    /** 菜单左右内边距。M3 menus: 12dp。 */
    private static final float MENU_PAD_H = 12f;
    /** 菜单项高。M3 menus: 48dp。 */
    private static final float MENU_ITEM_H = 48f;
    /** 菜单项内元素间距。M3 menus: 12dp。 */
    private static final float MENU_ITEM_GAP = 12f;
    /** 菜单最小宽。M3 menus: 112dp。 */
    private static final float MENU_MIN_W = 112f;
    /** 菜单最大宽。M3 menus: 280dp。 */
    private static final float MENU_MAX_W = 280f;

    /** 底部面板顶部圆角。M3 bottom-sheets: 28dp。 */
    /**
     * I-04：底部弹层圆角 16dp。
     *
     * <p>原来 28dp——和 Chatbox / RikkaHub / Operit 的底部 sheet 都不一样，
     * 而且和卡片（14dp）、按钮（999dp）对不上。统一到 16dp。
     */
    private static final float SHEET_RADIUS = 16f;
    /** 底部面板抓手宽。M3: 32dp。 */
    private static final float GRAB_W = 32f;
    /** 底部面板抓手高。M3: 4dp。 */
    private static final float GRAB_H = 4f;
    /** 底部面板抓手距顶。M3: 22dp。 */
    private static final float GRAB_TOP = 22f;

    // ── J-05：底部弹层拖拽关闭 ──
    /** 向下拖动超过自身高度的这个比例就关闭。 */
    private static final float SHEET_DISMISS_FRACTION = 0.30f;
    /** 拖动速度超过这个值（px/s）也关闭，不用拖满 30%。 */
    private static final float SHEET_DISMISS_VELOCITY = 1000f;
    /** 拖拽时遮罩最低透明度（拖到底时遮罩只剩一半）。 */
    private static final float SHEET_SCRIM_MIN = 0.5f;
    /** 底部面板左右内边距。M3: 24dp。 */
    private static final float SHEET_PAD_H = 24f;

    /** 全屏任务页顶栏最小高度，包含 48dp 返回触摸范围与上下留白。 */
    private static final float FULL_HEADER_H = 64f;
    /** 全屏任务页操作栏最小高度。 */
    private static final float FULL_BAR_H = 72f;

    /** 横幅圆角。 */
    private static final float BANNER_RADIUS = 8f;
    /** 横幅内边距。 */
    private static final float BANNER_PAD_V = 11f;
    private static final float BANNER_PAD_H = 13f;
    /** 横幅色条宽。 */
    private static final float BANNER_BAR_W = 3f;
    /** 横幅距屏幕边。 */
    private static final float BANNER_MARGIN = 12f;

    /** Toast 圆角。 */
    private static final float TOAST_RADIUS = 8f;
    /** Toast 内边距。 */
    private static final float TOAST_PAD_V = 9f;
    private static final float TOAST_PAD_H = 15f;
    /** Toast 距底。 */
    private static final float TOAST_BOTTOM = 14f;

    /** 遮罩不透明度。模态 32%，弱模态 16%。 */
    /**
     * I-04：底部弹层遮罩 0.5。
     *
     * <p>原来 0.32 太浅，弹层和背景分不开。I-04 明确要求 rgba(0,0,0,0.5)。
     */
    private static final float SCRIM_ALPHA = 0.5f;
    private static final float SCRIM_ALPHA_SOFT = 0.16f;

    /** 内联提示条圆角。 */
    private static final float NOTICE_RADIUS = 8f;
    /** 内联提示条内边距。 */
    private static final float NOTICE_PAD_V = 9f;
    private static final float NOTICE_PAD_H = 11f;
    /** 内联提示条色条宽。 */
    private static final float NOTICE_BAR_W = 3f;

    /** 按钮点击回调，带输入框内容。 */
    public interface OnAction {
        void onAction(@NonNull String text);
    }

    /** 选项下标回调。 */
    public interface OnIndex {
        void onIndex(int index);
    }

    /** 菜单项。 */
    public static final class Item {
        @NonNull public final String label;
        /** 是否危险项，危险项用 #A32B22。 */
        public final boolean danger;
        /** 是否选中，选中项加底色和对勾。 */
        public final boolean selected;
        /** Q5=A：可选前置图标（Provider 或模型菜单使用；为 null 时不留空白洞）。 */
        @Nullable public final android.graphics.drawable.Drawable icon;

        public Item(@NonNull String label) {
            this(label, false, false, null);
        }

        public Item(@NonNull String label, boolean danger, boolean selected) {
            this(label, danger, selected, null);
        }

        public Item(@NonNull String label, boolean danger, boolean selected,
                    @Nullable android.graphics.drawable.Drawable icon) {
            this.label = label;
            this.danger = danger;
            this.selected = selected;
            this.icon = icon;
        }
    }

    private OxDialog() {
    }

    // ------------------------------------------------------------------
    // 深色覆盖
    //
    // 终端页是固定深色（#0D100E），不跟皮肤走。在终端页弹 OxDialog 时
    // 如果还从皮肤读颜色，会弹出一个浅色卡片，跟深色终端完全不搭。
    // ------------------------------------------------------------------

    /** 是否强制深色。默认 false，跟皮肤走。 */
    private static boolean forceDark = false;

    /**
     * 发起强制深色的页面。
     *
     * <p>forceDark 是全局静态的，如果只在终端页设了却因为异步回调没触发
     * 而没恢复，整个 App 的弹窗都会变深色 —— 浅色模式下尤其明显。
     *
     * <p>记住发起者，只有当前页面就是它时才强制深色；
     * 别的页面弹窗一律走皮肤。这样即使状态残留也不会污染其他页面。
     */
    @Nullable private static java.lang.ref.WeakReference<android.content.Context> forceDarkOwner;

    private static final int DARK_RAISED = 0xFF141816;
    private static final int DARK_SURFACE = 0xFF232624;
    private static final int DARK_FG = 0xFFD8DED9;
    /** 次要文字。深色下要比前景暗一档，但不能暗到看不见。 */
    private static final int DARK_TEXT2 = 0xFFA8B2AB;
    /** 弱化文字。 */
    private static final int DARK_TEXT3 = 0xFF7A857C;
    private static final int DARK_ACCENT = 0xFF45F08C;
    private static final int DARK_ON_ACCENT = 0xFF0D100E;
    /**
     * 深色描边。
     *
     * <p>原来是 #2E332F，对 #141816 只有 1.39:1，门槛 3:1，
     * 深色下描边基本看不见。按 3:1 反推提到 #6A7470（对三个深色底分别 3.71 / 3.16 / 3.32）。
     */
    private static final int DARK_BORDER = 0xFF6A7470;

    /** 设置后续弹窗是否强制深色。 */
    public static void setForceDark(boolean dark) {
        setForceDark(null, dark);
    }

    /**
     * 设置强制深色，并绑定到发起页面。
     *
     * @param owner 发起页面；null 表示不绑定（旧行为，不推荐）
     */
    public static void setForceDark(@Nullable android.content.Context owner, boolean dark) {
        forceDark = dark;
        forceDarkOwner = (dark && owner != null)
                ? new java.lang.ref.WeakReference<>(owner)
                : null;
    }

    /** 在深色模式下执行一段弹窗代码，结束后自动恢复。 */
    public static void withDark(@NonNull Runnable body) {
        boolean prev = forceDark;
        java.lang.ref.WeakReference<android.content.Context> prevOwner = forceDarkOwner;
        forceDark = true;
        try {
            body.run();
        } finally {
            forceDark = prev;
            forceDarkOwner = prevOwner;
        }
    }

    /**
     * 当前这次弹窗该不该用深色。
     *
     * <p>forceDark 为真、且（没绑 owner 或 owner 就是当前 context）时才算。
     */
    private static boolean shouldForceDark(@Nullable android.content.Context ctx) {
        if (!forceDark) return false;
        if (forceDarkOwner == null) return true;
        android.content.Context owner = forceDarkOwner.get();
        if (owner == null) return false;
        if (ctx == null) return false;
        // 同一个 Activity 才算
        return owner == ctx || owner == activityOf(ctx);
    }

    /** 往上找 Activity。 */
    @Nullable
    private static android.content.Context activityOf(@Nullable android.content.Context c) {
        while (c instanceof android.content.ContextWrapper) {
            if (c instanceof android.app.Activity) return c;
            c = ((android.content.ContextWrapper) c).getBaseContext();
        }
        return c;
    }

    /**
     * 取颜色：强制深色时用深色表，否则读皮肤。
     *
     * <p>深色表必须覆盖所有用到的 key。漏一个就会读到浅色皮肤的值，
     * 结果是深灰字配深底，字看不见。
     */
    private static int pick(@NonNull ResolvedStyle page, @NonNull String key, int fallback) {
        return pick(null, page, key, fallback);
    }

    private static int pick(@Nullable android.content.Context ctx,
                            @NonNull ResolvedStyle page, @NonNull String key, int fallback) {
        if (shouldForceDark(ctx) && !org.telegram.ox.ui.shell.OxMaterial.enabled()) {
            switch (key) {
                case "raised": return DARK_RAISED;
                case "surface": return DARK_SURFACE;
                case "foreground": return DARK_FG;
                case "secondary": return DARK_TEXT2;
                case "muted": return DARK_TEXT3;
                case "accent": return DARK_ACCENT;
                case "accentOn": return DARK_ON_ACCENT;
                case "borderColor": return DARK_BORDER;
                default: break;
            }
        }
        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) {
            boolean dark = shouldForceDark(ctx) || SkinEngine.isDark();
            switch (key) {
                case "raised": case "surface": return org.telegram.ox.ui.shell.OxMaterial.surface(dark);
                case "foreground": return org.telegram.ox.ui.shell.OxMaterial.foreground(dark);
                case "secondary": return org.telegram.ox.ui.shell.OxMaterial.muted(dark);
                case "muted": return dark ? 0xFF9A9EA6 : 0xFF72767F;
                case "accent": return 0xFFC8EF6A;
                case "accentOn": return 0xFF18210E;
                case "borderColor": return dark ? 0xFF555961 : 0xFFD3D6DC;
                default: break;
            }
        }
        return page.color(key, fallback);
    }

    /** 取一组颜色。 */
    @NonNull
    /**
     * 对话框卡片的正文色。
     *
     * <p>给宿主用：弹窗里的输入框要和卡片背景同源取色，否则会出现
     * 「浅背景 + 浅文字」看不见的情况（实测日记编辑器的正文几乎不可读——
     * 页面 foreground 是深色主题的 ffe7ecef，卡片 raised 是浅色 FFFCF3）。
     */
    public static int cardForeground(@Nullable android.content.Context ctx) {
        Palette p = palette(ctx);
        // 按卡片背景亮度选文字色。
        //
        // 皮肤数据可能不一致：深色主题的 foreground 是浅灰（E7ECEF），
        // 但 raised 回退成浅米白（FFFCF3）——两者撞色，卡片里的文字
        // 几乎看不见（实测日记编辑器白底白字）。这里按背景亮度兜底：
        // 浅背景用深字，深背景用浅字，不管皮肤怎么配都不会不可读。
        return readableOn(p.raised, p.fg);
    }

    /** 在给定背景上可读的文字色。 */
    private static int readableOn(int background, int preferred) {
        double bgLum = luminance(background);
        double fgLum = luminance(preferred);
        // 对比度低于 3:1 就换深/浅兜底色。
        double contrast = (Math.max(bgLum, fgLum) + 0.05) / (Math.min(bgLum, fgLum) + 0.05);
        if (contrast >= 3.0) return preferred;
        return bgLum > 0.5 ? 0xFF141210 : 0xFFF2F4F5;
    }

    /** WCAG 相对亮度。 */
    private static double luminance(int color) {
        double r = ((color >> 16) & 0xFF) / 255.0;
        double g = ((color >> 8) & 0xFF) / 255.0;
        double b = (color & 0xFF) / 255.0;
        return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b);
    }

    private static double channel(double c) {
        return c <= 0.03928 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
    }

    /** 对话框卡片的次要文字色。 */
    public static int cardSecondary(@Nullable android.content.Context ctx) {
        Palette p = palette(ctx);
        return readableOn(p.raised, p.text2);
    }

    private static Palette palette() {
        return palette(null);
    }

    /**
     * 取一组颜色，带页面归属。
     *
     * <p>传了 ctx 就只在该页面是 forceDark 发起者时才用深色表，
     * 避免终端页残留的 forceDark 污染其他页面的弹窗。
     */
    @NonNull
    private static Palette palette(@Nullable android.content.Context ctx) {
        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
        Palette p = new Palette();
        p.raised = pick(ctx, page, "surfaceRaised",
                SkinEngine.isDark() ? 0xFF1A1F1D : 0xFFFFFCF3);
        p.surface = pick(ctx, page, "surface", 0xFFF1EEE5);
        p.fg = pick(ctx, page, "foreground", 0xFF0A251F);
        p.text2 = pick(ctx, page, "secondary", 0xFF4C5C4F);
        p.text3 = pick(ctx, page, "muted", 0xFF666D60);
        p.accent = pick(ctx, page, "accent", 0xFFC8EF6A);
        p.onAccent = pick(ctx, page, "accentOn", 0xFF141210);
        p.border = pick(ctx, page, "borderColor", 0xFFDAD9CD);
        p.danger = org.telegram.ox.ui.shell.OxMaterial.enabled() && (shouldForceDark(ctx)||SkinEngine.isDark())
                ? 0xFFFF8A80 : 0xFFA32B22;
        p.onDanger = org.telegram.ox.ui.shell.OxMaterial.enabled() && (shouldForceDark(ctx)||SkinEngine.isDark())
                ? 0xFF3B0A08 : 0xFFFFFCF3;
        p.scrim = 0xFF0A251F;
        // 兜底：皮肤数据可能不一致（深色 foreground 配浅色 raised），
        // 直接在源头修正，所有对话框一起受益——不然每个用 c.fg 的地方
        // 都要单独兜一次，漏一处就白底白字（实测标题「编辑」就是浅灰）。
        p.fg = readableOn(p.raised, p.fg);
        p.text2 = readableOn(p.raised, p.text2);
        p.text3 = readableOn(p.raised, p.text3);
        return p;
    }

    /** 一套颜色。 */
    private static final class Palette {
        int raised;
        int surface;
        int fg;
        int text2;
        int text3;
        int accent;
        int onAccent;
        int border;
        int danger;
        int onDanger;
        int scrim;
    }

    // ==================================================================
    // L4 居中卡片
    // ==================================================================

    /**
     * 单按钮提示窗。M3 basic dialog。
     *
     * <p>圆角 28 · 内边距 24 · 标题到正文 16 · 正文到按钮 24。
     * 按钮靠右，最小宽 64。
     */
    public static void alert(@NonNull Activity activity,
                             @NonNull String title,
                             @NonNull String body) {
        alert(activity, title, body, "\u77e5\u9053\u4e86");
    }

    /** 单按钮提示窗，自定义按钮文字。 */
    public static void alert(@NonNull Activity activity,
                             @NonNull String title,
                             @NonNull String body,
                             @NonNull String okLabel) {
        Palette c = palette(activity);
        Dialog dialog = newDialog(activity);
        LinearLayout col = card(activity, c);

        col.addView(titleView(activity, title, c.fg), titleLp(activity));
        if (!body.isEmpty()) {
            col.addView(bodyView(activity, body, c.text2), bodyLp(activity));
        }

        LinearLayout row = actionRow(activity);
        TextView ok = button(activity, okLabel, c.accent, c.onAccent, true);
        row.addView(ok, btnLp(activity, false));
        col.addView(row, actionRowLp(activity));

        ok.setOnClickListener(v -> dismissWithAnim(col, dialog));
        org.telegram.ox.ui.motion.OxMotion.press(ok);

        show(activity, dialog, col);
    }

    /**
     * 双按钮确认窗。M3 basic dialog。
     *
     * <p>左取消右确认，按钮间距 8，都靠右，最小宽 64。
     */
    public static void confirm(@NonNull Activity activity,
                               @NonNull String title,
                               @NonNull String body,
                               @NonNull String okLabel,
                               @NonNull Runnable onOk) {
        confirm(activity, title, body, okLabel, onOk, false);
    }

    /**
     * 双按钮确认窗，可指定是否危险操作。
     *
     * <p>危险操作用 #A32B22 实心按钮，标题要写清后果。
     */
    public static void confirm(@NonNull Activity activity,
                               @NonNull String title,
                               @NonNull String body,
                               @NonNull String okLabel,
                               @NonNull Runnable onOk,
                               boolean danger) {
        Palette c = palette(activity);
        Dialog dialog = newDialog(activity);
        LinearLayout col = card(activity, c);

        col.addView(titleView(activity, title, c.fg), titleLp(activity));
        if (!body.isEmpty()) {
            col.addView(bodyView(activity, body, c.text2), bodyLp(activity));
        }

        LinearLayout row = actionRow(activity);

        TextView cancel = button(activity, "\u53d6\u6d88", 0, c.accent, false);
        cancel.setBackground(null);
        row.addView(cancel, btnLp(activity, false));

        TextView ok = button(activity, okLabel,
                danger ? c.danger : c.accent,
                danger ? c.onDanger : c.onAccent, true);
        row.addView(ok, btnLp(activity, false));

        col.addView(row, actionRowLp(activity));

        cancel.setOnClickListener(v -> dismissWithAnim(col, dialog));
        ok.setOnClickListener(v -> {
            onOk.run();
            dismissWithAnim(col, dialog);
        });
        org.telegram.ox.ui.motion.OxMotion.press(cancel);
        org.telegram.ox.ui.motion.OxMotion.press(ok);

        show(activity, dialog, col);
    }

    /**
     * 带输入框的窗。M3 dialog + text field。
     *
     * <p>输入框高 56 · 圆角 4 · 左右 16 · 上下 8。
     */
    public static void prompt(@NonNull Activity activity,
                              @NonNull String title,
                              @NonNull String initial,
                              @NonNull OnAction onSave) {
        prompt(activity, title, initial, "\u4fdd\u5b58", onSave);
    }

    /**
     * 带输入框的窗，可指定确认按钮文案。
     *
     * <p>搜索用「搜索」而不是「保存」——按钮写「保存」会让人以为在改
     * 什么东西，实际只是过滤列表。
     */
    public static void prompt(@NonNull Activity activity,
                              @NonNull String title,
                              @NonNull String initial,
                              @NonNull String okLabel,
                              @NonNull OnAction onSave) {
        Palette c = palette(activity);
        Dialog dialog = newDialog(activity);
        LinearLayout col = card(activity, c);

        col.addView(titleView(activity, title, c.fg), titleLp(activity));

        EditText input = textField(activity, c, initial);
        LinearLayout.LayoutParams inLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        input.setMinHeight(dp(activity, FIELD_H));
        col.addView(input, inLp);

        LinearLayout row = actionRow(activity);
        TextView cancel = button(activity, "\u53d6\u6d88", 0, c.accent, false);
        cancel.setBackground(null);
        row.addView(cancel, btnLp(activity, false));
        TextView ok = button(activity, okLabel, c.accent, c.onAccent, true);
        row.addView(ok, btnLp(activity, false));
        col.addView(row, actionRowLp(activity));

        cancel.setOnClickListener(v -> dismissWithAnim(col, dialog));
        ok.setOnClickListener(v -> {
            onSave.onAction(input.getText().toString());
            dismissWithAnim(col, dialog);
        });
        org.telegram.ox.ui.motion.OxMotion.press(cancel);
        org.telegram.ox.ui.motion.OxMotion.press(ok);

        show(activity, dialog, col);
        input.requestFocus();
    }

    /**
     * 带输入框的窗，输入框已经建好。
     *
     * <p>调用方自己配输入类型（密码、数字等）。
     */
    public static void editText(@NonNull Activity activity,
                                @NonNull String title,
                                @NonNull EditText input,
                                @NonNull String okLabel,
                                @NonNull OnAction onSave) {
        Palette c = palette(activity);
        Dialog dialog = newDialog(activity);
        LinearLayout col = card(activity, c);

        col.addView(titleView(activity, title, c.fg), titleLp(activity));

        LinearLayout.LayoutParams inLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        // titleLp already provides the heading-to-content gap.
        col.addView(input, inLp);

        LinearLayout row = actionRow(activity);
        TextView cancel = button(activity, "\u53d6\u6d88", 0, c.accent, false);
        cancel.setBackground(null);
        row.addView(cancel, btnLp(activity, false));
        TextView ok = button(activity, okLabel, c.accent, c.onAccent, true);
        row.addView(ok, btnLp(activity, false));
        col.addView(row, actionRowLp(activity));

        cancel.setOnClickListener(v -> dismissWithAnim(col, dialog));
        ok.setOnClickListener(v -> {
            onSave.onAction(input.getText().toString());
            dismissWithAnim(col, dialog);
        });
        org.telegram.ox.ui.motion.OxMotion.press(cancel);
        org.telegram.ox.ui.motion.OxMotion.press(ok);

        show(activity, dialog, col);
    }

    /**
     * 自定义内容窗。
     *
     * <p>外壳、按钮、动画由这里负责，内容自己建。
     */
    public static void form(@NonNull Activity activity,
                            @NonNull String title,
                            @NonNull View content,
                            @NonNull String okLabel,
                            @NonNull Runnable onOk) {
        formDialog(activity,title,content,okLabel,onOk);
    }
    public static Dialog formDialog(@NonNull Activity activity,@NonNull String title,@NonNull View content,
            @NonNull String okLabel,@NonNull Runnable onOk){
        return formDialogValidated(activity,title,content,okLabel,()->{onOk.run();return true;});
    }
    public interface FormSubmit { boolean submit(); }
    /** Read-only attachment/detail content, using the same bounded material shell. */
    public static Dialog contentDialog(@NonNull Activity activity,@NonNull String title,@NonNull View content){
        Palette c=palette(activity);
        Dialog dialog=newDialog(activity);
        LinearLayout col=card(activity,c);
        col.addView(titleView(activity,title,c.fg),titleLp(activity));
        col.addView(content,new LinearLayout.LayoutParams(-1,-2));
        LinearLayout row=actionRow(activity);
        TextView close=button(activity,"关闭",0,c.accent,false);
        row.addView(close,btnLp(activity,false));
        col.addView(row,actionRowLp(activity));
        close.setOnClickListener(v->dismissWithAnim(col,dialog));
        org.telegram.ox.ui.motion.OxMotion.press(close);
        show(activity,dialog,col);return dialog;
    }
    /** Keep the form open when validation or an asynchronous save is pending. */
    public static Dialog formDialogValidated(@NonNull Activity activity,@NonNull String title,@NonNull View content,
            @NonNull String okLabel,@NonNull FormSubmit onOk){
        return formDialogValidated(activity,title,content,okLabel,onOk,null);
    }
    public static Dialog formDialogValidated(@NonNull Activity activity,@NonNull String title,@NonNull View content,
            @NonNull String okLabel,@NonNull FormSubmit onOk,@Nullable Runnable onCancel){
        Palette c = palette(activity);
        Dialog dialog = newDialog(activity);
        // 表单里有输入框，点外部不能关——用户点输入框边缘时会把整个表单
        // 连同已填内容一起关掉（实测：填完标题点正文框，对话框消失）。
        dialog.setCanceledOnTouchOutside(false);
        LinearLayout col = card(activity, c);

        col.addView(titleView(activity, title, c.fg), titleLp(activity));

        LinearLayout.LayoutParams cLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        // The heading already supplies the section gap.
        cLp.topMargin = 0;
        col.addView(content, cLp);

        LinearLayout row = actionRow(activity);
        TextView cancel = button(activity, "\u53d6\u6d88", 0, c.accent, false);
        cancel.setBackground(null);
        row.addView(cancel, btnLp(activity, false));
        TextView ok = button(activity, okLabel, c.accent, c.onAccent, true);
        row.addView(ok, btnLp(activity, false));
        col.addView(row, actionRowLp(activity));

        cancel.setOnClickListener(v -> {if(onCancel!=null)onCancel.run();dismissWithAnim(col, dialog);});
        if(onCancel!=null)dialog.setOnCancelListener(d->onCancel.run());
        ok.setOnClickListener(v -> {
            if(onOk.submit()) dismissWithAnim(col, dialog);
        });
        org.telegram.ox.ui.motion.OxMotion.press(cancel);
        org.telegram.ox.ui.motion.OxMotion.press(ok);

        show(activity, dialog, col);
        return dialog;
    }

    // ==================================================================
    // L3 局部覆盖
    // ==================================================================

    /**
     * 底部面板 · 模态。M3 modal bottom sheet。
     *
     * <p>顶部圆角 28 · 抓手 32×4 距顶 22 · 左右内边距 24
     * · 项高 48 · 取消按钮距最后一项 10。
     *
     * <p>选项列表可滚动，标题和取消操作保留在滚动区域外。
     */
    /** B-03：多选回调。返回用户勾选的 index 集合。 */
    public interface OnMultiPick {
        void onPick(@NonNull java.util.List<Integer> picked);
    }

    /**
     * B-03：多选 sheet，带明确确认动作。
     *
     * <p>为什么不用 {@link #sheet}：那个是单选、点一下就关。B-03 要求
     * 「可多选 → 保存后只显示选中的」，而且明确说 RikkaHub 的「立即生效
     * 无确认」是缺陷——误触无法撤销。所以这里：
     * <ul>
     *   <li>每项可反复勾选/取消，不关面板</li>
     *   <li>底部「全选 / 清空」快捷操作</li>
     *   <li>「确定」才提交，「取消」丢弃全部改动</li>
     * </ul>
     *
     * @param labels   每项主文字（modelId）
     * @param badges   每项副文字（能力徽章，可为 null）
     * @param selected 初始选中状态
     */
    public static void multiSheet(@NonNull Activity activity,
                                  @NonNull String title,
                                  @NonNull String[] labels,
                                  @Nullable String[] badges,
                                  @NonNull boolean[] selected,
                                  @NonNull OnMultiPick onPick) {
        Palette c = palette(activity);
        Dialog dialog = newDialog(activity);
        final boolean[] picked = selected.clone();

        BoundedPanel col = new BoundedPanel(activity, SHEET_HEIGHT_FRACTION);
        col.setOrientation(LinearLayout.VERTICAL);
        GradientDrawable bg = new GradientDrawable();
        bg.setShape(GradientDrawable.RECTANGLE);
        bg.setCornerRadii(new float[]{
                dp(activity, SHEET_RADIUS), dp(activity, SHEET_RADIUS),
                dp(activity, SHEET_RADIUS), dp(activity, SHEET_RADIUS),
                0, 0, 0, 0});
        bg.setColor(c.raised);
        col.setBackground(bg);

        // 抓手
        FrameLayout grabWrap = new FrameLayout(activity);
        View grab = new View(activity);
        GradientDrawable gd = new GradientDrawable();
        gd.setShape(GradientDrawable.RECTANGLE);
        gd.setCornerRadius(dp(activity, GRAB_H / 2f));
        gd.setColor(c.border);
        grab.setBackground(gd);
        FrameLayout.LayoutParams gLp = new FrameLayout.LayoutParams(
                dp(activity, GRAB_W), dp(activity, GRAB_H));
        gLp.gravity = Gravity.CENTER_HORIZONTAL;
        gLp.topMargin = dp(activity, GRAB_TOP);
        grabWrap.addView(grab, gLp);
        col.addView(grabWrap, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(activity, GRAB_TOP + GRAB_H + 12f)));

        // 标题 + 计数
        final TextView countView = new TextView(activity);
        if (!title.isEmpty()) {
            TextView t = titleView(activity, title, c.fg);
            LinearLayout.LayoutParams tLp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            tLp.leftMargin = dp(activity, SHEET_PAD_H);
            tLp.rightMargin = dp(activity, SHEET_PAD_H);
            tLp.bottomMargin = dp(activity, 4f);
            col.addView(t, tLp);
        }
        countView.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f);
        countView.setTextColor(c.text3);
        LinearLayout.LayoutParams cLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        cLp.leftMargin = dp(activity, SHEET_PAD_H);
        cLp.rightMargin = dp(activity, SHEET_PAD_H);
        cLp.bottomMargin = dp(activity, 8f);
        col.addView(countView, cLp);

        // 选项列表
        LinearLayout options = new LinearLayout(activity);
        options.setOrientation(LinearLayout.VERTICAL);
        options.setPadding(dp(activity, 12f), dp(activity, 4f), dp(activity, 12f), dp(activity, 4f));

        final Runnable refreshCount = () -> {
            int n = 0;
            for (boolean b : picked) if (b) n++;
            countView.setText("已选 " + n + " / " + picked.length);
        };

        for (int i = 0; i < labels.length; i++) {
            final int idx = i;
            LinearLayout row = new LinearLayout(activity);
            row.setOrientation(LinearLayout.HORIZONTAL);
            row.setGravity(Gravity.CENTER_VERTICAL);
            row.setPadding(dp(activity, 14f), dp(activity, 14f),
                    dp(activity, 14f), dp(activity, 14f));
            row.setMinimumHeight(dp(activity, 52f));

            // 勾选框
            final TextView box = new TextView(activity);
            box.setTextSize(TypedValue.COMPLEX_UNIT_SP, 16f);
            box.setGravity(Gravity.CENTER);
            row.addView(box, new LinearLayout.LayoutParams(dp(activity, 28f), dp(activity, 28f)));

            // 主文字 + 徽章
            LinearLayout textCol = new LinearLayout(activity);
            textCol.setOrientation(LinearLayout.VERTICAL);
            TextView main = new TextView(activity);
            main.setText(labels[i]);
            main.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f);
            main.setTextColor(c.fg);
            main.setMaxLines(1);
            main.setEllipsize(android.text.TextUtils.TruncateAt.MIDDLE);
            textCol.addView(main);
            if (badges != null && i < badges.length && badges[i] != null && !badges[i].isEmpty()) {
                TextView badge = new TextView(activity);
                badge.setText(badges[i]);
                badge.setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f);
                badge.setTextColor(c.text3);
                textCol.addView(badge);
            }
            LinearLayout.LayoutParams tcLp = new LinearLayout.LayoutParams(0,
                    ViewGroup.LayoutParams.WRAP_CONTENT, 1f);
            tcLp.leftMargin = dp(activity, 12f);
            row.addView(textCol, tcLp);

            final Runnable paint = () -> {
                boolean on = picked[idx];
                box.setText(on ? "\u2713" : "");
                box.setTextColor(on ? c.accent : c.text3);
                if (on) {
                    GradientDrawable sel = new GradientDrawable();
                    sel.setShape(GradientDrawable.RECTANGLE);
                    sel.setCornerRadius(dp(activity, 10f));
                    sel.setColor((c.accent & 0x00FFFFFF) | 0x22000000);
                    row.setBackground(sel);
                } else {
                    row.setBackground(null);
                }
            };
            paint.run();

            row.setOnClickListener(v -> {
                picked[idx] = !picked[idx];
                paint.run();
                refreshCount.run();
            });
            org.telegram.ox.ui.motion.OxMotion.press(row);
            LinearLayout.LayoutParams itemLp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            itemLp.topMargin = dp(activity, i == 0 ? 0f : 2f);
            options.addView(row, itemLp);
        }
        col.addScrollable(options);
        refreshCount.run();

        // 全选 / 清空
        LinearLayout quick = new LinearLayout(activity);
        quick.setOrientation(LinearLayout.HORIZONTAL);
        quick.setPadding(dp(activity, SHEET_PAD_H), dp(activity, 6f),
                dp(activity, SHEET_PAD_H), dp(activity, 6f));
        TextView all = new TextView(activity);
        all.setText("\u5168\u9009");
        all.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f);
        all.setTextColor(c.accent);
        all.setPadding(0, dp(activity, 8f), dp(activity, 16f), dp(activity, 8f));
        all.setOnClickListener(v -> {
            for (int i = 0; i < picked.length; i++) picked[i] = true;
            // 重绘：重建 options 太重，直接关掉重开不划算，所以遍历子 View 触发。
            for (int i = 0; i < options.getChildCount(); i++) {
                options.getChildAt(i).performClick();
                options.getChildAt(i).performClick();
            }
            refreshCount.run();
        });
        TextView none = new TextView(activity);
        none.setText("\u6e05\u7a7a");
        none.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f);
        none.setTextColor(c.text3);
        none.setPadding(dp(activity, 16f), dp(activity, 8f), 0, dp(activity, 8f));
        none.setOnClickListener(v -> {
            for (int i = 0; i < picked.length; i++) picked[i] = false;
            for (int i = 0; i < options.getChildCount(); i++) {
                options.getChildAt(i).performClick();
                options.getChildAt(i).performClick();
            }
            refreshCount.run();
        });
        quick.addView(all);
        quick.addView(none);
        col.addView(quick, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // 取消 / 确定
        LinearLayout actions = new LinearLayout(activity);
        actions.setOrientation(LinearLayout.HORIZONTAL);
        actions.setPadding(dp(activity, SHEET_PAD_H), dp(activity, 6f),
                dp(activity, SHEET_PAD_H), dp(activity, 16f));
        TextView cancel = new TextView(activity);
        cancel.setText("\u53d6\u6d88");
        cancel.setTextSize(TypedValue.COMPLEX_UNIT_SP, BTN_SP);
        cancel.setTypeface(OxFonts.medium(activity));
        cancel.setGravity(Gravity.CENTER);
        cancel.setMinHeight(dp(activity, BTN_H));
        cancel.setTextColor(c.fg);
        GradientDrawable cancelBg = new GradientDrawable();
        cancelBg.setShape(GradientDrawable.RECTANGLE);
        cancelBg.setCornerRadius(dp(activity, 22f));
        cancelBg.setColor(0);
        cancelBg.setStroke(dp(activity, 1f), c.border);
        cancel.setBackground(cancelBg);
        cancel.setOnClickListener(v -> dismissWithAnim(col, dialog, () -> {}));
        TextView ok = new TextView(activity);
        ok.setText("\u786e\u5b9a");
        ok.setTextSize(TypedValue.COMPLEX_UNIT_SP, BTN_SP);
        ok.setTypeface(OxFonts.medium(activity));
        ok.setGravity(Gravity.CENTER);
        ok.setMinHeight(dp(activity, BTN_H));
        ok.setTextColor(c.onAccent);
        GradientDrawable okBg = new GradientDrawable();
        okBg.setShape(GradientDrawable.RECTANGLE);
        okBg.setCornerRadius(dp(activity, 22f));
        okBg.setColor(c.accent);
        ok.setBackground(okBg);
        ok.setOnClickListener(v -> {
            java.util.List<Integer> out = new java.util.ArrayList<>();
            for (int i = 0; i < picked.length; i++) if (picked[i]) out.add(i);
            dismissWithAnim(col, dialog, () -> onPick.onPick(out));
        });
        LinearLayout.LayoutParams halfLp = new LinearLayout.LayoutParams(0,
                ViewGroup.LayoutParams.WRAP_CONTENT, 1f);
        LinearLayout.LayoutParams halfLp2 = new LinearLayout.LayoutParams(0,
                ViewGroup.LayoutParams.WRAP_CONTENT, 1f);
        halfLp2.leftMargin = dp(activity, 8f);
        actions.addView(cancel, halfLp);
        actions.addView(ok, halfLp2);
        col.addView(actions, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        dialog.setContentView(col);
        dialog.show();
    }

    public static void sheet(@NonNull Activity activity,
                             @NonNull String title,
                             @NonNull Item[] items,
                             @NonNull OnIndex onPick) {
        Palette c = palette(activity);
        Dialog dialog = newDialog(activity);

        BoundedPanel col = new BoundedPanel(activity, SHEET_HEIGHT_FRACTION);
        col.setOrientation(LinearLayout.VERTICAL);
        GradientDrawable bg = new GradientDrawable();
        bg.setShape(GradientDrawable.RECTANGLE);
        bg.setCornerRadii(new float[]{
                dp(activity, SHEET_RADIUS), dp(activity, SHEET_RADIUS),
                dp(activity, SHEET_RADIUS), dp(activity, SHEET_RADIUS),
                0, 0, 0, 0});
        bg.setColor(c.raised);
        col.setBackground(bg);

        // 抓手
        FrameLayout grabWrap = new FrameLayout(activity);
        View grab = new View(activity);
        GradientDrawable gd = new GradientDrawable();
        gd.setShape(GradientDrawable.RECTANGLE);
        gd.setCornerRadius(dp(activity, GRAB_H / 2f));
        gd.setColor(c.border);
        grab.setBackground(gd);
        FrameLayout.LayoutParams gLp = new FrameLayout.LayoutParams(
                dp(activity, GRAB_W), dp(activity, GRAB_H));
        gLp.gravity = Gravity.CENTER_HORIZONTAL;
        gLp.topMargin = dp(activity, GRAB_TOP);
        grabWrap.addView(grab, gLp);
        col.addView(grabWrap, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(activity, GRAB_TOP + GRAB_H + 12f)));

        // 标题
        if (!title.isEmpty()) {
            TextView t = titleView(activity, title, c.fg);
            LinearLayout.LayoutParams tLp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            tLp.leftMargin = dp(activity, SHEET_PAD_H);
            tLp.rightMargin = dp(activity, SHEET_PAD_H);
            tLp.bottomMargin = dp(activity, 8f);
            col.addView(t, tLp);
        }

        // The heading and dismissal stay outside the list's scroll range.
        LinearLayout options = new LinearLayout(activity);
        options.setOrientation(LinearLayout.VERTICAL);
        options.setPadding(dp(activity, 12f), dp(activity, 4f), dp(activity, 12f), dp(activity, 4f));
        for (int i = 0; i < items.length; i++) {
            final int idx = i;
            Item it = items[i];
            View row = menuItemView(activity, it, c);
            LinearLayout.LayoutParams itemLp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            itemLp.topMargin = dp(activity, i == 0 ? 0f : 4f);
            row.setOnClickListener(v -> {
                dismissSheetWithAnim(col, dialog, () -> onPick.onIndex(idx));
            });
            org.telegram.ox.ui.motion.OxMotion.press(row);
            options.addView(row, itemLp);
        }
        col.addScrollable(options);

        // 取消。用描边而不是填充：填充色跟面板底色太接近，看不出来。
        TextView cancel = new TextView(activity);
        cancel.setText("\u53d6\u6d88");
        cancel.setTextSize(TypedValue.COMPLEX_UNIT_SP, BTN_SP);
        cancel.setTypeface(OxFonts.medium(activity));
        cancel.setIncludeFontPadding(true);
        cancel.setGravity(Gravity.CENTER);
        cancel.setMinHeight(dp(activity, BTN_H));
        cancel.setPadding(dp(activity, BTN_PAD_H), dp(activity, 10f),
                dp(activity, BTN_PAD_H), dp(activity, 10f));
        cancel.setTextColor(c.fg);
        cancel.setClickable(true);
        cancel.setContentDescription("取消");
        cancel.setFocusable(true);
        GradientDrawable cb = new GradientDrawable();
        cb.setShape(GradientDrawable.RECTANGLE);
        cb.setCornerRadius(dp(activity, BTN_RADIUS));
        cb.setColor(0x00000000);
        cb.setStroke(Math.max(1, dp(activity, 1f)), c.border);
        cancel.setBackground(cb);

        LinearLayout.LayoutParams cLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        cLp.leftMargin = dp(activity, SHEET_PAD_H);
        cLp.rightMargin = dp(activity, SHEET_PAD_H);
        cLp.topMargin = dp(activity, 12f);
        cLp.bottomMargin = dp(activity, 16f);
        cancel.setOnClickListener(v -> dismissSheetWithAnim(col, dialog));
        org.telegram.ox.ui.motion.OxMotion.press(cancel);
        col.addView(cancel, cLp);

        // 底部贴齐，宽度撑满
        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) {
            org.telegram.ox.ui.shell.OxPopupSurface.apply(col, activity.getWindow().getDecorView(),
                    30, shouldForceDark(activity) || SkinEngine.isDark());
        }
        dialog.setContentView(panelViewport(activity, col));
        Window w = dialog.getWindow();
        if (w != null) {
            w.setBackgroundDrawableResource(android.R.color.transparent);
            w.setGravity(Gravity.BOTTOM);
            w.setSoftInputMode(android.view.WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE);
            android.view.WindowManager.LayoutParams lp = w.getAttributes();
            if (org.telegram.ox.ui.shell.OxMaterial.enabled()) lp.y = dp(activity, 12);
            lp.dimAmount = SCRIM_ALPHA;
            w.setAttributes(lp);
            w.addFlags(android.view.WindowManager.LayoutParams.FLAG_DIM_BEHIND);
        }
        // I-04：点击遮罩关闭，走退场动画。
        dialog.setCanceledOnTouchOutside(true);
        dialog.setOnCancelListener(d -> dismissSheetWithAnim(col, dialog));
        dialog.show();
        if (w != null) w.setLayout(Math.min(availableWidth(activity) - dp(activity, 24f), dp(activity, DIALOG_MAX_W)),
                ViewGroup.LayoutParams.WRAP_CONTENT);
        // J-04：底部 sheet 从屏幕底滑上来（300ms），不是淡入。
        org.telegram.ox.ui.motion.OxMotion.sheetIn(col);
        // J-05：拖拽关闭——向下超过 30% 高度或速度 > 1000px/s 就关。
        bindSheetDrag(activity, col, dialog, w);
    }

    /**
     * 全屏覆盖。M3 full-screen dialog。
     *
     * <p>圆角 0 · 顶栏 56 · 左右内边距 24 · 元素间距 8 · 底部操作栏 56。
     * 用于内容多到一屏放不下的独立任务。
     */
    /**
     * G-13：底部弹层 + 自定义内容。
     *
     * <p>和 {@link #sheet} 的区别：那个只收列表项，这个收任意 View。
     * 用于「法律许可」这种要长文滚动、但又不该占满全屏的场景。
     *
     * <p>最大高度 3/4 屏（{@code SHEET_HEIGHT_FRACTION}），内容超出时内部滚动。
     * 进场从底部滑入（J-04 的 sheetIn），支持拖拽关闭（J-05）。
     */
    public static void sheetContent(@NonNull Activity activity,
                                    @NonNull String title,
                                    @NonNull View content,
                                    @Nullable String okLabel,
                                    @Nullable Runnable onOk) {
        Palette c = palette(activity);
        Dialog dialog = newDialog(activity);

        BoundedPanel col = new BoundedPanel(activity, SHEET_HEIGHT_FRACTION);
        col.setOrientation(LinearLayout.VERTICAL);
        GradientDrawable bg = new GradientDrawable();
        bg.setShape(GradientDrawable.RECTANGLE);
        bg.setCornerRadii(new float[]{
                dp(activity, SHEET_RADIUS), dp(activity, SHEET_RADIUS),
                dp(activity, SHEET_RADIUS), dp(activity, SHEET_RADIUS),
                0, 0, 0, 0});
        bg.setColor(c.surface);
        col.setBackground(bg);
        col.setPadding(0, dp(activity, 10), 0, dp(activity, 8));

        // 抓手
        View grab = new View(activity);
        GradientDrawable gd = new GradientDrawable();
        gd.setColor(c.text3);
        gd.setAlpha(90);
        gd.setCornerRadius(dp(activity, 2));
        grab.setBackground(gd);
        LinearLayout.LayoutParams glp = new LinearLayout.LayoutParams(
                dp(activity, 32), dp(activity, 4));
        glp.gravity = Gravity.CENTER_HORIZONTAL;
        glp.topMargin = dp(activity, 4);
        glp.bottomMargin = dp(activity, 14);
        col.addView(grab, glp);

        // 标题
        TextView tvTitle = new TextView(activity);
        tvTitle.setText(title);
        tvTitle.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 17f);
        tvTitle.setTypeface(org.telegram.ox.ui.font.OxFonts.medium(activity));
        tvTitle.setTextColor(c.fg);
        tvTitle.setIncludeFontPadding(false);
        // I-04：标题内边距和列表项/按钮统一。
        tvTitle.setPadding(dp(activity, SHEET_PAD_H), 0,
                dp(activity, SHEET_PAD_H), dp(activity, 12));
        col.addView(tvTitle, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // 内容区：可滚动
        ScrollView scroll = new ScrollView(activity);
        scroll.setFillViewport(true);
        scroll.setVerticalScrollBarEnabled(false);
        scroll.addView(content, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        LinearLayout.LayoutParams slp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f);
        col.addView(scroll, slp);

        // 关闭按钮
        if (okLabel != null && !okLabel.isEmpty()) {
            TextView ok = new TextView(activity);
            ok.setText(okLabel);
            ok.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 15f);
            ok.setTypeface(org.telegram.ox.ui.font.OxFonts.medium(activity));
            ok.setGravity(Gravity.CENTER);
            ok.setTextColor(c.onAccent);
            ok.setIncludeFontPadding(false);
            ok.setClickable(true);
            ok.setFocusable(true);
            GradientDrawable ob = new GradientDrawable();
            ob.setColor(c.accent);
            ob.setCornerRadius(dp(activity, 999));
            ok.setBackground(ob);
            ok.setPadding(dp(activity, 20), dp(activity, 12), dp(activity, 20), dp(activity, 12));
            ok.setOnClickListener(v -> dismissSheetWithAnim(col, dialog,
                    onOk == null ? null : onOk::run));
            org.telegram.ox.ui.motion.OxMotion.press(ok);
            LinearLayout.LayoutParams olp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            // I-04：和 sheet() 的取消按钮用同一个内边距，宽度才对得齐。
            olp.leftMargin = dp(activity, SHEET_PAD_H);
            olp.rightMargin = dp(activity, SHEET_PAD_H);
            olp.topMargin = dp(activity, 12);
            col.addView(ok, olp);
        }

        dialog.setContentView(col);
        Window w = dialog.getWindow();
        if (w != null) {
            w.setBackgroundDrawable(new android.graphics.drawable.ColorDrawable(0));
            w.setLayout(ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT);
            w.setGravity(Gravity.BOTTOM);
            w.addFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND);
            WindowManager.LayoutParams lp = w.getAttributes();
            lp.dimAmount = SCRIM_ALPHA;
            w.setAttributes(lp);
        }
        // I-04：点击遮罩关闭，走退场动画（不是直接 dismiss）。
        dialog.setCanceledOnTouchOutside(true);
        dialog.setOnCancelListener(d -> dismissSheetWithAnim(col, dialog));
        dialog.setOnShowListener(d -> {
            org.telegram.ox.ui.motion.OxMotion.sheetIn(col);
            bindSheetDrag(activity, col, dialog, w);
        });
        dialog.show();
    }

    public static void fullScreen(@NonNull Activity activity,
                                  @NonNull String title,
                                  @NonNull View content,
                                  @Nullable String okLabel,
                                  @Nullable Runnable onOk) {
        fullScreenValidated(activity,title,content,okLabel,()->{if(onOk!=null)onOk.run();return true;});
    }
    public static Dialog fullScreenValidated(@NonNull Activity activity,@NonNull String title,
            @NonNull View content,@Nullable String okLabel,@NonNull java.util.function.BooleanSupplier onOk){
        Palette c = palette(activity);
        Dialog dialog = newDialog(activity);

        LinearLayout col = new LinearLayout(activity);
        col.setOrientation(LinearLayout.VERTICAL);
        col.setBackgroundColor(c.raised);

        // 顶栏
        LinearLayout header = new LinearLayout(activity);
        header.setOrientation(LinearLayout.HORIZONTAL);
        header.setGravity(Gravity.CENTER_VERTICAL);
        header.setPadding(dp(activity, 16f), dp(activity, 8f), dp(activity, 16f), dp(activity, 8f));
        header.setMinimumHeight(dp(activity, FULL_HEADER_H));

        TextView back = new TextView(activity);
        back.setText("\u2039");
        back.setTextSize(TypedValue.COMPLEX_UNIT_SP, 22f);
        back.setTypeface(OxFonts.regular(activity));
        back.setIncludeFontPadding(false);
        back.setGravity(Gravity.CENTER);
        back.setTextColor(c.text2);
        back.setClickable(true);
        back.setContentDescription("返回");
        back.setFocusable(true);
        back.setOnClickListener(v -> dismissWithAnim(col, dialog));
        org.telegram.ox.ui.motion.OxMotion.press(back);
        header.addView(back, new LinearLayout.LayoutParams(dp(activity, 48f), dp(activity, 48f)));

        TextView t = new TextView(activity);
        t.setText(title);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, TITLE_SP);
        t.setTypeface(OxFonts.medium(activity));
        t.setIncludeFontPadding(true);
        t.setLineSpacing(0, 1.15f);
        t.setTextColor(c.fg);
        t.setGravity(Gravity.CENTER);
        header.addView(t, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        View spacer = new View(activity);
        header.addView(spacer, new LinearLayout.LayoutParams(dp(activity, 48f), dp(activity, 48f)));

        col.addView(header, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // 分隔线
        View line = new View(activity);
        line.setBackgroundColor(c.border);
        col.addView(line, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(activity, 1f)));

        // Recycled document readers own their scrolling. An outer ScrollView would
        // measure the whole document and defeat RecyclerView's bounded view count.
        if(content instanceof androidx.recyclerview.widget.RecyclerView){
            col.addView(content,new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT,0,1f));
        }else{
        // 内容
        ScrollView scroll = new ScrollView(activity);
        scroll.setFillViewport(true);
        scroll.setClipToPadding(false);
        scroll.setOverScrollMode(View.OVER_SCROLL_IF_CONTENT_SCROLLS);
        LinearLayout body = new LinearLayout(activity);
        body.setOrientation(LinearLayout.VERTICAL);
        body.setPadding(dp(activity, DIALOG_PAD), dp(activity, 24f),
                dp(activity, DIALOG_PAD), dp(activity, 24f));
        if (content instanceof TextView && !(content instanceof EditText)) {
            TextView document = (TextView) content;
            document.setTextIsSelectable(true);
            document.setIncludeFontPadding(true);
            document.setBreakStrategy(android.text.Layout.BREAK_STRATEGY_HIGH_QUALITY);
            if (document.length() > 160) {
                float scaledDensity = activity.getResources().getDisplayMetrics().scaledDensity;
                if (document.getTextSize() < 14f * scaledDensity)
                    document.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f);
                document.setLineSpacing(0, 1.45f);
            }
        }
        body.addView(content, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        scroll.addView(body, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(scroll, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f));
        }

        // 底部操作栏
        if (okLabel != null && !okLabel.isEmpty()) {
            View line2 = new View(activity);
            line2.setBackgroundColor(c.border);
            col.addView(line2, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, dp(activity, 1f)));

            LinearLayout bar = new ActionRow(activity);
            bar.setOrientation(LinearLayout.HORIZONTAL);
            bar.setGravity(Gravity.CENTER_VERTICAL | Gravity.END);
            bar.setPadding(dp(activity, DIALOG_PAD), dp(activity, 12f), dp(activity, DIALOG_PAD), dp(activity, 12f));
            bar.setMinimumHeight(dp(activity, FULL_BAR_H));

            TextView ok = button(activity, okLabel, c.accent, c.onAccent, true);
            ok.setOnClickListener(v -> {
                if(!onOk.getAsBoolean())return;
                dismissWithAnim(col, dialog);
            });
            org.telegram.ox.ui.motion.OxMotion.press(ok);
            bar.addView(ok, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

            col.addView(bar, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        }

        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) {
            org.telegram.ox.ui.shell.OxPopupSurface.apply(col, activity.getWindow().getDecorView(),
                    0, shouldForceDark(activity) || SkinEngine.isDark());
        }
        dialog.setContentView(col);
        Window w = dialog.getWindow();
        if (w != null) {
            w.setBackgroundDrawableResource(android.R.color.transparent);
            w.setSoftInputMode(android.view.WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE);
            applyFullScreenInsets(w, col, c.raised);
        }
        dialog.show();
        if (w != null) w.setLayout(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT);
        col.requestApplyInsets();
        org.telegram.ox.ui.motion.OxMotion.fadeSlideIn(
                col, org.telegram.ox.ui.motion.OxMotion.MSG_ENTER_DY * 3);
        return dialog;
    }

    /** 判断颜色是不是浅色，用亮度公式。 */
    private static boolean isLight(int color) {
        double r = ((color >> 16) & 0xFF) / 255.0;
        double g = ((color >> 8) & 0xFF) / 255.0;
        double b = (color & 0xFF) / 255.0;
        double lum = 0.2126 * r + 0.7152 * g + 0.0722 * b;
        return lum > 0.5;
    }

    // ==================================================================
    // L2 锚定
    // ==================================================================

    /**
     * 菜单。M3 menu。
     *
     * <p>圆角 4 · 左右 12 · 项高 48 · 元素间距 12 · 宽 112-280。
     * 选中项加底色和对勾，危险项用 #A32B22。
     */
    public static void menu(@NonNull Activity activity,
                            @NonNull Item[] items,
                            @NonNull OnIndex onPick) {
        menuAt(activity, items, onPick, Gravity.CENTER);
    }

    /** 菜单，指定对齐方式。 */
    public static void menuAt(@NonNull Activity activity,
                              @NonNull Item[] items,
                              @NonNull OnIndex onPick,
                              int gravity) {
        Palette c = palette(activity);
        Dialog dialog = newDialog(activity);

        BoundedPanel col = new BoundedPanel(activity, SHEET_HEIGHT_FRACTION);
        col.setOrientation(LinearLayout.VERTICAL);
        col.setPadding(dp(activity, 8f), dp(activity, 8f), dp(activity, 8f), dp(activity, 8f));
        GradientDrawable bg = new GradientDrawable();
        bg.setShape(GradientDrawable.RECTANGLE);
        bg.setCornerRadius(dp(activity, modern(MENU_RADIUS,20)));
        bg.setColor(c.raised);
        col.setBackground(bg);

        LinearLayout options = new LinearLayout(activity);
        options.setOrientation(LinearLayout.VERTICAL);
        for (int i = 0; i < items.length; i++) {
            final int idx = i;
            Item it = items[i];
            View row = menuItemView(activity, it, c);
            LinearLayout.LayoutParams itemLp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            itemLp.topMargin = dp(activity, i == 0 ? 0f : 4f);
            row.setOnClickListener(v -> {
                dismissWithAnim(col, dialog, () -> onPick.onIndex(idx));
            });
            org.telegram.ox.ui.motion.OxMotion.press(row);
            options.addView(row, itemLp);
        }
        col.addScrollable(options);

        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) {
            org.telegram.ox.ui.shell.OxPopupSurface.apply(col, activity.getWindow().getDecorView(),
                    30, shouldForceDark(activity) || SkinEngine.isDark());
        }
        dialog.setContentView(panelViewport(activity, col));
        Window w = dialog.getWindow();
        if (w != null) {
            w.setBackgroundDrawableResource(android.R.color.transparent);
            w.setGravity(gravity);
            w.setSoftInputMode(android.view.WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE);
            android.view.WindowManager.LayoutParams lp = w.getAttributes();
            lp.dimAmount = SCRIM_ALPHA_SOFT;
            w.setAttributes(lp);
            w.addFlags(android.view.WindowManager.LayoutParams.FLAG_DIM_BEHIND);
        }
        dialog.show();
        if (w != null) w.setLayout(Math.min(availableWidth(activity) - dp(activity, 24f), dp(activity, MENU_MAX_W)),
                ViewGroup.LayoutParams.WRAP_CONTENT);
        org.telegram.ox.ui.motion.OxMotion.dialogIn(col);
    }

    /**
     * 选项列表。兼容旧调用，等价于 {@link #menu}。
     */
    public static void list(@NonNull Activity activity,
                            @NonNull String[] labels,
                            @NonNull OnIndex onPick) {
        Item[] items = new Item[labels.length];
        for (int i = 0; i < labels.length; i++) {
            items[i] = new Item(labels[i]);
        }
        menu(activity, items, onPick);
    }

    /**
     * 下拉选择。M3 menu，选中项打勾。
     */
    /**
     * 下拉菜单——按项数自动选形态。
     *
     * <p><b>P8 接线</b>：v4 P8 写了 {@code OxDropdownPolicy}
     * （{@code formFor} / {@code decide} / 256dp 高度上限 / &gt;8 项加搜索），
     * 但一处都没被调用。原来不管几项都弹下拉菜单——
     * 2 个选项弹下拉，点开再点一次，比直接两个按钮多一步。
     *
     * <p>现在按 {@link OxDropdownPolicy#formFor} 分流：
     * <ul>
     *   <li>{@code <= 2} 项 → {@link #confirm}（两个按钮直接点）</li>
     *   <li>{@code < 5} 项 → {@link #list}（普通列表）</li>
     *   <li>{@code >= 5} 项 → {@link #menu}（下拉）</li>
     * </ul>
     *
     * <p>为什么 2 项用 confirm 不用 switch：{@code dropdown} 的调用方
     * 传的是「选项列表」，不一定是开/关语义。{@code OxDropdownPolicy}
     * 的 {@code shouldUseSwitch} 需要判断词义，这里不猜——统一用 confirm。
     */
    public static void dropdown(@NonNull Activity activity,
                                @NonNull String[] labels,
                                int selected,
                                @NonNull OnIndex onPick) {
        String form = OxDropdownPolicy.formFor(labels.length);
        if (OxDropdownPolicy.FORM_CONFIRM.equals(form) && labels.length >= 1) {
            // 1-2 项：直接两个按钮
            String ok = labels.length > 1 ? labels[1] : labels[0];
            confirm(activity, labels[0], "", ok, () -> onPick.onIndex(labels.length > 1 ? 1 : 0));
            return;
        }
        if (OxDropdownPolicy.FORM_LIST.equals(form)) {
            // 3-4 项：普通列表
            list(activity, labels, onPick);
            return;
        }
        // >= 5 项：下拉
        Item[] items = new Item[labels.length];
        for (int i = 0; i < labels.length; i++) {
            items[i] = new Item(labels[i], false, i == selected);
        }
        menu(activity, items, onPick);
    }

    // ==================================================================
    // L1 瞬时
    // ==================================================================

    /**
     * Toast。圆角 8 · 内边距 9/15 · 距底 14 · 2 秒消失。
     *
     * <p>不用系统 Toast：系统 Toast 样式固定，跟 OxUI 不搭。
     */
    public static void toast(@NonNull Activity activity, @NonNull String text) {
        toastAt(activity, text, TOAST_BOTTOM);
    }

    /**
     * Toast，指定距屏幕底部的 dp 数。
     *
     * <p>页面底部有固定按钮栏时，用这个把 Toast 抬到按钮上方，
     * 否则会被按钮盖住。
     *
     * @param bottomDp 距底部 dp。传按钮栏高度 + 12 就够。
     */
    public static void toastAt(@NonNull Activity activity,@NonNull String text,float bottomDp) {
        toastWindow(activity,text,bottomDp);
    }
    /** A transient notice does not own focus, keyboard or touches; callers may dismiss it early. */
    public static Dialog toastWindow(@NonNull Activity activity,@NonNull String text,float bottomDp) {
        Palette c = palette(activity);
        Dialog dialog = newDialog(activity);

        TextView tv = new TextView(activity);
        tv.setText(text);
        tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f);
        tv.setTypeface(OxFonts.regular(activity));
        tv.setIncludeFontPadding(false);
        tv.setTextColor(0xFFF6F2E9);
        tv.setGravity(Gravity.CENTER);
        tv.setPadding(dp(activity, TOAST_PAD_H), dp(activity, TOAST_PAD_V),
                dp(activity, TOAST_PAD_H), dp(activity, TOAST_PAD_V));
        GradientDrawable bg = new GradientDrawable();
        bg.setShape(GradientDrawable.RECTANGLE);
        bg.setCornerRadius(dp(activity, TOAST_RADIUS));
        bg.setColor(0xFF0A251F);
        tv.setBackground(bg);

        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) {
            tv.setTextColor(cachedForeground(activity));
            org.telegram.ox.ui.shell.OxPopupSurface.apply(tv,activity.getWindow().getDecorView(),22,
                    shouldForceDark(activity)||SkinEngine.isDark());
        }
        dialog.setContentView(tv);
        Window w = dialog.getWindow();
        if (w != null) {
            w.setBackgroundDrawableResource(android.R.color.transparent);
            w.setLayout(ViewGroup.LayoutParams.WRAP_CONTENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT);
            w.setGravity(Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL);
            android.view.WindowManager.LayoutParams lp = w.getAttributes();
            lp.y = dp(activity, bottomDp);
            w.setAttributes(lp);
            w.clearFlags(android.view.WindowManager.LayoutParams.FLAG_DIM_BEHIND);
            w.addFlags(android.view.WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE
                    | android.view.WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE);
        }
        tv.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        dialog.setCancelable(false);
        dialog.show();
        org.telegram.ox.ui.motion.OxMotion.fadeIn(tv);

        tv.postDelayed(() -> {
            if (dialog.isShowing()) {
                org.telegram.ox.ui.motion.OxMotion.fadeOut(tv);
                tv.postDelayed(() -> {
                    if (dialog.isShowing()) dialog.dismiss();
                }, 200);
            }
        }, 2000);
        return dialog;
    }

    /**
     * Snackbar。圆角 8 · 内边距 10/14 · 最小高 40 · 距底 12 · 左右 12。
     *
     * <p>带一个可撤销的动作，4 秒后消失。
     */
    public static void snackbar(@NonNull Activity activity,
                                @NonNull String text,
                                @NonNull String actionLabel,
                                @NonNull Runnable onAction) {
        Palette c = palette(activity);
        Dialog dialog = newDialog(activity);

        LinearLayout row = new LinearLayout(activity);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setMinimumHeight(dp(activity, 40f));
        row.setPadding(dp(activity, 14f), dp(activity, 10f),
                dp(activity, 14f), dp(activity, 10f));
        GradientDrawable bg = new GradientDrawable();
        bg.setShape(GradientDrawable.RECTANGLE);
        bg.setCornerRadius(dp(activity, TOAST_RADIUS));
        bg.setColor(0xFF0A251F);
        row.setBackground(bg);

        TextView tv = new TextView(activity);
        tv.setText(text);
        tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f);
        tv.setTypeface(OxFonts.regular(activity));
        tv.setIncludeFontPadding(false);
        tv.setTextColor(0xFFF6F2E9);
        row.addView(tv, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        TextView act = new TextView(activity);
        act.setText(actionLabel);
        act.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f);
        act.setTypeface(OxFonts.medium(activity));
        act.setIncludeFontPadding(false);
        act.setTextColor(c.accent);
        act.setPadding(dp(activity, 12f), 0, 0, 0);
        act.setClickable(true);
        act.setContentDescription("操作");
        act.setFocusable(true);
        act.setOnClickListener(v -> {
            onAction.run();
            dialog.dismiss();
        });
        org.telegram.ox.ui.motion.OxMotion.press(act);
        row.addView(act, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        if (org.telegram.ox.ui.shell.OxMaterial.enabled())
            org.telegram.ox.ui.shell.OxPopupSurface.apply(row,activity.getWindow().getDecorView(),22,
                    shouldForceDark(activity)||SkinEngine.isDark());
        dialog.setContentView(row);
        Window w = dialog.getWindow();
        if (w != null) {
            w.setBackgroundDrawableResource(android.R.color.transparent);
            int screenW = activity.getResources().getDisplayMetrics().widthPixels;
            w.setLayout(screenW - dp(activity, 24f),
                    ViewGroup.LayoutParams.WRAP_CONTENT);
            w.setGravity(Gravity.BOTTOM);
            android.view.WindowManager.LayoutParams lp = w.getAttributes();
            lp.y = dp(activity, 12f);
            w.setAttributes(lp);
        }
        dialog.setCancelable(true);
        dialog.show();
        org.telegram.ox.ui.motion.OxMotion.fadeSlideIn(
                row, org.telegram.ox.ui.motion.OxMotion.MSG_ENTER_DY);

        row.postDelayed(() -> {
            if (dialog.isShowing()) dialog.dismiss();
        }, 4000);
    }

    // ==================================================================
    // L5 强制
    // ==================================================================

    /**
     * 强制确认。不能点遮罩关闭，单按钮撑满。
     *
     * <p>用于必须让用户知道的失败或风险。次要动作放文字链接。
     */
    public static void force(@NonNull Activity activity,
                             @NonNull String title,
                             @NonNull String body,
                             @NonNull String okLabel,
                             @Nullable String linkLabel,
                             @Nullable Runnable onLink) {
        Palette c = palette(activity);
        Dialog dialog = newDialog(activity);
        LinearLayout col = card(activity, c);

        // 图标
        TextView icon = new TextView(activity);
        icon.setText("!");
        icon.setTextSize(TypedValue.COMPLEX_UNIT_SP, 18f);
        icon.setTypeface(OxFonts.medium(activity));
        icon.setIncludeFontPadding(false);
        icon.setGravity(Gravity.CENTER);
        icon.setTextColor(c.danger);
        GradientDrawable ib = new GradientDrawable();
        ib.setShape(GradientDrawable.OVAL);
        ib.setColor(0xFFF7EDEA);
        icon.setBackground(ib);
        LinearLayout.LayoutParams iLp = new LinearLayout.LayoutParams(
                dp(activity, 40f), dp(activity, 40f));
        iLp.gravity = Gravity.CENTER_HORIZONTAL;
        iLp.bottomMargin = dp(activity, TITLE_BODY_GAP);
        col.addView(icon, iLp);

        // 标题居中
        TextView t = titleView(activity, title, c.fg);
        t.setGravity(Gravity.CENTER);
        LinearLayout.LayoutParams tLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        tLp.bottomMargin = dp(activity, 8f);
        col.addView(t, tLp);

        // 正文居中
        TextView b = bodyView(activity, body, c.text2);
        b.setGravity(Gravity.CENTER);
        col.addView(b, bodyLp(activity));

        // 单按钮撑满
        TextView ok = button(activity, okLabel, c.accent, c.onAccent, true);
        LinearLayout.LayoutParams okLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        okLp.topMargin = dp(activity, BODY_ACTION_GAP);
        col.addView(ok, okLp);
        ok.setOnClickListener(v -> dismissWithAnim(col, dialog));
        org.telegram.ox.ui.motion.OxMotion.press(ok);

        // 次要动作
        if (linkLabel != null && !linkLabel.isEmpty()) {
            TextView link = new TextView(activity);
            link.setText(linkLabel);
            link.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f);
            link.setTypeface(OxFonts.regular(activity));
            link.setIncludeFontPadding(false);
            link.setTextColor(c.text3);
            link.setGravity(Gravity.CENTER);
            link.setMinHeight(dp(activity, BTN_H));
            link.setPadding(0, dp(activity, 10f), 0, dp(activity, 10f));
            link.setClickable(true);
            link.setContentDescription("链接");
            link.setFocusable(true);
            link.setOnClickListener(v -> {
                if (onLink != null) onLink.run();
                dismissWithAnim(col, dialog);
            });
            LinearLayout.LayoutParams lLp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            lLp.topMargin = dp(activity, 10f);
            col.addView(link, lLp);
        }

        dialog.setCancelable(false);
        show(activity, dialog, col);
    }

    /**
     * 顶部横幅。L1 瞬时层，但可停留不消失。
     *
     * <p>圆角 8 · 内边距 11/13 · 左 3px 色条 · 距顶 12 · 左右 12 · 可关闭。
     * 用于「容器未安装」「网络异常」这类告知但不打断的情况。
     *
     * @param tone 0 普通（#567500）· 1 警告（#8A5A00）· 2 错误（#A32B22）
     */
    public static void banner(@NonNull Activity activity,
                              @NonNull String title,
                              @NonNull String body,
                              int tone) {
        bannerAt(activity, title, body, tone, 52f);
    }

    /**
     * 顶部横幅，指定距顶偏移。
     *
     * @param topDp 距屏幕顶部的 dp 数。传自己顶栏高度 + 12，避免盖住顶栏。
     */
    public static void bannerAt(@NonNull Activity activity,
                                @NonNull String title,
                                @NonNull String body,
                                int tone,
                                float topDp) {
        Palette c = palette(activity);
        Dialog dialog = newDialog(activity);

        int barColor;
        switch (tone) {
            case 1: barColor = 0xFF8A5A00; break;
            case 2: barColor = c.danger; break;
            default: barColor = 0xFF567500; break;
        }

        LinearLayout row = new LinearLayout(activity);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setPadding(dp(activity, BANNER_PAD_H), dp(activity, BANNER_PAD_V),
                dp(activity, BANNER_PAD_H), dp(activity, BANNER_PAD_V));
        GradientDrawable bg = new GradientDrawable();
        bg.setShape(GradientDrawable.RECTANGLE);
        bg.setCornerRadius(dp(activity, BANNER_RADIUS));
        bg.setColor(c.raised);
        row.setBackground(bg);

        // 左侧色条
        View bar = new View(activity);
        GradientDrawable bd = new GradientDrawable();
        bd.setShape(GradientDrawable.RECTANGLE);
        bd.setCornerRadius(dp(activity, BANNER_BAR_W / 2f));
        bd.setColor(barColor);
        bar.setBackground(bd);
        LinearLayout.LayoutParams bLp = new LinearLayout.LayoutParams(
                dp(activity, BANNER_BAR_W), ViewGroup.LayoutParams.MATCH_PARENT);
        bLp.rightMargin = dp(activity, 10f);
        row.addView(bar, bLp);

        // 文字
        LinearLayout text = new LinearLayout(activity);
        text.setOrientation(LinearLayout.VERTICAL);
        TextView t = new TextView(activity);
        t.setText(title);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f);
        t.setTypeface(OxFonts.medium(activity));
        t.setIncludeFontPadding(false);
        t.setTextColor(c.fg);
        text.addView(t, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        if (!body.isEmpty()) {
            TextView b = new TextView(activity);
            b.setText(body);
            b.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f);
            b.setTypeface(OxFonts.regular(activity));
            b.setIncludeFontPadding(false);
            b.setLineSpacing(0, 1.55f);
            b.setTextColor(c.text3);
            LinearLayout.LayoutParams bLp2 = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            bLp2.topMargin = dp(activity, 2f);
            text.addView(b, bLp2);
        }
        row.addView(text, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        // 关闭
        TextView x = new TextView(activity);
        x.setText("\u00d7");
        x.setTextSize(TypedValue.COMPLEX_UNIT_SP, 16f);
        x.setIncludeFontPadding(false);
        x.setGravity(Gravity.CENTER);
        x.setTextColor(c.text3);
        x.setAlpha(0.4f);
        x.setClickable(true);
        x.setContentDescription("关闭");
        x.setFocusable(true);
        LinearLayout.LayoutParams xLp = new LinearLayout.LayoutParams(
                dp(activity, 20f), dp(activity, 20f));
        xLp.leftMargin = dp(activity, 10f);
        row.addView(x, xLp);

        if (org.telegram.ox.ui.shell.OxMaterial.enabled())
            org.telegram.ox.ui.shell.OxPopupSurface.apply(row,activity.getWindow().getDecorView(),22,
                    shouldForceDark(activity)||SkinEngine.isDark());
        dialog.setContentView(row);
        Window w = dialog.getWindow();
        if (w != null) {
            w.setBackgroundDrawableResource(android.R.color.transparent);
            int screenW = activity.getResources().getDisplayMetrics().widthPixels;
            w.setLayout(screenW - dp(activity, BANNER_MARGIN * 2),
                    ViewGroup.LayoutParams.WRAP_CONTENT);
            w.setGravity(Gravity.TOP);
            android.view.WindowManager.LayoutParams lp = w.getAttributes();
            lp.y = dp(activity, BANNER_MARGIN + topDp);
            lp.dimAmount = SCRIM_ALPHA_SOFT;
            w.setAttributes(lp);
            w.addFlags(android.view.WindowManager.LayoutParams.FLAG_DIM_BEHIND);
        }
        dialog.setCancelable(true);
        dialog.show();
        org.telegram.ox.ui.motion.OxMotion.fadeSlideIn(
                row, -org.telegram.ox.ui.motion.OxMotion.MSG_ENTER_DY);

        x.setOnClickListener(v -> {
            org.telegram.ox.ui.motion.OxMotion.fadeSlideOut(
                    row, -org.telegram.ox.ui.motion.OxMotion.MSG_ENTER_DY);
            row.postDelayed(dialog::dismiss, 200);
        });
    }

    /**
     * Tooltip。L2 锚定层。
     *
     * <p>M3 plain tooltip：高 24 · 内边距 8 · 圆角 4 · 深色底白字。
     * 不承载操作，2 秒自动消失。
     */
    public static void tooltip(@NonNull Activity activity, @NonNull String text) {
        Dialog dialog = newDialog(activity);

        TextView tv = new TextView(activity);
        tv.setText(text);
        tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f);
        tv.setTypeface(OxFonts.regular(activity));
        tv.setIncludeFontPadding(false);
        tv.setTextColor(0xFFF6F2E9);
        tv.setGravity(Gravity.CENTER);
        tv.setPadding(dp(activity, 8f), 0, dp(activity, 8f), 0);
        tv.setMinHeight(dp(activity, 24f));
        GradientDrawable bg = new GradientDrawable();
        bg.setShape(GradientDrawable.RECTANGLE);
        bg.setCornerRadius(dp(activity, 4f));
        bg.setColor(0xFF0A251F);
        tv.setBackground(bg);

        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) {
            tv.setTextColor(cachedForeground(activity));
            org.telegram.ox.ui.shell.OxPopupSurface.apply(tv,activity.getWindow().getDecorView(),22,
                    shouldForceDark(activity)||SkinEngine.isDark());
        }
        dialog.setContentView(tv);
        Window w = dialog.getWindow();
        if (w != null) {
            w.setBackgroundDrawableResource(android.R.color.transparent);
            w.setLayout(ViewGroup.LayoutParams.WRAP_CONTENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT);
            w.setGravity(Gravity.CENTER);
            w.clearFlags(android.view.WindowManager.LayoutParams.FLAG_DIM_BEHIND);
        }
        dialog.setCancelable(true);
        dialog.show();
        org.telegram.ox.ui.motion.OxMotion.fadeIn(tv);

        tv.postDelayed(() -> {
            if (dialog.isShowing()) {
                org.telegram.ox.ui.motion.OxMotion.fadeOut(tv);
                tv.postDelayed(() -> {
                    if (dialog.isShowing()) dialog.dismiss();
                }, 200);
            }
        }, 2000);
    }

    /**
     * 侧边抽屉。L3 局部覆盖。
     *
     * <p>M3 side sheet：最大宽 400 · 左右内边距 24 · 顶部元素间距 12。
     * 从右滑入，保留主内容可见。
     */
    public static void sideSheet(@NonNull Activity activity,
                                 @NonNull String title,
                                 @NonNull View content) {
        Palette c = palette(activity);
        Dialog dialog = newDialog(activity);

        LinearLayout col = new LinearLayout(activity);
        col.setOrientation(LinearLayout.VERTICAL);
        col.setPadding(dp(activity, SHEET_PAD_H), dp(activity, 20f),
                dp(activity, SHEET_PAD_H), dp(activity, 20f));
        GradientDrawable bg = new GradientDrawable();
        bg.setShape(GradientDrawable.RECTANGLE);
        bg.setCornerRadii(new float[]{
                dp(activity, 16f), dp(activity, 16f),
                0, 0, 0, 0,
                dp(activity, 16f), dp(activity, 16f)});
        bg.setColor(c.raised);
        col.setBackground(bg);

        TextView t = titleView(activity, title, c.fg);
        LinearLayout.LayoutParams tLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        tLp.bottomMargin = dp(activity, 12f);
        col.addView(t, tLp);

        ScrollView scroll = new ScrollView(activity);
        scroll.setFillViewport(true);
        scroll.setClipToPadding(false);
        scroll.setPadding(0, dp(activity, 4f), 0, dp(activity, 12f));
        scroll.addView(content, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(scroll, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f));

        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) {
            org.telegram.ox.ui.shell.OxPopupSurface.apply(col, activity.getWindow().getDecorView(),
                    30, shouldForceDark(activity) || SkinEngine.isDark());
        }
        dialog.setContentView(col);
        Window w = dialog.getWindow();
        if (w != null) {
            w.setBackgroundDrawableResource(android.R.color.transparent);
            int screenW = activity.getResources().getDisplayMetrics().widthPixels;
            int wantW = Math.min(dp(activity, 400f), (int) (screenW * 0.78f));
            w.setLayout(wantW, ViewGroup.LayoutParams.MATCH_PARENT);
            w.setGravity(Gravity.END);
            w.setSoftInputMode(android.view.WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE);
            applyFullScreenInsets(w, col, c.raised);
            android.view.WindowManager.LayoutParams lp = w.getAttributes();
            lp.dimAmount = SCRIM_ALPHA_SOFT;
            w.setAttributes(lp);
            w.addFlags(android.view.WindowManager.LayoutParams.FLAG_DIM_BEHIND);
        }
        dialog.setCancelable(true);
        dialog.show();
        col.requestApplyInsets();
        org.telegram.ox.ui.motion.OxMotion.fadeSlideInX(
                col, org.telegram.ox.ui.motion.OxMotion.PAGE_ENTER_DX * 2);
    }

    /**
     * 阻塞进度。L4 居中卡片。
     *
     * <p>圆角 16 · 内边距 24/28 · 转圈 28。无按钮，不可点遮罩关闭。
     *
     * @return 关闭句柄，任务完成后调 {@code dismiss()}
     */
    @NonNull
    public static Runnable progress(@NonNull Activity activity, @NonNull String text) {
        Palette c = palette(activity);
        Dialog dialog = newDialog(activity);

        LinearLayout col = new LinearLayout(activity);
        col.setOrientation(LinearLayout.VERTICAL);
        col.setGravity(Gravity.CENTER_HORIZONTAL);
        col.setPadding(dp(activity, 28f), dp(activity, 24f),
                dp(activity, 28f), dp(activity, 24f));
        GradientDrawable bg = new GradientDrawable();
        bg.setShape(GradientDrawable.RECTANGLE);
        bg.setCornerRadius(dp(activity, 16f));
        bg.setColor(c.raised);
        col.setBackground(bg);

        // 转圈
        android.widget.ProgressBar spinner = new android.widget.ProgressBar(
                activity, null, android.R.attr.progressBarStyleSmall);
        spinner.setIndeterminate(true);
        LinearLayout.LayoutParams sLp = new LinearLayout.LayoutParams(
                dp(activity, 28f), dp(activity, 28f));
        sLp.bottomMargin = dp(activity, 12f);
        col.addView(spinner, sLp);

        TextView tv = new TextView(activity);
        tv.setText(text);
        tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f);
        tv.setTypeface(OxFonts.regular(activity));
        tv.setIncludeFontPadding(false);
        tv.setTextColor(c.text2);
        tv.setGravity(Gravity.CENTER);
        col.addView(tv, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) {
            org.telegram.ox.ui.shell.OxPopupSurface.apply(col, activity.getWindow().getDecorView(),
                    30, shouldForceDark(activity) || SkinEngine.isDark());
        }
        dialog.setContentView(col);
        Window w = dialog.getWindow();
        if (w != null) {
            w.setBackgroundDrawableResource(android.R.color.transparent);
            w.setLayout(ViewGroup.LayoutParams.WRAP_CONTENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT);
            android.view.WindowManager.LayoutParams lp = w.getAttributes();
            lp.dimAmount = SCRIM_ALPHA;
            w.setAttributes(lp);
            w.addFlags(android.view.WindowManager.LayoutParams.FLAG_DIM_BEHIND);
        }
        dialog.setCancelable(false);
        dialog.show();
        org.telegram.ox.ui.motion.OxMotion.dialogIn(col);

        return () -> {
            if (dialog.isShowing()) {
                org.telegram.ox.ui.motion.OxMotion.dialogOut(col, dialog::dismiss);
            }
        };
    }

    /**
     * 结果提示。L4 居中卡片。
     *
     * <p>圆角 28 · 内边距 24 · 图标 40 圆形底。
     * 成功 #EDF2E8/#1F7A4C，失败 #F7EDEA/#A32B22。
     */
    public static void result(@NonNull Activity activity,
                              @NonNull String title,
                              @NonNull String body,
                              boolean success,
                              @NonNull String okLabel) {
        Palette c = palette(activity);
        Dialog dialog = newDialog(activity);
        LinearLayout col = card(activity, c);

        // 图标
        TextView icon = new TextView(activity);
        icon.setText(success ? "\u2713" : "\u2715");
        icon.setTextSize(TypedValue.COMPLEX_UNIT_SP, 18f);
        icon.setTypeface(OxFonts.medium(activity));
        icon.setIncludeFontPadding(false);
        icon.setGravity(Gravity.CENTER);
        icon.setTextColor(success ? 0xFF1F7A4C : c.danger);
        GradientDrawable ib = new GradientDrawable();
        ib.setShape(GradientDrawable.OVAL);
        ib.setColor(success ? 0xFFEDF2E8 : 0xFFF7EDEA);
        icon.setBackground(ib);
        LinearLayout.LayoutParams iLp = new LinearLayout.LayoutParams(
                dp(activity, 40f), dp(activity, 40f));
        iLp.gravity = Gravity.CENTER_HORIZONTAL;
        iLp.bottomMargin = dp(activity, TITLE_BODY_GAP);
        col.addView(icon, iLp);

        TextView t = titleView(activity, title, c.fg);
        t.setGravity(Gravity.CENTER);
        LinearLayout.LayoutParams tLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        tLp.bottomMargin = dp(activity, 8f);
        col.addView(t, tLp);

        if (!body.isEmpty()) {
            TextView b = bodyView(activity, body, c.text3);
            b.setGravity(Gravity.CENTER);
            col.addView(b, bodyLp(activity));
        }

        LinearLayout row = actionRow(activity);
        row.setGravity(Gravity.CENTER);
        TextView ok = button(activity, okLabel, c.accent, c.onAccent, true);
        row.addView(ok, btnLp(activity, false));
        col.addView(row, actionRowLp(activity));

        ok.setOnClickListener(v -> dismissWithAnim(col, dialog));
        org.telegram.ox.ui.motion.OxMotion.press(ok);

        show(activity, dialog, col);
    }

    /**
     * 权限请求。L5 强制层。
     *
     * <p>申请系统权限前先说明用途和后果。无图标，两个按钮。
     */
    public static void permission(@NonNull Activity activity,
                                  @NonNull String title,
                                  @NonNull String body,
                                  @NonNull String note,
                                  @NonNull String denyLabel,
                                  @NonNull String allowLabel,
                                  @NonNull Runnable onAllow) {
        Palette c = palette(activity);
        Dialog dialog = newDialog(activity);
        LinearLayout col = card(activity, c);

        TextView t = titleView(activity, title, c.fg);
        LinearLayout.LayoutParams tLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        tLp.bottomMargin = dp(activity, 8f);
        col.addView(t, tLp);

        col.addView(bodyView(activity, body, c.text2), bodyLp(activity));

        if (!note.isEmpty()) {
            TextView n = new TextView(activity);
            n.setText(note);
            n.setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f);
            n.setTypeface(OxFonts.regular(activity));
            n.setIncludeFontPadding(false);
            n.setLineSpacing(0, 1.55f);
            n.setTextColor(c.text3);
            LinearLayout.LayoutParams nLp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            nLp.topMargin = dp(activity, 12f);
            col.addView(n, nLp);
        }

        LinearLayout row = actionRow(activity);
        row.setGravity(Gravity.CENTER_VERTICAL);

        TextView deny = button(activity, denyLabel, c.surface, c.fg, true);
        row.addView(deny, btnLp(activity, true));

        TextView allow = button(activity, allowLabel, c.accent, c.onAccent, true);
        row.addView(allow, btnLp(activity, true));

        col.addView(row, actionRowLp(activity));

        deny.setOnClickListener(v -> dismissWithAnim(col, dialog));
        allow.setOnClickListener(v -> {
            onAllow.run();
            dismissWithAnim(col, dialog);
        });
        org.telegram.ox.ui.motion.OxMotion.press(deny);
        org.telegram.ox.ui.motion.OxMotion.press(allow);

        dialog.setCancelable(false);
        show(activity, dialog, col);
    }

    /**
     * 错误恢复。L5 强制层。
     *
     * <p>正文写清「发生了什么」+「你可以怎么做」，最多两条建议。
     */
    public static void errorRecovery(@NonNull Activity activity,
                                     @NonNull String title,
                                     @NonNull String body,
                                     @NonNull String okLabel,
                                     @NonNull Runnable onOk,
                                     @Nullable String laterLabel,
                                     @Nullable Runnable onLater) {
        force(activity, title, body, okLabel, laterLabel, onLater);
    }

    // ==================================================================
    // L0 内联
    // ==================================================================

    /**
     * 内联提示条。圆角 8 · 内边距 9/11 · 左 3px 色条。
     *
     * @param tone 0 普通（#567500）· 1 警告（#8A5A00）· 2 错误（#A32B22）
     */
    @NonNull
    public static View notice(@NonNull Activity activity,
                              @NonNull String text,
                              int tone) {
        Palette c = palette(activity);
        int barColor;
        switch (tone) {
            case 1: barColor = 0xFF8A5A00; break;
            case 2: barColor = c.danger; break;
            default: barColor = 0xFF567500; break;
        }

        LinearLayout row = new LinearLayout(activity);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setPadding(dp(activity, NOTICE_PAD_H), dp(activity, NOTICE_PAD_V),
                dp(activity, NOTICE_PAD_H), dp(activity, NOTICE_PAD_V));
        GradientDrawable bg = new GradientDrawable();
        bg.setShape(GradientDrawable.RECTANGLE);
        bg.setCornerRadius(dp(activity, modern(NOTICE_RADIUS,18)));
        bg.setColor(c.surface);
        row.setBackground(bg);
        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) org.telegram.ox.ui.shell.OxMaterial.apply(row,
                org.telegram.ox.ui.shell.OxMaterial.resolve(org.telegram.ox.ui.shell.OxMaterial.Layer.CONTENT,
                        org.telegram.ox.OxMode.getMaterialStudy(),18),c.surface,0);

        View bar = new View(activity);
        GradientDrawable bd = new GradientDrawable();
        bd.setShape(GradientDrawable.RECTANGLE);
        bd.setCornerRadius(dp(activity, NOTICE_BAR_W / 2f));
        bd.setColor(barColor);
        bar.setBackground(bd);
        LinearLayout.LayoutParams bLp = new LinearLayout.LayoutParams(
                dp(activity, NOTICE_BAR_W), ViewGroup.LayoutParams.MATCH_PARENT);
        bLp.rightMargin = dp(activity, 8f);
        row.addView(bar, bLp);

        TextView tv = new TextView(activity);
        tv.setText(text);
        tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f);
        tv.setTypeface(OxFonts.regular(activity));
        tv.setIncludeFontPadding(false);
        tv.setLineSpacing(0, 1.55f);
        tv.setTextColor(c.text2);
        row.addView(tv, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        return row;
    }

    /** 字段错误提示。10.5sp · #A32B22 · 距字段 4。 */
    @NonNull
    public static View fieldError(@NonNull Activity activity, @NonNull String text) {
        Palette c = palette(activity);
        TextView tv = new TextView(activity);
        tv.setText(text);
        tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f);
        tv.setTypeface(OxFonts.regular(activity));
        tv.setIncludeFontPadding(false);
        tv.setLineSpacing(0, 1.5f);
        tv.setTextColor(c.danger);
        tv.setPadding(0, dp(activity, 4f), 0, 0);
        return tv;
    }

    /** 空状态。图标 32 圆形底 · 文字 12 居中 · 上下 26。 */
    @NonNull
    public static View emptyState(@NonNull Activity activity,
                                  @NonNull String title,
                                  @Nullable String hint) {
        Palette c = palette(activity);
        LinearLayout col = new LinearLayout(activity);
        col.setOrientation(LinearLayout.VERTICAL);
        col.setGravity(Gravity.CENTER_HORIZONTAL);
        col.setPadding(dp(activity, 12f), dp(activity, 26f),
                dp(activity, 12f), dp(activity, 26f));

        View icon = new View(activity);
        GradientDrawable ib = new GradientDrawable();
        ib.setShape(GradientDrawable.OVAL);
        ib.setColor(c.surface);
        icon.setBackground(ib);
        LinearLayout.LayoutParams iLp = new LinearLayout.LayoutParams(
                dp(activity, 32f), dp(activity, 32f));
        iLp.bottomMargin = dp(activity, 9f);
        col.addView(icon, iLp);

        TextView t = new TextView(activity);
        t.setText(title);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f);
        t.setTypeface(OxFonts.regular(activity));
        t.setIncludeFontPadding(false);
        t.setTextColor(c.text3);
        t.setGravity(Gravity.CENTER);
        col.addView(t, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        if (hint != null && !hint.isEmpty()) {
            TextView h = new TextView(activity);
            h.setText(hint);
            h.setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f);
            h.setTypeface(OxFonts.regular(activity));
            h.setIncludeFontPadding(false);
            h.setTextColor(c.text3);
            h.setAlpha(0.7f);
            h.setGravity(Gravity.CENTER);
            LinearLayout.LayoutParams hLp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            hLp.topMargin = dp(activity, 4f);
            col.addView(h, hLp);
        }

        return col;
    }

    // ==================================================================
    // 内部构件
    // ==================================================================

    private static float modern(float oldValue,float value) {
        return org.telegram.ox.ui.shell.OxMaterial.enabled()?value:oldValue;
    }
    private static int cachedForeground(Activity activity) {
        return org.telegram.ox.ui.shell.OxMaterial.foreground(shouldForceDark(activity)||SkinEngine.isDark());
    }

    /** 建一个无标题 Dialog。 */
    @NonNull
    private static Dialog newDialog(@NonNull Activity a) {
        Dialog d = new Dialog(a);
        org.telegram.ox.ui.shell.OxPresentation.own(d,a);
        d.requestWindowFeature(Window.FEATURE_NO_TITLE);
        return d;
    }

    /** 居中卡片外壳。圆角 28 · 内边距 24。 */
    @NonNull
    private static LinearLayout card(@NonNull Activity a, @NonNull Palette c) {
        LinearLayout col = new BoundedPanel(a, DIALOG_HEIGHT_FRACTION);
        col.setOrientation(LinearLayout.VERTICAL);
        col.setPadding(dp(a, DIALOG_PAD), dp(a, DIALOG_PAD),
                dp(a, DIALOG_PAD), dp(a, DIALOG_PAD));
        GradientDrawable bg = new GradientDrawable();
        bg.setShape(GradientDrawable.RECTANGLE);
        bg.setCornerRadius(dp(a, DIALOG_RADIUS));
        bg.setColor(c.raised);
        col.setBackground(bg);
        return col;
    }

    /** 标题。17sp medium。 */
    @NonNull
    private static TextView titleView(@NonNull Activity a, @NonNull String text, int color) {
        TextView t = new TextView(a);
        t.setText(text);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, TITLE_SP);
        t.setTypeface(OxFonts.medium(a));
        t.setIncludeFontPadding(true);
        t.setLineSpacing(0, 1.2f);
        t.setTag(TAG_HEADING);
        t.setTextColor(color);
        return t;
    }

    /** 正文：可选择的自然段，不通过空行填充布局间距。 */
    @NonNull
    private static TextView bodyView(@NonNull Activity a, @NonNull String text, int color) {
        TextView t = new TextView(a);
        t.setText(text);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, BODY_SP);
        t.setTypeface(OxFonts.regular(a));
        t.setIncludeFontPadding(true);
        t.setLineSpacing(0, BODY_LINE);
        t.setTextColor(color);
        t.setTextIsSelectable(true);
        return t;
    }

    /** 标题布局：距正文 20dp。 */
    @NonNull
    private static LinearLayout.LayoutParams titleLp(@NonNull Activity a) {
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        lp.bottomMargin = dp(a, TITLE_BODY_GAP);
        return lp;
    }

    /** 正文布局。 */
    @NonNull
    private static LinearLayout.LayoutParams bodyLp(@NonNull Activity a) {
        return new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
    }

    /** 按钮行：靠右，间距 8。 */
    @NonNull
    private static LinearLayout actionRow(@NonNull Activity a) {
        LinearLayout row = new ActionRow(a);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL | Gravity.END);
        row.setTag(TAG_ACTIONS);
        return row;
    }

    /** 按钮行布局：距正文 24。 */
    @NonNull
    private static LinearLayout.LayoutParams actionRowLp(@NonNull Activity a) {
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        lp.topMargin = dp(a, BODY_ACTION_GAP);
        return lp;
    }

    /** 按钮布局：最小宽 64，最小高 48，内容可增高，间距 8。 */
    @NonNull
    private static LinearLayout.LayoutParams btnLp(@NonNull Activity a, boolean stretch) {
        LinearLayout.LayoutParams lp;
        if (stretch) {
            lp = new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f);
        } else {
            lp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            lp.leftMargin = dp(a, BTN_GAP);
        }
        return lp;
    }

    /**
     * 建一个按钮。
     *
     * <p>最小高 48 · 圆角胶囊 · 最小宽 64 · 左右内边距 16 · 字号 13。
     * 背景色传 0 表示无背景（文字按钮）。
     */
    @NonNull
    private static TextView button(@NonNull Activity a, @NonNull String label,
                                   int bgColor, int fgColor, boolean bold) {
        TextView b = new TextView(a);
        b.setText(label);
        b.setTextSize(TypedValue.COMPLEX_UNIT_SP, BTN_SP);
        b.setTypeface(bold ? OxFonts.medium(a) : OxFonts.regular(a));
        b.setIncludeFontPadding(true);
        b.setGravity(Gravity.CENTER);
        b.setTextColor(fgColor);
        b.setMinWidth(dp(a, BTN_MIN_W));
        b.setMinHeight(dp(a, BTN_H));
        b.setPadding(dp(a, BTN_PAD_H), dp(a, 10f), dp(a, BTN_PAD_H), dp(a, 10f));
        b.setClickable(true);
        b.setContentDescription(label);
        b.setTag("dialog-action");
        b.setFocusable(true);
        if (bgColor != 0) {
            GradientDrawable d = new GradientDrawable();
            d.setShape(GradientDrawable.RECTANGLE);
            d.setCornerRadius(dp(a, BTN_RADIUS));
            d.setColor(bgColor);
            b.setBackground(d);
        }
        if(org.telegram.ox.ui.shell.OxMaterial.enabled()) {
            Palette palette=palette(a);
            org.telegram.ox.ui.shell.OxAction.Role role=bgColor==palette.danger
                    ?org.telegram.ox.ui.shell.OxAction.Role.DANGER
                    :bold && bgColor==palette.accent?org.telegram.ox.ui.shell.OxAction.Role.PRIMARY
                    :org.telegram.ox.ui.shell.OxAction.Role.SECONDARY;
            org.telegram.ox.ui.shell.OxAction.apply(b,role);
        }
        return b;
    }

    /** 菜单项。项高 48 · 元素间距 12 · 选中加底色和对勾。 */
    @NonNull
    private static View menuItemView(@NonNull Activity a,
                                         @NonNull Item it,
                                         @NonNull Palette c) {
        LinearLayout row = new LinearLayout(a);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setMinimumHeight(dp(a, MENU_ITEM_H));
        row.setPadding(dp(a, MENU_PAD_H), dp(a, 12f), dp(a, MENU_PAD_H), dp(a, 12f));
        row.setClickable(true);
        row.setContentDescription(it.label + (it.selected ? "，已选中" : ""));
        row.setSelected(it.selected);
        row.setFocusable(true);
        if (it.icon != null) {
            android.widget.ImageView iconView = new android.widget.ImageView(a);
            iconView.setScaleType(android.widget.ImageView.ScaleType.FIT_CENTER);
            iconView.setImageDrawable(it.icon);
            iconView.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
            LinearLayout.LayoutParams iLp = new LinearLayout.LayoutParams(
                    dp(a, 22f), dp(a, 22f));
            iLp.setMarginEnd(dp(a, 12f));
            row.addView(iconView, iLp);
        }
        TextView label = new TextView(a);
        label.setText(it.label);
        label.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f);
        label.setTypeface(it.selected ? OxFonts.medium(a) : OxFonts.regular(a));
        label.setIncludeFontPadding(true);
        label.setLineSpacing(0, 1.15f);
        label.setTextColor(it.danger ? c.danger : c.fg);
        label.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        row.addView(label, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        TextView marker = new TextView(a);
        marker.setText(it.selected ? "\u2713" : "");
        marker.setTextSize(TypedValue.COMPLEX_UNIT_SP, 16f);
        marker.setTypeface(OxFonts.medium(a));
        int selectionInk = it.danger ? c.danger : c.fg;
        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) selectionInk = org.telegram.ox.ui.shell.OxAction.ink(
                it.danger ? org.telegram.ox.ui.shell.OxAction.Role.DANGER : org.telegram.ox.ui.shell.OxAction.Role.PRIMARY,
                shouldForceDark(a) || SkinEngine.isDark());
        marker.setTextColor(selectionInk);
        marker.setGravity(Gravity.CENTER);
        marker.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        LinearLayout.LayoutParams markerLp = new LinearLayout.LayoutParams(
                dp(a, 24f), ViewGroup.LayoutParams.WRAP_CONTENT);
        markerLp.setMarginStart(dp(a, MENU_ITEM_GAP));
        row.addView(marker, markerLp);
        GradientDrawable fill = new GradientDrawable();
        fill.setCornerRadius(dp(a, 14f));
        int accent = it.danger ? c.danger : c.accent;
        fill.setColor(it.selected ? withAlpha(accent, .10f) : android.graphics.Color.TRANSPARENT);
        if (it.selected) fill.setStroke(Math.max(1, dp(a, .6f)), withAlpha(accent, .20f));
        GradientDrawable mask = new GradientDrawable();
        mask.setCornerRadius(dp(a, 14f));
        mask.setColor(android.graphics.Color.WHITE);
        row.setBackground(new RippleDrawable(ColorStateList.valueOf(withAlpha(accent, .14f)), fill, mask));
        return row;
    }

    /** 文本框。高 56 · 圆角 4 · 左右 16 · 上下 8。 */
    @NonNull
    private static EditText textField(@NonNull Activity a,
                                      @NonNull Palette c,
                                      @NonNull String initial) {
        EditText e = OxInput.raw(a);
        e.setText(initial);
        e.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f);
        e.setTypeface(OxFonts.regular(a));
        e.setIncludeFontPadding(false);
        e.setSingleLine(true);
        e.setTextColor(c.fg);
        e.setHintTextColor(c.text3);
        e.setPadding(dp(a, FIELD_PAD_H), dp(a, FIELD_PAD_V),
                dp(a, FIELD_PAD_H), dp(a, FIELD_PAD_V));
        GradientDrawable bg = new GradientDrawable();
        bg.setShape(GradientDrawable.RECTANGLE);
        bg.setCornerRadius(dp(a, modern(FIELD_RADIUS,14)));
        bg.setColor(c.surface);
        e.setBackground(bg);
        return e;
    }

    /** 显示居中卡片并挂进场动画。 */
    /**
     * 读屏焦点与退出语义（C01.研究1）。
     *
     * <p>三条：
     * <ul>
     *   <li><b>pane title</b>——弹窗是独立的无障碍窗格，TalkBack 打开时
     *       应该先念标题，而不是从「取消」按钮开始</li>
     *   <li><b>初始焦点</b>——焦点落在标题上，读屏用户先听到「这是什么弹窗」，
     *       再往下 Tab 到按钮</li>
     *   <li><b>标题可聚焦</b>——标题本身要能被读屏聚焦，否则 pane title
     *       念完就跳过了</li>
     * </ul>
     *
     * <p>没有标题的弹窗（纯内容弹窗）跳过，不硬塞空字符串。
     */
    private static void announceForScreenReader(@NonNull LinearLayout col) {
        TextView heading = null;
        for (int i = 0; i < col.getChildCount(); i++) {
            View child = col.getChildAt(i);
            if (TAG_HEADING.equals(child.getTag()) && child instanceof TextView) {
                heading = (TextView) child;
                break;
            }
        }
        if (heading == null) return;
        CharSequence title = heading.getText();
        if (title == null || title.length() == 0) return;

        if (android.os.Build.VERSION.SDK_INT >= 28) {
            col.setAccessibilityPaneTitle(title);
        }
        // 标题可聚焦：读屏用户能停在上面听完整标题。
        heading.setFocusable(true);
        heading.setFocusableInTouchMode(true);
        heading.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_YES);
        heading.requestFocus();
    }

    private static void show(@NonNull Activity a, @NonNull Dialog dialog,
                             @NonNull LinearLayout col) {
        // Find semantic regions rather than assuming child zero is always a title.
        // Result/force dialogs also have an icon; keeping their title with that icon
        // avoids moving the title into the body's scroll range.
        if (col instanceof BoundedPanel) {
            int bodyStart = 0;
            for (int i = 0; i < col.getChildCount(); i++) {
                if (TAG_HEADING.equals(col.getChildAt(i).getTag())) bodyStart = i + 1;
            }
            int actionStart = col.getChildCount();
            for (int i = bodyStart; i < col.getChildCount(); i++) {
                Object tag = col.getChildAt(i).getTag();
                if (TAG_ACTIONS.equals(tag) || "dialog-action".equals(tag)) {
                    actionStart = i;
                    break;
                }
            }
            if (actionStart > bodyStart) {
                LinearLayout body = new LinearLayout(a);
                body.setOrientation(LinearLayout.VERTICAL);
                int count = actionStart - bodyStart;
                while (count-- > 0) {
                    View child = col.getChildAt(bodyStart);
                    ViewGroup.LayoutParams old = child.getLayoutParams();
                    col.removeViewAt(bodyStart);
                    body.addView(child, old);
                }
                ((BoundedPanel) col).addScrollable(body, bodyStart);
            } else if (bodyStart > 0) {
                View heading = col.getChildAt(bodyStart - 1);
                LinearLayout.LayoutParams lp = (LinearLayout.LayoutParams) heading.getLayoutParams();
                lp.bottomMargin = 0;
            }
        }
        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) {
            org.telegram.ox.ui.shell.OxPopupSurface.apply(col, a.getWindow().getDecorView(),
                    30, shouldForceDark(a) || SkinEngine.isDark());
        }
        dialog.setContentView(panelViewport(a, col));
        Window w = dialog.getWindow();
        if (w != null) {
            w.setBackgroundDrawableResource(android.R.color.transparent);
            w.setSoftInputMode(android.view.WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE);
            android.view.WindowManager.LayoutParams lp = w.getAttributes();
            lp.dimAmount = SCRIM_ALPHA;
            w.setAttributes(lp);
            w.addFlags(android.view.WindowManager.LayoutParams.FLAG_DIM_BEHIND);
        }
        dialog.show();
        if (w != null) {
            int screenW = availableWidth(a);
            int wantW = Math.min(screenW - dp(a, 48f), dp(a, DIALOG_MAX_W));
            w.setLayout(Math.min(screenW - dp(a, 24f), Math.max(wantW, dp(a, DIALOG_MIN_W))),
                    ViewGroup.LayoutParams.WRAP_CONTENT);
        }
        announceForScreenReader(col);
        org.telegram.ox.ui.motion.OxMotion.dialogIn(col);
    }

    private static int withAlpha(int color, float alpha) {
        return (Math.round(255 * alpha) << 24) | (color & 0x00ffffff);
    }

    /** Full task pages draw their surface under system bars while controls stay in the safe area. */
    private static void applyFullScreenInsets(Window window, View content, int surface) {
        final int left = content.getPaddingLeft(), top = content.getPaddingTop();
        final int right = content.getPaddingRight(), bottom = content.getPaddingBottom();
        window.setStatusBarColor(android.graphics.Color.TRANSPARENT);
        window.setNavigationBarColor(android.graphics.Color.TRANSPARENT);
        window.addFlags(android.view.WindowManager.LayoutParams.FLAG_DRAWS_SYSTEM_BAR_BACKGROUNDS);
        window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_TRANSLUCENT_STATUS
                | android.view.WindowManager.LayoutParams.FLAG_TRANSLUCENT_NAVIGATION);
        if (android.os.Build.VERSION.SDK_INT >= 29) {
            window.setStatusBarContrastEnforced(false);
            window.setNavigationBarContrastEnforced(false);
        }
        if (android.os.Build.VERSION.SDK_INT >= 30) {
            window.setDecorFitsSystemWindows(false);
        } else {
            int flags = window.getDecorView().getSystemUiVisibility()
                            | View.SYSTEM_UI_FLAG_LAYOUT_STABLE
                            | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
                            | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION;
            flags = isLight(surface) ? flags | View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR
                    : flags & ~View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR;
            if (android.os.Build.VERSION.SDK_INT >= 26) flags = isLight(surface)
                    ? flags | View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR
                    : flags & ~View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
            window.getDecorView().setSystemUiVisibility(flags);
        }
        content.setOnApplyWindowInsetsListener((view, insets) -> {
            int safeLeft, safeTop, safeRight, safeBottom;
            if (android.os.Build.VERSION.SDK_INT >= 30) {
                android.graphics.Insets safe = insets.getInsets(
                        android.view.WindowInsets.Type.systemBars() | android.view.WindowInsets.Type.displayCutout());
                android.graphics.Insets keyboard = insets.getInsets(android.view.WindowInsets.Type.ime());
                safeLeft = Math.max(safe.left, keyboard.left);
                safeTop = Math.max(safe.top, keyboard.top);
                safeRight = Math.max(safe.right, keyboard.right);
                safeBottom = Math.max(safe.bottom, keyboard.bottom);
                android.view.WindowInsetsController controller = window.getInsetsController();
                if (controller != null) {
                    int mask = android.view.WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                            | android.view.WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
                    controller.setSystemBarsAppearance(isLight(surface) ? mask : 0, mask);
                }
            } else {
                safeLeft = insets.getSystemWindowInsetLeft();
                safeTop = insets.getSystemWindowInsetTop();
                safeRight = insets.getSystemWindowInsetRight();
                safeBottom = insets.getSystemWindowInsetBottom();
            }
            view.setPadding(left + safeLeft, top + safeTop, right + safeRight, bottom + safeBottom);
            return insets;
        });
    }

    private static int availableWidth(Activity activity) {
        if (android.os.Build.VERSION.SDK_INT >= 30) {
            android.view.WindowMetrics metrics = activity.getWindowManager().getCurrentWindowMetrics();
            android.graphics.Insets safe = metrics.getWindowInsets().getInsetsIgnoringVisibility(
                    android.view.WindowInsets.Type.systemBars() | android.view.WindowInsets.Type.displayCutout());
            return metrics.getBounds().width() - safe.left - safe.right;
        }
        Rect visible = new Rect();
        activity.getWindow().getDecorView().getWindowVisibleDisplayFrame(visible);
        return visible.width() > 0 ? visible.width() : activity.getResources().getDisplayMetrics().widthPixels;
    }

    /** The panel cap uses the app window, not physical-display metrics in split screen. */
    private static int panelMaximum(Activity activity, View panel, float fraction) {
        int full = activity.getResources().getDisplayMetrics().heightPixels;
        if (android.os.Build.VERSION.SDK_INT >= 30) {
            android.view.WindowMetrics metrics = activity.getWindowManager().getCurrentWindowMetrics();
            android.graphics.Insets safe = metrics.getWindowInsets().getInsetsIgnoringVisibility(
                    android.view.WindowInsets.Type.systemBars() | android.view.WindowInsets.Type.displayCutout());
            full = metrics.getBounds().height() - safe.top - safe.bottom;
        }
        Rect visible = new Rect();
        panel.getWindowVisibleDisplayFrame(visible);
        if (visible.height() <= 0) activity.getWindow().getDecorView().getWindowVisibleDisplayFrame(visible);
        int available = visible.height() > 0 ? Math.min(full, visible.height()) : full;
        // With an IME the keyboard-free space takes precedence over the usual cap.
        // No invented fixed header/footer subtraction: those regions are measured.
        return Math.max(1, Math.min(Math.round(full * fraction), available - dp(activity, 24f)));
    }

    /** Outer scrolling is a last resort when large text and an IME leave no room for chrome. */
    private static View panelViewport(Activity activity, LinearLayout panel) {
        float fraction = panel instanceof BoundedPanel
                ? ((BoundedPanel) panel).fraction : DIALOG_HEIGHT_FRACTION;
        ScrollView viewport = new ScrollView(activity) {
            @Override protected void onMeasure(int widthSpec, int heightSpec) {
                int maximum = panelMaximum(activity, this, fraction);
                if (MeasureSpec.getMode(heightSpec) != MeasureSpec.UNSPECIFIED)
                    maximum = Math.min(maximum, MeasureSpec.getSize(heightSpec));
                super.onMeasure(widthSpec, MeasureSpec.makeMeasureSpec(maximum, MeasureSpec.AT_MOST));
            }
        };
        viewport.setFillViewport(false);
        viewport.setClipToPadding(false);
        viewport.setVerticalScrollBarEnabled(false);
        viewport.setOverScrollMode(View.OVER_SCROLL_IF_CONTENT_SCROLLS);
        viewport.addView(panel, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        return viewport;
    }

    /** Weight shrinks only the scroll region, keeping title and actions visible. */
    private static final class BoundedPanel extends LinearLayout {
        private final Activity activity;
        private final float fraction;
        private ScrollView scrollBody;
        private int lastVisibleHeight;
        private final android.view.ViewTreeObserver.OnGlobalLayoutListener visibleChanges = () -> {
            Rect visible = new Rect();
            getWindowVisibleDisplayFrame(visible);
            if (lastVisibleHeight != visible.height()) {
                lastVisibleHeight = visible.height();
                requestLayout();
            }
        };

        BoundedPanel(Activity activity, float fraction) {
            super(activity);
            this.activity = activity;
            this.fraction = fraction;
        }

        void addScrollable(View body) { addScrollable(body, getChildCount()); }

        void addScrollable(View body, int index) {
            scrollBody = new ScrollView(activity);
            scrollBody.setFillViewport(false);
            scrollBody.setNestedScrollingEnabled(true);
            scrollBody.setClipToPadding(false);
            scrollBody.setPadding(0, dp(activity, 2f), 0, dp(activity, 2f));
            scrollBody.setOverScrollMode(View.OVER_SCROLL_IF_CONTENT_SCROLLS);
            scrollBody.addView(body, new FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
            addView(scrollBody, index, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        }

        @Override protected void onMeasure(int widthSpec, int heightSpec) {
            int maximum = panelMaximum(activity, this, fraction);
            if (MeasureSpec.getMode(heightSpec) != MeasureSpec.UNSPECIFIED)
                maximum = Math.min(maximum, MeasureSpec.getSize(heightSpec));
            super.onMeasure(widthSpec, MeasureSpec.makeMeasureSpec(maximum, MeasureSpec.AT_MOST));
            if (scrollBody == null) return;
            int chrome = getPaddingTop() + getPaddingBottom();
            for (int i = 0; i < getChildCount(); i++) {
                View child = getChildAt(i);
                if (child == scrollBody || child.getVisibility() == View.GONE) continue;
                LinearLayout.LayoutParams lp = (LinearLayout.LayoutParams) child.getLayoutParams();
                chrome += child.getMeasuredHeight() + lp.topMargin + lp.bottomMargin;
            }
            if (chrome + dp(activity, 64f) > maximum) {
                // In a very short landscape/large-font window, the outer viewport
                // scrolls the entire panel so every action remains reachable.
                super.onMeasure(widthSpec, MeasureSpec.makeMeasureSpec(0, MeasureSpec.UNSPECIFIED));
            }
        }

        @Override protected void onAttachedToWindow() {
            super.onAttachedToWindow();
            getViewTreeObserver().addOnGlobalLayoutListener(visibleChanges);
        }

        @Override protected void onDetachedFromWindow() {
            getViewTreeObserver().removeOnGlobalLayoutListener(visibleChanges);
            super.onDetachedFromWindow();
        }
    }

    /** Long translated labels or large text move to equal-height stacked actions. */
    private static final class ActionRow extends LinearLayout {
        private final Activity activity;
        private final java.util.WeakHashMap<View, LinearLayout.LayoutParams> original = new java.util.WeakHashMap<>();

        ActionRow(Activity activity) { super(activity); this.activity = activity; }

        @Override protected void onMeasure(int widthSpec, int heightSpec) {
            int available = MeasureSpec.getMode(widthSpec) == MeasureSpec.UNSPECIFIED
                    ? Integer.MAX_VALUE : MeasureSpec.getSize(widthSpec) - getPaddingLeft() - getPaddingRight();
            int desired = 0;
            for (int i = 0; i < getChildCount(); i++) {
                View child = getChildAt(i);
                if (!original.containsKey(child)) original.put(child,
                        new LinearLayout.LayoutParams((LinearLayout.LayoutParams) child.getLayoutParams()));
                child.setMinimumHeight(dp(activity, BTN_H));
                if (child instanceof TextView) {
                    TextView label = (TextView) child;
                    if (label.getMaxLines() != Integer.MAX_VALUE) label.setSingleLine(false);
                    if (!label.getIncludeFontPadding()) label.setIncludeFontPadding(true);
                    label.setPadding(dp(activity, BTN_PAD_H), dp(activity, 10f),
                            dp(activity, BTN_PAD_H), dp(activity, 10f));
                }
                child.measure(MeasureSpec.makeMeasureSpec(0, MeasureSpec.UNSPECIFIED),
                        MeasureSpec.makeMeasureSpec(0, MeasureSpec.UNSPECIFIED));
                desired += child.getMeasuredWidth() + (i == 0 ? 0 : dp(activity, BTN_GAP));
            }
            boolean stacked = desired > available;
            setOrientation(stacked ? VERTICAL : HORIZONTAL);
            for (int i = 0; i < getChildCount(); i++) {
                View child = getChildAt(i);
                LinearLayout.LayoutParams saved = original.get(child);
                LinearLayout.LayoutParams lp = (LinearLayout.LayoutParams) child.getLayoutParams();
                lp.width = stacked ? ViewGroup.LayoutParams.MATCH_PARENT : saved.width;
                lp.weight = stacked ? 0 : saved.weight;
                lp.height = ViewGroup.LayoutParams.WRAP_CONTENT;
                lp.leftMargin = !stacked && i > 0 ? dp(activity, BTN_GAP) : 0;
                lp.topMargin = stacked && i > 0 ? dp(activity, BTN_GAP) : 0;
            }
            super.onMeasure(widthSpec, heightSpec);
            if (getChildCount() > 1) {
                int largest = 0;
                for (int i = 0; i < getChildCount(); i++) largest = Math.max(largest, getChildAt(i).getMeasuredHeight());
                for (int i = 0; i < getChildCount(); i++) getChildAt(i).getLayoutParams().height = largest;
                super.onMeasure(widthSpec, heightSpec);
                for (int i = 0; i < getChildCount(); i++)
                    getChildAt(i).getLayoutParams().height = ViewGroup.LayoutParams.WRAP_CONTENT;
            }
        }
    }

    /** 带退场动画关闭。 */
    private static void dismissWithAnim(@NonNull View v, @NonNull Dialog dialog) {
        dismissWithAnim(v, dialog, null);
    }

    /**
     * J-05：给底部 sheet 绑拖拽关闭。
     *
     * <p>照 RikkaHub 的 model picker：抓手和标题区可拖，向下超过 30% 高度
     * 或速度 > 1000px/s 就关闭；没到阈值 SpringAnimation 回弹。
     * 拖拽时遮罩透明度跟随（alpha = 1 - progress * 0.5）。
     */
    private static void bindSheetDrag(@NonNull Activity activity,
                                      @NonNull View sheet,
                                      @NonNull Dialog dialog,
                                      @Nullable Window window) {
        final float density = activity.getResources().getDisplayMetrics().density;
        final float[] downY = new float[1];
        final float[] downTime = new float[1];
        final boolean[] dragging = new boolean[1];

        sheet.setOnTouchListener((v, ev) -> {
            switch (ev.getActionMasked()) {
                case android.view.MotionEvent.ACTION_DOWN:
                    downY[0] = ev.getRawY();
                    downTime[0] = ev.getEventTime();
                    dragging[0] = false;
                    return false;  // 不消费，让子 View 照常处理点击
                case android.view.MotionEvent.ACTION_MOVE: {
                    float dy = ev.getRawY() - downY[0];
                    if (dy <= 0) {
                        // 往上拖不处理（J-05 只要求向下关闭）。
                        if (dragging[0]) {
                            sheet.setTranslationY(0f);
                            applyScrim(window, 1f);
                            dragging[0] = false;
                        }
                        return false;
                    }
                    // 超过 8dp 才算拖拽，避免误触。
                    if (!dragging[0] && dy < 8 * density) return false;
                    dragging[0] = true;
                    sheet.setTranslationY(dy);
                    float h = Math.max(1f, sheet.getHeight());
                    applyScrim(window, 1f - Math.min(1f, dy / h) * (1f - SHEET_SCRIM_MIN));
                    return true;  // 拖拽中消费，防止列表跟着滚
                }
                case android.view.MotionEvent.ACTION_UP:
                case android.view.MotionEvent.ACTION_CANCEL: {
                    if (!dragging[0]) return false;
                    dragging[0] = false;
                    float dy = ev.getRawY() - downY[0];
                    float dt = Math.max(1f, ev.getEventTime() - downTime[0]);
                    float velocity = dy / dt * 1000f;  // px/s
                    float h = Math.max(1f, sheet.getHeight());
                    boolean shouldClose = dy > h * SHEET_DISMISS_FRACTION
                            || velocity > SHEET_DISMISS_VELOCITY;
                    if (shouldClose) {
                        dismissSheetWithAnim(sheet, dialog);
                    } else {
                        // 未达阈值：SpringAnimation 回弹到 0。
                        springBack(sheet, window);
                    }
                    return true;
                }
                default:
                    return false;
            }
        });
    }

    /**
     * J-05：松手未达阈值时弹回原位。
     *
     * <p>用 ValueAnimator + 超调 bezier 模拟弹簧（不引入 dynamicanimation 依赖）。
     */
    private static void springBack(@NonNull View sheet, @Nullable Window window) {
        float from = sheet.getTranslationY();
        android.animation.ValueAnimator anim =
                android.animation.ValueAnimator.ofFloat(from, 0f);
        anim.setDuration(OxMotion.DIALOG_IN_MS);
        // 超调 bezier：控制点 y1=1.4 会冲过 0 再回来，形成弹簧感。
        anim.setInterpolator(new android.view.animation.PathInterpolator(0.34f, 1.4f, 0.64f, 1f));
        anim.addUpdateListener(a -> {
            float value = (float) a.getAnimatedValue();
            sheet.setTranslationY(value);
            float h = Math.max(1f, sheet.getHeight());
            applyScrim(window, 1f - Math.min(1f, Math.abs(value) / h) * (1f - SHEET_SCRIM_MIN));
        });
        anim.start();
    }

    /** J-05：设置遮罩透明度（1 = 全暗，0 = 全透明）。 */
    private static void applyScrim(@Nullable Window window, float factor) {
        if (window == null) return;
        WindowManager.LayoutParams lp = window.getAttributes();
        lp.dimAmount = SCRIM_ALPHA * Math.max(0f, Math.min(1f, factor));
        window.setAttributes(lp);
    }

    /** J-04：底部 sheet 退场——滑回屏幕底（250ms），不是缩放。 */
    private static void dismissSheetWithAnim(@NonNull View v, @NonNull Dialog dialog) {
        dismissSheetWithAnim(v, dialog, null);
    }

    private static void dismissSheetWithAnim(@NonNull View v, @NonNull Dialog dialog,
                                             @Nullable Runnable after) {
        disableDismissedTree(v);
        org.telegram.ox.ui.motion.OxMotion.sheetOut(v, () -> {
            Window window = dialog.getWindow();
            if (dialog.isShowing() && window != null && window.getDecorView().isAttachedToWindow()) {
                dialog.dismiss();
            }
            if (after != null) after.run();
        });
    }

    private static void dismissWithAnim(@NonNull View v, @NonNull Dialog dialog,
                                        @Nullable Runnable after) {
        disableDismissedTree(v);
        org.telegram.ox.ui.motion.OxMotion.dialogOut(v, () -> {
            Window window = dialog.getWindow();
            // An owner can finish/recreate while the exit animation is running.
            if (dialog.isShowing() && window != null && window.getDecorView().isAttachedToWindow()) {
                dialog.dismiss();
            }
            if (after != null) after.run();
        });
    }

    private static void disableDismissedTree(View view) {
        view.setEnabled(false);
        if (view instanceof ViewGroup) {
            ViewGroup group = (ViewGroup) view;
            for (int i = 0; i < group.getChildCount(); i++) disableDismissedTree(group.getChildAt(i));
        }
    }

    private static int dp(@NonNull Activity a, float v) {
        return Math.round(v * a.getResources().getDisplayMetrics().density);
    }
}
