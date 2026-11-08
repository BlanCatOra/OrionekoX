package org.telegram.ox.ui.shell;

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

import org.telegram.ox.ui.icon.OxIconDrawable;
import org.telegram.ox.ui.icon.OxIcons;
import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.SkinEngine;

import java.util.ArrayList;
import java.util.List;

public class OxNavBar extends FrameLayout {

    /** 一个导航项。 */
    public static final class Item {
        public final String id;
        public final String icon;
        public final String label;
        public boolean visible = true;

        public Item(@NonNull String id, @NonNull String icon, @NonNull String label) {
            this.id = id;
            this.icon = icon;
            this.label = label;
        }
    }

    /** 点击回调。 */
    public interface OnItemSelected {
        void onSelected(@NonNull String id);
    }

    /** 默认四项，和 D1 线框一致。 */
    @NonNull
    public static List<Item> defaultItems() {
        List<Item> out = new ArrayList<>();
        out.add(new Item("chats", "agents", "会话"));
        out.add(new Item("contacts", "contact", "联系人"));
        out.add(new Item("settings", "settings", "设置"));
        out.add(new Item("profile", "contact", "我的"));
        return out;
    }

    @NonNull private final List<Item> items = defaultItems();
    @Nullable private OnItemSelected listener;
    @NonNull private String selectedId = "chats";
    @NonNull private NavConfig config = NavConfig.DEFAULT;

    @NonNull private final LinearLayout container;

