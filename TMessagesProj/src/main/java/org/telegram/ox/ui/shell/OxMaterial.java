package org.telegram.ox.ui.shell;

import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.RenderEffect;
import android.graphics.Shader;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.os.Build;
import android.view.View;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.SkinEngine;

/**
 * 材质：Apple Liquid Glass 体系。
 *
 * <p>六种材质：
 * <ul>
 *   <li>{@link Kind#NONE} 透明排版 —— 不要底</li>
 *   <li>{@link Kind#SOLID} 实色内容 —— 不透明纯色</li>
 *   <li>{@link Kind#TONAL} 强调色填充 —— 不透明强调色</li>
 *   <li>{@link Kind#STANDARD} 标准材质 —— 内容层，轻模糊</li>
 *   <li>{@link Kind#GLASS} Liquid Glass · Regular —— 控件层</li>
 *   <li>{@link Kind#CLEAR_GLASS} Liquid Glass · Clear —— 媒体背景</li>
 * </ul>
 *
 * <p>分层规则（{@link Layer}）：
 * <ul>
 *   <li>content —— 卡片、设置分组、消息。用 STANDARD，不折射</li>
 *   <li>control —— 按钮、导航、输入框。用 GLASS</li>
 *   <li>presentation —— 菜单、对话框、抽屉、面板。用 GLASS</li>
 *   <li>container —— 顶栏。按场景</li>
 *   <li>child —— 子控件。跟随父级</li>
 *   <li>demo —— 光学标尺。用 CLEAR_GLASS</li>
 * </ul>
 *
 * <p>三版调校（{@link Study}）：A 标准 / B 柔雾 / C 通透。
 *
 * <p>架构决策 D10 仍然生效：
 * API 31+ 用 {@link RenderEffect} 实时模糊，API 23–30 用预模糊静态位图。
 */
public final class OxMaterial {

    /** 材质类型。 */
    public enum Kind {
        /** 透明排版，不要底。 */
        NONE,
        /** 实色内容，不透明纯色。 */
        SOLID,
        /** 强调色填充，不透明。 */
        TONAL,
        /** 标准材质，内容层用。轻模糊 + 低不透明度。 */
        STANDARD,
        /** Liquid Glass · Regular，控件层用。 */
        GLASS,
        /** Liquid Glass · Clear，媒体背景用。 */
        CLEAR_GLASS
    }

    /**
     * 分层。
     *
     * <p>决定一个控件该用哪种材质。
     */
    public enum Layer {
        /** 内容层：卡片、设置分组、消息正文。 */
        CONTENT,
        /** 控件层：按钮、导航、输入框、顶栏按钮。 */
        CONTROL,
        /** 呈现层：菜单、对话框、抽屉、底部面板。 */
        PRESENTATION,
        /** 容器层：顶栏、导航条。 */
        CONTAINER,
        /** 子控件：跟随父级。 */
        CHILD,
        /** A card lifted above the content while dragging. */
        LIFTED,
        /** 演示层：光学标尺。 */
        DEMO
    }

    /**
     * 三版调校。
     *
     * <p>Apple 只有 Regular 和 Clear 两种变体，这三版是自定义对比预设：
     * A 和 B 都是 Regular 的不同调校，C 是 Clear + Regular 混合。
     */
    public enum Study {
        /** A 标准玻璃：均衡。 */
        A,
        /** B 柔雾玻璃：散射更柔和。 */
        B,
        /** C 通透玻璃：Clear 用于媒体，Regular 用于文字。 */
        C
    }

    /** 一套材质参数。 */
    public static final class Spec {
        @NonNull public final Kind kind;
        /** 模糊半径，dp。 */
        public final float blur;
        /** 着色不透明度，0–1。 */
        public final float alpha;
        /** 背景位移强度，0–100。 */
        public final float strength;
        /** 折射边缘宽度，dp。 */
        public final float edge;
        /** 描边宽度，dp。 */
        public final float border;
        /** 边缘光强度，0–1。 */
        public final float rim;
        /** 按压弹性，0–0.5。 */
        public final float elastic;
        /** 圆角，dp。 */
        public final float radius;
        /**
         * 所属层。M7.1：均衡档只对局部控件做实时模糊，大面积卡片/面板走预模糊采样；
         * 性能与极速档才把实时模糊铺到整块表面。
         */
        @NonNull public final Layer layer;

