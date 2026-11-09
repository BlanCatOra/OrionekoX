package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.view.View;

import androidx.annotation.NonNull;

import java.util.ArrayList;
import java.util.List;

/**
 * 待办/Agent 元数据标签的紧凑叠放（LB04）。
 *
 * <p>标签横向排列，超出宽度时后面的叠到前面之上并显示「+N」。点一下
 * 展开成完整列表（由宿主处理），本类只画叠放状态。
 *
 * <p>正文不跳位：标签区高度固定，标签多少都不改变行高。
 */
public final class OxMetaStackView extends View {

    /** 标签区固定高度，避免正文跳位。 */
    public static final float HEIGHT_DP = 20f;
    /** 单个标签的水平步进。 */
    private static final float STEP_DP = 26f;
    /** 标签圆角。 */
    private static final float RADIUS_DP = 9f;

    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final List<String> labels = new ArrayList<>();
    private float stepPx;
    private float radiusPx;

    public OxMetaStackView(@NonNull Context context) {
        super(context);
        paint.setStyle(Paint.Style.FILL);
        float density = getResources().getDisplayMetrics().density;
        stepPx = STEP_DP * density;
        radiusPx = RADIUS_DP * density;
        setLayerType(LAYER_TYPE_SOFTWARE, null);
    }

    /** 设置标签。顺序即显示顺序。 */
    public void setLabels(@NonNull List<String> next) {
        labels.clear();
        labels.addAll(next);
        invalidate();
    }

    /** 无障碍：把全部标签读出来，不只是可见的那几个。 */
    @Override
    public CharSequence getContentDescription() {
        if (labels.isEmpty()) return null;
        return "标签：" + String.join("、", labels);
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!OxEffect.shouldDraw("meta_stack", isShown())) return;
        if (labels.isEmpty()) return;

        int w = getWidth(), h = getHeight();
        int fit = Math.max(1, (int) ((w - stepPx) / stepPx));
        int shown = Math.min(labels.size(), fit);
        float y = h / 2f;
        for (int i = 0; i < shown; i++) {
            float x = i * stepPx;
            // 后面的叠在前面之上：越靠后越亮。
            int alpha = 90 + i * 30;
            paint.setColor((Math.min(255, alpha) << 24) | 0xC8EF6A);
            canvas.drawRoundRect(x, y - radiusPx, x + stepPx * 1.6f, y + radiusPx,
                    radiusPx, radiusPx, paint);
        }
        // 超出的用 +N 表示。
        int extra = labels.size() - shown;
        if (extra > 0) {
            paint.setColor(0xCCC8EF6A);
            paint.setTextSize(radiusPx * 1.2f);
            canvas.drawText("+" + extra, shown * stepPx, y + radiusPx * 0.5f, paint);
        }
    }
}
