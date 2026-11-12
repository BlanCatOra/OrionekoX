package org.telegram.ox.ui.component;

import android.animation.ValueAnimator;
import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.RectF;
import android.view.View;
import android.view.ViewGroup;
import android.view.accessibility.AccessibilityNodeInfo;
import android.view.animation.OvershootInterpolator;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.OxMode;
import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.SkinEngine;

/**
 * M1.2 / D02：全应用唯一的开关组件（Apple Liquid Glass 轨道与滑块弹性动画、浅色高辨识描边与禁用态）。
 *
 * <p>轨道 52×32dp、全圆角胶囊、滑块 24dp；支持滑块连续平滑过渡、系统减少动态即时到位、
 * 禁用态视觉/语义区分及 {@link OnCheckedChangeListener} 回调。
 */
public class OxSwitch extends OxComponent {

    public static final String ID = "switch";
    private static final long ANIM_MS = 190L;

    /** 状态变化回调。 */
    public interface OnCheckedChangeListener {
        void onCheckedChanged(boolean checked);
    }

    /** 内部自绘轨道与弹性滑块视图（同时供 OxRows.Switch 复用同一渲染内核）。 */
    public static final class TrackView extends View {
        final Paint fillPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        final Paint strokePaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        final Paint thumbPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        final Paint shadowPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        final RectF rect = new RectF();

        int colorOn = OxDefaults.ACCENT;
        int colorOff = OxDefaults.TRACK_OFF;
        int strokeOff = 0x558A9188;
        int thumb = OxDefaults.WHITE;
        float radiusPx = 0;
        float thumbRadiusPx = 0;
        boolean checked = false;
        float progress = 0f;
        @Nullable ValueAnimator animator;

        public TrackView(Context context) {
            super(context);
            fillPaint.setStyle(Paint.Style.FILL);
            strokePaint.setStyle(Paint.Style.STROKE);
            strokePaint.setStrokeWidth(Math.max(1f,
                    context.getResources().getDisplayMetrics().density));
            thumbPaint.setStyle(Paint.Style.FILL);
            shadowPaint.setStyle(Paint.Style.FILL);
            shadowPaint.setColor(0x26000000);
            setAccessibilityDelegate(new AccessibilityDelegate() {
                @Override
                public void onInitializeAccessibilityNodeInfo(
                        @NonNull View host, @NonNull AccessibilityNodeInfo info) {
                    super.onInitializeAccessibilityNodeInfo(host, info);
                    info.setCheckable(true);
                    info.setChecked(checked);
                    info.setEnabled(host.isEnabled());
                    info.setClassName("android.widget.Switch");
                }
            });
        }

        public void applyThemeDefaults() {
            boolean dark = SkinEngine.isDark();
            ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
            colorOn = page.color("accent", 0xFFC8EF6A);
            if (dark) {
                colorOff = 0x33FFFFFF;
                strokeOff = 0x40FFFFFF;
                thumb = checked ? page.color("accentOn", 0xFF141815) : 0xFFF4F6F5;
            } else {
                // M1.2：浅色背景下未开启轨道使用清晰灰米底 + 中度描边，杜绝与浅底融成一片
                colorOff = 0xFFD5D2C6;
                strokeOff = 0xFF8C938A;
                thumb = 0xFFFFFFFF;
            }
            invalidate();
        }

        public void setCheckedState(boolean next, boolean animate) {
            boolean changed = (this.checked != next);
            this.checked = next;
            if (animator != null) {
                animator.cancel();
                animator = null;
            }
            float target = next ? 1f : 0f;
            if (!animate || !changed || OxMode.isReducedMotion() || !isAttachedToWindow()) {
                progress = target;
                invalidate();
                return;
            }
            animator = ValueAnimator.ofFloat(progress, target);
            animator.setDuration(ANIM_MS);
            animator.setInterpolator(new OvershootInterpolator(0.85f));
            animator.addUpdateListener(a -> {
                progress = Math.max(0f, Math.min(1.06f, (float) a.getAnimatedValue()));
                invalidate();
            });
            animator.start();
        }

        @Override
        protected void onDetachedFromWindow() {
            if (animator != null) {
                animator.cancel();
                animator = null;
            }
            progress = checked ? 1f : 0f;
            super.onDetachedFromWindow();
        }

