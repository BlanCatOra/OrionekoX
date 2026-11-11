package org.telegram.ox.ui.motion;

import org.telegram.ox.OxRuntime;

import android.animation.TimeInterpolator;
import android.animation.ValueAnimator;
import android.content.Context;
import android.provider.Settings;
import android.view.View;
import android.view.animation.PathInterpolator;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.ox.ui.skin.SkinEngine;

/**
 * 动效。时长和曲线全部从皮肤读，任何部件不自己写数字。
 *
 * <p>皮肤里的 motion 令牌：
 * <pre>
 * duration: instant 80 / fast 120 / base 200 / slow 320
 * easing:   standard / decelerate / accelerate / spring
 * </pre>
 *
 * <p>系统开了「移除动画」时所有时长归零，动画直接跳到终点。
 */
public final class OxMotion {

    // ---------- J-01：统一时长规范 ----------
    //
    // 参考来源：
    //   · M3 easing-and-duration（m3.material.io/styles/motion/easing-and-duration）
    //     Emphasized 500ms / Emphasized decelerate 400ms / Emphasized accelerate 200ms
    //     Standard 300ms / Standard decelerate 250ms / Standard accelerate 200ms
    //   · M3 duration tokens：short2 100ms / short4 200ms / medium1 250ms / medium2 300ms
    //   · iOS HIG 实践：micro interaction 0.2s easeOut，navigation 0.35s spring
    //
    // 四档语义（所有动画必须走这四档，禁止各处硬编码）：
    //   微交互 120ms —— 按钮按下、开关切换、勾选、图标变化
    //   常规   200ms —— 弹窗进出、列表项插入、折叠展开
    //   页面   300ms —— 页面转场（slide + fade）
    //   复杂   400ms —— 多元素编排、大范围位移

    /** J-01：微交互时长 120ms。按钮按下、开关、勾选。 */
    public static final long MICRO_MS = 120L;

    /** J-01：常规时长 200ms。弹窗进出、列表项插入。 */
    public static final long REGULAR_MS = 200L;

    /** J-01：页面转场时长 300ms。 */
    public static final long PAGE_MS = 300L;

    /** J-01：复杂编排时长 400ms。 */
    public static final long COMPLEX_MS = 400L;

    /** 按下反馈的缩放比例。0.97 是手指能感觉到、又不觉得按钮在跳的量。 */
    /**
     * J-02：按下缩放。
     *
     * <p>iOS 惯例是 0.96；原来 0.97 太浅，肉眼几乎看不出来。
     */
    public static final float PRESS_SCALE = 0.96f;

    /** J-02：长按保持的缩放（比按下更深，形成「压住」的感觉）。 */
    public static final float PRESS_SCALE_LONG = 0.94f;

    /** J-02：长按判定阈值，与系统一致。 */
    public static final long LONG_PRESS_MS = 400L;

    /**
     * P8-1：按压回弹的过冲比例。
     *
     * <p>松手时先弹到 1.03 再回 1.0——手指能感觉到「弹回来」，
     * 但不超过 1.05（再大就像在抖）。
     */
    public static final float PRESS_RELEASE_OVERSHOOT = 1.03f;

    /** P8-1：按压回弹时长。比按下略长，回弹要「缓」。 */
    public static final long PRESS_RELEASE_MS = 180L;

    /** 弹窗出现的起始缩放。 */
    public static final float DIALOG_FROM_SCALE = 0.92f;

    /** J-04：弹窗进场时长 280ms（比退场慢，大厂惯例）。 */
    public static final long DIALOG_IN_MS = 280L;

    /** J-04：弹窗退场时长 200ms。 */
    public static final long DIALOG_OUT_MS = 200L;

    /** J-04：退场缩到 0.95（不是回到 0.92，那样会显得「弹回去」）。 */
    public static final float DIALOG_OUT_SCALE = 0.95f;

    /** J-04：底部 sheet 进场 300ms。 */
    public static final long SHEET_IN_MS = 300L;

    /** J-04：底部 sheet 退场 250ms。 */
    public static final long SHEET_OUT_MS = 250L;

