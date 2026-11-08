package org.telegram.ox.ui.shell;

import org.telegram.ox.OxRuntime;

import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.ColorFilter;
import android.graphics.Matrix;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.PixelFormat;
import android.graphics.RectF;
import android.graphics.drawable.Drawable;
import android.view.View;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/** Window-local live backdrop, refreshed by lower windows only; API <31 retains a snapshot fallback. */
public final class OxPopupSurface extends Drawable {
    private static final java.util.ArrayList<java.lang.ref.WeakReference<View>> VISIBLE = new java.util.ArrayList<>();
    private static final View.OnAttachStateChangeListener TRACK = new View.OnAttachStateChangeListener() {
        @Override public void onViewAttachedToWindow(View view) { VISIBLE.add(new java.lang.ref.WeakReference<>(view));
            if(view.getBackground() instanceof OxPopupSurface)view.post(()->((OxPopupSurface)view.getBackground()).positionOrigin());
        }
        @Override public void onViewDetachedFromWindow(View view) {
            VISIBLE.removeIf(reference -> reference.get()==null || reference.get()==view);
            if(view.getBackground() instanceof OxPopupSurface)((OxPopupSurface)view.getBackground()).dispose();
        }
    };
    private final View panel;
    private final Bitmap backdrop;
    private final float scale;
    private float radius;
    private final int tint;
    private final boolean darkSurface;
    private final int[] origin = new int[2];
    private final Matrix localToSource=new Matrix(),sourceToLocal=new Matrix();
    private final float[] panelTransform=new float[9],previousPanelTransform=new float[9];
    private int previousWidth=-1,previousHeight=-1;
    private boolean hasPanelTransform;
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
    private final Path clip = new Path();
    private final RectF rect = new RectF();
    private android.graphics.RenderNode node;
    private android.graphics.RuntimeShader shader;
    private android.graphics.RuntimeShader lighting;
    private String signature;
    private Bitmap fallback;
    private boolean failed;
    private final View sourceRoot;
    private final java.lang.ref.WeakReference<View> sourceAnchor;
    private final java.util.ArrayList<java.lang.ref.WeakReference<View>> lowerWindows=new java.util.ArrayList<>();
    private android.graphics.RenderNode liveBackdrop;
    private boolean capturing;
    private boolean disposed;
    private long prefixSignature=Long.MIN_VALUE;
    private final float[] matrixValues=new float[9];
    private final android.view.ViewTreeObserver.OnPreDrawListener sourceFrames=()->{
        if(sourceChanged())refreshLive();
        return true;
    };
    private final android.view.ViewTreeObserver.OnPreDrawListener panelFrames=()->{
        preparePanelFrame();
        return true;
    };
    private void preparePanelFrame(){
        if(disposed)return;
        updateTransform();localToSource.getValues(panelTransform);
        boolean changed=!hasPanelTransform||panel.getWidth()!=previousWidth||panel.getHeight()!=previousHeight;
        for(int i=0;i<9;i++)if(Math.abs(panelTransform[i]-previousPanelTransform[i])>.001f)changed=true;
        if(changed){
            System.arraycopy(panelTransform,0,previousPanelTransform,0,9);hasPanelTransform=true;
            previousWidth=panel.getWidth();previousHeight=panel.getHeight();panel.invalidate();
        }
    }
    private boolean sourceChanged(){return sourceRoot!=panel.getRootView()||lowerPrefixChanged();}

