package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.view.View;

import androidx.annotation.NonNull;

/**
 * 自有 Ox 标记的 ASCII 物体预览（LB44）。
 *
 * <p>用字符拼出一个 Ox 角形轮廓。这是预览样本，与真实终端文字完全分离：
 * 它不读终端内容、不写终端缓冲，只在装饰层画。
 *
 * <p>低质量回退：字符网格按可用宽度算，太窄时自动减少列数，保证仍能
 * 看出形状而不是糊成一团。
 */
public final class OxAsciiPreviewView extends View {

    /** 目标列数。 */
    private static final int TARGET_COLS = 28;
    /** 最小列数：再少就看不出形状了。 */
    private static final int MIN_COLS = 12;

    /** 形状模板：1 表示画字符，0 表示空。 */
    private static final String[] SHAPE = {
            "0000000000000000",
            "0100000000000010",
            "0110000000000110",
            "0111000000001110",
            "0111100000011110",
            "0111110000111110",
            "0111111001111110",
            "0111111111111110",
            "0111111111111110",
            "0111111111111110",
            "0111111111111110",
            "0111111111111110",
            "0000000000000000",
    };

    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private int cols;
    private int rows;
    private float cellW;
    private float cellH;

    public OxAsciiPreviewView(@NonNull Context context) {
        super(context);
        paint.setColor(0xFFC8EF6A);
        paint.setTypeface(org.telegram.ox.ui.font.OxFonts.mono());
        setLayerType(LAYER_TYPE_SOFTWARE, null);
    }

    @Override
    protected void onSizeChanged(int w, int h, int o, int oh) {
        super.onSizeChanged(w, h, o, oh);
        rows = SHAPE.length;
        // 低质量回退：宽度不够就减列，但不少于 MIN_COLS。
        cols = Math.max(MIN_COLS, Math.min(TARGET_COLS, w / 12));
        cellW = w / (float) cols;
        cellH = h / (float) rows;
        paint.setTextSize(Math.min(cellW, cellH) * 0.92f);
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!OxEffect.shouldDraw("ox_ascii", isShown())) return;
        if (cols == 0) return;

        for (int r = 0; r < rows; r++) {
            String line = SHAPE[r];
            for (int c = 0; c < cols; c++) {
                // 模板按比例映射到当前列数。
                int src = (int) (c * (line.length() / (float) cols));
                if (src >= line.length() || line.charAt(src) != '1') continue;
                // 用不同字符表现密度，边缘用淡的。
                char glyph = (c % 3 == 0) ? '#' : (c % 3 == 1 ? '+' : '·');
                canvas.drawText(String.valueOf(glyph),
                        c * cellW + cellW * 0.1f,
                        r * cellH + cellH * 0.8f, paint);
            }
        }
    }
}