    /** 页面进场时从右侧位移多少 dp。 */
    /**
     * 页面进场横向位移。
     *
     * <p>M3 forward/backward 规范：Android 用「淡入 + 短距滑动」，
     * 不做整屏滑。24dp 是实测能感知到方向、又不显得笨重的值。
     */
    public static final float PAGE_ENTER_DX = 24f;

    /** 页面退场横向位移。退场比进场短，符合 M3 的 accelerate 语义。 */
    public static final float PAGE_EXIT_DX = 8f;

    /** 消息进场时从下方位移多少 dp。 */
    public static final float MSG_ENTER_DY = 12f;

    /** 回底胶囊出现时从下方位移多少 dp。 */
    public static final float JUMP_ENTER_DY = 8f;

    private OxMotion() {
    }

    // ---------- 时长 ----------

    /** 取一档时长，毫秒。减动效时返回 0。 */
    public static long duration(@NonNull String name) {
        if (reduced()) return 0L;
        JSONObject d = motionTokens();
        if (d != null) {
            JSONObject dur = d.optJSONObject("duration");
            if (dur != null) {
                JSONObject one = dur.optJSONObject(name);
                if (one != null) return (long) one.optDouble("ms", fallbackMs(name));
            }
        }
        return fallbackMs(name);
    }

    /**
     * 皮肤读不到时的兜底。数值取自 M3 官方时长阶梯
     * （m3.material.io/styles/motion/easing-and-duration）。
     */
    private static long fallbackMs(@NonNull String name) {
        switch (name) {
            // M3 短时长：小元素的状态变化
            case "short1": return 50L;
            case "short2": return 100L;
            case "short3": return 150L;
            case "short4": return 200L;
            // M3 中时长：组件进出
            case "medium1": return 250L;
            case "medium2": return 300L;
            case "medium3": return 350L;
            case "medium4": return 400L;
            // M3 长时长：整屏转场
            case "long1": return 450L;
            case "long2": return 500L;
            case "long3": return 550L;
            case "long4": return 600L;
            case "extraLong1": return 700L;
            case "extraLong2": return 800L;
            case "extraLong3": return 900L;
            case "extraLong4": return 1000L;

            // 语义别名，映射到 M3 阶梯
            // J-02：按下 100ms（DecelerateInterpolator），松开 120ms（Overshoot）。
            case "instant": return 100L;   // J-02 按下
            case "fast":    return 120L;   // J-02 松开回弹
            case "base":    return 250L;   // medium1
            case "slow":    return 400L;   // medium4
            case "pageIn":  return 400L;   // emphasizedDecelerate
            case "pageOut": return 200L;   // emphasizedAccelerate

            // J-01：四档语义时长（统一规范）。
            //
            // 参考 M3 官方阶梯（m3.material.io/styles/motion/easing-and-duration）
            // 和 iOS HIG 的 micro-interaction 0.2s 惯例：
            //   微交互 120ms → M3 short2（100ms）+ 按下反馈的 20ms 余量
            //   常规   200ms → M3 emphasizedAccelerate / short4
            //   页面   300ms → M3 standard（begin and end on screen）
            //   复杂   400ms → M3 emphasizedDecelerate（enter the screen）
            case "micro":   return 120L;   // 按钮按下、开关、勾选
            case "regular": return 200L;   // 弹窗进出、列表项插入
            case "page":    return 300L;   // 页面转场
            case "complex": return 400L;   // 多元素编排

            default:        return 250L;
        }
    }

    // ---------- 曲线 ----------

    /** 取一条曲线。减动效时返回线性。 */
    @NonNull
    public static TimeInterpolator easing(@NonNull String name) {
        if (reduced()) return t -> t;
        JSONObject m = motionTokens();
        if (m != null) {
            JSONObject e = m.optJSONObject("easing");
            if (e != null) {
                JSONObject one = e.optJSONObject(name);
                if (one != null) {
                    JSONArray b = one.optJSONArray("bezier");
                    if (b != null && b.length() == 4) {
                        return new PathInterpolator(
                                (float) b.optDouble(0), (float) b.optDouble(1),
                                (float) b.optDouble(2), (float) b.optDouble(3));
                    }
                }
            }
        }
        return fallbackEase(name);
    }