    private OxPopupSurface(View panel, View anchor, float radiusDp, boolean dark) {
        this.panel = panel;darkSurface=dark;sourceAnchor=new java.lang.ref.WeakReference<>(anchor);
        this.radius = radiusDp * panel.getResources().getDisplayMetrics().density;
        this.tint = OxMaterial.surface(dark);
        View root = anchor.getRootView();sourceRoot=root;
        root.getLocationOnScreen(origin);
        scale = .25f;
        backdrop = Bitmap.createBitmap(Math.max(1, Math.round(root.getWidth() * scale)),
                Math.max(1, Math.round(root.getHeight() * scale)), Bitmap.Config.ARGB_8888);
        Canvas capture = new Canvas(backdrop);
        capture.scale(scale, scale);
        drawSource(capture,root);
        // A chooser opened over a form must sample the visible form too, not jump
        // back to the Activity wallpaper. Keep only weak references to live windows.
        java.util.HashSet<View> captured = new java.util.HashSet<>();captured.add(root);
        for (java.lang.ref.WeakReference<View> reference : VISIBLE) {
            View visible = reference.get();
            if(visible==null || !visible.isAttachedToWindow() || visible.getContext()!=panel.getContext()) continue;
            View window=visible.getRootView();if(!captured.add(window))continue;
            if(panel.isAttachedToWindow()&&window==panel.getRootView())continue;
            int[] offset=new int[2];window.getLocationOnScreen(offset);
            int save=capture.save();capture.translate(offset[0]-origin[0],offset[1]-origin[1]);
            window.draw(capture);capture.restoreToCount(save);
            lowerWindows.add(new java.lang.ref.WeakReference<>(window));
        }

        if(android.os.Build.VERSION.SDK_INT>=31){
            refreshLive();root.getViewTreeObserver().addOnPreDrawListener(sourceFrames);
            for(java.lang.ref.WeakReference<View> reference:lowerWindows){View lower=reference.get();
                if(lower!=null)lower.getViewTreeObserver().addOnPreDrawListener(sourceFrames);}
        }
        panel.getViewTreeObserver().addOnPreDrawListener(panelFrames);
    }
    /** Keep the backdrop in its own coordinates while the presentation scales or scrolls. */
    private void updateTransform(){
        localToSource.reset();
        if(android.os.Build.VERSION.SDK_INT>=29){
            panel.transformMatrixToGlobal(localToSource);
            sourceRoot.transformMatrixToLocal(localToSource);
        }else{
            int[] source=new int[2],target=new int[2];
            sourceRoot.getLocationOnScreen(source);panel.getLocationOnScreen(target);
            localToSource.setTranslate(target[0]-source[0],target[1]-source[1]);
        }
        if(!localToSource.invert(sourceToLocal))sourceToLocal.reset();
    }
    private void drawSource(Canvas canvas,View root){
        if(panel.isAttachedToWindow()&&panel.getRootView()==root)
            OxMaterialScene.drawBelow(canvas,root,panel);
        else root.draw(canvas);
    }
    private boolean lowerPrefixChanged(){
        java.util.Set<View> ancestors=java.util.Collections.newSetFromMap(new java.util.IdentityHashMap<>());
        View parent=panel;while(parent.getParent() instanceof View){parent=(View)parent.getParent();ancestors.add(parent);}
        long[] state={1,0};fingerprint(sourceRoot,ancestors,state);
        boolean changed=state[1]!=0||state[0]!=prefixSignature;prefixSignature=state[0];return changed;
    }
    private boolean fingerprint(View view,java.util.Set<View> ancestors,long[] state){
        if(view==panel)return true;
        if(view.getVisibility()!=View.VISIBLE)return false;
        state[0]=state[0]*31+System.identityHashCode(view);
        state[0]=state[0]*31+view.getLeft();state[0]=state[0]*31+view.getTop();
        state[0]=state[0]*31+view.getWidth();state[0]=state[0]*31+view.getHeight();
        state[0]=state[0]*31+view.getScrollX();state[0]=state[0]*31+view.getScrollY();
        state[0]=state[0]*31+Float.floatToIntBits(view.getAlpha());
        view.getMatrix().getValues(matrixValues);
        for(float value:matrixValues)state[0]=state[0]*31+Float.floatToIntBits(value);
        if(!ancestors.contains(view)&&view.isDirty())state[1]=1;
        if(view instanceof android.view.ViewGroup){android.view.ViewGroup group=(android.view.ViewGroup)view;
            java.util.ArrayList<View> children=new java.util.ArrayList<>();
            for(int i=0;i<group.getChildCount();i++)children.add(group.getChildAt(i));
            children.sort((a,b)->Float.compare(a.getZ(),b.getZ()));
            for(View child:children)if(fingerprint(child,ancestors,state))return true;
        }
        return false;
    }
    private void positionOrigin(){
        View anchor=sourceAnchor.get();if(anchor==null||panel.getWidth()==0)return;
        int[] a=new int[2],p=new int[2];anchor.getLocationOnScreen(a);panel.getLocationOnScreen(p);
        panel.setPivotX(Math.max(0,Math.min(panel.getWidth(),a[0]+anchor.getWidth()*.5f-p[0])));
        panel.setPivotY(Math.max(0,Math.min(panel.getHeight(),a[1]+anchor.getHeight()*.5f-p[1])));
    }
    private void refreshLive(){
        if(disposed||capturing||android.os.Build.VERSION.SDK_INT<31||sourceRoot.getWidth()==0)return;
        capturing=true;
        if(liveBackdrop==null)liveBackdrop=new android.graphics.RenderNode("OxUI live presentation backdrop");
        sourceRoot.getLocationOnScreen(origin);
        liveBackdrop.setPosition(0,0,sourceRoot.getWidth(),sourceRoot.getHeight());
        Canvas capture=liveBackdrop.beginRecording(sourceRoot.getWidth(),sourceRoot.getHeight());
        try{
            drawSource(capture,sourceRoot);
            for(java.lang.ref.WeakReference<View> reference:lowerWindows){View window=reference.get();
                if(window==null||!window.isAttachedToWindow())continue;
                int[] offset=new int[2];window.getLocationOnScreen(offset);int save=capture.save();
                capture.translate(offset[0]-origin[0],offset[1]-origin[1]);window.draw(capture);capture.restoreToCount(save);
            }
        }finally{liveBackdrop.endRecording();capturing=false;}
        invalidateSelf();
    }
    private void dispose(){
        if(disposed)return;disposed=true;
        if(panel.getViewTreeObserver().isAlive())panel.getViewTreeObserver().removeOnPreDrawListener(panelFrames);
        if(sourceRoot.getViewTreeObserver().isAlive())sourceRoot.getViewTreeObserver().removeOnPreDrawListener(sourceFrames);
        for(java.lang.ref.WeakReference<View> reference:lowerWindows){View lower=reference.get();
            if(lower!=null&&lower.getViewTreeObserver().isAlive())lower.getViewTreeObserver().removeOnPreDrawListener(sourceFrames);}
        lowerWindows.clear();
        if(android.os.Build.VERSION.SDK_INT>=29){if(liveBackdrop!=null)liveBackdrop.discardDisplayList();if(node!=null)node.discardDisplayList();}
        if(!backdrop.isRecycled())backdrop.recycle();if(fallback!=null&&!fallback.isRecycled())fallback.recycle();
    }

