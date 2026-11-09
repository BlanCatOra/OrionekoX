package org.telegram.ox.ui.shell;

import android.animation.ValueAnimator;
import android.graphics.Canvas;
import android.graphics.Path;
import android.graphics.Rect;
import android.graphics.RectF;
import android.graphics.drawable.ColorDrawable;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowManager;
import android.view.accessibility.AccessibilityEvent;
import android.widget.FrameLayout;
import android.widget.PopupWindow;
import org.telegram.ox.ui.motion.OxMotion;
import org.telegram.ox.ui.skin.SkinEngine;

/** An anchored, modal capsule. Bounds change; native foreground content is never scaled. */
public final class OxMorphMenu {
    private static final java.util.WeakHashMap<View,java.lang.ref.WeakReference<OxMorphMenu>> OPEN = new java.util.WeakHashMap<>();
    private final View anchor, source, content, previousFocus;
    private final FrameLayout host;
    private final MorphFrame panel;
    private final PopupWindow window;
    private final int preferredWidth;
    private final Rect visible = new Rect(), previousVisible = new Rect();
    private final RectF start = new RectF(), target = new RectF(), current = new RectF();
    private final int[] origin = new int[2], location = new int[2];
    private ValueAnimator animator;
    private Runnable pendingAction;
    private android.window.OnBackInvokedDispatcher backDispatcher;
    private android.window.OnBackInvokedCallback backCallback;
    private boolean closed, closing, commitAction, laidOut;
    private float progress;
    private final View.OnAttachStateChangeListener attachment = new View.OnAttachStateChangeListener() {
        public void onViewAttachedToWindow(View view) { }
        public void onViewDetachedFromWindow(View view) { dispose(); }
    };
    private final android.view.ViewTreeObserver.OnPreDrawListener follow = this::followFrame;
    private boolean followFrame() {
        if (closed) return true;
        if (!anchor.isAttachedToWindow() || !anchor.isShown()) { dispose(); return true; }
        source.getWindowVisibleDisplayFrame(visible);
        anchor.getLocationOnScreen(location); host.getLocationOnScreen(origin);
        RectF next = new RectF(location[0]-origin[0],location[1]-origin[1],
                location[0]-origin[0]+anchor.getWidth(),location[1]-origin[1]+anchor.getHeight());
        if (!laidOut || !previousVisible.equals(visible) || !start.equals(next)) layout();
        if (animator != null && OxMotion.reduced()) animateTo(closing ? 0 : 1);
        return true;
    }