    /**
     * 皮肤读不到时的兜底曲线。数值取自 M3 官方缓动表。
     */
    @NonNull
    private static TimeInterpolator fallbackEase(@NonNull String name) {
        switch (name) {
            // M3 官方曲线
            case "emphasized":           return new PathInterpolator(0.2f, 0f, 0f, 1f);
            case "emphasizedDecelerate": return new PathInterpolator(0.05f, 0.7f, 0.1f, 1f);
            case "emphasizedAccelerate": return new PathInterpolator(0.3f, 0f, 0.8f, 0.15f);
            case "standard":             return new PathInterpolator(0.2f, 0f, 0f, 1f);
            case "standardDecelerate":   return new PathInterpolator(0f, 0f, 0f, 1f);
            case "standardAccelerate":   return new PathInterpolator(0.3f, 0f, 1f, 1f);
            case "linear":               return new PathInterpolator(0f, 0f, 1f, 1f);

            // 语义别名
            case "decelerate": return new PathInterpolator(0.05f, 0.7f, 0.1f, 1f);
            case "accelerate": return new PathInterpolator(0.3f, 0f, 0.8f, 0.15f);
            case "spring":     return new PathInterpolator(0.34f, 1.56f, 0.64f, 1f);
            default:           return new PathInterpolator(0.2f, 0f, 0f, 1f);
        }
    }

    @Nullable
    private static JSONObject motionTokens() {
        try {
            if (SkinEngine.document() == null) return null;
            return SkinEngine.document().tokens.optJSONObject("motion");
        } catch (Throwable e) {
            return null;
        }
    }

    // ---------- 减动效 ----------

    /** 系统是否要求移除动画。 */
    /**
     * P8-1：按压回弹——松手时先弹到 {@link #PRESS_RELEASE_OVERSHOOT} 再回 1.0。
     *
     * <p>用 {@code OvershootInterpolator}，不是简单的 spring。
     * 过冲量 0.03 是「能感觉到但不夸张」的量。
     *
     * <p>无障碍「减少动画」开启时直接回 1.0，不弹。
     *
     * @param v 要回弹的 View
     */
    public static void pressRelease(@Nullable android.view.View v) {
        if (v == null) return;
        v.animate().cancel();
        if (reduced()) {
            v.animate().scaleX(1f).scaleY(1f)
                    .setDuration(MICRO_MS)
                    .setInterpolator(easing("standard"))
                    .start();
            return;
        }
        v.animate()
                .scaleX(1f)
                .scaleY(1f)
                .setDuration(PRESS_RELEASE_MS)
                .setInterpolator(new android.view.animation.OvershootInterpolator(
                        // tension 由过冲量反推：OvershootInterpolator 的 tension
                        // 越大过冲越多。0.03 对应约 1.2。
                        1.2f))
                .start();
    }

    /**
     * P8-1：按压下去——缩到 {@link #PRESS_SCALE}。
     *
     * @param v 要缩的 View
     */
    public static void pressDown(@Nullable android.view.View v) {
        if (v == null) return;
        v.animate().cancel();
        v.animate()
                .scaleX(PRESS_SCALE)
                .scaleY(PRESS_SCALE)
                .setDuration(MICRO_MS)
                .setInterpolator(easing("standard"))
                .start();
    }

    /**
     * P8-1：按压回弹的插值器（给自定义动画用）。
     *
     * @return OvershootInterpolator
     */
    @NonNull
    public static TimeInterpolator pressReleaseInterpolator() {
        return new android.view.animation.OvershootInterpolator(1.2f);
    }

