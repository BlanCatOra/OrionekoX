package org.telegram.ox.ui.icon;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.ColorFilter;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.PixelFormat;
import android.graphics.Rect;
import android.graphics.RectF;
import android.graphics.drawable.Drawable;

import androidx.annotation.ColorInt;
import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/**
 * 一个图标一件事：语义名 → 矢量图形。
 *
 * <p>设计原则（{@code D1-设计系统.md} §6）：
 * <ul>
 *   <li>线宽统一 1.75dp，视觉重心一致</li>
 *   <li>24×24 视口，内容留 2dp 边距</li>
 *   <li>全部矢量自绘，不引第三方图标库，不依赖 emoji</li>
 *   <li>颜色由调用方给，图标本身不着色</li>
 * </ul>
 *
 * <p>为什么不用 emoji：旧 OxUI 用 Unicode 字形当图标（⚙ ☰ ◐ ❯），
 * 跨设备渲染不一致，且无法控制线宽和视觉重心。B3 全部换成矢量。
 */
public final class OxIconDrawable extends Drawable {

    /** 视口尺寸。 */
    public static final int VIEWPORT = 24;
    /** 内容边距。 */
    public static final float INSET = 2f;
    /** 线宽。 */
    public static final float STROKE = 1.75f;

    @NonNull private final OxIcons.Glyph glyph;
    @NonNull private final Paint stroke = new Paint(Paint.ANTI_ALIAS_FLAG);
    @NonNull private final Paint fill = new Paint(Paint.ANTI_ALIAS_FLAG);
    @NonNull private final RectF tmp = new RectF();

    private int tint = Color.BLACK;
    private float scale = 1f;

    public OxIconDrawable(@NonNull OxIcons.Glyph glyph) {
        this.glyph = glyph;
        stroke.setStyle(Paint.Style.STROKE);
        stroke.setStrokeWidth(STROKE);
        stroke.setStrokeCap(Paint.Cap.ROUND);
        stroke.setStrokeJoin(Paint.Join.ROUND);
        fill.setStyle(Paint.Style.FILL);
    }

    /** 设置颜色。 */
    @NonNull
    public OxIconDrawable tint(@ColorInt int color) {
        this.tint = color;
        invalidateSelf();
        return this;
    }

    /** 设置缩放，1.0 是标准尺寸。 */
    @NonNull
    public OxIconDrawable scale(float s) {
        this.scale = s;
        invalidateSelf();
        return this;
    }

    @NonNull
    public OxIcons.Glyph glyph() {
        return glyph;
    }

    @Override
    public void draw(@NonNull Canvas canvas) {
        Rect b = getBounds();
        if (b.isEmpty()) return;

        float side = Math.min(b.width(), b.height()) * scale;
        float ox = b.left + (b.width() - side) / 2f;
        float oy = b.top + (b.height() - side) / 2f;
        float unit = side / VIEWPORT;

        stroke.setColor(tint);
        fill.setColor(tint);
        // 线宽用视口单位，canvas.scale 会统一放大。若在这里也乘 unit 就是双重缩放，
        // 实测会从 1.75 变成 21px，所有图形糊成实心块。
        stroke.setStrokeWidth(STROKE);

        canvas.save();
        canvas.translate(ox, oy);
        canvas.scale(unit, unit);
        glyph.draw(canvas, stroke, fill, tmp);
        canvas.restore();
    }

    @Override
    public void setAlpha(int alpha) {
        stroke.setAlpha(alpha);
        fill.setAlpha(alpha);
        invalidateSelf();
    }

    @Override
    public void setColorFilter(@Nullable ColorFilter cf) {
        stroke.setColorFilter(cf);
        fill.setColorFilter(cf);
        invalidateSelf();
    }

    @Override
    public int getOpacity() {
        return PixelFormat.TRANSLUCENT;
    }

    @Override
    public int getIntrinsicWidth() {
        return (int) (VIEWPORT * 3);
    }

    @Override
    public int getIntrinsicHeight() {
        return (int) (VIEWPORT * 3);
    }

    /** 从 Context 造一个。 */
    @NonNull
    public static OxIconDrawable of(@NonNull Context context, @NonNull String semanticName) {
        return new OxIconDrawable(OxIcons.get(semanticName));
    }
}
