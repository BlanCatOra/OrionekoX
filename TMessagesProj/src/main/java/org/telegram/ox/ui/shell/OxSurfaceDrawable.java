package org.telegram.ox.ui.shell;

import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.ColorFilter;
import android.graphics.LinearGradient;
import android.graphics.Matrix;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.PixelFormat;
import android.graphics.RectF;
import android.graphics.RenderEffect;
import android.graphics.RenderNode;
import android.graphics.RuntimeShader;
import android.graphics.Shader;
import android.os.Build;
import android.view.View;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/** Background-only scattering and refraction. Text and icons stay native and sharp. */
final class OxSurfaceDrawable extends android.graphics.drawable.Drawable {
    private final View view;
    private final OxMaterial.Spec baseSpec;
    private OxMaterial.Spec spec;
    private final int tint;
    private final int borderColor;
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Path clip = new Path();
    private final RectF rect = new RectF();
    private final int[] position = new int[2];
    private final int[] scenePosition = new int[2];
    private final Matrix localToScene = new Matrix(), sceneToLocal = new Matrix();
    private final float[] transform = new float[9], previousTransform = new float[9];
    private boolean hasTransform;
    @Nullable private RenderNode effectNode;
    @Nullable private RuntimeShader shader;
    @Nullable private RuntimeShader lighting;
    private String signature;
    private boolean shaderFailed;
    private int alpha = 255;
    private float press;
    private float hotspotX = -1, hotspotY = -1;
    private float radiusOverride = -1;
    private android.animation.ValueAnimator pressAnimator;

    OxSurfaceDrawable(View view, OxMaterial.Spec spec, int tint, int borderColor) {
        this.borderColor=borderColor;
        this.view = view;
        this.baseSpec = spec;
        this.spec = spec;
        this.tint = tint;
    }

    boolean isGlass(){return baseSpec.kind==OxMaterial.Kind.GLASS || baseSpec.kind==OxMaterial.Kind.CLEAR_GLASS;}
    void setCornerRadius(float dp){
        if(Math.abs(radiusOverride-dp)<.001f)return;
        radiusOverride=Math.max(0,dp);invalidateSelf();view.invalidateOutline();
    }

    private void updateTransform(OxMaterialScene scene) {
        localToScene.reset();
        if (Build.VERSION.SDK_INT >= 29) {
            view.transformMatrixToGlobal(localToScene);
            scene.transformMatrixToLocal(localToScene);
        } else {
            view.getLocationInWindow(position);scene.getLocationInWindow(scenePosition);
            localToScene.setTranslate(position[0]-scenePosition[0],position[1]-scenePosition[1]);
        }
        if (!localToScene.invert(sceneToLocal)) sceneToLocal.reset();
    }

