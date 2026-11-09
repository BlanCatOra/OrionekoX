package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.view.View;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/**
 * 长说明/设定文件的章节滚动指示（LB33）。
 *
 * <p>右侧一列短横线，每根对应一个真实章节。当前章节加长加亮，其余变短
 * 变淡。章节由调用方从真实文档结构传入，本类不猜。
 *
 * <p>静态绘制，不需要逐帧重绘，所以不标 continuous。
 */
public final class OxScrollIndicatorView extends View {

    private static final float BAR_W = 2.5f;
    private static final float BAR_GAP = 7f;
    private static final float ACTIVE_W = 5f;
    private static final float MIN_H = 8f;

    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private int count;
    private int active;

    public OxScrollIndicatorView(@NonNull Context context) {
        super(context);
        paint.setColor(0xFFC8EF6A);
        setLayerType(LAYER_TYPE_SOFTWARE, null);
    }

    /**
     * 设置章节数与当前章节。
     *
     * @param count  真实章节数；0 或 1 时不绘制
     * @param active 当前章节索引，越界会被夹住
     */
    public void setSections(int count, int active) {
        this.count = Math.max(0, count);
        this.active = this.count == 0 ? 0 : Math.max(0, Math.min(this.count - 1, active));
        invalidate();
    }

    /** 无障碍：告诉读屏当前在第几章。 */
    @Override
    public CharSequence getContentDescription() {
        if (count <= 1) return null;
        return "第 " + (active + 1) + " 章，共 " + count + " 章";
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!OxEffect.shouldDraw("scroll_indicator", isShown())) return;
        // 只有一章时指示器没有意义，不画。
        if (count <= 1) return;

        float totalH = count * BAR_W + (count - 1) * BAR_GAP;
        float y = (getHeight() - totalH) / 2f;
        float cx = getWidth() / 2f;
        for (int i = 0; i < count; i++) {
            boolean on = i == active;
            paint.setAlpha(on ? 255 : 90);
            float w = on ? ACTIVE_W : BAR_W;
            float h = on ? BAR_W * 2.4f : BAR_W;
            float left = cx - w / 2f;
            float top = y + (BAR_W - h) / 2f;
            canvas.drawRoundRect(left, top, left + w, top + Math.max(MIN_H, h),
                    w / 2f, w / 2f, paint);
            y += BAR_W + BAR_GAP;
        }
    }
}
