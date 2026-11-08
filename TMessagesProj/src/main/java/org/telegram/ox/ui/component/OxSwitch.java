package org.telegram.ox.ui.component;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RectF;
import android.view.View;
import android.view.ViewGroup;

import androidx.annotation.NonNull;

import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.SkinEngine;

/**
 * 开关。{@code D1-组件规范.md} §8.1：轨道 52×32dp、圆角全圆、滑块 24dp。
 *
 * <p>自绘，不用 SwitchCompat，因为轨道色、滑块色、圆角都要从皮肤读。
 */
public class OxSwitch extends OxComponent {

    public static final String ID = "switch";

    /** 内部自绘 View。 */
    private static final class TrackView extends View {
        final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        final RectF rect = new RectF();
        int colorOn = OxDefaults.ACCENT;
        int colorOff = OxDefaults.TRACK_OFF;
        int thumb = OxDefaults.WHITE;
        float radiusPx = 0;
        float thumbRadiusPx = 0;
        boolean checked = false;

        TrackView(Context context) {
            super(context);
        }

        @Override
        protected void onDraw(Canvas canvas) {
            float w = getWidth();
            float h = getHeight();
            float r = radiusPx > 0 ? radiusPx : h / 2f;

            paint.setColor(checked ? colorOn : colorOff);
            rect.set(0, 0, w, h);
            canvas.drawRoundRect(rect, r, r, paint);

            float tr = thumbRadiusPx > 0 ? thumbRadiusPx : h / 2f - 4f;
            float cx = checked ? (w - r) : r;
            float cy = h / 2f;
            paint.setColor(thumb);
            canvas.drawCircle(cx, cy, tr, paint);
        }
    }

    @NonNull private final TrackView track;

    public OxSwitch(@NonNull Context context) {
        super(context, new TrackView(context));
        this.track = (TrackView) view;
        view.setClickable(true);
        view.setContentDescription("开关");
        view.setFocusable(true);
        view.setOnClickListener(v -> setChecked(!isChecked()));
        org.telegram.ox.ui.motion.OxMotion.press(view);
        applyCurrentStyle();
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
        if (track.checked == checked) return;
        track.checked = checked;
        setSelectedState(checked);
        track.invalidate();
    }

    @Override
    protected void applyStyle(@NonNull ResolvedStyle s) {
        track.colorOn = color(s, "trackOn", OxDefaults.ACCENT);
        track.colorOff = color(s, "trackOff", OxDefaults.TRACK_OFF);
        track.thumb = color(s, "thumb", OxDefaults.WHITE);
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
