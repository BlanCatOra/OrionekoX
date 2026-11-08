package org.telegram.ox.ui.component;

import androidx.annotation.ColorInt;
import androidx.annotation.NonNull;

/**
 * 组件兜底值。
 *
 * <p>简报 B2 要求「组件里不许出现颜色字面量、dp 字面量」。所有兜底值集中在这里，
 * 组件代码只引用常量名，不写数字。这些值只在皮肤完全没定义某个属性时生效，
 * 正常路径一律走 {@link org.telegram.ox.ui.skin.SkinEngine#resolve}。
 *
 * <p>集中一处的另一个好处：grep 检查时只需排除这一个文件，其余组件零字面量。
 */
public final class OxDefaults {

    private OxDefaults() {
    }

    // ---------- 颜色 ----------

    /** 透明。 */
    @ColorInt public static final int TRANSPARENT = 0x00000000;
    /** 纯黑文字。 */
    @ColorInt public static final int TEXT = 0xFF000000;
    /** 纯白。 */
    @ColorInt public static final int WHITE = 0xFFFFFFFF;
    /** 次要文字灰。 */
    @ColorInt public static final int TEXT_SECONDARY = 0xFF888888;
    /** 三级文字灰。 */
    @ColorInt public static final int TEXT_TERTIARY = 0xFF999999;
    /** 中性填充。 */
    @ColorInt public static final int SURFACE = 0xFFEEEEEE;
    /** 输入框底。 */
    @ColorInt public static final int INPUT_BG = 0xFFF0F0F0;
    /** 卡片底。 */
    @ColorInt public static final int CARD_BG = 0xFFFFFFFF;
    /** 强调色（开关打开）。 */
    @ColorInt public static final int ACCENT = 0xFF4CAF50;
    /** 开关关闭轨道。 */
    @ColorInt public static final int TRACK_OFF = 0xFFCCCCCC;
    /** 徽章底。 */
    @ColorInt public static final int BADGE_BG = 0xFFE53935;
    /** 主按钮底。 */
    @ColorInt public static final int BUTTON_PRIMARY_BG = 0xFF888888;
    /** 气泡底。 */
    @ColorInt public static final int BUBBLE_BG = 0xFFEEEEEE;

    // ---------- 尺寸（dp）----------

    /** 最小触控区。 */
    public static final float TOUCH_MIN = 48f;
    /** 按钮高。 */
    public static final float BUTTON_HEIGHT = 48f;
    /** 按钮水平内边距。 */
    public static final float BUTTON_PAD_H = 20f;
    /** 按钮垂直内边距。 */
    public static final float BUTTON_PAD_V = 12f;
    /** 按钮圆角。 */
    public static final float BUTTON_RADIUS = 8f;
    /** 描边宽度。 */
    public static final float BORDER_WIDTH = 1f;
    /** 气泡圆角。 */
    public static final float BUBBLE_RADIUS = 20f;
    /** 工具气泡圆角。 */
    public static final float TOOL_RADIUS = 8f;
    /** 气泡水平内边距。 */
    public static final float BUBBLE_PAD_H = 14f;
    /** 气泡垂直内边距。 */
    public static final float BUBBLE_PAD_V = 10f;
    /** 气泡最大宽度比例。 */
    public static final float BUBBLE_MAX_WIDTH = 0.78f;
    /** 输入框高。 */
    public static final float INPUT_HEIGHT = 48f;
    /** 输入框圆角。 */
    public static final float INPUT_RADIUS = 24f;
    /** 输入框水平内边距。 */
    public static final float INPUT_PAD_H = 16f;
    /** 输入框垂直内边距。 */
    public static final float INPUT_PAD_V = 12f;
    /** 列表项高。 */
    public static final float LIST_ITEM_HEIGHT = 56f;
    /** 列表项水平内边距。 */
    public static final float LIST_ITEM_PAD_H = 16f;
    /** 列表项垂直内边距。 */
    public static final float LIST_ITEM_PAD_V = 8f;
    /** 分组标题高。 */
    public static final float SECTION_HEADER_HEIGHT = 40f;
    /** 开关宽。 */
    public static final float SWITCH_WIDTH = 52f;
    /** 开关高。 */
    public static final float SWITCH_HEIGHT = 32f;
    /** 开关轨道圆角。 */
    public static final float SWITCH_RADIUS = 16f;
    /** 开关滑块半径。 */
    public static final float SWITCH_THUMB_RADIUS = 12f;
    /** 标签高。 */
    public static final float CHIP_HEIGHT = 32f;
    /** 标签水平内边距。 */
    public static final float CHIP_PAD_H = 12f;
    /** 标签圆角。 */
    public static final float CHIP_RADIUS = 16f;
    /** 徽章最小尺寸。 */
    public static final float BADGE_MIN_SIZE = 20f;
    /** 徽章水平内边距。 */
    public static final float BADGE_PAD_H = 6f;
    /** 徽章圆角。 */
    public static final float BADGE_RADIUS = 10f;
    /** 卡片圆角。 */
    public static final float CARD_RADIUS = 12f;
    /** 卡片内边距。 */
    public static final float CARD_PAD = 16f;

    // ---------- 字号（sp）----------

    /** 正文。 */
    public static final float FONT_BODY = 16f;
    /** 按钮、列表标题。 */
    public static final float FONT_LABEL = 14f;
    /** 时间戳、说明。 */
    public static final float FONT_CAPTION = 12f;
    /** 徽章。 */
    public static final float FONT_BADGE = 11f;
    /** 行高倍数。 */
    public static final float LINE_HEIGHT = 1.625f;
}
