package org.telegram.ox.ui.shell;

import android.graphics.Color;
import android.graphics.drawable.ColorDrawable;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.view.View;
import android.view.ViewGroup;
import android.widget.ImageView;
import android.widget.TextView;
import org.telegram.ox.ui.icon.OxIconDrawable;
import org.telegram.ox.ui.skin.SkinEngine;
import java.util.WeakHashMap;

/** Applies material roles to legacy native pages without changing their data or listeners. */
final class OxMaterialStyler {
    private final View root;
    private final WeakHashMap<View, Drawable> applied = new WeakHashMap<>();
    private final WeakHashMap<View, Drawable> originals = new WeakHashMap<>();
    private final WeakHashMap<TextView, android.content.res.ColorStateList> textColors = new WeakHashMap<>();
    private boolean dark;
    OxMaterialStyler(View root) { this.root = root; }
    void refresh() { restore(); apply(); }
    void restore() {
        for (java.util.Map.Entry<View, Drawable> entry : originals.entrySet()) {
            View view = entry.getKey();
            if (applied.containsKey(view) && view.getBackground() == applied.get(view))
                view.setBackground(entry.getValue());
        }
        for (java.util.Map.Entry<TextView, android.content.res.ColorStateList> entry : textColors.entrySet())
            entry.getKey().setTextColor(entry.getValue());
        originals.clear(); textColors.clear(); applied.clear();
    }
    void apply() { dark = SkinEngine.isDark(); walk(root, false); }

    private void walk(View view, boolean preview) {
        if (view.getVisibility() == View.GONE || view.getWidth() == 0 || view.getHeight() == 0) return;
        String tag = String.valueOf(view.getTag());
        // 用户自选颜色的内容（便签纸色等）不是页面装饰，styler 不能改它。
        // 原来浅绿 #E8F5E0 被判成中性色，整块被换成材质层，颜色就没了。
        if (tag.startsWith("ox.content.")) return;
        Object component = view.getTag(org.telegram.ox.R.id.ox_component);
        if (component instanceof String && ((String)component).startsWith("button.")) return;
        // A skin editor's color samples and embedded previews are content, not page chrome.
        boolean sample = preview || tag.toLowerCase(java.util.Locale.ROOT).contains("swatch") || tag.startsWith("palette")
                || tag.startsWith("preview") || tag.startsWith("avatar");
        if (!applied.containsKey(view) || applied.get(view) != view.getBackground()) {
            if (!sample) {
                originals.put(view, view.getBackground());
                if (view instanceof TextView) textColors.put((TextView) view, ((TextView) view).getTextColors());
                style(view, tag);
            }
            applied.put(view, view.getBackground());
        }
        if (OxAction.role(view)!=null) return;
        if (view instanceof ViewGroup) {
            ViewGroup group = (ViewGroup) view;
            for (int i = 0; i < group.getChildCount(); i++) walk(group.getChildAt(i), sample);
        }
    }

