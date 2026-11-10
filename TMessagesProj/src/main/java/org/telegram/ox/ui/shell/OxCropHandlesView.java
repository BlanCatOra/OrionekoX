package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RectF;
import android.view.MotionEvent;
import android.view.View;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/**
 * 照片裁切的变形把手（LB23）。
 *
 * <p>四角各一个把手，拖动改变裁切框；框外压暗，框内保持原色。拖动时
 * 实时显示尺寸提示。{@link #cancel()} 回到初始框。
 *
 * <p>首页仍吸附四种尺寸：本类只负责框的交互，吸附由宿主按最终框决定。
 */
public final class OxCropHandlesView extends View {

    /** 把手触摸半径（dp）。 */
    private static final float HANDLE_TOUCH_DP = 22f;
    /** 把手视觉半径（dp）。 */
    private static final float HANDLE_R_DP = 5f;
    /** 最小裁切边长（dp）。 */
    private static final float MIN_SIDE_DP = 48f;

    /** 尺寸变化回调。 */
    public interface OnSize {
        void onSize(int width, int height);
    }

    private final Paint dim = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint handle = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint border = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint label = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final RectF box = new RectF();
    private final RectF initial = new RectF();
    private float touchR, handleR, minSide;
    private int active = -1;      // 0..3 四角，-1 无
    private float downX, downY;
    private final RectF downBox = new RectF();
    @Nullable private OnSize onSize;

    public OxCropHandlesView(@NonNull Context context) {
        super(context);
        float d = getResources().getDisplayMetrics().density;
        touchR = HANDLE_TOUCH_DP * d;
        handleR = HANDLE_R_DP * d;
        minSide = MIN_SIDE_DP * d;
        dim.setColor(0x99000000);
        handle.setColor(0xFFC8EF6A);
        border.setColor(0xFFC8EF6A);
        border.setStyle(Paint.Style.STROKE);
        border.setStrokeWidth(1.5f * d);
        label.setColor(0xFFFFFFFF);
        label.setTextSize(11f * getResources().getDisplayMetrics().scaledDensity);
        setLayerType(LAYER_TYPE_SOFTWARE, null);
    }

    public void setOnSize(@Nullable OnSize l) {
        onSize = l;
    }

    @Override
    protected void onSizeChanged(int w, int h, int o, int oh) {
        super.onSizeChanged(w, h, o, oh);
        // 初始框：居中、占 80%。
        float bw = w * 0.8f, bh = h * 0.8f;
        box.set((w - bw) / 2f, (h - bh) / 2f, (w + bw) / 2f, (h + bh) / 2f);
        initial.set(box);
    }

    /**
     * 当前裁切框（相对本 View 的像素坐标）。
     *
     * <p>宿主拿它去裁原图：把框按 View 尺寸归一化，再乘原图尺寸。
     * 返回副本，调用方改它不影响内部状态。
     */
    @NonNull
    public RectF currentBox() {
        return new RectF(box);
    }

    /**
     * 把裁切框（View 坐标）映射到原图像素。
     *
     * <p>FIT_CENTER 会留黑边：先减掉黑边偏移，再除以缩放比例，才是原图
     * 上的像素位置。这段最容易出错（偏移方向、缩放比例、越界钳制），
     * 所以抽成静态方法，两处（头像裁切、照片裁切）共用，也有单测钉住。
     *
     * @param box   View 坐标下的裁切框 {left, top, right, bottom}
     * @param viewW 承载 View 的宽
     * @param viewH 承载 View 的高
     * @param imgW  原图宽
     * @param imgH  原图高
     * @return {x, y, w, h}，已钳制在原图范围内
     */
    @NonNull
    public static int[] mapCropToImage(@NonNull float[] box,
                                       float viewW, float viewH, int imgW, int imgH) {
        if (viewW <= 0 || viewH <= 0 || imgW <= 0 || imgH <= 0) {
            return new int[]{0, 0, 1, 1};
        }
        float scale = Math.min(viewW / imgW, viewH / imgH);
        float drawW = imgW * scale, drawH = imgH * scale;
        float offX = (viewW - drawW) / 2f, offY = (viewH - drawH) / 2f;
        int x = Math.round((box[0] - offX) / scale);
        int y = Math.round((box[1] - offY) / scale);
        int w = Math.round((box[2] - box[0]) / scale);
        int h = Math.round((box[3] - box[1]) / scale);
        x = Math.max(0, Math.min(x, imgW - 1));
        y = Math.max(0, Math.min(y, imgH - 1));
        w = Math.max(1, Math.min(w, imgW - x));
        h = Math.max(1, Math.min(h, imgH - y));
        return new int[]{x, y, w, h};
    }