        Spec(@NonNull Kind kind, float blur, float alpha, float strength, float edge,
             float border, float rim, float elastic, float radius) {
            this(kind, blur, alpha, strength, edge, border, rim, elastic, radius, Layer.CONTENT);
        }

        Spec(@NonNull Kind kind, float blur, float alpha, float strength, float edge,
             float border, float rim, float elastic, float radius, @NonNull Layer layer) {
            this.kind = kind;
            this.blur = blur;
            this.alpha = alpha;
            this.strength = strength;
            this.edge = edge;
            this.border = border;
            this.rim = rim;
            this.elastic = elastic;
            this.radius = radius;
            this.layer = layer;
        }

        /** 换成另一个层，其余光学参数保持不变。 */
        @NonNull
        Spec withLayer(@NonNull Layer next) {
            if (layer == next) return this;
            return new Spec(kind, blur, alpha, strength, edge, border, rim, elastic, radius, next);
        }
    }

    // ══════════════════════════════════════════════════════
    // 三版参数
    // ══════════════════════════════════════════════════════

    // ══════════════════════════════════════════════════════
    // E-01：液态玻璃三要素
    //
    //
    // 根因：三套 content 参数都低于液态玻璃的下限——
    //   A: blur 10dp / alpha 0.13
    //   B: blur 18dp / alpha 0.10
    //   C: blur  5dp / alpha 0.045  ← 低于 0.05，看起来就是个透明框
    //
    // E-01 要求的三要素：
    //   1. 背景模糊 20-30dp
    //   2. 半透明填充 8-15%（不能低于 0.05，否则像框框）
    //   3. 边缘高光 1dp 内描边，白色 20% 透明度
    //
    // 三套都按这个区间重设。C 从「最通透」改成「最厚」——原来 C 的
    // alpha 0.045 是 bug 不是设计。
    // ══════════════════════════════════════════════════════

    /** A 标准玻璃：均衡的 Regular。blur 22dp / alpha 0.13。 */
    private static final Spec A_CONTROL =
            new Spec(Kind.GLASS, 22f, 0.24f, 34f, 14f, 0.40f, 0.24f, 0.12f, 20f, Layer.CONTROL);
    private static final float A_CONTENT_BLUR = 22f;
    private static final float A_CONTENT_ALPHA = 0.13f;
    private static final float A_READING_ALPHA = 0.86f;

    /** B 柔雾玻璃：散射更柔和，优先文字清晰。blur 28dp / alpha 0.11。 */
    private static final Spec B_CONTROL =
            new Spec(Kind.GLASS, 28f, 0.38f, 25f, 14f, 0.35f, 0.22f, 0.10f, 20f, Layer.CONTROL);
    private static final float B_CONTENT_BLUR = 28f;
    private static final float B_CONTENT_ALPHA = 0.11f;
    private static final float B_READING_ALPHA = 0.89f;

    /** C 通透玻璃：Clear 用于媒体，Regular 用于文字。blur 20dp / alpha 0.09。 */
    private static final Spec C_CONTROL =
            new Spec(Kind.GLASS, 20f, 0.18f, 50f, 16f, 0.40f, 0.28f, 0.18f, 20f, Layer.CONTROL);
    private static final float C_CONTENT_BLUR = 20f;
    private static final float C_CONTENT_ALPHA = 0.09f;
    private static final float C_READING_ALPHA = 0.84f;

    /**
     * Clear 变体：媒体上的最轻玻璃。
     *
     * <p>E-01 的「不要纯透明」也适用于这里——原来 blur 0 / alpha 0.035
     * 等于没玻璃。现在给最小但可见的厚度：blur 20dp / alpha 0.08。
     */
    private static final Spec CLEAR =
            new Spec(Kind.CLEAR_GLASS, 20f, 0.08f, 64f, 18f, 0.35f, 0.32f, 0.18f, 20f, Layer.LIFTED);

    /** 标准内容材质。blur 20dp / alpha 0.10。 */
    private static final Spec STANDARD =
            new Spec(Kind.STANDARD, 20f, 0.10f, 0f, 14f, 0.35f, 0.20f, 0.08f, 20f);

    private OxMaterial() {
    }

    // ══════════════════════════════════════════════════════
    // 对外
    // ══════════════════════════════════════════════════════