    private void style(View view, String tag) {
        float density = view.getResources().getDisplayMetrics().density;
        float h = view.getHeight() / density, w = view.getWidth() / density;
        Drawable background = view.getBackground();
        if (OxBackNav.TAG_BACK_NAV.equals(tag)) {
            OxBackNav.refreshColors(view, OxMaterial.foreground(dark));
            return;
        }
        boolean back = "back".equals(tag) || "backBtn".equals(tag);
        if (back) {
            // Q3=A / M1.8：左上角返回不套圆形玻璃底圈
            view.setBackground(null);
            if (view instanceof ImageView) {
                ((ImageView) view).setColorFilter(OxMaterial.foreground(dark));
            }
            return;
        }
        boolean button = "fab".equals(tag) || (view.isClickable() && h >= 28 && h <= 64
                && w >= 28 && w <= 170 && !(view instanceof android.widget.CompoundButton));
        OxAction.Role action=OxAction.role(view);
        if(action==null){
            if("danger".equals(tag))action=OxAction.Role.DANGER;
            else if("save".equals(tag)||"done".equals(tag)||"edit".equals(tag)||"fab".equals(tag)||"add-card".equals(tag)||"backup".equals(tag)||"apply".equals(tag)
                    ||"newFile".equals(tag)||"newAgent".equals(tag)||"import".equals(tag))action=OxAction.Role.PRIMARY;
            else if("restore".equals(tag)||"outline".equals(tag))action=OxAction.Role.SECONDARY;
            else if(view.isClickable()&&h>=28&&h<=80&&isOpaqueAccent(background)
                    &&!(view instanceof android.widget.CompoundButton))action=OxAction.Role.PRIMARY;
            else if(button && !(view instanceof android.widget.EditText))action=OxAction.Role.SECONDARY;
        }
        if(action!=null){OxAction.apply(view,action);return;}
        if (background instanceof OxSurfaceDrawable) return;
        if (button && !isOpaqueAccent(background) && !(view instanceof android.widget.SeekBar)) {
            OxMaterial.apply(view,OxMaterial.resolve(OxMaterial.Layer.CONTROL,
                    org.telegram.ox.OxMode.getMaterialStudy(),22),OxMaterial.surface(dark),0);
        } else if (background instanceof ColorDrawable) {
            int color = ((ColorDrawable) background).getColor();
            // Keep dividers and semantic accent fills; clear opaque page and scroll planes.
            boolean plane = view == root || (view instanceof ViewGroup && view.getWidth() >= root.getWidth()*.85f
                    && view.getHeight() >= root.getHeight()*.85f);
            if (view instanceof ViewGroup && (plane || neutral(color))) view.setBackground(null);
            else if (h <= 1.5f && neutral(color)) view.setBackgroundColor(dark ? 0x22FFFFFF : 0x1F000000);
        } else if (background instanceof GradientDrawable && android.os.Build.VERSION.SDK_INT >= 24) {
            GradientDrawable gradient = (GradientDrawable) background;
            android.content.res.ColorStateList fill = gradient.getColor();
            if (fill != null && neutral(fill.getDefaultColor()) && Color.alpha(fill.getDefaultColor()) > 32) {
                float radius = gradient.getCornerRadius() / density;
                if (radius > 0 && w > 80 && h > 28)
                    OxMaterial.apply(view, OxMaterial.settingsGroup(org.telegram.ox.OxMode.getMaterialStudy()),
                            OxMaterial.surface(dark), 0);
            }
        }
        if (view instanceof TextView) {
            TextView text = (TextView) view;
            OxTypography.fit(text);
            int color = text.getCurrentTextColor();
            Integer onFill=accentInk(view);
            if (onFill!=null) text.setTextColor(onFill);
            else if (neutral(color)) {
                String lower = tag.toLowerCase(java.util.Locale.ROOT);
                boolean secondary = lower.contains("hint") || lower.contains("sub") || lower.contains("muted")
                        || lower.contains("meta") || lower.contains("size") || text.getTextSize()/density <= 12;
                text.setTextColor(secondary ? OxMaterial.muted(dark) : OxMaterial.foreground(dark));
                if (text instanceof android.widget.EditText) text.setHintTextColor(OxMaterial.muted(dark));
            }
        } else if (view instanceof ImageView && ((ImageView) view).getDrawable() instanceof OxIconDrawable) {
            Integer ink=accentInk(view);
            ((ImageView) view).setColorFilter(ink==null?OxMaterial.foreground(dark):ink);
        }
    }

    private Integer accentInk(View view) {
        View current=view;
        while(!(current instanceof OxMaterialScene)) {
            if(isOpaqueAccent(current.getBackground())) {
                int fill=((GradientDrawable)current.getBackground()).getColor().getDefaultColor();
                return OxMaterial.legibleOn(fill);
            }
            if(!(current.getParent() instanceof View))break;
            current=(View)current.getParent();
        }
        return null;
    }
    private boolean isOpaqueAccent(Drawable drawable) {
        if(android.os.Build.VERSION.SDK_INT<24 || !(drawable instanceof GradientDrawable))return false;
        android.content.res.ColorStateList colors=((GradientDrawable)drawable).getColor();
        if(colors==null)return false;
        int fill=colors.getDefaultColor();return Color.alpha(fill)>220&&!neutral(fill);
    }

    private boolean neutral(int color) {
        return OxMaterial.isNeutralSurface(color);
    }
}
