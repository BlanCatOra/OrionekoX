package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RectF;
import android.graphics.RenderNode;
import android.os.Build;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.ScrollView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.OxMode;
import org.telegram.ox.ui.skin.SkinEngine;

/** One window-sized backdrop; foreground views never receive a blur effect. */
public final class OxMaterialScene extends FrameLayout {
    public final String scene;
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
    private final RectF photoBounds = new RectF();
    private final int[] location = new int[2];
    private final int[] childLocation = new int[2];
    @Nullable private RenderNode contentNode;
    @Nullable private RenderNode planeNode;
    private boolean recording;
    private long frame;
    private boolean backdropDirty=true,refreshingSurfaces;
    @Nullable private View movingOverlay;
    private final java.util.WeakHashMap<View,RenderNode> prefixes=new java.util.WeakHashMap<>();
    private final java.util.WeakHashMap<View,Long> prefixFrames=new java.util.WeakHashMap<>();

    public OxMaterialScene(@NonNull Context context, @NonNull String scene) {
        super(context);
        this.scene = scene;
        setWillNotDraw(false);
        setClipToPadding(false);
        // Dirty child display lists must be invalidated before Android starts recording
        // this frame. Doing it in dispatchDraw is too late on the phone's HWUI cache.
        getViewTreeObserver().addOnPreDrawListener(()->{
            if(OxMode.isModernMaterialEnabled() && Build.VERSION.SDK_INT>=31 && getWidth()>0 && getHeight()>0){
                refreshingSurfaces=true;
                boolean moved=prepareSurfaces(this);
                refreshingSurfaces=false;
                if(!backdropDirty&&!moved)return true;
                // HWUI can reuse this parent's display list while drawing a dirty child.
                // Advance backdrop generation here, even when dispatchDraw is skipped.
                recordContent();refreshingSurfaces=true;invalidateGlass(this);refreshingSurfaces=false;backdropDirty=false;
            }
            return true;
        });
    }

    public static void styleSystemBars(android.app.Activity activity, boolean dark) {
        android.view.Window window = activity.getWindow();
        window.setStatusBarColor(android.graphics.Color.TRANSPARENT);
        window.setNavigationBarColor(android.graphics.Color.TRANSPARENT);
        window.getDecorView().setBackgroundColor(OxMaterial.background(dark));
        int mask = View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR;
        if (Build.VERSION.SDK_INT >= 26) mask |= View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
        int flags = window.getDecorView().getSystemUiVisibility();
        window.getDecorView().setSystemUiVisibility(dark ? flags & ~mask : flags | mask);
        if (Build.VERSION.SDK_INT >= 30 && window.getInsetsController() != null) {
            int appearance = android.view.WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                    | android.view.WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
            window.getInsetsController().setSystemBarsAppearance(dark ? 0 : appearance, appearance);
        }
    }

    public boolean isDark() {
        return "terminal".equals(scene) || SkinEngine.isDark();
    }

    public float readingAlpha() {
        return OxMaterial.wallpaperReadingAlpha(OxMode.getWallpaperStrength(scene));
    }

    public boolean clearContext() {
        return "home".equals(scene) && isDark() && OxMode.isModernMaterialEnabled()
                && OxMode.getWallpaperStrength(scene) > 0
                && !hasWindowFocusLost();
    }

    private boolean hasWindowFocusLost() {
        return isAttachedToWindow() && !hasWindowFocus();
    }

    @Nullable public static OxMaterialScene find(@NonNull View view) {
        View current = view;
        while (true) {
            if (current instanceof OxMaterialScene) return (OxMaterialScene) current;
            if (!(current.getParent() instanceof View)) return null;
            current = (View) current.getParent();
        }
    }

    @Override protected void onDraw(@NonNull Canvas canvas) {
        // 新的一帧：先递增令牌，再画 plane。子 view 的 drawPlane 会命中同一令牌。
        frameToken++;
        if (OxMode.isModernMaterialEnabled()) drawPlane(canvas, 0f);
        super.onDraw(canvas);
    }

    /**
     * 同一帧内相同模糊度的 plane 只画一次（LB42.3）。
     *
     * <p>原来每个 {@code OxSurfaceDrawable} 的 draw() 都会调 drawPlane——
     * 8 张卡就是 8 次全屏壁纸位图绘制。而 {@code OxMaterialScene.onDraw()}
     * 本身已经画过一次，这些是纯重复。
     *
     * <p>帧令牌由 {@link #onDraw} 递增。ViewGroup 的 draw 顺序是
     * onDraw → dispatchDraw（子 view），所以 onDraw 里递增后，本帧所有
     * 子 view 的 drawPlane 都落在同一个令牌上。
     *
     * <p>模糊度不同不能复用——同一帧里 0dp 和 12dp 是两张不同的位图。
     */
    private int frameToken = 0;
    private int planeDrawnToken = -1;
    private int planeDrawnBlurKey = Integer.MIN_VALUE;

