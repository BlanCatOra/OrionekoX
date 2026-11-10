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
 * 聊天表情面板的固定搜索与折边滚动（LB12）。
 *
 * <p>顶部搜索框固定不动，下面网格可滚动；滚到边缘时折起一条边提示还有
 * 内容。选中由调用方按索引处理，键盘与减动效由宿主适配。
 *
 * <p>网格按列数算，不写死行数——横屏和大字模式都能用。
 */
public final class OxEmojiPanelView extends View {

    /** 选中回调。 */
    public interface OnPick {
        void onPick(int index);
    }

    /** 每行个数。 */
    private static final int COLS = 8;
    /** 单元格边长（dp）。 */
    private static final float CELL_DP = 40f;
    /** 搜索框高度（dp）。 */
    private static final float SEARCH_H_DP = 36f;

    private final Paint bg = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint cell = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint search = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint fold = new Paint(Paint.ANTI_ALIAS_FLAG);
    /** 画表情字符。 */
    private final Paint glyph = new Paint(Paint.ANTI_ALIAS_FLAG);
    private int count;
    /** 表情字符表；宿主喂进来，面板只负责画。 */
    @Nullable private String[] labels;
    private float scroll;      // 已滚动像素
    private float maxScroll;
    private float downY, downScroll;
    private boolean dragging;
    private OnPick onPick;
    private float cellPx, searchH;

    public OxEmojiPanelView(@NonNull Context context) {
        super(context);
        float d = getResources().getDisplayMetrics().density;
        cellPx = CELL_DP * d;
        searchH = SEARCH_H_DP * d;
        // 不透明：半透明会让聊天内容透出来，面板看起来是「脏」的。
        bg.setColor(0xFF14171A);
        cell.setColor(0x33C8EF6A);
        search.setColor(0x1AFFFFFF);
        fold.setColor(0x55C8EF6A);
        glyph.setColor(0xFFFFFFFF);
        glyph.setTextSize(CELL_DP * d * 0.62f);
        glyph.setTextAlign(Paint.Align.CENTER);
        setLayerType(LAYER_TYPE_SOFTWARE, null);
    }

    public void setOnPick(OnPick l) {
        onPick = l;
    }

    /** 表情总数。 */
    /** 设置表情字符表（LB12）。 */
    public void setLabels(@Nullable String[] next) {
        labels = next == null ? null : next.clone();
        count = labels == null ? 0 : labels.length;
        updateScrollBounds();
        invalidate();
    }

    public void setCount(int n) {
        count = Math.max(0, n);
        updateScrollBounds();
        invalidate();
    }

    private void updateScrollBounds() {
        int rows = (count + COLS - 1) / COLS;
        float contentH = rows * cellPx;
        float viewH = getHeight() - searchH;
        maxScroll = Math.max(0, contentH - viewH);
        scroll = Math.max(0, Math.min(maxScroll, scroll));
    }

    @Override
    protected void onSizeChanged(int w, int h, int o, int oh) {
        super.onSizeChanged(w, h, o, oh);
        updateScrollBounds();
    }

    @Override
    public boolean onTouchEvent(@NonNull MotionEvent e) {
        // F-02：这里也不能用 shouldDraw。onDraw 已经去掉了门控，但触摸
        // 还留着——结果是面板画出来了、点上去没反应（实测点表情输入框
        // 内容不变）。功能组件的可见性和可交互性由宿主控制。
        if (!isShown()) return false;
        switch (e.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
                downY = e.getY();
                downScroll = scroll;
                dragging = false;
                return true;
            case MotionEvent.ACTION_MOVE:
                // 搜索框区域不滚动。
                if (e.getY() < searchH) return true;
                float dy = downY - e.getY();
                if (Math.abs(dy) > 6f) dragging = true;
                if (dragging) {
                    scroll = Math.max(0, Math.min(maxScroll, downScroll + dy));
                    invalidate();
                }
                return true;
            case MotionEvent.ACTION_UP:
                if (!dragging && e.getY() > searchH) {
                    int idx = hitTest(e.getX(), e.getY());
                    if (idx >= 0 && onPick != null) onPick.onPick(idx);
                }
                dragging = false;
                return true;
            default:
                return false;
        }
    }

    /** 命中哪个格子。 */
    private int hitTest(float x, float y) {
        if (y < searchH) return -1;
        float cw = getWidth() / (float) COLS;
        int col = (int) (x / cw);
        int row = (int) ((y - searchH + scroll) / cellPx);
        if (col < 0 || col >= COLS || row < 0) return -1;
        int idx = row * COLS + col;
        return idx < count ? idx : -1;
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        // F-02：不能用 OxEffect.shouldDraw 门控。
        //
        // shouldDraw 是给「装饰性效果」用的——默认关闭，用户开了才画。
        // 表情面板是用户主动点开的**功能**，不是装饰：点了「表情」就该
        // 出现网格。用 shouldDraw 的结果是面板展开、胶囊上移，但网格一片
        // 空白（实测截图里只有背景色）。
        //
        // 可见性由宿主控制（showPanelFixed / hidePanel），这里只判 isShown。
        if (!isShown()) return;

        int w = getWidth(), h = getHeight();
        canvas.drawRect(0, 0, w, h, bg);

        // 网格：裁剪到搜索框以下。
        canvas.save();
        canvas.clipRect(0, searchH, w, h);
        float cw = w / (float) COLS;
        int rows = (count + COLS - 1) / COLS;
        for (int r = 0; r < rows; r++) {
            for (int c = 0; c < COLS; c++) {
                int idx = r * COLS + c;
                if (idx >= count) break;
                float left = c * cw + 2f;
                float top = searchH + r * cellPx - scroll + 2f;
                float right = left + cw - 4f;
                float bottom = top + cellPx - 4f;
                if (bottom < searchH || top > h) continue;
                canvas.drawRoundRect(new RectF(left, top, right, bottom), 8f, 8f, cell);
                // 表情字符：格子中心。
                //
                // 原来只画格子不画字符——面板打开是一片空绿方块，用户不知道
                // 点哪个是什么。字符来自宿主喂的真实表情表。
                if (labels != null && idx < labels.length) {
                    float cx = (left + right) / 2f;
                    float cy = (top + bottom) / 2f - (glyph.descent() + glyph.ascent()) / 2f;
                    canvas.drawText(labels[idx], cx, cy, glyph);
                }
            }
        }
        canvas.restore();

        // 折边：滚到边缘时提示还有内容。
        if (scroll > 0) {
            canvas.drawRect(0, searchH, w, searchH + 2f, fold);
        }
        if (scroll < maxScroll) {
            canvas.drawRect(0, h - 2f, w, h, fold);
        }

        // 搜索框固定在最上。
        canvas.drawRoundRect(0, 0, w, searchH - 4f, searchH / 2f, searchH / 2f, search);
    }
}