    /**
     * 按分层和调校解析出一套参数。
     *
     * @param layer 分层
     * @param study 调校
     * @param radiusDp 圆角覆盖，传 {@code -1} 用默认
     */
    @NonNull
    public static Spec resolve(@NonNull Layer layer, @NonNull Study study, float radiusDp) {
        Spec base;
        switch (layer) {
            case CONTENT:
                base = contentSpec(study);
                break;
            case PRESENTATION:
                base = controlSpec(study);
                break;
            case LIFTED:
            case DEMO:
                base = CLEAR;
                break;
            case CONTAINER:
            case CONTROL:
            case CHILD:
            default:
                base = controlSpec(study);
                break;
        }
        return preferences(base,radiusDp).withLayer(layer);
    }

    private static Spec preferences(Spec base,float radiusDp){
        return accessible(base,radiusDp,org.telegram.ox.OxMode.isReducedTransparency(),
                org.telegram.ox.OxMode.isIncreasedContrast(),org.telegram.ox.ui.motion.OxMotion.reduced());
    }

    /** Readability modifiers apply after every material variant has been selected. */
    static Spec accessible(Spec base,float radiusDp,boolean reducedTransparency,
                           boolean increasedContrast,boolean reducedMotion){
        return new Spec(base.kind,reducedTransparency?Math.max(24,base.blur):base.blur,
                Math.max(base.alpha,reducedTransparency?.88f:increasedContrast?.70f:0),
                reducedTransparency?0:base.strength,base.edge,
                increasedContrast?Math.max(1,base.border):base.border,
                reducedTransparency?Math.min(.08f,base.rim):base.rim,
                reducedMotion?0:base.elastic,radiusDp>=0?radiusDp:base.radius,base.layer);
    }

    /** Extra presentation tint must never reduce a readability modifier's opacity. */
    static float presentationAlpha(Spec spec){
        return Math.max(spec.alpha,Math.min(.62f,spec.alpha+.10f));
    }

    @NonNull
    private static Spec controlSpec(@NonNull Study study) {
        switch (study) {
            case B: return B_CONTROL;
            case C: return C_CONTROL;
            case A:
            default: return A_CONTROL;
        }
    }

    @NonNull
    /**
     * E-01：内容层也要玻璃。
     *
     * <p>原来这里硬编码 {@code Kind.STANDARD} + {@code rim=0}——内容层
     * 根本没有玻璃效果，也没有边缘高光。用户看到的「透明框框」就是
     * 这个：一个半透明填充 + 一圈描边，没有模糊、没有厚度、没有光。
     *
     * <p>现在改成 {@code Kind.GLASS} + {@code rim} 跟着套系走，和控件层
     * 用同一套三要素（模糊 20-30dp / 填充 8-15% / 边缘光）。
     *
     * <p>{@code strength} 保持 0：内容层不做折射（折射只给控件和呈现层，
     * 卡片大面积折射会晕）。
     */
    private static Spec contentSpec(@NonNull Study study) {
        float blur;
        float alpha;
        float rim;
        switch (study) {
            case B: blur = B_CONTENT_BLUR; alpha = B_CONTENT_ALPHA; rim = 0.22f; break;
            case C: blur = C_CONTENT_BLUR; alpha = C_CONTENT_ALPHA; rim = 0.28f; break;
            case A:
            default: blur = A_CONTENT_BLUR; alpha = A_CONTENT_ALPHA; rim = 0.24f; break;
        }
        return new Spec(Kind.GLASS, blur, alpha, 0f, 14f, 0.35f, rim, 0.08f, 20f);
    }

    /** 阅读区不透明度（终端、设置正文）。 */
    public static float readingAlpha(@NonNull Study study) {
        switch (study) {
            case B: return B_READING_ALPHA;
            case C: return C_READING_ALPHA;
            case A:
            default: return A_READING_ALPHA;
        }
    }

    /**
     * 应用材质到一个 View。
     *
     * @param view     目标
     * @param spec     参数
     * @param tint     着色，0 表示用皮肤 surface
     * @param border   描边色，0 表示用皮肤 border
     */
    public static void apply(@NonNull View view, @NonNull Spec spec,
                             int tint, int border) {
        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
        int fill = tint != 0 ? tint : page.color("surface", 0xFFFFFFFF);
        int line = border != 0 ? border : page.color("border", 0xFFEEEEEE);
        if(Build.VERSION.SDK_INT>=26)view.setDefaultFocusHighlightEnabled(
                spec.kind!=Kind.STANDARD&&spec.kind!=Kind.GLASS&&spec.kind!=Kind.CLEAR_GLASS);

        switch (spec.kind) {
            case NONE:
                view.setBackground(null);
                clearEffect(view);
                break;
            case SOLID:
                view.setBackground(solid(fill, line, px(view, spec.radius), px(view, spec.border)));
                clearEffect(view);
                break;
            case TONAL: {
                int accent = page.color("accent", 0xFFC8EF6A);
                view.setBackground(solid(accent, line, px(view, spec.radius), px(view, spec.border)));
                clearEffect(view);
                break;
            }
            case STANDARD:
            case GLASS:
            case CLEAR_GLASS:
            default:
                applyBlur(view, spec, fill, border);
                break;
        }
    }