    /** Center-cover + 1.07 overscan, exactly the same transform as the WebUI. */
    void drawPlane(@NonNull Canvas canvas, float blurDp) {
        int blurKey = Math.round(blurDp * 10);
        if (planeDrawnToken == frameToken && planeDrawnBlurKey == blurKey) return;
        planeDrawnToken = frameToken;
        planeDrawnBlurKey = blurKey;
        final boolean dark = isDark();
        final int bg = dark ? 0xFF111315 : 0xFFF5F5F7;
        canvas.drawColor(bg);
        float reading = readingAlpha();
        float scattering = (float) Math.hypot(OxMaterial.wallpaperBlur(scene), blurDp);
        Bitmap bitmap = OxWallpaper.rendered(getContext(), dark, scattering,
                getWidth(), getHeight());
        if (bitmap != null) {
            float scale = Math.max((float) getWidth() / bitmap.getWidth(),
                    (float) getHeight() / bitmap.getHeight()) * 1.07f;
            float w = bitmap.getWidth() * scale, h = bitmap.getHeight() * scale;
            photoBounds.set((getWidth() - w) / 2f, (getHeight() - h) / 2f,
                    (getWidth() + w) / 2f, (getHeight() + h) / 2f);
            paint.setAlpha(dark ? 255 : 71);
            canvas.drawBitmap(bitmap, null, photoBounds, paint);
            paint.setAlpha(255);
        }
        float alpha = reading;
        if (alpha > 0) {
            paint.setColor((Math.round(alpha * 255) << 24) | (bg & 0xFFFFFF));
            canvas.drawRect(0, 0, getWidth(), getHeight(), paint);
        }
    }

    @Override protected void dispatchDraw(@NonNull Canvas canvas) {
        // Record only scrolling content. Controls never sample themselves, and the
        // node is updated only when Android schedules a real frame, not an idle loop.
        if (OxMode.isModernMaterialEnabled() && Build.VERSION.SDK_INT >= 31
                && canvas.isHardwareAccelerated() && getWidth() > 0 && getHeight() > 0) {
            if(planeNode==null)recordContent();
        }
        super.dispatchDraw(canvas);
    }

    @Override public void onDescendantInvalidated(View child,View target){
        super.onDescendantInvalidated(child,target);
        if(!recording&&!refreshingSurfaces&&!inMovingOverlay(target))backdropDirty=true;
    }
    private static void invalidateGlass(View view){
        if(view.getVisibility()!=VISIBLE)return;
        if(view.getBackground() instanceof OxSurfaceDrawable && ((OxSurfaceDrawable)view.getBackground()).isGlass())view.invalidate();
        if(view instanceof ViewGroup){ViewGroup group=(ViewGroup)view;for(int i=0;i<group.getChildCount();i++)invalidateGlass(group.getChildAt(i));}
    }

    private boolean prepareSurfaces(View view){
        if(view.getVisibility()!=VISIBLE)return false;
        boolean moved=view.getBackground() instanceof OxSurfaceDrawable
                && ((OxSurfaceDrawable)view.getBackground()).prepareFrame(this);
        if(inMovingOverlay(view))moved=false;
        if(view instanceof ViewGroup){ViewGroup group=(ViewGroup)view;
            for(int i=0;i<group.getChildCount();i++)moved=prepareSurfaces(group.getChildAt(i))||moved;}
        return moved;
    }

    /** Schedule one traversal for a property-only animation; no idle rendering loop. */
    public void invalidateBackdrop(){backdropDirty=true;invalidate();}

    /** A raised overlay changes its lens position, not the static content below it. */
    public void setMovingOverlay(@Nullable View overlay){movingOverlay=overlay;invalidateBackdrop();}
    private boolean inMovingOverlay(View view){
        if(movingOverlay==null)return false;
        while(true){if(view==movingOverlay)return true;
            if(!(view.getParent() instanceof View))return false;view=(View)view.getParent();}
    }

    /** Custom ViewGroup paint that belongs below its children in the backdrop. */
    public interface BackdropPaint { void drawBackdrop(Canvas canvas); }

