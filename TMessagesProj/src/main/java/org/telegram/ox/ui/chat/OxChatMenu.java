package org.telegram.ox.ui.chat;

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
import android.widget.PopupWindow;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.icon.OxIconDrawable;
import org.telegram.ox.ui.icon.OxIcons;
import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.SkinEngine;

import java.util.ArrayList;
import java.util.List;

/**
 * 消息长按菜单。按设计稿 D1 定稿 3-6。
 *
 * <p>浮层 196dp 宽，圆角 16dp，投影 0 10dp 34dp 20% 黑。
 * 每项 48dp 高：30dp 圆角方块图标 + 14sp 文字。
 * 删除项和上面几项之间有一条 1dp 分隔线。
 */
public class OxChatMenu {

    // ---------- 规格（dp / sp）----------

    /** 浮层宽度。 */
    private static final float PANEL_W = 196f;
    /** 浮层圆角。 */
    private static final float PANEL_RADIUS = org.telegram.ox.ui.shell.OxDimens.R_PILL;
    /** 浮层内边距。 */
    private static final float PANEL_PAD = 7f;
    /** 浮层投影：y 偏移。 */
    private static final float SHADOW_DY = 10f;
    /** 浮层投影：模糊半径。 */
    private static final float SHADOW_BLUR = 34f;
    /** 浮层投影：透明度。 */
    private static final float SHADOW_ALPHA = 0.20f;

    /** 每项高度。 */
    private static final float ITEM_H = 48f;
    /** 每项圆角。 */
    private static final float ITEM_RADIUS = org.telegram.ox.ui.shell.OxDimens.R_SMALL;
    /** 每项左右内边距。 */
    private static final float ITEM_PAD_H = 10f;
    /** 图标方块尺寸。 */
    private static final float ICON_BOX = 30f;
    /** 图标方块圆角。 */
    private static final float ICON_BOX_RADIUS = org.telegram.ox.ui.shell.OxDimens.R_SMALL;
    /** 图标本身尺寸。 */
    private static final float ICON_SIZE = 15f;
    /** 图标方块到文字的间距。 */
    private static final float ICON_GAP = 11f;
    /** 文字字号。 */
    private static final float LABEL_SP = 14f;

    /** 分隔线高度。 */
    private static final float DIVIDER_H = 1f;
    /** 分隔线左右内边距。 */
    private static final float DIVIDER_PAD_H = 10f;
    /** 分隔线上下间距。 */
    private static final float DIVIDER_GAP = 4f;

    /** 菜单项。 */
    public static final class Item {
        @NonNull public final String id;
        @NonNull public final String icon;
        @NonNull public final String label;
        public boolean danger;

        public Item(@NonNull String id, @NonNull String icon, @NonNull String label) {
            this.id = id;
            this.icon = icon;
            this.label = label;
        }

        @NonNull
        public Item danger() {
            danger = true;
            return this;
        }
    }

    /** 点击回调。 */
    public interface OnSelect {
        void onSelect(@NonNull String id);
    }

    @NonNull private final Context context;
    @Nullable private PopupWindow popup;

    public OxChatMenu(@NonNull Context context) {
        this.context = context;
    }

    /**
     * 默认菜单项：回复、引用、复制、标签、删除。
     *
     * <p>设计稿 3-6 就是这五项，删除单独一组。
     */
    @NonNull
    public static List<Item> defaultItems(boolean canEdit) {
        List<Item> out = new ArrayList<>();
        out.add(new Item("reply", "reply", "\u56de\u590d"));
        out.add(new Item("quote", "reply", "\u5f15\u7528"));
        out.add(new Item("copy", "copy", "\u590d\u5236"));
        out.add(new Item("label", "pin", "\u6807\u7b7e"));
        // 2026-11-12（UI-14）：第 7 层入口——只改这一条消息的样式。
        //
        // 七层合并链最高层是 instances.message，写入 API 早就有了
        // （SkinDocument.putInstanceScope），但没有任何 UI 入口。
        // 用户想「只把这一条气泡改个色」做不到。
        out.add(new Item("style_one", "tune", "\u53ea\u6539\u8fd9\u4e00\u6761"));
        out.add(new Item("delete", "delete", "\u5220\u9664").danger());
        return out;
    }

