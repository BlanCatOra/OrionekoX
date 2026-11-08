package org.telegram.ox.ui.home;

import androidx.annotation.NonNull;

/**
 * 卡片尺寸。
 *
 * <p>网格是 2 列。1×1 占半格，2×1 占整宽一行，1×2 占半宽两行，2×2 占整宽两行。
 * 每张卡在每种尺寸下有自己的内容排布，见 {@link OxCardData}。
 */
public enum OxCardSize {

    /** 半宽一格。标签 + 2 行正文 + 脚注。 */
    S1x1(1, 1, "1x1"),

    /** 整宽一行。横向排布：标签浮左上，大数字 / 正文在右。 */
    S2x1(2, 1, "2x1"),

    /** 半宽两行。竖长，正文多显示几行。 */
    S1x2(1, 2, "1x2"),

    /** 整宽两行。放大数字和正文。 */
    S2x2(2, 2, "2x2");

    /** 占几列。 */
    public final int cols;
    /** 占几行。 */
    public final int rows;
    /** 存本地用的名字。 */
    @NonNull public final String key;

    OxCardSize(int cols, int rows, @NonNull String key) {
        this.cols = cols;
        this.rows = rows;
        this.key = key;
    }

    /** 从存本地的名字还原。认不出就返回 1×1。 */
    @NonNull
    public static OxCardSize fromKey(@NonNull String key) {
        for (OxCardSize s : values()) {
            if (s.key.equals(key)) return s;
        }
        return S1x1;
    }

    /** 下一个尺寸，按 1×1 → 2×1 → 1×2 → 2×2 → 1×1 循环。 */
    @NonNull
    public OxCardSize next() {
        OxCardSize[] all = values();
        return all[(ordinal() + 1) % all.length];
    }
}
