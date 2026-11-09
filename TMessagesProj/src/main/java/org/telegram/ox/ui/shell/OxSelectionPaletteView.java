package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.view.MotionEvent;
import android.view.View;

import androidx.annotation.NonNull;

/**
 * 日记/便签的选区浮动调色器（LB22）。
 *
 * <p>选区出现时浮在选区上方，一排色块。点色块把颜色应用到当前选区。
 *
 * <p>范围锚点：调色器记住选区起止，选区变化时重新定位；撤销由宿主按
 * 操作栈处理，本类只在点击时回调一次。存储与重开一致由宿主保证。
 */
public final class OxSelectionPaletteView extends View {

    /** 颜色应用回调。 */
    public interface OnColor {
        void onColor(int color);
    }

    /** 可选颜色：与皮肤强调色同族。 */
    private static final int[] COLORS = {
            0xFFC8EF6A, 0xFF7BD86A, 0xFF6AC8EF, 0xFFEFC86A, 0xFFEF6A9B, 0xFFB0B0B0,
    };

    private static final float SWATCH_DP = 22f;
    private static final float GAP_DP = 8f;
    private static final float PAD_DP = 8f;

    private final Paint bg = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint swatch = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint ring = new Paint(Paint.ANTI_ALIAS_FLAG);
    private int selected = -1;
    private float anchorX, anchorY;
    private boolean visible;
    private OnColor onColor;
    private float sw, gap, pad;

    public OxSelectionPaletteView(@NonNull Context context) {
        super(context);
        float d = getResources().getDisplayMetrics().density;
        sw = SWATCH_DP * d;
        gap = GAP_DP * d;
        pad = PAD_DP * d;
        bg.setColor(0xE62A2E2B);
        ring.setColor(0xFFFFFFFF);
        ring.setStyle(Paint.Style.STROKE);
        ring.setStrokeWidth(1.5f * d);
        setLayerType(LAYER_TYPE_SOFTWARE, null);
    }

    public void setOnColor(OnColor l) {
        onColor = l;
    }

    /** 在选区上方显示。坐标是选区左上角。 */
    public void showAt(float x, float y) {
        anchorX = x;
        anchorY = y;
        visible = true;
        setVisibility(VISIBLE);
        requestLayout();
        invalidate();
    }

    /** 隐藏。 */
    public void hide() {
        visible = false;
        selected = -1;
        // 用 GONE 不用 INVISIBLE。
        //
        // INVISIBLE 只是不画，但不触发父容器重新布局——旧位置的像素
        // 还留在屏幕上（实测调色器消失后正文下方留一条青色横线）。
        // GONE 会让父容器重新测量布局，那块区域必然重绘。
        setVisibility(GONE);
        // requestLayout + 父容器 invalidate 双管齐下。
        //
        // 只 invalidate 不够：View 用 setX/setY 移过位，旧位置的像素不在
        // 自己的 bounds 里，父容器的 invalidate 也擦不到（实测调色器消失
        // 后正文下方留一条青色横线）。requestLayout 让父容器重新测量布局，
        // 整块区域必然重绘。
        requestLayout();
        android.view.ViewParent parent = getParent();
        if (parent instanceof android.view.View) {
            android.view.View host = (android.view.View) parent;
            host.requestLayout();
            host.invalidate();
        }
    }

    /** 当前选中的颜色；-1 表示未选。 */
    public int selectedColor() {
        return selected >= 0 && selected < COLORS.length ? COLORS[selected] : 0;
    }

    @Override
    protected void onMeasure(int wSpec, int hSpec) {
        float w = COLORS.length * sw + (COLORS.length - 1) * gap + pad * 2;
        setMeasuredDimension(Math.round(w), Math.round(sw + pad * 2));
    }

    @Override
    public boolean onTouchEvent(@NonNull MotionEvent e) {
        // 用 enabled() 不用 shouldDraw()——和 onDraw 同一个原因：调色器是
        // 功能不是动效，减动效用户也要能点色块。shouldDraw 还会看 isShown()，
        // 而 View 刚 attach 时它是 false，点击会被吞掉（实测点色块无反应）。
        if (!visible || !OxEffect.enabled("floating_palette")) return false;
        if (e.getActionMasked() != MotionEvent.ACTION_UP) return true;
        int idx = hitTest(e.getX(), e.getY());
        if (idx >= 0) {
            selected = idx;
            invalidate();
            if (onColor != null) onColor.onColor(COLORS[idx]);
        }
        return true;
    }

    /** 命中哪个色块。 */
    private int hitTest(float x, float y) {
        // 本地坐标：View 尺寸就是调色器尺寸，不用再减偏移。
        if (y < pad || y > pad + sw) return -1;
        for (int i = 0; i < COLORS.length; i++) {
            float left = pad + i * (sw + gap);
            if (x >= left && x <= left + sw) return i;
        }
        return -1;
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!visible) return;
        if (!OxEffect.shouldDraw("floating_palette", isShown())) return;

        // 画在自己的框里（0,0,pw,ph）。
        //
        // 定位交给宿主的 setX/setY——View 尺寸就是调色器尺寸（onMeasure
        // 算出来的），在框内再按 anchor 偏移会超出边界被裁掉（实测只剩
        // 一条细线）。anchor 只用于宿主算位置，不参与绘制。
        float pw = COLORS.length * sw + (COLORS.length - 1) * gap + pad * 2;
        float ph = sw + pad * 2;
        canvas.drawRoundRect(0, 0, pw, ph, ph / 2f, ph / 2f, bg);
        for (int i = 0; i < COLORS.length; i++) {
            float cx = pad + i * (sw + gap) + sw / 2f;
            float cy = ph / 2f;
            swatch.setColor(COLORS[i]);
            canvas.drawCircle(cx, cy, sw / 2f, swatch);
            if (i == selected) {
                canvas.drawCircle(cx, cy, sw / 2f + 2f, ring);
            }
        }
    }

    /** 调色器在屏幕上的实际左上角（和 onDraw 里的钳制一致）。 */
    private float[] origin() {
        float pw = COLORS.length * sw + (COLORS.length - 1) * gap + pad * 2;
        float ph = sw + pad * 2;
        return new float[]{
                Math.max(pad, Math.min(anchorX, getWidth() - pw - pad)),
                Math.max(pad, Math.min(anchorY, getHeight() - ph - pad))};
    }
}