    @androidx.annotation.RequiresApi(31)
    private void recordContent() {
        frame++;
        if(planeNode==null)planeNode=new RenderNode("OxUI wallpaper plane");
        planeNode.setPosition(0,0,getWidth(),getHeight());
        Canvas canvas=planeNode.beginRecording(getWidth(),getHeight());drawPlane(canvas,0);planeNode.endRecording();
    }
    boolean isRecording(){return recording;}
    @Nullable RenderNode contentNode(){return planeNode;}

    /** A strict painter-order prefix: never includes the target, later siblings or their foreground. */
    @androidx.annotation.RequiresApi(31)
    @Nullable RenderNode backdropFor(View target){
        if(recording||planeNode==null)return planeNode;
        RenderNode node=prefixes.get(target);
        if(node==null){node=new RenderNode("OxUI below "+target.getClass().getSimpleName());prefixes.put(target,node);}
        Long seen=prefixFrames.get(target);if(seen!=null&&seen==frame)return node;
        java.util.Set<View> route=java.util.Collections.newSetFromMap(new java.util.IdentityHashMap<>());
        View ancestor=target;while(ancestor!=this){route.add(ancestor);if(!(ancestor.getParent() instanceof View))return planeNode;ancestor=(View)ancestor.getParent();}
        node.setPosition(0,0,getWidth(),getHeight());Canvas canvas=node.beginRecording(getWidth(),getHeight());
        recording=true;
        try{canvas.drawRenderNode(planeNode);recordBelow(this,target,canvas,this);}
        finally{recording=false;node.endRecording();}
        prefixFrames.put(target,frame);return node;
    }
    /** Draw a same-window prefix without reusing an ancestor display list containing the lens. */
    static void drawBelow(Canvas canvas,View root,View target){recordBelow(root,target,canvas,null);}
    private static boolean recordBelow(View view,View target,Canvas canvas,View skipBackground){
        if(view==target)return true;
        if(view.getVisibility()!=VISIBLE||view.getWidth()==0||view.getAlpha()==0)return false;
        if(!(view instanceof ViewGroup)){view.draw(canvas);return false;}
        ViewGroup group=(ViewGroup)view;
        if(view!=skipBackground&&view.getBackground()!=null)view.getBackground().draw(canvas);
        // Inline presentations record a prefix starting at the decor, rather than
        // backdropFor's already-recorded plane. Include the scene's custom paint.
        if(view!=skipBackground&&view instanceof OxMaterialScene && OxMaterial.enabled())
            ((OxMaterialScene)view).drawPlane(canvas,0);
        if(view instanceof BackdropPaint)((BackdropPaint)view).drawBackdrop(canvas);
        java.util.List<View> children=new java.util.ArrayList<>();
        for(int i=0;i<group.getChildCount();i++)children.add(group.getChildAt(i));
        children.sort((a,b)->Float.compare(a.getZ(),b.getZ()));
        for(View child:children){
            if(child.getVisibility()!=VISIBLE)continue;
            int save=canvas.save();
            if(group.getClipChildren())canvas.clipRect(0,0,group.getWidth(),group.getHeight());
            canvas.translate(child.getLeft()-group.getScrollX(),child.getTop()-group.getScrollY());
            if(!child.getMatrix().isIdentity())canvas.concat(child.getMatrix());
            boolean stop=recordBelow(child,target,canvas,skipBackground);canvas.restoreToCount(save);
            if(stop)return true;
        }
        if(android.os.Build.VERSION.SDK_INT>=23&&view.getForeground()!=null)view.getForeground().draw(canvas);
        return false;
    }

    @Override public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        refreshBackdrop();
    }

    /** Refresh cached view display lists after a wallpaper preference changes. */
    public void refreshBackdrop() {
        invalidateSurfaces(this);
    }

    private static void invalidateSurfaces(View view) {
        if (view.getBackground() != null) view.getBackground().invalidateSelf();
        view.invalidate();
        if (view instanceof ViewGroup) {
            ViewGroup group = (ViewGroup) view;
            for (int i = 0; i < group.getChildCount(); i++) invalidateSurfaces(group.getChildAt(i));
        }
    }

    @Override protected void onDetachedFromWindow() {
        if (Build.VERSION.SDK_INT >= 29 && contentNode != null) {
            contentNode.discardDisplayList();
            contentNode = null;
        }
        if (Build.VERSION.SDK_INT >= 29 && planeNode != null) {
            planeNode.discardDisplayList(); planeNode = null;
        }
        if(Build.VERSION.SDK_INT>=29)for(RenderNode node:prefixes.values())node.discardDisplayList();
        prefixes.clear();prefixFrames.clear();
        super.onDetachedFromWindow();
    }
}
