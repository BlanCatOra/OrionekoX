package org.telegram.ox.ui.shell;

import android.content.res.ColorStateList;
import android.graphics.Color;
import android.graphics.drawable.GradientDrawable;
import android.view.View;
import android.view.ViewGroup;
import android.widget.EditText;
import android.widget.TextView;

/** Shared foreground treatment for all modal, anchored and transient presentations. */
public final class OxPresentation {
    private OxPresentation() { }
    private static final java.util.WeakHashMap<EditText,java.lang.ref.WeakReference<TextView>> errors=new java.util.WeakHashMap<>();
    /** Inline validation stays in the form's reading order, rather than a platform tooltip. */
    public static void fieldError(EditText field,String message){
        java.lang.ref.WeakReference<TextView> reference=errors.get(field);TextView error=reference==null?null:reference.get();
        if(error==null && field.getParent() instanceof android.widget.LinearLayout){
            android.widget.LinearLayout parent=(android.widget.LinearLayout)field.getParent();
            error=new TextView(field.getContext());error.setTextSize(12);error.setLineSpacing(0,1.4f);
            error.setTag("field-error");error.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
            int pad=Math.round(8*field.getResources().getDisplayMetrics().density);error.setPadding(pad,pad,pad,pad);
            parent.addView(error,parent.indexOfChild(field)+1,new android.widget.LinearLayout.LayoutParams(-1,-2));
            errors.put(field,new java.lang.ref.WeakReference<>(error));TextView hint=error;
            field.addTextChangedListener(new android.text.TextWatcher(){
                public void beforeTextChanged(CharSequence s,int st,int c,int a){}
                public void onTextChanged(CharSequence s,int st,int before,int count){hint.setVisibility(View.GONE);}
                public void afterTextChanged(android.text.Editable s){}
            });
        }
        if(error!=null){error.setTextColor(OxAction.ink(OxAction.Role.DANGER,org.telegram.ox.ui.skin.SkinEngine.isDark()));
            error.setText(message);error.setVisibility(View.VISIBLE);}
        field.requestFocus();field.announceForAccessibility(message);
    }
    private static boolean lifecycleInstalled;
    private static final java.util.ArrayList<java.lang.ref.WeakReference<android.app.Dialog>> dialogs = new java.util.ArrayList<>();
    private static final java.util.WeakHashMap<android.app.Activity,java.util.ArrayList<java.lang.ref.WeakReference<android.widget.PopupWindow>>> popups = new java.util.WeakHashMap<>();
    public static void own(android.widget.PopupWindow popup, android.content.Context context) {
        while(context instanceof android.content.ContextWrapper && !(context instanceof android.app.Activity))
            context=((android.content.ContextWrapper)context).getBaseContext();
        if (!(context instanceof android.app.Activity)) return;
        android.app.Activity activity=(android.app.Activity)context;
        java.util.ArrayList<java.lang.ref.WeakReference<android.widget.PopupWindow>> list=popups.get(activity);
        if(list==null){list=new java.util.ArrayList<>();popups.put(activity,list);}
        list.add(new java.lang.ref.WeakReference<>(popup));installLifecycle(activity);
    }
    public static void own(android.app.Dialog dialog, android.app.Activity activity) {
        dialog.setOwnerActivity(activity);
        dialogs.add(new java.lang.ref.WeakReference<>(dialog));
        installLifecycle(activity);
    }
    private static void installLifecycle(android.app.Activity activity) {
        if(lifecycleInstalled)return;
        lifecycleInstalled=true;
        activity.getApplication().registerActivityLifecycleCallbacks(new android.app.Application.ActivityLifecycleCallbacks() {
            public void onActivityDestroyed(android.app.Activity owner) {
                java.util.ArrayList<java.lang.ref.WeakReference<android.widget.PopupWindow>> list=popups.remove(owner);
                if(list!=null)for(java.lang.ref.WeakReference<android.widget.PopupWindow> reference:list){
                    android.widget.PopupWindow popup=reference.get();if(popup!=null)popup.dismiss();
                }
                java.util.Iterator<java.lang.ref.WeakReference<android.app.Dialog>> iterator=dialogs.iterator();
                while(iterator.hasNext()) {
                    android.app.Dialog current=iterator.next().get();
                    if(current==null){iterator.remove();continue;}
                    if(current.getOwnerActivity()==owner){if(current.isShowing())current.dismiss();iterator.remove();}
                }
            }
            public void onActivityCreated(android.app.Activity a,android.os.Bundle b){}
            public void onActivityStarted(android.app.Activity a){}
            public void onActivityResumed(android.app.Activity a){}
            public void onActivityPaused(android.app.Activity a){}
            public void onActivityStopped(android.app.Activity a){}
            public void onActivitySaveInstanceState(android.app.Activity a,android.os.Bundle b){}
        });
    }

