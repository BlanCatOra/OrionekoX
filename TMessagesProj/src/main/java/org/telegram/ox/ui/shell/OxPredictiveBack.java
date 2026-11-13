package org.telegram.ox.ui.shell;

import android.app.Activity;
import android.os.Build;
import android.view.View;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/**
 * M2.11：预测性返回。
 *
 * <p>目标系统与 API（已核验）：`targetSdk 36` + Manifest `enableOnBackInvokedCallback="true"`，
 * 因此系统返回手势走 {@code OnBackInvokedDispatcher}，不再以 {@code onBackPressed()} 为主入口。
 * Android 13（API 33）起提供 {@code OnBackAnimationCallback}：`onBackStarted` /
 * `onBackProgressed` / `onBackCancelled` / `onBackInvoked`。
 *
 * <p>做法：
 * <ul>
 *   <li>提交与否只由系统回调决定——收到 {@code onBackInvoked} 才 finish，不用「滑动超过某个比例」这类自设阈值；</li>
 *   <li>`onBackProgressed` 给出 0..1 的进度，按进度平移/缩放当前页面，松手回滑时
 *       {@code onBackCancelled} 复位，位置与输入都恢复；</li>
 *   <li>API 33 以下不注册，沿用 {@code onBackPressed()} 回退路径，行为不变。</li>
 * </ul>
 *
 * <p>页面若自己接管返回（聊天、引导、裁剪等），由基类跳过注册，避免两套回调互相覆盖。
 */
public final class OxPredictiveBack {

    /** 拖动到 100% 时页面横向位移占屏宽的比例。保守取值，避免整页飞出。 */
    public static final float MAX_TRANSLATION_FRACTION = 0.12f;
    /** 进度 0→1 时页面的最小缩放。 */
    public static final float MIN_SCALE = 0.96f;
    /** 进度 0→1 时页面的最小透明度。 */
    public static final float MIN_ALPHA = 0.85f;

    @NonNull private final Activity activity;
    @Nullable private final View target;
    @NonNull private final Runnable onCommit;
    @Nullable private Object callback;

    private OxPredictiveBack(@NonNull Activity activity, @Nullable View target,
                             @NonNull Runnable onCommit) {
        this.activity = activity;
        this.target = target;
        this.onCommit = onCommit;
    }

    /**
     * 给页面挂上预测性返回。
     *
     * <p>API 33 以下直接返回空壳（不注册），提交仍走原有的 onBackPressed 路径。
     */
    @NonNull
    public static OxPredictiveBack attach(@NonNull Activity activity, @Nullable View target,
                                          @NonNull Runnable onCommit) {
        OxPredictiveBack handler = new OxPredictiveBack(activity, target, onCommit);
        if (Build.VERSION.SDK_INT >= 33) {
            handler.callback = new Impl33(handler).register();
        }
        return handler;
    }

    /** 取消注册；页面销毁时调用。 */
    public void detach() {
        if (Build.VERSION.SDK_INT >= 33 && callback != null) {
            try {
                activity.getOnBackInvokedDispatcher()
                        .unregisterOnBackInvokedCallback(
                                (android.window.OnBackInvokedCallback) callback);
            } catch (Throwable ignored) {
            }
            callback = null;
        }
    }

    // ------------------------------------------------------------------
    // 进度换算（纯函数，可单测）
    // ------------------------------------------------------------------

    public static float clampProgress(float progress) {
        if (progress < 0f) return 0f;
        if (progress > 1f) return 1f;
        return progress;
    }

    /** 进度对应的横向位移（px，向右为正）。 */
    public static float translationFor(float progress, int width) {
        return clampProgress(progress) * width * MAX_TRANSLATION_FRACTION;
    }

    /** 进度对应的缩放：1.0 → {@link #MIN_SCALE}，无回弹。 */
    public static float scaleFor(float progress) {
        return 1f - clampProgress(progress) * (1f - MIN_SCALE);
    }

    /** 进度对应的透明度：1.0 → {@link #MIN_ALPHA}。 */
    public static float alphaFor(float progress) {
        return 1f - clampProgress(progress) * (1f - MIN_ALPHA);
    }

    // ------------------------------------------------------------------
    // API 33 实现（只在 SDK >= 33 时加载）
    // ------------------------------------------------------------------

    private void applyProgress(float progress) {
        if (target == null) return;
        target.setTranslationX(translationFor(progress, target.getWidth()));
        target.setScaleX(scaleFor(progress));
        target.setScaleY(scaleFor(progress));
        target.setAlpha(alphaFor(progress));
    }

    private void reset() {
        if (target == null) return;
        if (org.telegram.ox.ui.motion.OxMotion.reduced()) {
            // 减少动态：直接回到原位，不播复位动画。
            target.setTranslationX(0f);
            target.setScaleX(1f);
            target.setScaleY(1f);
            target.setAlpha(1f);
            return;
        }
        target.animate().translationX(0f).scaleX(1f).scaleY(1f).alpha(1f)
                .setDuration(org.telegram.ox.ui.motion.OxMotion.MICRO_MS).start();
    }

    private void commit() {
        reset();
        onCommit.run();
    }

    private static final class Impl33 implements android.window.OnBackAnimationCallback {
        @NonNull private final OxPredictiveBack owner;

        Impl33(@NonNull OxPredictiveBack owner) {
            this.owner = owner;
        }

        @NonNull
        android.window.OnBackAnimationCallback register() {
            try {
                owner.activity.getOnBackInvokedDispatcher().registerOnBackInvokedCallback(
                        android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT, this);
            } catch (Throwable ignored) {
            }
            return this;
        }

        @Override
        public void onBackStarted(@NonNull android.window.BackEvent backEvent) {
            // 从 0 起步；不在这里播放任何「已确认返回」的效果。
        }

        @Override
        public void onBackProgressed(@NonNull android.window.BackEvent backEvent) {
            owner.applyProgress(backEvent.getProgress());
        }

        @Override
        public void onBackCancelled() {
            owner.reset();
        }

        @Override
        public void onBackInvoked() {
            owner.commit();
        }
    }
}