    /** Property animations can move a cached display list without calling draw(). */
    boolean prepareFrame(OxMaterialScene scene) {
        updateTransform(scene);localToScene.getValues(transform);
        boolean changed=!hasTransform;
        for(int i=0;i<9;i++)if(Math.abs(transform[i]-previousTransform[i])>.01f)changed=true;
        if(changed){System.arraycopy(transform,0,previousTransform,0,9);hasTransform=true;view.invalidate();}
        return changed;
    }
    @Override public void draw(@NonNull Canvas canvas) {
        OxMaterialScene scene = OxMaterialScene.find(view);
        spec = baseSpec.kind == OxMaterial.Kind.GLASS && scene != null && scene.clearContext()
                && org.telegram.ox.OxMode.getMaterialStudy() == OxMaterial.Study.C
                ? OxMaterial.clearSpec(baseSpec.radius) : baseSpec;
        float density = view.getResources().getDisplayMetrics().density;
        float radius = Math.min((radiusOverride>=0?radiusOverride:spec.radius) * density,
                Math.min(getBounds().width(), getBounds().height()) / 2f);
        rect.set(getBounds());
        clip.rewind();
        clip.addRoundRect(rect, radius, radius, Path.Direction.CW);
        int save = canvas.save();
        canvas.clipPath(clip);
        boolean glass = spec.kind == OxMaterial.Kind.GLASS || spec.kind == OxMaterial.Kind.CLEAR_GLASS;
        if (scene != null) {
            updateTransform(scene);localToScene.getValues(transform);
            float x=transform[Matrix.MTRANS_X],y=transform[Matrix.MTRANS_Y];
            if (glass && !scene.isRecording() && Build.VERSION.SDK_INT >= 31
                    && canvas.isHardwareAccelerated() && scene.contentNode() != null) {
                drawLive(canvas, scene, x, y, radius, density);
            } else {
                int backgroundSave=canvas.save();canvas.concat(sceneToLocal);
                scene.drawPlane(canvas, spec.blur);
                canvas.restoreToCount(backgroundSave);
            }
        }
        paint.setShader(null);
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(withAlpha(tint, spec.alpha * alpha / 255f));
        canvas.drawRect(rect, paint);
        if (glass) {
            float hx = hotspotX < 0 ? rect.width() * .25f : hotspotX;
            float hy = hotspotY < 0 ? 0 : hotspotY;
            paint.setShader(new android.graphics.RadialGradient(hx, hy,
                    Math.max(1, Math.max(rect.width(), rect.height()) * .85f),
                    new int[]{withAlpha(Color.WHITE, .035f + press * .10f), Color.TRANSPARENT},
                    null, Shader.TileMode.CLAMP));
            canvas.drawRect(rect, paint);
            paint.setShader(null);
        }
        canvas.restoreToCount(save);
        // Quiet inset outline; standard content has no refractive rim.
        boolean focused=view.isFocused()&&view.hasWindowFocus();
        float border = Math.max(spec.border,focused?1.3f:0) * density;
        if (border > 0) {
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(border);
            paint.setShader(null);
            boolean dark=scene!=null&&scene.isDark();
            OxAction.Role role=OxAction.role(view);
            paint.setColor(focused?withAlpha(OxAction.ink(role==null?OxAction.Role.PRIMARY:role,dark),.9f*alpha/255f):org.telegram.ox.OxMode.isIncreasedContrast()
                    ?withAlpha(dark?Color.WHITE:0xFF141820,.65f*alpha/255f)
                    :borderColor!=0?borderColor:withAlpha(dark?Color.WHITE:0xFF141820,.22f*alpha/255f));
            rect.inset(border / 2f, border / 2f);
            canvas.drawRoundRect(rect, Math.max(0, radius - border / 2f),
                    Math.max(0, radius - border / 2f), paint);
        }
        if (glass && spec.rim > 0) {
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(density);
            paint.setShader(new LinearGradient(0, 0, getBounds().width(), getBounds().height(),
                    new int[]{withAlpha(Color.WHITE, spec.rim * .82f), Color.TRANSPARENT,
                            withAlpha(Color.WHITE, spec.rim * .31f)},
                    new float[]{0, .5f, 1}, Shader.TileMode.CLAMP));
            canvas.drawRoundRect(rect, radius, radius, paint);
            paint.setShader(null);
        }
        paint.setStyle(Paint.Style.FILL);
    }

