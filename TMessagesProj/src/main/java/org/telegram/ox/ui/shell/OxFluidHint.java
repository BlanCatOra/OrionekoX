package org.telegram.ox.ui.shell;

import android.animation.Animator;
import android.animation.AnimatorListenerAdapter;
import android.animation.ValueAnimator;
import android.graphics.Matrix;
import android.graphics.RectF;
import android.os.Build;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewTreeObserver;
import android.widget.FrameLayout;
import android.widget.TextView;
import org.telegram.ox.OxMode;
import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.motion.OxMotion;

/** Non-modal native text in a moving glass capsule; only binds unused hint gestures. */
public final class OxFluidHint extends FrameLayout {
    private final FrameLayout host;
    private final TextView text;
    private final boolean dark;
    private final RectF anchorRect=new RectF(),avoidRect=new RectF();
    private final Matrix matrix=new Matrix();
    private final int[] anchorLocation=new int[2],hostLocation=new int[2];
    private View anchor,avoid;
    private ValueAnimator animator;
    private float currentX,currentY,currentWidth,currentHeight,goalX,goalY;
    private int goalWidth,goalHeight;
    private boolean observing,hiding;
    private final Runnable timeout=()->dismiss(true);
    private final ViewTreeObserver.OnPreDrawListener follow=()->{
        if(anchor==null)return true;
        if(!usable(anchor)){dismiss(false);return true;}
        float x=goalX,y=goalY;place();
        if(animator==null&&(Math.abs(x-goalX)>.5f||Math.abs(y-goalY)>.5f))transition(false);
        return true;
    };