    public static void dress(View root, boolean dark) { walk(root, dark, false); }
    private static void walk(View view, boolean dark, boolean sample) {
        String tag = String.valueOf(view.getTag()).toLowerCase(java.util.Locale.ROOT);
        sample |= tag.contains("swatch") || tag.startsWith("preview") || tag.startsWith("palette");
        if (sample) return;
        float density=view.getResources().getDisplayMetrics().density;
        if (view instanceof EditText) {
            EditText field=(EditText)view;
            field.setTextColor(OxMaterial.foreground(dark));field.setHintTextColor(OxMaterial.muted(dark));
            field.setBackground(rounded(dark?0x33111315:0x88FFFFFF,dark?0x38FFFFFF:0x22000000,14*density,density*.6f));
            field.setMinHeight(Math.round(44*density));
            field.setPadding(Math.round(14*density),Math.round(10*density),Math.round(14*density),Math.round(10*density));
        } else if (view instanceof android.widget.CompoundButton) {
            android.widget.CompoundButton check=(android.widget.CompoundButton)view;
            check.setTextColor(OxMaterial.foreground(dark));
            check.setButtonTintList(new ColorStateList(new int[][]{new int[]{android.R.attr.state_checked},new int[]{}},
                    new int[]{0xFFC8EF6A,dark?0xFFB7BBC4:0xFF676B73}));
        } else if (view instanceof TextView) {
            TextView text=(TextView)view;
            OxTypography.fit(text);
            String desc=String.valueOf(view.getContentDescription());
            boolean action="dialog-action".equals(tag)||"按钮".equals(desc)||"取消".equals(desc)||"返回".equals(desc)||"关闭".equals(desc);
            if (action || OxAction.role(view)!=null) {
                OxAction.Role role=OxAction.role(view);
                if(role==null)role=OxAction.Role.SECONDARY;
                OxAction.apply(view,role);
            } else if (coloredFill(view)!=0) {
                int fill=coloredFill(view);
                text.setTextColor(OxMaterial.legibleOn(fill));
                if(view.isClickable() && view.getBackground() instanceof GradientDrawable)
                    ((GradientDrawable)view.getBackground()).setCornerRadius(24*density);
            } else if(neutral(text.getCurrentTextColor())) {
                text.setTextColor(text.getTextSize()/density<=12?OxMaterial.muted(dark):OxMaterial.foreground(dark));
            }
        }
        if(view instanceof ViewGroup){ViewGroup group=(ViewGroup)view;
            for(int i=0;i<group.getChildCount();i++)walk(group.getChildAt(i),dark,sample);
        }
    }
    private static int coloredFill(View view) {
        if(android.os.Build.VERSION.SDK_INT>=24 && view.getBackground() instanceof GradientDrawable) {
            ColorStateList colors=((GradientDrawable)view.getBackground()).getColor();
            if(colors!=null){int fill=colors.getDefaultColor();if(Color.alpha(fill)>200&&!neutral(fill))return fill;}
        }
        return 0;
    }
    private static boolean neutral(int color){return OxMaterial.isNeutralSurface(color);}
    public static GradientDrawable rounded(int fill,int border,float radius,float width){
        GradientDrawable d=new GradientDrawable();d.setColor(fill);d.setCornerRadius(radius);
        if(border!=0)d.setStroke(Math.max(1,Math.round(width)),border);return d;
    }
}
