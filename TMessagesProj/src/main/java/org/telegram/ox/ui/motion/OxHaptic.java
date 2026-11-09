package org.telegram.ox.ui.motion;

import android.content.Context;
import android.os.Build;
import android.os.VibrationEffect;
import android.os.Vibrator;
import android.view.HapticFeedbackConstants;
import android.view.View;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/**
 * 全局触感。
 *
 * <p>Q02 / Q05 要求：全局触感入口覆盖点击、选择、步进和拖放；关闭时不产生
 * 多余震动；步进有适量触感、连续滑动不产生过密震动；支持跟随系统和可调强度。
 *
 * <p>原来只有首页拖拽自己调了三次 {@code performHapticFeedback}，别处都没有，
 * 也没有任何开关——用户想关关不掉，想调强度没地方调。
 *
 * <p>四类动作分开，因为它们的语义不同：
 * <ul>
 *   <li>{@link Kind#TAP} 点击：轻，短</li>
 *   <li>{@link Kind#SELECT} 选择：比点击稍重，表示「选中了」</li>
 *   <li>{@link Kind#STEP} 步进：极轻的刻度感，连续滑动时要做节流</li>
 *   <li>{@link Kind#DRAG} 拖放：拖起和落下各一次，中间不震</li>
 * </ul>
 *
 * <p>「跟随系统」是默认：读系统设置里的触感开关，用户关了就不震。
 */
public final class OxHaptic {

    /** 触感动作类型。 */
    public enum Kind {
        /** 点击。 */
        TAP,
        /** 选择（选中某一项）。 */
        SELECT,
        /** 数值步进。 */
        STEP,
        /** 拖放：拖起。 */
        DRAG_START,
        /** 拖放：落下。 */
        DRAG_END
    }

    /** 强度档位。 */
    public static final int LEVEL_SYSTEM = -1;
    public static final int LEVEL_OFF = 0;
    public static final int LEVEL_LIGHT = 1;
    public static final int LEVEL_MEDIUM = 2;
    public static final int LEVEL_STRONG = 3;

    /** 步进节流：连续滑动时两次震动的最小间隔。 */
    private static final long STEP_MIN_INTERVAL_MS = 60;
    private static long lastStepAt;

    private OxHaptic() {
    }

    /**
     * 当前是否应该震动。
     *
     * <p>三个条件同时满足：用户没关、系统没关、设备有震动器。
     */
    public static boolean enabled(@NonNull Context ctx) {
        int level = org.telegram.ox.OxMode.getHapticLevel();
        if (level == LEVEL_OFF) return false;
        if (level == LEVEL_SYSTEM && !systemHapticsOn(ctx)) return false;
        return hasVibrator(ctx);
    }

    /**
     * 触发一次触感。
     *
     * <p>关闭时直接返回，不产生任何震动——这是 Q05 明确要求的「关闭时不产生
     * 多余震动」。步进类做节流，连续滑动不会震成一片。
     */
    public static void play(@NonNull Context ctx, @NonNull Kind kind) {
        if (!enabled(ctx)) return;
        if (kind == Kind.STEP) {
            long now = System.currentTimeMillis();
            if (now - lastStepAt < STEP_MIN_INTERVAL_MS) return;
            lastStepAt = now;
        }
        int level = resolveLevel(ctx);
        try {
            Vibrator v = (Vibrator) ctx.getSystemService(Context.VIBRATOR_SERVICE);
            if (v == null || !v.hasVibrator()) return;
            if (Build.VERSION.SDK_INT >= 26) {
                VibrationEffect effect = effectFor(kind, level);
                if (effect != null) v.vibrate(effect);
            } else {
                v.vibrate(durationFor(kind, level));
            }
        } catch (Throwable t) {
            org.telegram.ox.OxLog.ignorable("OxHaptic", "触感失败", t);
        }
    }

