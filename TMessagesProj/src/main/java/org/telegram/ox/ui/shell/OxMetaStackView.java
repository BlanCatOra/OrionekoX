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
    private final Paint textPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final List<String> labels = new ArrayList<>();
    private float stepPx;
    private float radiusPx;

    public OxMetaStackView(@NonNull Context context) {
        super(context);
        paint.setStyle(Paint.Style.FILL);
        textPaint.setStyle(Paint.Style.FILL);
        textPaint.setTypeface(org.telegram.ox.ui.font.OxFonts.regular(context));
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
        float density = getResources().getDisplayMetrics().density;
        float padH = 10f * density;          // 胶囊左右内边距
        float gap = 6f * density;            // 胶囊之间
        float left = 16f * density;          // 与页面左边距对齐
        float top = h / 2f - radiusPx;
        float bottom = h / 2f + radiusPx;

        textPaint.setTextSize(11f * density);

        // 先算每个标签要多宽，再决定能放下几个。
        // 放不下的不硬塞——挤在一起会看不清，改成「+N」。
        java.util.List<Float> widths = new java.util.ArrayList<>();
        for (String label : labels) {
            widths.add(textPaint.measureText(label) + padH * 2);
        }
        float available = w - left - 16f * density;
        int shown = 0;
        float used = 0;
        for (int i = 0; i < labels.size(); i++) {
            float need = widths.get(i) + (i == 0 ? 0 : gap);
            // 最后一个位置要留给「+N」，所以提前留出空间。
            float reserve = (i < labels.size() - 1) ? 34f * density : 0f;
            if (used + need + reserve > available) break;
            used += need;
            shown++;
        }
        if (shown == 0 && !labels.isEmpty()) shown = 1;   // 至少显示一个

        float x = left;
        for (int i = 0; i < shown; i++) {
            float cw = widths.get(i);
            // 后面的略淡，形成叠放层次；但文字必须清楚。
            int alpha = 255 - i * 28;
            paint.setColor((Math.max(150, alpha) << 24) | 0xC8EF6A);
            canvas.drawRoundRect(x, top, x + cw, bottom, radiusPx, radiusPx, paint);
            textPaint.setColor(0xFF111315);
            textPaint.setAlpha(Math.max(150, alpha));
            canvas.drawText(labels.get(i), x + padH, h / 2f + textPaint.getTextSize() * 0.35f, textPaint);
            x += cw + gap;
        }

        int extra = labels.size() - shown;
        if (extra > 0) {
            String more = "+" + extra;
            float mw = textPaint.measureText(more) + padH * 2;
            paint.setColor(0x33C8EF6A);
            canvas.drawRoundRect(x, top, x + mw, bottom, radiusPx, radiusPx, paint);
            textPaint.setColor(0xFFC8EF6A);
            canvas.drawText(more, x + padH, h / 2f + textPaint.getTextSize() * 0.35f, textPaint);
        }
    }

    /** 触点是否落在标签行内（纵向 ±radius，横向到画完的宽度）。 */
    private boolean insideTagRow(float x, float y) {
        float density = getResources().getDisplayMetrics().density;
        float left = 16f * density;
        float half = radiusPx + 6f * density;   // 上下各留一点余量，手指没那么准
        float centerY = getHeight() / 2f;
        return y >= centerY - half && y <= centerY + half && x >= left - half;
    }

    /**
     * 点按展开（LB04）。
     *
     * <p>叠放时只显示前几个，点一下把完整列表弹出来。用 OxDialog.sheet
     * 而不是自己画——列表样式跟全应用一致，也自带读屏支持。
     */
    @Override
    public boolean onTouchEvent(@NonNull android.view.MotionEvent event) {
        // 只认标签行那一条。
        //
        // 这个层是全屏的（MATCH_PARENT），如果整层都吃点击，用户在资料页
        // 任意空白处点一下都会弹出元数据列表——那是骚扰，不是功能。
        if (!insideTagRow(event.getX(), event.getY())) return false;
        if (event.getActionMasked() != android.view.MotionEvent.ACTION_UP) {
            return event.getActionMasked() == android.view.MotionEvent.ACTION_DOWN;
        }
        if (labels.isEmpty()) return false;
        org.telegram.ox.ui.component.OxDialog.Item[] items =
                new org.telegram.ox.ui.component.OxDialog.Item[labels.size()];
        for (int i = 0; i < labels.size(); i++) {
            items[i] = new org.telegram.ox.ui.component.OxDialog.Item(labels.get(i));
        }
        android.content.Context context = getContext();
        if (context instanceof android.app.Activity) {
            org.telegram.ox.ui.component.OxDialog.sheet(
                    (android.app.Activity) context, "元数据", items, which -> { });
        }
        return true;
    }
}