    /** The drawable renders a distinct backdrop; it never filters the foreground View. */
    private static void applyBlur(@NonNull View view, @NonNull Spec spec,
                                  int tint, int border) {
        clearEffect(view);
        view.setBackground(new OxSurfaceDrawable(view, spec, tint, border));
        boolean glass = spec.kind == Kind.GLASS || spec.kind == Kind.CLEAR_GLASS;
        view.setElevation(glass ? px(view, 3) : 0);
        if (Build.VERSION.SDK_INT >= 28 && glass) {
            view.setOutlineAmbientShadowColor(0x26000000);
            view.setOutlineSpotShadowColor(0x33000000);
        }
    }

    static Spec clearSpec(float radiusDp) {
        return preferences(CLEAR,radiusDp);
    }

    public static boolean enabled() { return org.telegram.ox.OxMode.isModernMaterialEnabled(); }
    /** Update a continuously reshaping surface without replacing its backdrop drawable. */
    public static void cornerRadius(View view,float dp){
        Drawable background=view.getBackground();
        if(background instanceof OxSurfaceDrawable)((OxSurfaceDrawable)background).setCornerRadius(dp);
        else if(background instanceof GradientDrawable)((GradientDrawable)background).setCornerRadius(px(view,dp));
    }
    public static int background(boolean dark) { return dark ? 0xFF111315 : 0xFFF5F5F7; }

    public static int clampWallpaperStrength(int value) {
        return Math.max(0, Math.min(100, value));
    }

    /** Default: softened but recognizable wallpaper on reading pages. */
    public static int defaultWallpaperStrength(@NonNull String scene) {
        return 100;
    }

    public static float wallpaperReadingAlpha(int strength) {
        return 1f - clampWallpaperStrength(strength) / 100f;
    }

    public static float wallpaperBlur(@NonNull String scene) {
        if ("home".equals(scene)) return 0;
        if ("terminal".equals(scene)) return 20;
        return 16;
    }
    public static int surface(boolean dark) { return dark ? 0xFF292C30 : 0xFFFFFFFF; }
    public static int foreground(boolean dark) { return dark ? 0xFFF5F5F7 : 0xFF1D1D1F; }
    /** Legacy palettes may use saturated browns for neutral surfaces. Match roles, not hue. */
    public static boolean isNeutralSurface(int color) {
        ResolvedStyle page=SkinEngine.resolve("page",null,SkinEngine.STATE_DEFAULT,null);
        for(String role:new String[]{"background","surface","raised","surfaceRaised","surfaceSunken","accentSoft","warm"}) {
            int value=page.color(role,Integer.MIN_VALUE);
            if(value!=Integer.MIN_VALUE && (value&0xFFFFFF)==(color&0xFFFFFF))return true;
        }
        int r=(color>>16)&255,g=(color>>8)&255,b=color&255;
        int max=Math.max(r,Math.max(g,b)),min=Math.min(r,Math.min(g,b));
        return max<64 || max-min<max*.25f;
    }

    /** Choose the higher-contrast ink for opaque semantic fills, never for wallpaper text. */
    public static int legibleOn(int color) {
        double luminance = .2126 * linear((color >> 16) & 255)
                + .7152 * linear((color >> 8) & 255) + .0722 * linear(color & 255);
        return (luminance + .05) / .05 >= 1.05 / (luminance + .05)
                ? 0xFF000000 : 0xFFFFFFFF;
    }
    private static double linear(int channel) {
        double value=channel/255.0;
        return value<=.04045 ? value/12.92 : Math.pow((value+.055)/1.055,2.4);
    }

    public static int muted(boolean dark) { return dark ? 0xFFD0D2D6 : 0xFF51545B; }