        @Override
        protected void onDraw(Canvas canvas) {
            float w = getWidth();
            float h = getHeight();
            if (w <= 0 || h <= 0) return;

            boolean enabled = isEnabled();
            int saveCount = canvas.save();
            if (!enabled) {
                canvas.saveLayerAlpha(0, 0, w, h, 108);
            }

            float clamped = Math.max(0f, Math.min(1f, progress));
            float r = radiusPx > 0 ? radiusPx : h / 2f;
            float inset = strokePaint.getStrokeWidth() * 0.5f;

            fillPaint.setColor(blendColor(colorOff, colorOn, clamped));
            rect.set(inset, inset, w - inset, h - inset);
            canvas.drawRoundRect(rect, r, r, fillPaint);

            if (clamped < 0.95f) {
                int stAlpha = Math.round(Color.alpha(strokeOff) * (1f - clamped));
                strokePaint.setColor((stAlpha << 24) | (strokeOff & 0x00FFFFFF));
                canvas.drawRoundRect(rect, r, r, strokePaint);
            }

            float density = getResources().getDisplayMetrics().density;
            float tr = thumbRadiusPx > 0 ? thumbRadiusPx : Math.max(4f, h / 2f - 4f * density);
            float minCx = h / 2f;
            float maxCx = Math.max(minCx, w - h / 2f);
            float cx = minCx + (maxCx - minCx) * progress;
            float cy = h / 2f;

            canvas.drawCircle(cx, cy + density, tr, shadowPaint);
            thumbPaint.setColor(thumb);
            canvas.drawCircle(cx, cy, tr, thumbPaint);

            canvas.restoreToCount(saveCount);
        }

        private static int blendColor(int a, int b, float t) {
            int aa = Math.round(Color.alpha(a) * (1f - t) + Color.alpha(b) * t);
            int rr = Math.round(Color.red(a) * (1f - t) + Color.red(b) * t);
            int gg = Math.round(Color.green(a) * (1f - t) + Color.green(b) * t);
            int bb = Math.round(Color.blue(a) * (1f - t) + Color.blue(b) * t);
            return Color.argb(aa, rr, gg, bb);
        }
    }

    @NonNull private final TrackView track;
    @Nullable private OnCheckedChangeListener listener;

    public OxSwitch(@NonNull Context context) {
        super(context, new TrackView(context));
        this.track = (TrackView) view;
        view.setClickable(true);
        view.setContentDescription("开关");
        view.setFocusable(true);
        view.setOnClickListener(v -> {
            if (!view.isEnabled()) return;
            boolean next = !isChecked();
            setChecked(next, true);
            if (listener != null) listener.onCheckedChanged(next);
        });
        org.telegram.ox.ui.motion.OxMotion.press(view);
        applyCurrentStyle();
    }

    public void setOnCheckedChangeListener(@Nullable OnCheckedChangeListener l) {
        this.listener = l;
    }

    public void setEnabled(boolean enabled) {
        view.setEnabled(enabled);
        view.setClickable(enabled);
        view.setFocusable(enabled);
        track.invalidate();
    }

    public boolean isEnabled() {
        return view.isEnabled();
    }

    @NonNull
    @Override
    public String componentId() {
        return ID;
    }

    public boolean isChecked() {
        return track.checked;
    }

    public void setChecked(boolean checked) {
        setChecked(checked, true);
    }

    public void setChecked(boolean checked, boolean animate) {
        track.setCheckedState(checked, animate);
        track.applyThemeDefaults();
        setSelectedState(checked);
    }

    @Override
    protected void applyStyle(@NonNull ResolvedStyle s) {
        track.applyThemeDefaults();
        track.colorOn = color(s, "trackOn", track.colorOn);
        track.radiusPx = dp(dimen(s, "radius", OxDefaults.SWITCH_RADIUS));
        track.thumbRadiusPx = dp(dimen(s, "thumbRadius", OxDefaults.SWITCH_THUMB_RADIUS));

        int w = dp(dimen(s, "width", OxDefaults.SWITCH_WIDTH));
        int h = dp(dimen(s, "height", OxDefaults.SWITCH_HEIGHT));
        ViewGroup.LayoutParams lp = view.getLayoutParams();
        if (lp != null) {
            lp.width = w;
            lp.height = h;
            view.setLayoutParams(lp);
        } else {
            view.setMinimumWidth(w);
            view.setMinimumHeight(h);
        }
        track.invalidate();
    }
}