    public static void apply(View panel, View anchor, float radiusDp, boolean dark) {
        if (anchor.getRootView().getWidth() <= 0) return;
        if(panel.getBackground() instanceof OxPopupSurface)((OxPopupSurface)panel.getBackground()).dispose();
        panel.setBackground(new OxPopupSurface(panel, anchor, radiusDp, dark));
        OxPresentation.dress(panel, dark);
        panel.removeOnAttachStateChangeListener(TRACK);panel.addOnAttachStateChangeListener(TRACK);
    }

    /** Morphing presentations update the optical lens as well as its foreground clip. Pixels. */
    public void setCornerRadius(float pixels) {
        float value=Math.max(0,pixels);
        if(Math.abs(value-radius)<.01f)return;
        radius=value;invalidateSelf();
    }

    @Override public void draw(@NonNull Canvas canvas) {
        if(disposed||capturing)return;
        rect.set(getBounds());clip.rewind();clip.addRoundRect(rect, radius, radius, Path.Direction.CW);
        int save = canvas.save();canvas.clipPath(clip);
        updateTransform();
        paint.setStyle(Paint.Style.FILL);paint.setColor(0xFFFFFFFF);
        OxMaterial.Spec spec = OxMaterial.resolve(OxMaterial.Layer.PRESENTATION,
                org.telegram.ox.OxMode.getMaterialStudy(), radius / panel.getResources().getDisplayMetrics().density);
        if (android.os.Build.VERSION.SDK_INT >= 31 && canvas.isHardwareAccelerated()) {
            drawOptics(canvas, spec);
        } else {
            if (fallback == null) {
                fallback = backdrop.copy(Bitmap.Config.ARGB_8888, true);
                OxRuntime.stackBlur(fallback,
                        Math.max(1, Math.round(spec.blur * panel.getResources().getDisplayMetrics().density * scale * 2.45f)));
            }
            int background=canvas.save();canvas.concat(sourceToLocal);
            canvas.drawBitmap(fallback, null,
                    new RectF(0,0,backdrop.getWidth()/scale,backdrop.getHeight()/scale),paint);
            canvas.restoreToCount(background);
        }
        paint.setColor((Math.round(OxMaterial.presentationAlpha(spec)*255)<<24)|(tint&0xFFFFFF));
        canvas.drawRect(rect, paint);
        paint.setShader(new android.graphics.LinearGradient(0,0,0,rect.height(),
                new int[]{0x0CFFFFFF, 0x00FFFFFF},null,android.graphics.Shader.TileMode.CLAMP));
        canvas.drawRect(rect,paint);paint.setShader(null);
        canvas.restoreToCount(save);
        boolean contrast=org.telegram.ox.OxMode.isIncreasedContrast();
        float border=contrast?Math.max(1,spec.border*panel.getResources().getDisplayMetrics().density):1;
        rect.inset(border/2,border/2);paint.setStyle(Paint.Style.STROKE);paint.setStrokeWidth(border);
        paint.setColor(contrast?(darkSurface?0xA6FFFFFF:0xA6141820):0x28FFFFFF);
        canvas.drawRoundRect(rect,Math.max(0,radius-border/2),Math.max(0,radius-border/2),paint);
    }

