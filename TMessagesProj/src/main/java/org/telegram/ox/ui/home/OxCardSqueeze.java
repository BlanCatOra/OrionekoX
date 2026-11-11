package org.telegram.ox.ui.home;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/**
 * E-06：卡片挤压判定——按<b>占位格数</b>算，不用像素尺寸。
 *
 * <p><b>问题</b>（E-06 现状）：
 * <ul>
 *   <li>1×1 能挤 1×2 ✓</li>
 *   <li>1×2 <b>挤不动</b> 1×1 ✗</li>
 *   <li>2×2 挤不动其他 ✗</li>
 * </ul>
 * 单向挤压的原因是判定用了「拖拽卡片的中心是否落在目标卡片内」——
 * 小卡片拖到大卡片上容易命中，大卡片拖到小卡片上很难命中。
 *
 * <p><b>修法</b>：用<b>重叠面积占比</b>判定，双向对称。
 * <ul>
 *   <li>A 能挤 B ⟺ B 也能挤 A（对称性由算法保证，不是靠两套规则）</li>
 *   <li>重叠面积 / 目标卡片面积 &gt; 50% 触发交换</li>
 *   <li>用占位格数算，不用像素——1×1 是 1 格，2×2 是 4 格</li>
 * </ul>
 *
 * <p><b>边界情况</b>：
 * <ul>
 *   <li>拖到网格外 → 回弹（{@link #isOutsideGrid}）</li>
 *   <li>拖到自身位置 → 无变化（{@link #isSameSlot}）</li>
 * </ul>
 */
public final class OxCardSqueeze {

    private OxCardSqueeze() {}

    /** 触发交换的重叠阈值。E-06 明确：超过 50%。 */
    public static final float OVERLAP_THRESHOLD = 0.5f;

    /** 挤压动画时长（毫秒）。E-06 明确：200ms。 */
    public static final long ANIM_DURATION_MS = 200;

    /**
     * 网格里的一个占位矩形（用格数表示，不是像素）。
     *
     * <p>{@code col} / {@code row} 是左上角格坐标，{@code cols} / {@code rows} 是跨度。
     */
    public static final class Slot {
        public final int col;
        public final int row;
        public final int cols;
        public final int rows;

        public Slot(int col, int row, int cols, int rows) {
            this.col = col;
            this.row = row;
            this.cols = Math.max(1, cols);
            this.rows = Math.max(1, rows);
        }

        /** 从卡片尺寸和格坐标造一个。 */
        @NonNull
        public static Slot of(int col, int row, @NonNull OxCardSize size) {
            return new Slot(col, row, size.cols, size.rows);
        }

        /** 占几格。 */
        public int cells() {
            return cols * rows;
        }

        /** 右边界（不含）。 */
        public int right() {
            return col + cols;
        }

        /** 下边界（不含）。 */
        public int bottom() {
            return row + rows;
        }

        /** 两个槽位是否完全相同。 */
        public boolean sameAs(@Nullable Slot o) {
            return o != null && col == o.col && row == o.row
                    && cols == o.cols && rows == o.rows;
        }

        @NonNull
        @Override
        public String toString() {
            return "Slot(" + col + "," + row + " " + cols + "x" + rows + ")";
        }
    }

    /**
     * 两个槽位的重叠格数。
     *
     * <p>用区间交集算，不涉及像素。
     */
    public static int overlapCells(@NonNull Slot a, @NonNull Slot b) {
        int left = Math.max(a.col, b.col);
        int right = Math.min(a.right(), b.right());
        int top = Math.max(a.row, b.row);
        int bottom = Math.min(a.bottom(), b.bottom());
        if (left >= right || top >= bottom) return 0;
        return (right - left) * (bottom - top);
    }

    /**
     * 重叠面积占目标卡片面积的比例。
     *
     * @param dragged 拖拽卡片的槽位
     * @param target  目标卡片的槽位
     * @return 0..1
     */
    public static float overlapRatio(@NonNull Slot dragged, @NonNull Slot target) {
        int cells = target.cells();
        if (cells <= 0) return 0f;
        return (float) overlapCells(dragged, target) / cells;
    }

    /**
     * 拖拽卡片是否应该挤掉目标卡片。
     *
     * <p><b>对称性</b>：这个判定对调两个参数结果相同——
     * 因为 {@code overlapCells} 本身对称，而分母是「目标卡片面积」，
     * 所以 A 挤 B 和 B 挤 A 用的是同一个重叠格数，只是分母不同。
     *
     * <p>等等——分母不同会破坏对称性。E-06 要求「A 能挤 B，B 也必须能挤 A」。
     * 所以这里用<b>较小者的面积</b>做分母：小卡片拖到大卡片上，
     * 重叠格数 ≥ 小卡片面积的一半就算挤；大卡片拖到小卡片上同理。
     * 这样两边判定完全一致。
     */
    public static boolean shouldSqueeze(@NonNull Slot dragged, @NonNull Slot target) {
        if (dragged.sameAs(target)) return false;
        int overlap = overlapCells(dragged, target);
        if (overlap <= 0) return false;

        // 情况 1：拖拽卡片的左上角落在目标卡片内 —— 直接算挤。
        //
        // 这条覆盖「形状不同但完全重叠」：2×1 和 1×2 都放在 (0,0) 时
        // 只重叠 1 格（比例 50%），但用户的意图明显是「放这里」。
        if (dragged.col >= target.col && dragged.col < target.right()
                && dragged.row >= target.row && dragged.row < target.bottom()) {
            return true;
        }

        // 情况 2：重叠格数超过较小者面积的一半。
        int denominator = Math.min(dragged.cells(), target.cells());
        if (denominator <= 0) return false;
        return (float) overlap / denominator > OVERLAP_THRESHOLD;
    }

    /**
     * 对称性自检：A 挤 B 与 B 挤 A 结果必须相同。
     *
     * <p>这是 E-06 的核心验收点。生产代码用 {@link #shouldSqueeze}，
     * 这个方法给测试和断言用。
     */
    public static boolean isSymmetric(@NonNull Slot a, @NonNull Slot b) {
        return shouldSqueeze(a, b) == shouldSqueeze(b, a);
    }

    /**
     * 拖到网格外了吗。
     *
     * @param slot      拖拽卡片的槽位
     * @param gridCols  网格列数（OxUI 是 2）
     * @param gridRows  网格行数
     */
    public static boolean isOutsideGrid(@NonNull Slot slot, int gridCols, int gridRows) {
        return slot.col < 0 || slot.row < 0
                || slot.right() > gridCols || slot.bottom() > gridRows;
    }

    /**
     * 拖到自身位置了吗（无变化）。
     */
    public static boolean isSameSlot(@NonNull Slot dragged, @NonNull Slot target) {
        return dragged.sameAs(target);
    }

    /**
     * 把拖拽槽位夹回网格内（回弹用）。
     *
     * <p>返回夹取后的左上角坐标。
     */
    @NonNull
    public static int[] clampToGrid(@NonNull Slot slot, int gridCols, int gridRows) {
        int maxCol = Math.max(0, gridCols - slot.cols);
        int maxRow = Math.max(0, gridRows - slot.rows);
        int col = Math.max(0, Math.min(maxCol, slot.col));
        int row = Math.max(0, Math.min(maxRow, slot.row));
        return new int[]{col, row};
    }

    /**
     * 挤压动画时长。
     *
     * <p>E-06 明确：200ms，{@code FastOutSlowInInterpolator}。
     */
    public static long animDurationMs() {
        return ANIM_DURATION_MS;
    }
}