    public OxMorphMenu(View anchor, View content, int preferredWidthDp) {
        this.anchor=anchor;this.content=content;source=anchor.getRootView();previousFocus=source.findFocus();
        preferredWidth=dp(preferredWidthDp);
        host=new FrameLayout(anchor.getContext()){
            @Override public boolean dispatchKeyEvent(android.view.KeyEvent event){
                if(event.getKeyCode()==android.view.KeyEvent.KEYCODE_BACK || event.getKeyCode()==android.view.KeyEvent.KEYCODE_ESCAPE){
                    if(event.getAction()==android.view.KeyEvent.ACTION_UP)dismiss();return true;
                }
                return super.dispatchKeyEvent(event);
            }
        };host.setTag("morph-menu-host");
        host.setClipChildren(false);host.setClipToPadding(false);
        host.setOnClickListener(v->dismiss());
        panel=new MorphFrame();panel.setTag("morph-menu-panel");panel.setClickable(true);
        panel.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_YES);
        host.addView(panel,new FrameLayout.LayoutParams(1,1));
        panel.addView(content,new FrameLayout.LayoutParams(1,1));
        window=new PopupWindow(host,ViewGroup.LayoutParams.MATCH_PARENT,ViewGroup.LayoutParams.MATCH_PARENT,true);
        window.setBackgroundDrawable(new ColorDrawable(android.graphics.Color.TRANSPARENT));
        // This menu contains actions, not an editor. Retain the Activity's IME target;
        // its window ends above an existing keyboard, so keyboard touches still work.
        window.setOutsideTouchable(true);window.setInputMethodMode(PopupWindow.INPUT_METHOD_NOT_NEEDED);
        window.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_NOTHING);
        window.setAnimationStyle(0);window.setElevation(0);
        window.setOnDismissListener(this::onDismiss);
        host.setOnKeyListener((v,key,event)->{
            if (key!=android.view.KeyEvent.KEYCODE_BACK && key!=android.view.KeyEvent.KEYCODE_ESCAPE) return false;
            if (event.getAction()==android.view.KeyEvent.ACTION_UP) dismiss();
            return true;
        });
        host.setFocusableInTouchMode(true);
        host.addOnLayoutChangeListener((v,l,t,r,b,ol,ot,or,ob)->{if(r-l!=or-ol || b-t!=ob-ot)layout();});
    }

    public void show() {
        // 快速反转：正在收起时再点开，从当前进度往回走，不闪回。
        //
        // 原来 closing=true 后 show() 直接返回——用户手快点两下，第二下
        // 被吞掉，面板继续收完才要再点一次。现在打断收起动画，从当前
        // progress 反向展开。
        if (closing && window.isShowing()) {
            closing = false;
            pendingAction = null;
            commitAction = false;
            animateTo(1);
            return;
        }
        if (closed || window.isShowing() || !anchor.isAttachedToWindow() || !anchor.isShown()) return;
        java.lang.ref.WeakReference<OxMorphMenu> ref=OPEN.get(source);
        OxMorphMenu prior=ref==null?null:ref.get();if(prior!=null && prior!=this)prior.dispose();
        OPEN.put(source,new java.lang.ref.WeakReference<>(this));
        if(OxMaterial.enabled())OxPopupSurface.apply(panel,anchor,28,SkinEngine.isDark());
        else panel.setBackground(OxPresentation.rounded(OxMaterial.surface(SkinEngine.isDark()),0x38FFFFFF,dp(28),dp(1)));
        OxPresentation.own(window,anchor.getContext());
        anchor.addOnAttachStateChangeListener(attachment);
        source.getViewTreeObserver().addOnPreDrawListener(follow);
        source.getWindowVisibleDisplayFrame(visible);window.setHeight(Math.max(1,visible.height()));
        window.showAtLocation(source,Gravity.TOP|Gravity.LEFT,0,0);
        host.requestFocus();
        host.post(()->{if(!closed){
            if(android.os.Build.VERSION.SDK_INT>=33){backDispatcher=host.findOnBackInvokedDispatcher();if(backDispatcher!=null){backCallback=this::dismiss;backDispatcher.registerOnBackInvokedCallback(android.window.OnBackInvokedDispatcher.PRIORITY_OVERLAY,backCallback);}}
            layout();animateTo(1);
        }});
    }

    public boolean isShowing(){return !closed && window.isShowing();}

    /** 是否正在收起（LB26 快速反转用）。 */
    public boolean isClosing(){return closing && window.isShowing();}
    public void dismiss(){if(!closed && !closing){closing=true;animateTo(0);}}
    /** The selected action runs once, after the native popup has relinquished its window. */
    public void dismissThen(Runnable action){
        if(closed || closing)return;
        pendingAction=action;dismiss();
    }
    /** Lifecycle/replacement cancellation never executes a pending navigation or data mutation. */
    public void dispose(){pendingAction=null;commitAction=false;if(window.isShowing())window.dismiss();else onDismiss();}

    private void layout(){
        if(closed || host.getWidth()==0 || host.getHeight()==0)return;
        source.getWindowVisibleDisplayFrame(visible);previousVisible.set(visible);
        int availableHeight=Math.max(1,visible.height());
        if(window.isShowing() && window.getHeight()!=availableHeight)window.update(-1,availableHeight);
        host.getLocationOnScreen(origin);anchor.getLocationOnScreen(location);
        start.set(location[0]-origin[0],location[1]-origin[1],location[0]-origin[0]+anchor.getWidth(),location[1]-origin[1]+anchor.getHeight());
        float left=Math.max(dp(12),visible.left-origin[0]+dp(12));
        float right=Math.min(host.getWidth()-dp(12),visible.right-origin[0]-dp(12));
        float top=Math.max(dp(12),visible.top-origin[1]+dp(12));
        float bottom=Math.min(host.getHeight()-dp(12),visible.bottom-origin[1]-dp(12));
        int width=Math.max(1,Math.min(preferredWidth,Math.round(right-left)));
        int maxHeight=Math.max(1,Math.round(bottom-top));
        content.measure(View.MeasureSpec.makeMeasureSpec(width,View.MeasureSpec.EXACTLY),View.MeasureSpec.makeMeasureSpec(maxHeight,View.MeasureSpec.AT_MOST));
        int height=Math.max(1,Math.min(maxHeight,content.getMeasuredHeight()));
        FrameLayout.LayoutParams child=(FrameLayout.LayoutParams)content.getLayoutParams();
        if(child.width!=width || child.height!=height){child.width=width;child.height=height;content.setLayoutParams(child);}
        float x=Math.max(left,Math.min(right-width,start.centerX()-width*.5f));
        float above=start.top-dp(10)-height,below=start.bottom+dp(10);
        float y=above>=top?above:below+height<=bottom?below:Math.max(top,Math.min(bottom-height,start.centerY()-height*.5f));
        target.set(x,y,x+width,y+height);laidOut=true;render(progress);
    }
    private void animateTo(float end){
        if(animator!=null){ValueAnimator prior=animator;animator=null;prior.cancel();}
        long duration=OxMotion.duration(end==1?"slow":"base");
        if(duration==0 || Math.abs(progress-end)<.001f){render(end);settled(end);return;}
        ValueAnimator next=ValueAnimator.ofFloat(progress,end);animator=next;
        next.setDuration(Math.max(1,Math.round(duration*Math.abs(end-progress))));next.setInterpolator(OxMotion.easing("decelerate"));
        next.addUpdateListener(value->{if(animator==next)render((float)value.getAnimatedValue());});
        next.addListener(new android.animation.AnimatorListenerAdapter(){
            @Override public void onAnimationEnd(android.animation.Animator value){if(animator==next){animator=null;render(end);settled(end);}}
        });next.start();
    }
    private void render(float value){
        progress=value;if(!laidOut)return;
        current.set(mix(start.left,target.left,value),mix(start.top,target.top,value),mix(start.right,target.right,value),mix(start.bottom,target.bottom,value));
        FrameLayout.LayoutParams lp=(FrameLayout.LayoutParams)panel.getLayoutParams();
        lp.width=Math.max(1,Math.round(current.width()));lp.height=Math.max(1,Math.round(current.height()));panel.setLayoutParams(lp);
        panel.setTranslationX(current.left);panel.setTranslationY(current.top);
        panel.radius=mix(Math.min(start.width(),start.height())*.5f,dp(28),value);
        if(panel.getBackground() instanceof OxPopupSurface)((OxPopupSurface)panel.getBackground()).setCornerRadius(panel.radius);
        else if(panel.getBackground() instanceof android.graphics.drawable.GradientDrawable)((android.graphics.drawable.GradientDrawable)panel.getBackground()).setCornerRadius(panel.radius);
        content.setAlpha(Math.max(0,Math.min(1,(value-.12f)/.64f)));
        content.setImportantForAccessibility(value>=.999f?View.IMPORTANT_FOR_ACCESSIBILITY_AUTO:View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS);
        panel.invalidate();
    }
    private void settled(float end){
        if(closed)return;
        if(end==0){commitAction=true;window.dismiss();}
        else {content.sendAccessibilityEvent(AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED);}
    }
    private void onDismiss(){
        if(closed)return;closed=true;
        if(animator!=null){ValueAnimator prior=animator;animator=null;prior.cancel();}
        if(source.getViewTreeObserver().isAlive())source.getViewTreeObserver().removeOnPreDrawListener(follow);
        anchor.removeOnAttachStateChangeListener(attachment);
        if(android.os.Build.VERSION.SDK_INT>=33 && backDispatcher!=null && backCallback!=null){backDispatcher.unregisterOnBackInvokedCallback(backCallback);backDispatcher=null;backCallback=null;}
        java.lang.ref.WeakReference<OxMorphMenu> ref=OPEN.get(source);if(ref!=null && ref.get()==this)OPEN.remove(source);
        if(previousFocus!=null && previousFocus.isAttachedToWindow())previousFocus.requestFocus();
        Runnable action=commitAction?pendingAction:null;pendingAction=null;
        android.app.Activity activity=activityOf(anchor.getContext());
        if(action!=null && activity!=null && !activity.isFinishing() && !activity.isDestroyed())action.run();
    }
    private static android.app.Activity activityOf(android.content.Context context){
        while(context instanceof android.content.ContextWrapper){if(context instanceof android.app.Activity)return (android.app.Activity)context;context=((android.content.ContextWrapper)context).getBaseContext();}return null;
    }
    private int dp(float value){return Math.round(value*anchor.getResources().getDisplayMetrics().density);}
    private static float mix(float a,float b,float t){return a+(b-a)*t;}
    // Package-local native QA observes the actual rendered view rather than a duplicate motion model.
    View panelView(){return panel;} float reveal(){return progress;} RectF targetBounds(){return new RectF(target);}
    private final class MorphFrame extends FrameLayout {
        float radius;final Path clip=new Path();
        MorphFrame(){super(anchor.getContext());setClipChildren(true);}
        @Override public void draw(Canvas canvas){clip.rewind();clip.addRoundRect(0,0,getWidth(),getHeight(),radius,radius,Path.Direction.CW);int save=canvas.save();canvas.clipPath(clip);super.draw(canvas);canvas.restoreToCount(save);}
        @Override public boolean onInterceptTouchEvent(android.view.MotionEvent event){return closing || progress<.999f || super.onInterceptTouchEvent(event);}
    }
}
