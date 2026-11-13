package org.telegram.ox.ui.chat;

/**
 * 结构化阅读的尺寸与配色，全部从 {@link OxChatSpec} 和当前皮肤取。
 *
 * <p>数值来源是设计稿 3-7-3 面板：正文 17sp / 行高 1.5，代码 13sp / 1.35，
 * 标题按级别递减，表格 13sp。这些是阅读层的排版参数，不是新的视觉体系。
 */
final class RichTextStyle {

    private RichTextStyle() {
    }

    // ---------- 字号 ----------

    /** 正文字号，跟普通消息一致。 */
    /**
     * 正文字号。
     *
     * <p>改成方法而不是常量：字号要跟用户设置走（Q03），常量在类加载时
     * 就定死了，改设置不会生效。
     */
    static float BODY_SP() {
        return OxChatSpec.bodySp(null);
    }

    static float BODY_SP(@androidx.annotation.Nullable org.telegram.ox.ui.skin.ScopeKey scope) {
        return OxChatSpec.bodySp(scope);
    }

    static float BODY_LINE_MULT(@androidx.annotation.Nullable org.telegram.ox.ui.skin.ScopeKey scope) {
        return OxChatSpec.bodyLineMult(scope);
    }

    /** 正文行高倍数。 */
    static final float BODY_LINE_MULT = OxChatSpec.BODY_LINE_MULT;

    /** 代码字号。比正文小一号，等宽。 */
    static final float CODE_SP = 13f;

    /** 代码行高倍数。 */
    static final float CODE_LINE_MULT = org.telegram.ox.OxTextMetrics.CODE;

    /** 表格字号。 */
    static final float TABLE_SP = 13f;

    /** 表格行高倍数。 */
    static final float TABLE_LINE_MULT = 1.4f;

    /** 公式字号。 */
    static final float FORMULA_SP = 15f;

    /** 标题字号：h1..h6。 */
    static final float[] HEADING_SP = {21f, 19f, 17.5f, 16.5f, 16f, 15.5f};

    /** 标题行高倍数。 */
    static final float HEADING_LINE_MULT = 1.35f;

    // ---------- 间距 ----------

    /** 块之间的垂直间距。 */
    static final float BLOCK_GAP = 10f;

    /** 标题上方的额外间距。 */
    static final float HEADING_GAP_TOP = 6f;

    /** 列表缩进，每级。 */
    static final float LIST_INDENT = 18f;

    /** 列表标记到文字的间距。 */
    static final float LIST_MARKER_GAP = 8f;

    /** 引用左侧竖线宽度。 */
    static final float QUOTE_BAR_W = 2.5f;

    /** 引用竖线到文字的间距。 */
    static final float QUOTE_GAP = 10f;

    /** 代码块内边距。 */
    static final float CODE_PAD = 12f;

    /** 代码块圆角。 */
    static final float CODE_RADIUS = 10f;

    /** 表格单元格内边距。 */
    static final float CELL_PAD_H = 10f;

    /** 表格单元格垂直内边距。 */
    static final float CELL_PAD_V = 7f;

    /** 表格圆角。 */
    static final float TABLE_RADIUS = 10f;

    /** 分隔线高度。 */
    static final float RULE_H = 1f;

    /** 分隔线上下间距。 */
    static final float RULE_GAP = 14f;

    /** 行内代码的左右内边距。 */
    static final float INLINE_CODE_PAD = 3f;

    /** 行内代码圆角。 */
    static final float INLINE_CODE_RADIUS = 4f;

    /** 块级元素的最大宽度占比，长表格要能横向读。 */
    static final float TABLE_MAX_SCREEN = 0.94f;
}