    public OxFluidHint(FrameLayout host,boolean dark){
        super(host.getContext());this.host=host;this.dark=dark;
        setVisibility(GONE);setClickable(false);setFocusable(false);
        setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO);
        setClipChildren(true);setClipToPadding(true);
        text=new TextView(getContext());text.setTextSize(13);text.setTypeface(OxFonts.medium(getContext()));
        text.setIncludeFontPadding(false);text.setGravity(Gravity.CENTER);text.setMaxLines(2);
        text.setEllipsize(android.text.TextUtils.TruncateAt.END);text.setPadding(dp(14),dp(9),dp(14),dp(9));
        text.setTextColor(OxMaterial.foreground(dark));text.setClickable(false);text.setFocusable(false);
        addView(text,new FrameLayout.LayoutParams(-1,-1,Gravity.CENTER));
        host.addView(this,new FrameLayout.LayoutParams(0,0));
    }

    /** Existing click actions remain native; a consumed long press only reveals its description. */
    public void bind(View target,String description){bind(target,description,null);}
    public void bind(View target,String description,View exclusion){
        target.setOnLongClickListener(v->{show(v,description,3500,exclusion);v.announceForAccessibility(description);return true;});
        target.setOnFocusChangeListener((v,focused)->{if(focused)show(v,description,0,exclusion);else if(anchor==v)dismiss(true);});
        target.setOnHoverListener((v,event)->{
            if(event.getActionMasked()==MotionEvent.ACTION_HOVER_ENTER)show(v,description,0,exclusion);
            else if(event.getActionMasked()==MotionEvent.ACTION_HOVER_EXIT&&anchor==v)dismiss(true);
            return false;
        });
        target.addOnAttachStateChangeListener(new OnAttachStateChangeListener(){
            @Override public void onViewDetachedFromWindow(View v){if(anchor==v)dismiss(false);}
            @Override public void onViewAttachedToWindow(View v){}
        });
    }

    public void show(View target,CharSequence description,long timeoutMs){show(target,description,timeoutMs,null);}
    private void show(View target,CharSequence description,long timeoutMs,View exclusion){
        if(!usable(target)||description==null||description.length()==0)return;
        host.removeCallbacks(timeout);cancelAnimation();hiding=false;
        boolean visible=getVisibility()==VISIBLE;
        anchor=target;avoid=exclusion;text.setText(description);
        int available=host.getWidth()-host.getPaddingLeft()-host.getPaddingRight()-dp(24);
        if(available<=0)return;
        text.measure(MeasureSpec.makeMeasureSpec(available,MeasureSpec.AT_MOST),MeasureSpec.makeMeasureSpec(0,MeasureSpec.UNSPECIFIED));
        goalWidth=Math.min(available,Math.max(dp(56),text.getMeasuredWidth()));
        goalHeight=Math.max(dp(36),text.getMeasuredHeight());
        text.setLayoutParams(new FrameLayout.LayoutParams(goalWidth,goalHeight,Gravity.CENTER));
        if(OxMaterial.enabled()){
            OxMaterial.Spec base=OxMaterial.resolve(OxMaterial.Layer.PRESENTATION,OxMode.getMaterialStudy(),goalHeight/getResources().getDisplayMetrics().density/2);
            OxMaterial.apply(this,new OxMaterial.Spec(base.kind,base.blur,OxMaterial.presentationAlpha(base),base.strength,base.edge,base.border,base.rim,base.elastic,base.radius),OxMaterial.surface(dark),0);
        }else setBackground(OxPresentation.rounded(dark?0xF0222629:0xF5FFFFFF,dark?0x40FFFFFF:0x28000000,goalHeight/2f,dp(1)));
        place();
        if(!visible){currentWidth=Math.min(dp(44),goalWidth);currentHeight=goalHeight;currentX=Math.max(host.getPaddingLeft()+dp(12),anchorRect.centerX()-currentWidth/2);currentY=goalY+dp(4);setAlpha(0);}
        setVisibility(VISIBLE);bringToFront();observe();applyFrame();transition(false);
        if(timeoutMs>0)host.postDelayed(timeout,timeoutMs);
    }

    public void dismiss(boolean animated){
        host.removeCallbacks(timeout);stopObserving();anchor=null;avoid=null;hiding=true;cancelAnimation();
        if(!animated||OxMotion.reduced()||!isAttachedToWindow()||getVisibility()!=VISIBLE){gone();return;}
        transition(true);
    }

    private boolean usable(View target){return host.isAttachedToWindow()&&host.getWidth()>0&&target.isAttachedToWindow()&&target.isShown()&&target.getWindowToken()==host.getWindowToken()&&host.hasWindowFocus();}
    private void place(){
        if(anchor==null)return;
        boundsInHost(anchor,anchorRect);
        if(avoid!=null&&usable(avoid))boundsInHost(avoid,avoidRect);else avoidRect.set(anchorRect);
        float left=host.getPaddingLeft()+dp(12),right=host.getWidth()-host.getPaddingRight()-dp(12)-goalWidth;
        goalX=Math.max(left,Math.min(right,anchorRect.centerX()-goalWidth/2f));
        float top=host.getPaddingTop()+dp(8),bottom=host.getHeight()-host.getPaddingBottom()-dp(8)-goalHeight;
        float above=avoidRect.top-goalHeight-dp(10);
        goalY=Math.max(top,Math.min(bottom,above>=top?above:avoidRect.bottom+dp(10)));
    }
    private void boundsInHost(View target,RectF result){
        matrix.reset();
        if(Build.VERSION.SDK_INT>=29){target.transformMatrixToGlobal(matrix);host.transformMatrixToLocal(matrix);}
        else{target.getLocationInWindow(anchorLocation);host.getLocationInWindow(hostLocation);matrix.setTranslate(anchorLocation[0]-hostLocation[0],anchorLocation[1]-hostLocation[1]);}
        result.set(0,0,target.getWidth(),target.getHeight());matrix.mapRect(result);
    }
    private void transition(boolean close){
        cancelAnimation();float x=currentX,y=currentY,w=currentWidth,h=currentHeight,alpha=getAlpha();
        if(OxMotion.reduced()){
            if(close)gone();else{currentX=goalX;currentY=goalY;currentWidth=goalWidth;currentHeight=goalHeight;setAlpha(1);applyFrame();}return;
        }
        ValueAnimator next=ValueAnimator.ofFloat(0,1);animator=next;
        next.setDuration(OxMotion.duration(close?"fast":"base"));next.setInterpolator(OxMotion.easing(close?"accelerate":"decelerate"));
        next.addUpdateListener(a->{
            if(animator!=next)return;
            if(OxMotion.reduced()){cancelAnimation();if(close)gone();else{currentX=goalX;currentY=goalY;currentWidth=goalWidth;currentHeight=goalHeight;setAlpha(1);applyFrame();}return;}
            float t=(float)a.getAnimatedValue();
            currentX=x+((close?x:goalX)-x)*t;currentY=y+((close?y+dp(4):goalY)-y)*t;
            currentWidth=w+((close?Math.min(w,dp(44)):goalWidth)-w)*t;currentHeight=h+((close?h:goalHeight)-h)*t;
            setAlpha(alpha+((close?0:1)-alpha)*t);applyFrame();
        });
        next.addListener(new AnimatorListenerAdapter(){@Override public void onAnimationEnd(Animator a){if(animator!=next)return;animator=null;if(close&&hiding)gone();}});next.start();
    }
    private void applyFrame(){FrameLayout.LayoutParams lp=(FrameLayout.LayoutParams)getLayoutParams();lp.width=Math.max(1,Math.round(currentWidth));lp.height=Math.max(1,Math.round(currentHeight));setLayoutParams(lp);setTranslationX(currentX);setTranslationY(currentY);}
    private void cancelAnimation(){if(animator!=null){ValueAnimator old=animator;animator=null;old.cancel();old.removeAllUpdateListeners();old.removeAllListeners();}}
    private void observe(){if(!observing){host.getViewTreeObserver().addOnPreDrawListener(follow);observing=true;}}
    private void stopObserving(){if(observing&&host.getViewTreeObserver().isAlive())host.getViewTreeObserver().removeOnPreDrawListener(follow);observing=false;}
    private void gone(){cancelAnimation();stopObserving();anchor=null;avoid=null;setVisibility(GONE);setAlpha(1);}
    @Override protected void onDetachedFromWindow(){dismiss(false);super.onDetachedFromWindow();}
    @Override public void onWindowFocusChanged(boolean focused){super.onWindowFocusChanged(focused);if(!focused)dismiss(false);}
    private int dp(float value){return Math.round(value*getResources().getDisplayMetrics().density);}
}