    /** 取消：回到初始框。 */
    public void cancel() {
        box.set(initial);
        active = -1;
        invalidate();
        if (onSize != null) onSize.onSize(Math.round(box.width()), Math.round(box.height()));
    }

    @Override
    public boolean onTouchEvent(@NonNull MotionEvent e) {
        // F-02 同类：裁剪手柄是交互控件，不是装饰。用 shouldDraw 门控会让
        // 手柄画出来了但拖不动——用户以为坏了。
        if (!isShown()) return false;
        switch (e.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
                active = hitCorner(e.getX(), e.getY());
                downX = e.getX();
                downY = e.getY();
                downBox.set(box);
                return active >= 0;
            case MotionEvent.ACTION_MOVE:
                if (active < 0) return false;
                drag(e.getX(), e.getY());
                return true;
            case MotionEvent.ACTION_UP:
            case MotionEvent.ACTION_CANCEL:
                if (active >= 0 && onSize != null) {
                    onSize.onSize(Math.round(box.width()), Math.round(box.height()));
                }
                active = -1;
                return true;
            default:
                return false;
        }
    }

    /** 命中哪个角：0 左上、1 右上、2 右下、3 左下。 */
    private int hitCorner(float x, float y) {
        float[][] corners = {
                {box.left, box.top}, {box.right, box.top},
                {box.right, box.bottom}, {box.left, box.bottom}};
        for (int i = 0; i < 4; i++) {
            if (Math.hypot(x - corners[i][0], y - corners[i][1]) <= touchR) return i;
        }
        return -1;
    }

    /** 拖动：只动被抓住的那个角，且不小于最小边长。 */
    private void drag(float x, float y) {
        float dx = x - downX, dy = y - downY;
        float l = downBox.left, t = downBox.top, r = downBox.right, b = downBox.bottom;
        switch (active) {
            case 0: l += dx; t += dy; break;
            case 1: r += dx; t += dy; break;
            case 2: r += dx; b += dy; break;
            case 3: l += dx; b += dy; break;
            default: return;
        }
        // 夹到视图内，并保证最小边长。
        l = Math.max(0, Math.min(l, r - minSide));
        t = Math.max(0, Math.min(t, b - minSide));
        r = Math.min(getWidth(), Math.max(r, l + minSide));
        b = Math.min(getHeight(), Math.max(b, t + minSide));
        box.set(l, t, r, b);
        invalidate();
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        // 裁切把手不是「可选装饰」，是功能本身。
        //
        // 原来走 OxEffect.shouldDraw——开关关着、或者构建期 isShown() 还是
        // false 时整层不画，用户看到一张没有框的图，根本没法裁。裁切框
        // 必须始终可见；效果开关只控制「是否用把手式裁切」，不是「画不画框」。
        if (!isShown()) return;

        int w = getWidth(), h = getHeight();
        // 框外压暗：四块矩形，不覆盖框内。
        canvas.drawRect(0, 0, w, box.top, dim);
        canvas.drawRect(0, box.bottom, w, h, dim);
        canvas.drawRect(0, box.top, box.left, box.bottom, dim);
        canvas.drawRect(box.right, box.top, w, box.bottom, dim);
        canvas.drawRect(box, border);
        // 四角把手。
        float[][] corners = {
                {box.left, box.top}, {box.right, box.top},
                {box.right, box.bottom}, {box.left, box.bottom}};
        for (int i = 0; i < 4; i++) {
            canvas.drawCircle(corners[i][0], corners[i][1],
                    i == active ? handleR * 1.4f : handleR, handle);
        }
        // 实时尺寸提示，贴在框下方。
        String size = Math.round(box.width()) + " × " + Math.round(box.height());
        canvas.drawText(size, box.left, Math.min(h - 6f, box.bottom + label.getTextSize() * 1.6f), label);
    }
}