    public OxNavBar(@NonNull Context context) {
        super(context);
        container = new LinearLayout(context);
        addView(container, new LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        applyConfig(config);
    }

    public void setOnItemSelected(@Nullable OnItemSelected l) {
        this.listener = l;
    }

    public void setSelected(@NonNull String id) {
        if (selectedId.equals(id)) return;
        selectedId = id;
        rebuild();
    }

    @NonNull
    public String selected() {
        return selectedId;
    }

    /** 换配置，即时生效。 */
    public void applyConfig(@NonNull NavConfig cfg) {
        this.config = cfg;
        rebuild();
    }

    @NonNull
    public NavConfig config() {
        return config;
    }

    // ---------- 重建 ----------

    private void rebuild() {
        container.removeAllViews();
        container.setOrientation(config.isVertical()
                ? LinearLayout.VERTICAL : LinearLayout.HORIZONTAL);
        container.setGravity(Gravity.CENTER);

        if (!config.shouldShow()) {
            setVisibility(GONE);
            return;
        }
        setVisibility(VISIBLE);

        ResolvedStyle style = SkinEngine.resolve("nav", null, SkinEngine.STATE_DEFAULT, null);

        // 容器背景：材质由 OxMaterial 处理（D10）
        //
        // 导航是控件层，用 GLASS。三版调校从 OxMode 读，
        // 默认 B（柔雾玻璃）。
        float radius = style.dimen("radius", config.form == NavConfig.Form.FLOATING ? 28f : 0f);
        OxMaterial.Study study = org.telegram.ox.OxMode.getMaterialStudy();
        OxMaterial.Spec spec;
        switch (config.material) {
            case NONE:
                spec = OxMaterial.resolve(OxMaterial.Layer.CONTROL, study, radius);
                spec = new OxMaterial.Spec(OxMaterial.Kind.NONE, 0f, 0f, 0f, 0f,
                        0f, 0f, 0f, radius);
                break;
            case SOLID:
                spec = new OxMaterial.Spec(OxMaterial.Kind.SOLID, 0f, 1f, 0f, 0f,
                        0.6f, 0f, 0f, radius);
                break;
            case CLEAR_GLASS:
                spec = OxMaterial.resolve(OxMaterial.Layer.DEMO, study, radius);
                break;
            case GLASS:
            default:
                spec = OxMaterial.resolve(OxMaterial.Layer.CONTROL, study, radius);
                break;
        }
        OxMaterial.apply(container, spec, 0, 0);

        // 内边距
        float padH = style.dimen("paddingH", config.isVertical() ? 8f : 12f);
        float padV = style.dimen("paddingV", config.isVertical() ? 12f : 8f);
        container.setPadding(dp(padH), dp(padV), dp(padH), dp(padV));

        // 每一项
        int textColor = style.color("foreground", 0xFF000000);
        int activeColor = style.color("activeColor", textColor);
        float iconSize = style.dimen("iconSize", 24f);
        float fontSize = style.dimen("fontSize", 11f);

        for (Item item : items) {
            if (!item.visible) continue;
            container.addView(buildItem(item, textColor, activeColor, iconSize, fontSize));
        }

        // 尺寸
        ViewGroup.LayoutParams lp = getLayoutParams();
        if (lp != null) {
            if (config.isVertical()) {
                lp.width = ViewGroup.LayoutParams.WRAP_CONTENT;
                lp.height = ViewGroup.LayoutParams.MATCH_PARENT;
            } else if (config.form == NavConfig.Form.FLOATING) {
                // 悬浮胶囊：宽度跟着内容走，不撑满屏幕。
                // 撑满就没有「悬浮」的观感，和顶栏也对不上。
                lp.width = ViewGroup.LayoutParams.WRAP_CONTENT;
                lp.height = ViewGroup.LayoutParams.WRAP_CONTENT;
            } else {
                lp.width = ViewGroup.LayoutParams.MATCH_PARENT;
                lp.height = ViewGroup.LayoutParams.WRAP_CONTENT;
            }
            setLayoutParams(lp);
        }
    }

    @NonNull
    private View buildItem(@NonNull Item item, int textColor, int activeColor,
                           float iconSize, float fontSize) {
        boolean active = item.id.equals(selectedId);

        LinearLayout cell = new LinearLayout(getContext());
        cell.setOrientation(config.isVertical()
                ? LinearLayout.VERTICAL : LinearLayout.VERTICAL);
        cell.setGravity(Gravity.CENTER);
        cell.setClickable(true);
        cell.setContentDescription("单元格");
        cell.setFocusable(true);
        cell.setTag(org.telegram.ox.R.id.ox_component, "nav." + item.id);

        // 图标
        OxIconDrawable icon = new OxIconDrawable(OxIcons.get(item.icon));
        icon.tint(active ? activeColor : textColor);
        ImageView iv = new ImageView(getContext());
        iv.setImageDrawable(icon);
        int iconPx = dp(iconSize);
        cell.addView(iv, new LinearLayout.LayoutParams(iconPx, iconPx));

        // 文字
        TextView tv = new TextView(getContext());
        tv.setText(item.label);
        tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, fontSize);
        tv.setTextColor(active ? activeColor : textColor);
        tv.setGravity(Gravity.CENTER);
        tv.setSingleLine(true);
        LinearLayout.LayoutParams tvLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        tvLp.topMargin = dp(2);
        cell.addView(tv, tvLp);

        // 触控区 ≥ 48dp
        float minTouch = 48f;
        cell.setMinimumWidth(dp(minTouch));
        cell.setMinimumHeight(dp(minTouch));

        boolean floatForm = config.form == NavConfig.Form.FLOATING;
        LinearLayout.LayoutParams lp;
        if (config.isVertical() || floatForm) {
            // 悬浮胶囊：每项按内容宽度，不分配权重
            lp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT, 0f);
        } else {
            lp = new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f);
        }
        lp.setMargins(dp(4), dp(4), dp(4), dp(4));
        cell.setLayoutParams(lp);

        cell.setOnClickListener(v -> {
            setSelected(item.id);
            if (listener != null) listener.onSelected(item.id);
        });
        org.telegram.ox.ui.motion.OxMotion.press(cell);

        return cell;
    }

    @NonNull
    private GradientDrawable makeBackground(int fill, float radiusDp, int stroke, float strokeW) {
        GradientDrawable d = new GradientDrawable();
        d.setShape(GradientDrawable.RECTANGLE);
        d.setColor(fill);
        d.setCornerRadius(dp(radiusDp));
        if (strokeW > 0) d.setStroke(dp(strokeW), stroke);
        return d;
    }

    private int dp(float v) {
        return Math.round(TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, v, getResources().getDisplayMetrics()));
    }
}