    @androidx.annotation.RequiresApi(31)
    private void drawLive(Canvas canvas, OxMaterialScene scene, float x, float y,
                          float radius, float density) {
        RenderNode backdrop = scene.backdropFor(view);
        if (backdrop == null) {
            int save=canvas.save();canvas.concat(sceneToLocal);scene.drawPlane(canvas,spec.blur);canvas.restoreToCount(save);return;
        }
        if (effectNode == null) effectNode = new RenderNode("OxUI local glass optics");
        // Only filter the local rectangle with enough overscan for the blur kernel.
        int pad = Math.max(2, (int) Math.ceil((spec.blur * 3 + spec.edge) * density));
        int width = getBounds().width() + pad * 2, height = getBounds().height() + pad * 2;
        String next = width + "/" + height + "/" + spec.kind + "/" + spec.blur + "/" + spec.strength
                + "/" + radius + "/" + press + "/" + Math.round(x/density)+"/"+Math.round(y/density)
                +"/"+org.telegram.ox.OxMode.isHighQualityOptics()+"/"+org.telegram.ox.OxMode.isMaterialRefractionEnabled();
        if (!next.equals(signature)) {
            effectNode.setPosition(0, 0, width, height);
            RenderEffect blur = spec.blur > 0 ? RenderEffect.createBlurEffect(
                    spec.blur * density, spec.blur * density, Shader.TileMode.CLAMP) : null;
            RenderEffect result = blur;
            if (Build.VERSION.SDK_INT >= 33 && spec.strength > 0 && !shaderFailed
                    && org.telegram.ox.OxMode.isMaterialRefractionEnabled()) {
                try {
                    if (shader == null) {
                        shader = new RuntimeShader(REFRACTION);
                        android.util.Log.i("OxMaterial", "AGSL refraction ready; foreground excluded");
                    }
                    shader.setFloatUniform("origin", pad, pad);
                    shader.setFloatUniform("size", getBounds().width(), getBounds().height());
                    shader.setFloatUniform("radius", radius);
                    shader.setFloatUniform("edge", spec.edge * density);
                    // SVG maps its normal into [0,1]: half the signed displacement.
                    shader.setFloatUniform("trace",org.telegram.ox.OxMode.isHighQualityOptics()?1:0);
                    shader.setFloatUniform("strength", spec.strength * spec.edge * .007f * density * (1 + press * .28f));
                    RenderEffect refract = RenderEffect.createRuntimeShaderEffect(shader, "image");
                    // CSS filter order: displacement -> blur -> saturation.
                    result = blur == null ? refract : RenderEffect.createChainEffect(blur, refract);
                } catch (RuntimeException e) {
                    shaderFailed = true;
                    org.telegram.ox.OxLog.w("OxMaterial", "折射不可用，保留背景模糊", e);
                }
            }
            android.graphics.ColorMatrix saturation = new android.graphics.ColorMatrix();
            saturation.setSaturation(1.1f);
            RenderEffect color = RenderEffect.createColorFilterEffect(new android.graphics.ColorMatrixColorFilter(saturation));
            result = result == null ? color : RenderEffect.createChainEffect(color, result);
            if(Build.VERSION.SDK_INT>=33 && !shaderFailed){
                try{
                    if(lighting==null)lighting=new RuntimeShader(OxOptics.LIGHTING);
                    lighting.setFloatUniform("origin",pad,pad);lighting.setFloatUniform("size",getBounds().width(),getBounds().height());
                    lighting.setFloatUniform("radius",radius);lighting.setFloatUniform("edge",spec.edge*density);
                    lighting.setFloatUniform("strength",spec.strength*.007f*spec.edge*density);
                    lighting.setFloatUniform("light",-.75f+x/Math.max(1,scene.getWidth())*.4f,-.85f+y/Math.max(1,scene.getHeight())*.35f);
                    lighting.setFloatUniform("press",press);
                    OxAction.Role role=OxAction.role(view);
                    lighting.setFloatUniform("inkLuma",(float)org.telegram.ox.ui.skin.Contrast.luminance(
                            role==null?OxMaterial.foreground(scene.isDark()):OxAction.ink(role,scene.isDark())));
                    lighting.setFloatUniform("dark",scene.isDark()?1:0);
                    result=RenderEffect.createChainEffect(RenderEffect.createRuntimeShaderEffect(lighting,"image"),result);
                }catch(RuntimeException e){shaderFailed=true;org.telegram.ox.OxLog.w("OxMaterial","光照不可用",e);}
            }
            effectNode.setRenderEffect(result); signature = next;
        }
        Canvas recording = effectNode.beginRecording(width, height);
        recording.translate(pad, pad);
        recording.concat(sceneToLocal);
        recording.drawRenderNode(backdrop);
        effectNode.endRecording();
        int save = canvas.save();
        canvas.translate(-pad, -pad);
        canvas.drawRenderNode(effectNode);
        canvas.restoreToCount(save);
    }

    @Override public boolean isStateful() { return true; }
    @Override protected boolean onStateChange(int[] states) {
        boolean pressed = false;
        for (int state : states) if (state == android.R.attr.state_pressed) pressed = true;
        float target = pressed ? 1 : 0;
        if (pressAnimator != null) pressAnimator.cancel();
        if(Math.abs(press-target)<.001f){press=target;invalidateSelf();return true;}
        if (spec.kind == OxMaterial.Kind.STANDARD || !view.isAttachedToWindow() || org.telegram.ox.ui.motion.OxMotion.reduced()) {
            press = target; invalidateSelf(); return true;
        }
        pressAnimator = android.animation.ValueAnimator.ofFloat(press, target);
        pressAnimator.setDuration(pressed ? 100 : 220);
        pressAnimator.addUpdateListener(animation -> {press = (float) animation.getAnimatedValue(); invalidateSelf();});
        pressAnimator.start(); return true;
    }
    @Override public void setHotspot(float x, float y) { hotspotX=x;hotspotY=y;invalidateSelf(); }
    @Override public void getOutline(@NonNull android.graphics.Outline outline) {
        outline.setRoundRect(getBounds(), (radiusOverride>=0?radiusOverride:spec.radius) * view.getResources().getDisplayMetrics().density);
        outline.setAlpha(.35f);
    }

    static final String REFRACTION=OxOptics.REFRACTION;

    private static int withAlpha(int color, float alpha) {
        return (Math.round(Math.max(0, Math.min(1, alpha)) * 255) << 24) | (color & 0xFFFFFF);
    }

    @Override public void setAlpha(int alpha) { this.alpha = alpha; invalidateSelf(); }
    @Override public void setColorFilter(@Nullable ColorFilter filter) { }
    @Override public int getOpacity() { return PixelFormat.TRANSLUCENT; }
}