    public static Spec settingsGroup(Study study) {
        return preferences(new Spec(Kind.STANDARD, study == Study.B ? 24 : 18,
                study == Study.B ? .42f : .36f, 0, 12, .35f, 0, .08f, 20),-1);
    }

    /**
     * 对一个纯背景 View 应用实时模糊。
     *
     * <p>这个 View 里不能有文字或图标，否则会被一起模糊。
     * 用法：卡片里放一个 match_parent 的背景子 View，
     * 对它调这个方法，内容放上层。
     */
    public static void applyBackgroundBlur(@NonNull View backgroundView, float blurDp) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && blurDp > 0) {
            try {
                RenderEffect effect = RenderEffect.createBlurEffect(
                        blurDp, blurDp, Shader.TileMode.CLAMP);
                backgroundView.setRenderEffect(effect);
            } catch (Throwable t) {
                org.telegram.ox.OxLog.w("OxMaterial", "实时模糊不可用", t);
            }
        } else {
            clearEffect(backgroundView);
        }
    }

    private static void clearEffect(@NonNull View view) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            try {
                view.setRenderEffect(null);
            } catch (Throwable t) {
                org.telegram.ox.OxLog.ignorable("OxMaterial", "清除模糊效果", t);
            }
        }
    }

    private static float px(View view, float dp) {
        return dp * view.getResources().getDisplayMetrics().density;
    }

    /** 实色背景。 */
    @NonNull
    private static Drawable solid(int fill, int border, float radiusDp, float borderDp) {
        GradientDrawable d = new GradientDrawable();
        d.setShape(GradientDrawable.RECTANGLE);
        d.setColor(fill);
        d.setCornerRadius(radiusDp);
        if (borderDp > 0) {
            d.setStroke(Math.max(1, Math.round(borderDp)), border);
        }
        return d;
    }

    /** 着色 + 描边层。 */
    @NonNull
    private static Drawable tinted(int tint, float alpha, int border,
                                   float radiusDp, float borderDp) {
        int a = Math.round(Math.max(0f, Math.min(1f, alpha)) * 255f);
        int argb = Color.argb(a, Color.red(tint), Color.green(tint), Color.blue(tint));

        GradientDrawable fill = new GradientDrawable();
        fill.setShape(GradientDrawable.RECTANGLE);
        fill.setColor(argb);
        fill.setCornerRadius(radiusDp);
        if (borderDp > 0) {
            // 描边本身也带透明度，跟 webui 的 border:0.35 对应
            int ba = Math.round(Math.max(0f, Math.min(1f, borderDp)) * 255f);
            int bc = Color.argb(ba, Color.red(border), Color.green(border), Color.blue(border));
            fill.setStroke(Math.max(1, Math.round(borderDp * 2f)), bc);
        }
        return fill;
    }

    // ══════════════════════════════════════════════════════
    // 降级
    // ══════════════════════════════════════════════════════

    /**
     * 预模糊一张位图。给 API 23–30 的降级用。
     *
     * <p>只在背景变化时算一次，不是每帧。
     */
    @NonNull
    public static Bitmap preblur(@NonNull Bitmap src, float radius) {
        if (radius <= 0) return src;
        try {
            int w = Math.max(1, (int) (src.getWidth() / Math.max(1, radius / 4)));
            int h = Math.max(1, (int) (src.getHeight() / Math.max(1, radius / 4)));
            Bitmap small = Bitmap.createScaledBitmap(src, w, h, true);
            Bitmap out = Bitmap.createBitmap(src.getWidth(), src.getHeight(),
                    Bitmap.Config.ARGB_8888);
            Canvas c = new Canvas(out);
            Paint p = new Paint(Paint.FILTER_BITMAP_FLAG);
            c.drawBitmap(small, null,
                    new android.graphics.Rect(0, 0, out.getWidth(), out.getHeight()), p);
            small.recycle();
            return out;
        } catch (Throwable t) {
            org.telegram.ox.OxLog.ignorable("OxMaterial", "预模糊失败，用原图", t);
            return src;
        }
    }

    /** 当前设备是否支持实时模糊。 */
    public static boolean supportsRealtimeBlur() {
        return Build.VERSION.SDK_INT >= Build.VERSION_CODES.S;
    }

    /** 描述，给验收用。 */
    @NonNull
    public static String describe() {
        return "API " + Build.VERSION.SDK_INT
                + "，实时模糊: " + (supportsRealtimeBlur() ? "支持" : "降级到预模糊");
    }
}
