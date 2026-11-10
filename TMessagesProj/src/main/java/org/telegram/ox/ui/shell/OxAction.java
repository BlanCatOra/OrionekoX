package org.telegram.ox.ui.shell;

import android.graphics.Color;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.ImageView;
import android.widget.TextView;
import org.telegram.ox.ui.skin.Contrast;
import org.telegram.ox.ui.skin.SkinEngine;
import org.telegram.ox.ui.skin.ResolvedStyle;
import java.util.WeakHashMap;

/** One semantic action family shared by page controls, floating actions and presentations. */
public final class OxAction {
    public enum Role { PRIMARY, SECONDARY, DANGER }
    private static final WeakHashMap<View,Role> roles = new WeakHashMap<>();
    private OxAction() { }
    public static Role role(View view) { return roles.get(view); }
    /** Font-independent icon inside the same transparent semantic capsule, with a 44dp target. */
    public static ImageView icon(android.content.Context context,String name,String description,Role role){
        android.widget.ImageButton button=new android.widget.ImageButton(context);
        button.setImageDrawable(new org.telegram.ox.ui.icon.OxIconDrawable(org.telegram.ox.ui.icon.OxIcons.get(name)));
        button.setContentDescription(description);button.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        int pad=Math.round(12*context.getResources().getDisplayMetrics().density);button.setPadding(pad,pad,pad,pad);
        apply(button,role);org.telegram.ox.ui.motion.OxMotion.press(button);return button;
    }
    public static int ink(Role role, boolean dark) {
        ResolvedStyle page=SkinEngine.resolve("page",null,SkinEngine.STATE_DEFAULT,null);
        int color=role==Role.DANGER ? page.color("danger",dark?0xFFFF8A85:0xFFB42332)
                : role==Role.PRIMARY ? page.color("accentText",dark?0xFFC8EF9B:0xFF486A24)
                : OxMaterial.foreground(dark);
        int surface=OxMaterial.surface(dark);
        for(int i=0;i<12 && Contrast.ratio(color,surface)<4.5;i++)
            color=Contrast.blend(color,dark?Color.WHITE:Color.BLACK,.12f);
        return color|0xFF000000;
    }
    public static void apply(View view, Role role) {
        roles.put(view,role);
        boolean dark=SkinEngine.isDark();
        int color=ink(role,dark);
        float density=view.getResources().getDisplayMetrics().density;
        float height=view.getLayoutParams()!=null && view.getLayoutParams().height>0
                ? view.getLayoutParams().height/density : 48;
        float radius=Math.max(22,height*.5f);
        if(OxMaterial.enabled()) {
            OxMaterial.Spec base=OxMaterial.resolve(OxMaterial.Layer.CONTROL,
                    org.telegram.ox.OxMode.getMaterialStudy(),radius);
            OxMaterial.Spec spec=spec(base,role,radius,
                    org.telegram.ox.OxMode.isReducedTransparency()||org.telegram.ox.OxMode.isIncreasedContrast());
            OxMaterial.apply(view,spec,role==Role.DANGER && !org.telegram.ox.OxMode.isReducedTransparency()
                            && !org.telegram.ox.OxMode.isIncreasedContrast()?color:OxMaterial.surface(dark),
                    (role==Role.SECONDARY?0x36:0x68)<<24 | color&0xFFFFFF);
        } else {
            view.setBackground(OxPresentation.rounded(role==Role.DANGER?0x15FF5265:0,
                    0x55FFFFFF&color,radius*density,density*.7f));
        }
        view.setMinimumHeight(Math.round(44*density));
        view.setMinimumWidth(Math.round(44*density));
        if(view instanceof TextView) {
            TextView text=(TextView)view;
            text.setGravity(Gravity.CENTER);text.setIncludeFontPadding(false);
            text.setSingleLine(true);
            text.setPadding(Math.round(18*density),Math.round(8*density),Math.round(18*density),Math.round(8*density));
            text.setMinWidth(Math.round(64*density));
            float needed=text.getPaint().getFontMetrics().descent-text.getPaint().getFontMetrics().ascent+16*density;
            ViewGroup.LayoutParams lp=view.getLayoutParams();
            if(lp!=null && lp.height>0 && lp.height<needed){lp.height=(int)Math.ceil(needed);view.setLayoutParams(lp);}
            text.setTextColor(new android.content.res.ColorStateList(
                    new int[][]{new int[]{-android.R.attr.state_enabled},new int[]{}},
                    new int[]{(color&0xFFFFFF)|0x70000000,color}));
            // 危险动作必须有文字或图标说明，不能只换颜色（B05.研究1 契约第 1 条）。
            // 已经有图标的（compound drawable 非空）不重复加。
            if (role == Role.DANGER && text.getCompoundDrawables()[0] == null) {
                android.graphics.drawable.Drawable warn =
                        new org.telegram.ox.ui.icon.OxIconDrawable(
                                org.telegram.ox.ui.icon.OxIcons.get("warning"));
                int size = Math.round(16 * density);
                warn.setBounds(0, 0, size, size);
                warn.setTint(color);
                text.setCompoundDrawables(warn, null, null, null);
                text.setCompoundDrawablePadding(Math.round(6 * density));
            }
        } else colorTree(view,color);
        OxTouchTargets.register(view);
        if(android.os.Build.VERSION.SDK_INT>=26)view.setDefaultFocusHighlightEnabled(!(view.getBackground() instanceof OxSurfaceDrawable));
        view.setElevation(0);
    }
    /** Semantic emphasis must preserve the resolved accessibility floor. */
    static OxMaterial.Spec spec(OxMaterial.Spec base,Role role,float radius,boolean readable) {
        return new OxMaterial.Spec(base.kind,base.blur,
                readable?base.alpha:role==Role.DANGER?.10f:Math.min(base.alpha,.18f),
                base.strength,base.edge,Math.max(base.border,role==Role.SECONDARY?.5f:.7f),
                base.rim,base.elastic,radius);
    }
    public static void colorTree(View view,int color) {
        if(view instanceof TextView){
            TextView label=(TextView)view;
            label.setTextColor(new android.content.res.ColorStateList(new int[][]{new int[]{-android.R.attr.state_enabled},new int[]{}},
                    new int[]{(color&0xFFFFFF)|0x70000000,color}));
            if(!label.isClickable())label.setDuplicateParentStateEnabled(true);
            for(android.graphics.drawable.Drawable icon:label.getCompoundDrawables())if(icon!=null)icon.mutate().setTint(color);
        }
        else if(view instanceof ImageView)((ImageView)view).setColorFilter(color);
        if(view instanceof ViewGroup){ViewGroup group=(ViewGroup)view;
            for(int i=0;i<group.getChildCount();i++){View child=group.getChildAt(i);child.setBackground(null);colorTree(child,color);}}
    }
}