    public static List<Item> defaultItems(ChatMessage message) {
        List<Item> items = defaultItems(message.isOut());
        String delivery = message.entry.delivery;
        if ("user".equals(message.entry.role)) {
            if ("failed".equals(delivery) || "interrupted".equals(delivery) || "cancelled".equals(delivery) || "partial".equals(delivery))
                items.add(0, new Item("retry", "reply", "重试发送"));
            if ("queued".equals(delivery) || "sending".equals(delivery))
                items.add(0, new Item("cancel_send", "close", "取消发送"));
        } else if ("assistant".equals(message.entry.role)
                && message.entry.payload != null
                && message.entry.payload.contains("\"guarded\":true")) {
            // R04 / D06：被后置控制改写过（拦截 / 脱敏 / 打标）的回复，
            // 原文不丢弃——可随时查看，也允许标记误报回流到规则权重。
            if (message.entry.payload.contains("\"raw\":"))
                items.add(0, new Item("guard_view_raw", "copy", "查看被拦截原文"));
            items.add(0, new Item("guard_false_positive", "check", "标记误报"));
        }
        return items;
    }

    /** 显示菜单。 */
    public void show(@NonNull View anchor, @NonNull List<Item> items,
                     @NonNull OnSelect listener) {
        dismiss();

        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
        int surface = page.color("surface", 0xFFFFFCF3);
        int text = page.color("foreground", 0xFF0A251F);
        int danger = page.color("error", 0xFFA32B22);
        int iconBg = page.color("surfaceSunken", 0xFFF1EEE5);
        int iconBgDanger = page.color("errorSoft", 0xFFF6E8E6);
        int divider = page.color("divider", 0xFFE3E1D6);
        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) {
            boolean dark = SkinEngine.isDark();
            surface = org.telegram.ox.ui.shell.OxMaterial.surface(dark);
            text = org.telegram.ox.ui.shell.OxMaterial.foreground(dark);
            danger = dark ? 0xFFFF8A80 : 0xFFA32B22;
            iconBg = 0x00000000;iconBgDanger = 0x00000000;
        }

        LinearLayout col = new LinearLayout(context);
        col.setOrientation(LinearLayout.VERTICAL);
        col.setPadding(dp(PANEL_PAD), dp(PANEL_PAD), dp(PANEL_PAD), dp(PANEL_PAD));

        GradientDrawable panel = new GradientDrawable();
        panel.setShape(GradientDrawable.RECTANGLE);
        panel.setColor(surface);
        panel.setCornerRadius(dp(PANEL_RADIUS));
        col.setBackground(panel);
        col.setElevation(dp(SHADOW_DY));