    public static boolean reduced() {
        if(org.telegram.ox.OxMode.isReducedMotion())return true;
        try {
            Context c = OxRuntime.app();
            if (c == null) return false;
            return Settings.Global.getFloat(c.getContentResolver(),
                    Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f;
        } catch (Throwable e) {
            return false;
        }
    }

    // ---------- 常用动作 ----------

    /**
     * 挂按下反馈：按下缩到 0.97，松手回弹。
     *
     * <p>用 base 的时长配 spring 的曲线，回弹只在小元素上用。
     */
    public static void press(@NonNull View v) {
        press(v, PRESS_SCALE);
    }

    /**
     * 挂按下反馈，自定义缩放比例。
     *
     * <p>小元素（图标按钮、胶囊）用更深的缩放才看得出来。
     * 大卡片用 0.97 就够，再深会显得在抖。
     *
     * @param v     目标
     * @param scale 按下时缩到多少，0.90 比 0.97 明显
     */
    public static void press(@NonNull View v, float scale) {
        PressFeedback previous=presses.remove(v);
        if(previous!=null){previous.reset(v);v.removeOnAttachStateChangeListener(previous);}
        PressFeedback feedback=new PressFeedback(Math.max(.85f,Math.min(1f,scale)));
        presses.put(v,feedback);v.setOnTouchListener(feedback);v.addOnAttachStateChangeListener(feedback);
    }

    private static final java.util.WeakHashMap<View,PressFeedback> presses=new java.util.WeakHashMap<>();
    private static final class PressFeedback implements View.OnTouchListener,View.OnAttachStateChangeListener {
        final float pressedScale;ValueAnimator animator;boolean down;
        /** J-02：长按计时器。按住超过 LONG_PRESS_MS 就缩到 PRESS_SCALE_LONG 并保持。 */
        Runnable longPress;boolean longPressed;
        android.view.ViewTreeObserver observer;android.view.ViewTreeObserver.OnPreDrawListener watcher;
        void watch(View view){
            stopWatching();observer=view.getViewTreeObserver();
            watcher=()->{if(!view.isEnabled()||!view.isShown()||!view.hasWindowFocus()||reduced())reset(view);return true;};
            observer.addOnPreDrawListener(watcher);
        }
        void stopWatching(){if(observer!=null&&observer.isAlive()&&watcher!=null)observer.removeOnPreDrawListener(watcher);observer=null;watcher=null;}
        PressFeedback(float scale){pressedScale=scale;}
        void cancel(){if(animator!=null){ValueAnimator old=animator;animator=null;old.cancel();old.removeAllUpdateListeners();old.removeAllListeners();}}
        void reset(View view){
            cancelLongPress(view);cancel();stopWatching();down=false;longPressed=false;
            view.setScaleX(1);view.setScaleY(1);
        }
        /** J-02：取消长按计时。 */
        void cancelLongPress(View view){
            if(longPress!=null){view.removeCallbacks(longPress);longPress=null;}
        }
        /** J-02：开始长按计时——400ms 后缩到 0.94 并保持。 */
        void startLongPress(View view){
            cancelLongPress(view);
            longPress=()->{
                longPress=null;
                if(!down||reduced()||!view.isEnabled())return;
                longPressed=true;
                move(view,PRESS_SCALE_LONG,false);
            };
            view.postDelayed(longPress,LONG_PRESS_MS);
        }
        void move(View view,float target,boolean pressing){
            cancel();
            if(reduced()||!view.isAttachedToWindow()){view.setScaleX(1);view.setScaleY(1);return;}
            float fromX=view.getScaleX(),fromY=view.getScaleY();
            ValueAnimator next=ValueAnimator.ofFloat(0,1);animator=next;
            next.setDuration(duration(pressing?"instant":"fast"));
            next.setInterpolator(easing(pressing?"standard":"spring"));
            next.addUpdateListener(a->{
                if(animator!=next)return;
                if(reduced()||!view.isEnabled()){reset(view);return;}
                float t=(float)a.getAnimatedValue();view.setScaleX(fromX+(target-fromX)*t);view.setScaleY(fromY+(target-fromY)*t);
            });
            next.addListener(new android.animation.AnimatorListenerAdapter(){
                @Override public void onAnimationEnd(android.animation.Animator a){if(animator==next)animator=null;}
            });next.start();
        }
        @Override public boolean onTouch(View view,android.view.MotionEvent event){
            if(!view.isEnabled()||reduced()){reset(view);return false;}
            switch(event.getActionMasked()){
                case android.view.MotionEvent.ACTION_DOWN:
                    down=true;longPressed=false;watch(view);move(view,pressedScale,true);
                    startLongPress(view);
                    break;
                case android.view.MotionEvent.ACTION_MOVE:
                    if(down&&(event.getX()<0||event.getX()>view.getWidth()||event.getY()<0||event.getY()>view.getHeight())){down=false;longPressed=false;cancelLongPress(view);stopWatching();move(view,1,false);}break;
                case android.view.MotionEvent.ACTION_UP:
                    // 点击触感：只在手指仍在控件内时给，滑出去再抬起不算点击。
                    // 统一走 OxHaptic，用户关了就不震（Q05）。
                    boolean inside = event.getX() >= 0 && event.getX() <= view.getWidth()
                            && event.getY() >= 0 && event.getY() <= view.getHeight();
                    if (down && inside) {
                        OxHaptic.play(view, OxHaptic.Kind.TAP);
                    }
                    down=false;longPressed=false;cancelLongPress(view);stopWatching();move(view,1,false);break;
                case android.view.MotionEvent.ACTION_CANCEL:down=false;longPressed=false;cancelLongPress(view);stopWatching();move(view,1,false);break;
            }
            return false;
        }
        @Override public void onViewDetachedFromWindow(View view){reset(view);}
        @Override public void onViewAttachedToWindow(View view){}
    }

    /** 小元素（图标按钮、胶囊）的按下缩放。 */
    public static final float PRESS_SCALE_SMALL = 0.90f;

    /** 淡入。 */
    public static void fadeIn(@Nullable View v) {
        if (v == null) return;
        v.setAlpha(0f);
        v.setVisibility(View.VISIBLE);
        v.animate().alpha(1f)
                .setDuration(duration("base"))
                .setInterpolator(easing("standard"))
                .start();
    }

    /** 淡出，结束后隐藏。 */
    public static void fadeOut(@Nullable View v) {
        if (v == null) return;
        v.animate().alpha(0f)
                .setDuration(duration("fast"))
                .setInterpolator(easing("standard"))
                .withEndAction(() -> v.setVisibility(View.GONE))
                .start();
    }

    /**
     * 淡入 + 位移。
     *
     * @param dy 起始的垂直偏移，dp。负数从上方来，正数从下方来
     */
    public static void fadeSlideIn(@Nullable View v, float dy) {
        if (v == null) return;
        float px = dp(v.getContext(), dy);
        v.setAlpha(0f);
        v.setTranslationY(px);
        v.setVisibility(View.VISIBLE);
        v.animate().alpha(1f).translationY(0f)
                .setDuration(duration("base"))
                .setInterpolator(easing("decelerate"))
                .start();
    }

    /** 淡出 + 位移，结束后隐藏。 */
    public static void fadeSlideOut(@Nullable View v, float dy) {
        if (v == null) return;
        float px = dp(v.getContext(), dy);
        v.animate().alpha(0f).translationY(px)
                .setDuration(duration("fast"))
                .setInterpolator(easing("accelerate"))
                .withEndAction(() -> {
                    v.setVisibility(View.GONE);
                    v.setTranslationY(0f);
                })
                .start();
    }

    /** 淡入 + 水平位移，页面进场用。 */
    public static void fadeSlideInX(@Nullable View v, float dx) {
        if (v == null) return;
        float px = dp(v.getContext(), dx);
        v.setAlpha(0f);
        v.setTranslationX(px);
        v.setVisibility(View.VISIBLE);
        v.animate().alpha(1f).translationX(0f)
                .setDuration(duration("base"))
                .setInterpolator(easing("decelerate"))
                .start();
    }

    /**
     * 弹窗出现：从 0.92 弹到 1，同时淡入。
     *
     * <p>用 spring 曲线，收尾时轻微过冲，是「弹」出来的感觉。
     */
    public static void dialogIn(@Nullable View v) {
        if (v == null) return;
        // J-04：scale 0.92→1.0 + alpha 0→1，280ms，Overshoot。
        v.setAlpha(0f);
        v.setScaleX(DIALOG_FROM_SCALE);
        v.setScaleY(DIALOG_FROM_SCALE);
        v.animate().alpha(1f).scaleX(1f).scaleY(1f)
                .setDuration(reduced() ? 0L : DIALOG_IN_MS)
                .setInterpolator(easing("spring"))
                .start();
    }

    /**
     * J-04：底部 sheet 进场——从屏幕底滑上来。
     *
     * <p>translationY 从自身高度（100%）到 0，300ms，FastOutSlowIn。
     * 和中心弹窗的缩放不同：sheet 是「推上来」不是「弹出来」。
     */
    public static void sheetIn(@Nullable View v) {
        if (v == null) return;
        v.setAlpha(0f);
        v.post(() -> {
            float h = v.getHeight() > 0 ? v.getHeight() : dp(v, 320);
            v.setTranslationY(h);
            v.animate().alpha(1f).translationY(0f)
                    .setDuration(reduced() ? 0L : SHEET_IN_MS)
                    .setInterpolator(easing("standardDecelerate"))
                    .start();
        });
    }

    /** J-04：底部 sheet 退场——滑回屏幕底，250ms。 */
    public static void sheetOut(@Nullable View v, @Nullable Runnable after) {
        if (v == null) {
            if (after != null) after.run();
            return;
        }
        float h = v.getHeight() > 0 ? v.getHeight() : dp(v, 320);
        v.animate().alpha(0f).translationY(h)
                .setDuration(reduced() ? 0L : SHEET_OUT_MS)
                .setInterpolator(easing("standardAccelerate"))
                .withEndAction(() -> {
                    if (after != null) after.run();
                })
                .start();
    }

    /** dp 换算（OxMotion 内部用）。 */
    private static float dp(@NonNull View v, float value) {
        return value * v.getResources().getDisplayMetrics().density;
    }

    /** 弹窗消失：反向。 */
    public static void dialogOut(@Nullable View v, @Nullable Runnable after) {
        if (v == null) {
            if (after != null) after.run();
            return;
        }
        // J-04：scale 1.0→0.95 + alpha 1→0，200ms。
        v.animate().alpha(0f).scaleX(DIALOG_OUT_SCALE).scaleY(DIALOG_OUT_SCALE)
                .setDuration(reduced() ? 0L : DIALOG_OUT_MS)
                .setInterpolator(easing("accelerate"))
                .withEndAction(() -> {
                    if (after != null) after.run();
                })
                .start();
    }

    /**
     * 折叠展开。
     *
     * <p>Android 没有 CSS Grid 的 0fr→1fr，这里用测量高度做起点：
     * 先量出内容高度，从 0 动画到它，同时淡入。
     */
    public static void unfold(@Nullable View v, boolean open) {
        if(v==null)return;
        Fold old=folds.remove(v);
        int original=old!=null?old.originalHeight:v.getLayoutParams()!=null?v.getLayoutParams().height:android.view.ViewGroup.LayoutParams.WRAP_CONTENT;
        int from=old!=null?old.currentHeight:v.getVisibility()==View.VISIBLE?v.getHeight():0;
        float alpha=v.getVisibility()==View.VISIBLE?v.getAlpha():0;
        if(old!=null)old.cancel();
        if(v.getLayoutParams()==null||reduced()||!v.isAttachedToWindow()){
            settleFold(v,open,original);return;
        }
        if(!open&&v.getVisibility()!=View.VISIBLE){settleFold(v,false,original);return;}
        int target=open?foldHeight(v,original):0;
        if(from==target){settleFold(v,open,original);return;}
        Fold next=new Fold(v,open,original,from);folds.put(v,next);
        v.addOnAttachStateChangeListener(next);v.setVisibility(View.VISIBLE);
        v.getLayoutParams().height=from;v.setAlpha(alpha);v.requestLayout();
        next.animator=ValueAnimator.ofFloat(0,1);
        next.animator.setDuration(duration("slow"));next.animator.setInterpolator(easing(open?"decelerate":"accelerate"));
        next.animator.addUpdateListener(a->{
            if(folds.get(v)!=next)return;
            if(reduced()){next.finish();return;}
            float t=(float)a.getAnimatedValue();next.currentHeight=Math.max(0,Math.round(from+(target-from)*t));
            v.getLayoutParams().height=next.currentHeight;v.setAlpha(alpha+((open?1:0)-alpha)*t);v.requestLayout();
        });
        next.animator.addListener(new android.animation.AnimatorListenerAdapter(){
            @Override public void onAnimationEnd(android.animation.Animator a){if(folds.get(v)==next)next.finish();}
        });next.animator.start();
    }

    /** The requested state remains authoritative while a close animation is visible. */
    public static boolean isUnfolded(@NonNull View view){Fold active=folds.get(view);return active!=null?active.open:view.getVisibility()==View.VISIBLE;}
    private static final java.util.WeakHashMap<View,Fold> folds=new java.util.WeakHashMap<>();
    private static void settleFold(View view,boolean open,int original){
        if(view.getLayoutParams()!=null)view.getLayoutParams().height=original;
        view.setAlpha(1);view.setVisibility(open?View.VISIBLE:View.GONE);view.requestLayout();
    }
    private static int foldHeight(View view,int original){
        if(original>=0)return original;
        android.view.ViewGroup parent=view.getParent() instanceof android.view.ViewGroup?(android.view.ViewGroup)view.getParent():null;
        int width=parent!=null?parent.getWidth()-parent.getPaddingLeft()-parent.getPaddingRight():view.getWidth();
        int height=parent!=null?parent.getHeight()-parent.getPaddingTop()-parent.getPaddingBottom():0;
        android.view.ViewGroup.LayoutParams lp=view.getLayoutParams();
        if(lp instanceof android.view.ViewGroup.MarginLayoutParams){android.view.ViewGroup.MarginLayoutParams margins=(android.view.ViewGroup.MarginLayoutParams)lp;width-=margins.leftMargin+margins.rightMargin;height-=margins.topMargin+margins.bottomMargin;}
        if(width<=0)width=view.getResources().getDisplayMetrics().widthPixels;
        int actualWidth=lp.width>=0?lp.width:width;
        int widthMode=lp.width==android.view.ViewGroup.LayoutParams.WRAP_CONTENT?View.MeasureSpec.AT_MOST:View.MeasureSpec.EXACTLY;
        int heightMode=original==android.view.ViewGroup.LayoutParams.MATCH_PARENT&&height>0?View.MeasureSpec.EXACTLY:View.MeasureSpec.UNSPECIFIED;
        view.measure(View.MeasureSpec.makeMeasureSpec(Math.max(0,actualWidth),widthMode),View.MeasureSpec.makeMeasureSpec(Math.max(0,height),heightMode));
        return view.getMeasuredHeight();
    }
    private static final class Fold implements View.OnAttachStateChangeListener {
        final View view;final boolean open;final int originalHeight;int currentHeight;ValueAnimator animator;
        Fold(View view,boolean open,int original,int height){this.view=view;this.open=open;originalHeight=original;currentHeight=height;}
        void cancel(){view.removeOnAttachStateChangeListener(this);if(animator!=null){ValueAnimator old=animator;animator=null;old.cancel();old.removeAllUpdateListeners();old.removeAllListeners();}}
        void finish(){if(folds.get(view)!=this)return;folds.remove(view);cancel();settleFold(view,open,originalHeight);}
        @Override public void onViewDetachedFromWindow(View v){finish();}
        @Override public void onViewAttachedToWindow(View v){}
    }

    /** 箭头旋转。 */
    public static void rotate(@Nullable View v, float degrees) {
        if (v == null) return;
        v.animate().rotation(degrees)
                .setDuration(duration("base"))
                .setInterpolator(easing("standard"))
                .start();
    }

    /** 颜色过渡：给背景色做渐变。 */
    public static void crossFade(@Nullable View from, @Nullable View to) {
        if (from == null || to == null) return;
        to.setAlpha(0f);
        to.setVisibility(View.VISIBLE);
        to.animate().alpha(1f)
                .setDuration(duration("base"))
                .setInterpolator(easing("standard"))
                .start();
        from.animate().alpha(0f)
                .setDuration(duration("base"))
                .setInterpolator(easing("standard"))
                .withEndAction(() -> from.setVisibility(View.GONE))
                .start();
    }

    // ---------- 页面转场 ----------

    /**
     * 页面进场的动画资源。
     *
     * <p>减动效时返回 0，系统会直接切。
     */
    public static int pageEnterAnim(@NonNull Context c) {
        if (reduced()) return 0;
        return c.getResources().getIdentifier(
                "ox_page_enter", "anim", c.getPackageName());
    }

    /**
     * 给 Activity 挂上统一的页面切换动画。
     *
     * <p>在 onCreate 末尾调一次即可。不调的话走系统默认，
     * 有些机型默认无动画，页面会硬切。
     *
     * <p>数值来自 M3 forward/backward 规范：
     * 进场 400ms emphasizedDecelerate，退场 200ms emphasizedAccelerate。
     */
    public static void applyPageTransition(@NonNull android.app.Activity a) {
        if (reduced()) {
            a.overridePendingTransition(0, 0);
            return;
        }
        int in = pageEnterAnim(a);
        int out = pageExitAnim(a);
        if (in != 0 && out != 0) {
            a.overridePendingTransition(in, out);
        }
    }

    /**
     * J-06：返回转场。
     *
     * <p>反向 shared axis X：当前页向右滑走，上一页从左滑回。
     * 250ms，比前进的 300ms 快——退出要干脆。
     */
    public static void applyPageTransitionBack(@NonNull android.app.Activity a) {
        if (reduced()) {
            a.overridePendingTransition(0, 0);
            return;
        }
        int in = animRes(a, "ox_page_enter_back");
        int out = animRes(a, "ox_page_exit_back");
        if (in != 0 && out != 0) {
            a.overridePendingTransition(in, out);
        }
    }

    /**
     * J-06：同级切换（tab）转场。
     *
     * <p>同级没有前后关系，只做 200ms 淡入淡出，不做位移。
     */
    public static void applyPageTransitionFade(@NonNull android.app.Activity a) {
        if (reduced()) {
            a.overridePendingTransition(0, 0);
            return;
        }
        int in = animRes(a, "ox_page_fade_in");
        int out = animRes(a, "ox_page_fade_out");
        if (in != 0 && out != 0) {
            a.overridePendingTransition(in, out);
        }
    }

    /** 按名字取 anim 资源 id，取不到返回 0。 */
    private static int animRes(@NonNull Context c, @NonNull String name) {
        return c.getResources().getIdentifier(name, "anim", c.getPackageName());
    }

    /** 页面出场的动画资源。 */
    public static int pageExitAnim(@NonNull Context c) {
        if (reduced()) return 0;
        return c.getResources().getIdentifier(
                "ox_page_exit", "anim", c.getPackageName());
    }

    // ---------- 开关 ----------

    /**
     * 开关滑块移动。
     *
     * <p>用 spring 曲线，滑块过冲一点再回来。
     */
    public static void slideKnob(@Nullable View knob, float toX) {
        if (knob == null) return;
        knob.animate().translationX(toX)
                .setDuration(duration("fast"))
                .setInterpolator(easing("spring"))
                .start();
    }

    /** 开关底色过渡。 */
    public static void fadeColor(@Nullable View v) {
        if (v == null) return;
        v.animate().alpha(1f)
                .setDuration(duration("fast"))
                .setInterpolator(easing("standard"))
                .start();
    }

    private static float dp(@NonNull Context c, float v) {
        return v * c.getResources().getDisplayMetrics().density;
    }
}