    /** 给 View 用的版本：走系统触感反馈，尊重系统设置。 */
    public static void play(@Nullable View v, @NonNull Kind kind) {
        if (v == null) return;
        Context ctx = v.getContext();
        if (!enabled(ctx)) return;
        if (kind == Kind.STEP) {
            long now = System.currentTimeMillis();
            if (now - lastStepAt < STEP_MIN_INTERVAL_MS) return;
            lastStepAt = now;
        }
        int constant = constantFor(kind);
        try {
            v.performHapticFeedback(constant);
        } catch (Throwable t) {
            org.telegram.ox.OxLog.ignorable("OxHaptic", "View 触感失败", t);
        }
    }

    /** 动作 → 系统触感常量。 */
    private static int constantFor(@NonNull Kind kind) {
        switch (kind) {
            case SELECT:
                return HapticFeedbackConstants.CONTEXT_CLICK;
            case STEP:
                return HapticFeedbackConstants.CLOCK_TICK;
            case DRAG_START:
                return HapticFeedbackConstants.LONG_PRESS;
            case DRAG_END:
                return HapticFeedbackConstants.CLOCK_TICK;
            case TAP:
            default:
                return HapticFeedbackConstants.VIRTUAL_KEY;
        }
    }

    /** 实际生效的强度：跟随系统时按中等处理。 */
    private static int resolveLevel(@NonNull Context ctx) {
        int level = org.telegram.ox.OxMode.getHapticLevel();
        if (level == LEVEL_SYSTEM) return LEVEL_MEDIUM;
        return level;
    }

    /** 按动作和强度生成震动效果。 */
    @Nullable
    private static VibrationEffect effectFor(@NonNull Kind kind, int level) {
        if (Build.VERSION.SDK_INT < 26) return null;
        int amp = amplitudeFor(level);
        switch (kind) {
            case TAP:
                return VibrationEffect.createOneShot(12, amp);
            case SELECT:
                return VibrationEffect.createOneShot(18, amp);
            case STEP:
                return VibrationEffect.createOneShot(8, Math.max(1, amp - 40));
            case DRAG_START:
                return VibrationEffect.createOneShot(24, amp);
            case DRAG_END:
                return VibrationEffect.createOneShot(14, amp);
            default:
                return VibrationEffect.createOneShot(12, amp);
        }
    }

    /** 强度 → 振幅（1–255）。 */
    private static int amplitudeFor(int level) {
        switch (level) {
            case LEVEL_LIGHT:
                return 60;
            case LEVEL_STRONG:
                return 255;
            case LEVEL_MEDIUM:
            default:
                return 140;
        }
    }

    /** 旧系统的时长（毫秒）。 */
    private static long durationFor(@NonNull Kind kind, int level) {
        long base;
        switch (kind) {
            case STEP:
                base = 8;
                break;
            case TAP:
                base = 12;
                break;
            case DRAG_END:
                base = 14;
                break;
            case SELECT:
                base = 18;
                break;
            case DRAG_START:
                base = 24;
                break;
            default:
                base = 12;
                break;
        }
        return level == LEVEL_LIGHT ? Math.max(5, base - 4) : base;
    }

    /** 设备有没有震动器。 */
    private static boolean hasVibrator(@NonNull Context ctx) {
        try {
            Vibrator v = (Vibrator) ctx.getSystemService(Context.VIBRATOR_SERVICE);
            return v != null && v.hasVibrator();
        } catch (Throwable t) {
            return false;
        }
    }

    /**
     * 系统触感是否开启。
     *
     * <p>读 {@code Settings.System.HAPTIC_FEEDBACK_ENABLED}。读不到时按开启
     * 处理——大多数设备默认开，读不到多半是权限问题，不该因此静默失效。
     */
    private static boolean systemHapticsOn(@NonNull Context ctx) {
        try {
            return android.provider.Settings.System.getInt(
                    ctx.getContentResolver(),
                    android.provider.Settings.System.HAPTIC_FEEDBACK_ENABLED, 1) != 0;
        } catch (Throwable t) {
            return true;
        }
    }
}
