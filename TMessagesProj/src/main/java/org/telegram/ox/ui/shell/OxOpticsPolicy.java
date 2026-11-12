package org.telegram.ox.ui.shell;

import android.content.Context;
import android.os.Build;
import android.os.PowerManager;
import android.view.WindowManager;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.OxMode;
import org.telegram.ox.perf.OxPerformanceProfile;

/**
 * Q4 / M7.1 / M2.13 / R13：性能四档与系统模糊能力和现代材质光学管线的统一联动策略。
 *
 * <ul>
 *   <li><b>省电（saver）</b>：回退预模糊静态采样平面（{@code drawPlane}），停用每帧 {@code RenderNode} 实时模糊、
 *       AGSL 折射着色器与持续性装饰特效，同时完整保留透明胶囊与卡片布局（不变回另一套 UE）。</li>
 *   <li><b>均衡（balanced，默认）</b>：局部实时 {@code RenderEffect} 模糊 + 基础单次边缘折射，关闭多重追踪（trace=0）。</li>
 *   <li><b>性能（performance）</b>：开启完整实时模糊、AGSL 折射与菲涅耳高光合成。</li>
 *   <li><b>极速（extreme）</b>：在性能档基础上默认开启多重光学追踪（trace=1）。</li>
 * </ul>
 */
public final class OxOpticsPolicy {

    private OxOpticsPolicy() {}

    /** 当前实际生效的性能档位（锁档优先）。 */
    @NonNull
    public static String effectiveTier() {
        String locked = OxMode.perfTierLocked();
        if (!locked.isEmpty() && OxPerformanceProfile.isValidTier(locked)) {
            return locked;
        }
        return OxMode.perfTier();
    }

    /** 中文档位名（供设置界面与降档轻提示展示）。 */
    @NonNull
    public static String tierLabel(@Nullable String tier) {
        if (OxPerformanceProfile.TIER_SAVER.equals(tier)) return "省电（静态采样）";
        if (OxPerformanceProfile.TIER_PERFORMANCE.equals(tier)) return "性能（完整折射）";
        if (OxPerformanceProfile.TIER_EXTREME.equals(tier)) return "极速（高精追踪）";
        return "均衡（局部实时）";
    }

    /**
     * 核验系统级模糊/省电限制（Android 12+ WindowManager.isCrossWindowBlurEnabled 与系统省电模式）。
     */
    public static boolean isSystemBlurRestricted(@Nullable Context context) {
        if (context == null) return false;
        try {
            if (Build.VERSION.SDK_INT >= 31) {
                WindowManager wm = (WindowManager) context.getSystemService(Context.WINDOW_SERVICE);
                if (wm != null && !wm.isCrossWindowBlurEnabled()) {
                    return true;
                }
            }
            // 若用户未手动锁定高性能档，且系统开启了全局省电模式，则自动跟随回退省电采样
            if (OxMode.perfTierLocked().isEmpty()) {
                PowerManager pm = (PowerManager) context.getSystemService(Context.POWER_SERVICE);
                if (pm != null && pm.isPowerSaveMode()) {
                    return true;
                }
            }
        } catch (Throwable ignored) { }
        return false;
    }

    /** 是否允许使用 RenderNode 局部实时背景模糊（省电档、减少透明或系统禁模糊时回退预模糊静态采样）。 */
    public static boolean allowLiveBackdropBlur(@Nullable Context context) {
        if (!OxMode.isModernMaterialEnabled()) return false;
        if (OxMode.isReducedTransparency()) return false;
        String tier = effectiveTier();
        if (OxPerformanceProfile.TIER_SAVER.equals(tier)) return false;
        return !isSystemBlurRestricted(context);
    }

    /**
     * 该层是否属于「大面积表面」。
     *
     * <p>内容卡片、菜单/弹层、容器条与拖起卡片覆盖整块区域；按钮、输入框、子控件只是局部小块。
     */
    public static boolean isLargeSurface(@NonNull OxMaterial.Layer layer) {
        switch (layer) {
            case CONTROL:
            case CHILD:
            case DEMO:
                return false;
            default:
                return true;
        }
    }

    /**
     * 大面积表面是否也允许实时模糊。
     *
     * <p>均衡档只给局部控件做实时模糊，大面积表面回退预模糊静态采样（观感一致、开销更稳）；
     * 性能与极速档才把实时模糊铺满整块面板——这正是「均衡局部、性能允许更多区域」的落点。
     */
    public static boolean allowLiveBlurForLargeSurface(@Nullable Context context) {
        if (!allowLiveBackdropBlur(context)) return false;
        String tier = effectiveTier();
        return OxPerformanceProfile.TIER_PERFORMANCE.equals(tier)
                || OxPerformanceProfile.TIER_EXTREME.equals(tier);
    }

    /** 按层判断实时模糊是否启用。 */
    public static boolean allowLiveBackdropBlur(@Nullable Context context,
                                                @NonNull OxMaterial.Layer layer) {
        if (!allowLiveBackdropBlur(context)) return false;
        return !isLargeSurface(layer) || allowLiveBlurForLargeSurface(context);
    }

    /** 是否允许运行 AGSL 实时折射着色器（API 33+，省电档或折射开关关闭时停用）。 */
    public static boolean allowRealtimeRefraction(@Nullable Context context) {
        if (!allowLiveBackdropBlur(context)) return false;
        if (!OxMode.isMaterialRefractionEnabled()) return false;
        String tier = effectiveTier();
        return !OxPerformanceProfile.TIER_SAVER.equals(tier);
    }

    /** 是否启用多重折射光学追踪（trace=1：用户显式开高精度折射，或处于极速档）。 */
    public static boolean allowRaymarchTrace(@Nullable Context context) {
        if (!allowRealtimeRefraction(context)) return false;
        if (OxMode.isHighQualityOptics()) return true;
        return OxPerformanceProfile.TIER_EXTREME.equals(effectiveTier());
    }

    /** 是否允许持续重绘类装饰特效（省电档自动停绘为静帧，不白耗电量）。 */
    public static boolean allowContinuousEffects() {
        return !OxPerformanceProfile.TIER_SAVER.equals(effectiveTier());
    }

    /** 拼入 OxSurfaceDrawable 缓存签名：档位或开关变化后下一帧立即重建着色器链，无需重建页面。 */
    @NonNull
    public static String signatureToken(@Nullable Context context) {
        return effectiveTier()
                + "/" + allowLiveBackdropBlur(context)
                + "/" + allowLiveBlurForLargeSurface(context)
                + "/" + allowRealtimeRefraction(context)
                + "/" + allowRaymarchTrace(context)
                + "/" + OxMode.isReducedTransparency()
                + "/" + OxMode.isIncreasedContrast();
    }
}