        for (int i = 0; i < items.size(); i++) {
            Item item = items.get(i);
            // 删除项前面加分隔线
            if (item.danger && i > 0) {
                View line = new View(context);
                line.setBackgroundColor(divider);
                LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT, dp(DIVIDER_H));
                lp.leftMargin = dp(DIVIDER_PAD_H);
                lp.rightMargin = dp(DIVIDER_PAD_H);
                lp.topMargin = dp(DIVIDER_GAP);
                lp.bottomMargin = dp(DIVIDER_GAP);
                col.addView(line, lp);
            }
            col.addView(buildRow(item, text, danger, iconBg, iconBgDanger, listener));
        }

        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) {
            org.telegram.ox.ui.shell.OxPopupSurface.apply(col, anchor, PANEL_RADIUS, SkinEngine.isDark());
        }
        popup = new PopupWindow(col, dp(PANEL_W), ViewGroup.LayoutParams.WRAP_CONTENT, true);
        org.telegram.ox.ui.shell.OxPresentation.own(popup,context);
        popup.setBackgroundDrawable(null);
        popup.setElevation(dp(SHADOW_BLUR));
        popup.setOutsideTouchable(true);

        // 设计稿把菜单放在右侧，贴着屏幕右边缘。
        // 用 showAtLocation 按屏幕宽度算位置，showAsDropDown 的 gravity 做不到。
        int screenW = context.getResources().getDisplayMetrics().widthPixels;
        int[] loc = new int[2];
        anchor.getLocationOnScreen(loc);
        // 设计稿浮层顶部在 y=196，长按的消息行顶部在 y=203 附近。
        // 实测差 7dp，这里用 15dp 的偏移把浮层提到设计稿的位置。
        int x = screenW - dp(PANEL_W) - dp(12);
        int y = Math.max(dp(56), Math.min(loc[1] + dp(44),
                context.getResources().getDisplayMetrics().heightPixels - dp(items.size() * ITEM_H + PANEL_PAD * 2 + 32)));
        popup.showAtLocation(anchor, Gravity.NO_GRAVITY, x, y);

        // 进场：从 0.92 弹到 1，同时淡入。
        // PopupWindow 本身没有动画，得手动给内容挂。
        // 用右上角做缩放原点，看起来是从按钮里弹出来的。
        col.setPivotX(dp(PANEL_W));
        col.setPivotY(0f);
        col.setScaleX(0.92f);
        col.setScaleY(0.92f);
        col.setAlpha(0f);
        col.animate()
                .scaleX(1f).scaleY(1f).alpha(1f)
                .setDuration(org.telegram.ox.ui.motion.OxMotion.duration("base"))
                .setInterpolator(org.telegram.ox.ui.motion.OxMotion.easing("spring"))
                .start();
    }

    @NonNull
    private View buildRow(@NonNull Item item, int textColor, int dangerColor,
                          int iconBg, int iconBgDanger, @NonNull OnSelect listener) {
        LinearLayout row = new LinearLayout(context);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setPadding(dp(ITEM_PAD_H), 0, dp(ITEM_PAD_H), 0);
        row.setMinimumHeight(dp(ITEM_H));
        row.setClickable(true);
        // F-09：菜单项，语义由调用方设置。
        row.setContentDescription("\u83dc\u5355\u9879");
        row.setFocusable(true);

        GradientDrawable rowBg = new GradientDrawable();
        rowBg.setShape(GradientDrawable.RECTANGLE);
        rowBg.setColor(0x00000000);
        rowBg.setCornerRadius(dp(ITEM_RADIUS));
        row.setBackground(rowBg);

        int color = item.danger ? dangerColor : textColor;

        // 图标方块
        FrameLayout box = new FrameLayout(context);
        GradientDrawable boxDraw = new GradientDrawable();
        boxDraw.setShape(GradientDrawable.RECTANGLE);
        boxDraw.setColor(item.danger ? iconBgDanger : iconBg);
        boxDraw.setCornerRadius(dp(ICON_BOX_RADIUS));
        box.setBackground(boxDraw);

        ImageView icon = new ImageView(context);
        icon.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        OxIconDrawable d = new OxIconDrawable(OxIcons.get(item.icon));
        d.tint(color);
        icon.setImageDrawable(d);
        box.addView(icon, new FrameLayout.LayoutParams(
                dp(ICON_SIZE), dp(ICON_SIZE), Gravity.CENTER));

        LinearLayout.LayoutParams boxLp = new LinearLayout.LayoutParams(
                dp(ICON_BOX), dp(ICON_BOX));
        boxLp.rightMargin = dp(ICON_GAP);
        row.addView(box, boxLp);

        TextView tv = new TextView(context);
        tv.setText(item.label);
        tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, LABEL_SP);
        tv.setTypeface(OxFonts.regular(context));
        tv.setTextColor(color);
        tv.setIncludeFontPadding(false);
        row.addView(tv, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        row.setOnClickListener(v -> {
            dismiss();
            listener.onSelect(item.id);
        });
        org.telegram.ox.ui.motion.OxMotion.press(row);

        return row;
    }

    /** 关闭。 */
    public void dismiss() {
        if (popup != null && popup.isShowing()) {
            View content = popup.getContentView();
            if (content != null) {
                // 退场：缩回 0.92 并淡出，跟进场对称
                content.animate()
                        .scaleX(0.92f).scaleY(0.92f).alpha(0f)
                        .setDuration(org.telegram.ox.ui.motion.OxMotion.duration("fast"))
                        .setInterpolator(org.telegram.ox.ui.motion.OxMotion.easing("accelerate"))
                        .withEndAction(() -> {
                            if (popup != null) popup.dismiss();
                        })
                        .start();
                return;
            }
            popup.dismiss();
        }
    }

    public boolean isShowing() {
        return popup != null && popup.isShowing();
    }

    private int dp(float v) {
        return Math.round(TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, v, context.getResources().getDisplayMetrics()));
    }
}