    @androidx.annotation.RequiresApi(31)
    private void drawOptics(Canvas canvas, OxMaterial.Spec spec) {
        float density = panel.getResources().getDisplayMetrics().density;
        int pad = Math.max(2, (int) Math.ceil((spec.blur * 3 + spec.edge) * density));
        int w = getBounds().width()+pad*2, h = getBounds().height()+pad*2;
        String key=spec.blur+"/"+spec.edge+"/"+spec.strength+"/"+org.telegram.ox.OxMode.isHighQualityOptics()+"/"+org.telegram.ox.OxMode.isMaterialRefractionEnabled();
        if(node==null)node=new android.graphics.RenderNode("OxUI sheet optics");
        node.setPosition(0,0,w,h);
        if(!key.equals(signature)) {
            shader=null;lighting=null;
            android.graphics.RenderEffect effect=android.graphics.RenderEffect.createBlurEffect(
                    spec.blur*density,spec.blur*density,android.graphics.Shader.TileMode.CLAMP);
            if(android.os.Build.VERSION.SDK_INT>=33 && !failed && org.telegram.ox.OxMode.isMaterialRefractionEnabled()) {
                try {
                    shader=new android.graphics.RuntimeShader(OxSurfaceDrawable.REFRACTION);
                    shader.setFloatUniform("origin",pad,pad);
                    shader.setFloatUniform("size",getBounds().width(),getBounds().height());
                    shader.setFloatUniform("radius",radius);shader.setFloatUniform("edge",spec.edge*density);
                    shader.setFloatUniform("trace",org.telegram.ox.OxMode.isHighQualityOptics()?1:0);
                    shader.setFloatUniform("strength",spec.strength*spec.edge*.007f*density);
                    effect=android.graphics.RenderEffect.createChainEffect(effect,
                            android.graphics.RenderEffect.createRuntimeShaderEffect(shader,"image"));
                }catch(RuntimeException e){failed=true;org.telegram.ox.OxLog.w("OxMaterial","浮层折射不可用",e);}
            }
            if(android.os.Build.VERSION.SDK_INT>=33&&!failed){try{
                lighting=new android.graphics.RuntimeShader(OxOptics.LIGHTING);
                lighting.setFloatUniform("origin",pad,pad);lighting.setFloatUniform("size",getBounds().width(),getBounds().height());
                lighting.setFloatUniform("radius",radius);lighting.setFloatUniform("edge",spec.edge*density);
                lighting.setFloatUniform("strength",spec.strength*.007f*spec.edge*density);
                lighting.setFloatUniform("light",-.65f,-.85f);lighting.setFloatUniform("press",0);
                lighting.setFloatUniform("inkLuma",(float)org.telegram.ox.ui.skin.Contrast.luminance(OxMaterial.foreground(darkSurface)));
                lighting.setFloatUniform("dark",darkSurface?1:0);
                effect=android.graphics.RenderEffect.createChainEffect(android.graphics.RenderEffect.createRuntimeShaderEffect(lighting,"image"),effect);
            }catch(RuntimeException e){failed=true;org.telegram.ox.OxLog.w("OxMaterial","浮层光照不可用",e);}}
            node.setRenderEffect(effect);signature=key;
        }
        // Morph dimensions are uniforms, not new shader/effect programs every frame.
        if(android.os.Build.VERSION.SDK_INT>=33){
            if(shader!=null){shader.setFloatUniform("size",getBounds().width(),getBounds().height());shader.setFloatUniform("radius",radius);}
            if(lighting!=null){lighting.setFloatUniform("size",getBounds().width(),getBounds().height());lighting.setFloatUniform("radius",radius);}
        }
        Canvas recording=node.beginRecording(w,h);recording.translate(pad,pad);
        recording.concat(sourceToLocal);
        if(liveBackdrop!=null)recording.drawRenderNode(liveBackdrop);
        else recording.drawBitmap(backdrop,null,new RectF(0,0,backdrop.getWidth()/scale,backdrop.getHeight()/scale),paint);
        node.endRecording();int save=canvas.save();canvas.translate(-pad,-pad);canvas.drawRenderNode(node);canvas.restoreToCount(save);
    }

    @Override public void setAlpha(int alpha) { }
    @Override public void setColorFilter(@Nullable ColorFilter filter) { }
    @Override public int getOpacity() { return PixelFormat.TRANSLUCENT; }
}
