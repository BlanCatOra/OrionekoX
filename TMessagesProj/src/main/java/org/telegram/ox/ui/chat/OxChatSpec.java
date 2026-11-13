package org.telegram.ox.ui.chat;

/**
 * 聊天页的精确尺寸，全部来自设计稿 {@code D1-定稿对比.html} 的 3-7 面板。
 *
 * <p>设计稿的手机框是 411x914 CSS px，模拟器是 411x914 dp，两者一一对应，
 * 所以这里所有数值都可以直接当 dp 用，不需要换算。
 *
 * <p>取数方式：用 chromium 载入设计稿，读每个元素的
 * {@code getBoundingClientRect()} 和 {@code getComputedStyle()}，
 * 减去手机框原点 (285.0, 233.7) 得到相对坐标。
 *
 * <p>改这里的任何数值之前，先重新跑一遍取数，不要凭印象调。
 */
public final class OxChatSpec {

    private OxChatSpec() {
    }

    // ---------- 页面 ----------

    /** 状态栏高度。设计稿画的占位，Android 上由系统绘制。 */
    public static final float STATUS_BAR_H = 48f;

    /** 手势条高度。 */
    public static final float GESTURE_BAR_H = 24f;

    // ---------- 顶栏（3-4-2 胶囊悬浮）----------

    /** 顶栏容器高度。 */
    public static final float HEADER_H = 56f;

    /** 会话内搜索栏高度。跟顶栏同高，展开时把列表往下压一栏。 */
    public static final float SEARCH_H = 52f;

    /** 胶囊左右外边距。 */
    public static final float HEADER_MARGIN_H = 16f;

    /** 胶囊距容器顶部的偏移。 */
    public static final float HEADER_TOP = 6f;

    /** 胶囊高度。 */
    public static final float HEADER_PILL_H = 44f;

    /** 胶囊圆角。 */
    public static final float HEADER_PILL_RADIUS = 22f;

    /** 胶囊内左边距。 */
    public static final float HEADER_PAD_L = 0f;

    /** 胶囊内右边距。 */
    public static final float HEADER_PAD_R = 0f;

    /** 图标按钮尺寸。 */
    public static final float HEADER_ICON_BTN = 44f;

    /** 图标本身尺寸。 */
    public static final float HEADER_ICON = 20f;

    /** 标题字号。 */
    public static final float HEADER_TITLE_SP = 17f;

    /** 标题字重。 */
    public static final float HEADER_TITLE_WEIGHT = 600f;

    /** 胶囊阴影：y 偏移。 */
    public static final float HEADER_SHADOW_DY = 3f;

    /** 胶囊阴影：模糊半径。 */
    public static final float HEADER_SHADOW_BLUR = 14f;

    /** 胶囊阴影：透明度。 */
    public static final float HEADER_SHADOW_ALPHA = 0.10f;

    // ---------- 消息列表 ----------

    /** 列表左右内边距。 */
    public static final float LIST_PAD_H = 20f;

    /** 列表顶部内边距。 */
    public static final float LIST_PAD_TOP = 24f;

    /** 列表底部内边距。 */
    /**
     * 列表底部内边距。
     *
     * <p>输入区是悬浮的，浮在列表上方，所以列表底部要让出它的高度：
     * 61（胶囊）+ 10（底边距）+ 8（空隙）= 79。少让了最后一条消息会被压住。
     */
    public static final float LIST_PAD_BOTTOM = 80f;

    /** 行间距。 */
    public static final float ROW_GAP = 20f;

    // ---------- 消息行 ----------

    /** 竖线宽度。 */
    public static final float BAR_W = 3f;

    /** 竖线圆角。 */
    public static final float BAR_RADIUS = 2f;

    /** 竖线到内容的间距。 */
    public static final float BAR_GAP = 11f;

    /** 头像尺寸。 */
    public static final float AVATAR = 27f;

    /** 头像圆角（圆形）。 */
    public static final float AVATAR_RADIUS = 14f;

    /** 头像字号。 */
    public static final float AVATAR_SP = 11f;

    /** 头像到名字的间距。 */
    public static final float AVATAR_GAP = 8f;

    /** 名字字号。 */
    public static final float NAME_SP = 12f;

    /** 名字字重。 */
    public static final float NAME_WEIGHT = 600f;

    /** 时间字号。 */
    public static final float TIME_SP = 10f;

    /** 头像行高度。 */
    public static final float HEAD_ROW_H = 40f;

    /** 头像行顶部内边距。 */
    public static final float HEAD_ROW_PAD_TOP = 4f;

    /** 头像行底部内边距。 */
    public static final float HEAD_ROW_PAD_BOTTOM = 10f;

    // ---------- 正文 ----------

    /** 正文字号。 */
    public static final float BODY_SP = 17f;

    /**
     * 按微调皮肤（含全局/会话/Agent 作用域覆盖）与用户缩放计算正文字号（LIVE09 / S05 / Q03）。
     */
    public static float bodySp() {
        return bodySp(null);
    }

    public static float bodySp(@androidx.annotation.Nullable org.telegram.ox.ui.skin.ScopeKey scope) {
        float base = BODY_SP;
        org.telegram.ox.ui.skin.SkinDocument doc = org.telegram.ox.ui.skin.SkinEngine.document();
        if (doc != null) {
            org.telegram.ox.ui.skin.ResolvedStyle chatStyle = org.telegram.ox.ui.skin.SkinEngine.resolve(
                    "chat", null, org.telegram.ox.ui.skin.SkinEngine.STATE_DEFAULT, scope);
            float scoped = chatStyle.dimen("bodySize", -1f);
            if (scoped >= 10f && scoped <= 36f) {
                base = scoped;
            } else {
                double legacyFlat = doc.tokens.optDouble("bodySize", -1.0);
                if (legacyFlat >= 10.0 && legacyFlat <= 36.0) {
                    base = (float) legacyFlat;
                } else {
                    org.json.JSONObject typeObj = doc.tokens.optJSONObject("type");
                    org.json.JSONObject bodyObj = typeObj == null ? null : typeObj.optJSONObject("body");
                    if (bodyObj != null && bodyObj.has("size")) {
                        double sz = bodyObj.optDouble("size", BODY_SP);
                        if (sz >= 10.0 && sz <= 36.0) base = (float) sz;
                    }
                }
            }
        }
        return base * org.telegram.ox.OxMode.getBodyScale();
    }

    /** 按微调皮肤（含作用域覆盖）计算正文行高倍数。 */
    public static float bodyLineMult(@androidx.annotation.Nullable org.telegram.ox.ui.skin.ScopeKey scope) {
        org.telegram.ox.ui.skin.SkinDocument doc = org.telegram.ox.ui.skin.SkinEngine.document();
        if (doc != null) {
            org.telegram.ox.ui.skin.ResolvedStyle chatStyle = org.telegram.ox.ui.skin.SkinEngine.resolve(
                    "chat", null, org.telegram.ox.ui.skin.SkinEngine.STATE_DEFAULT, scope);
            float scoped = chatStyle.dimen("lineHeight", -1f);
            if (scoped >= 1.0f && scoped <= 3.0f) return scoped;
            double legacyFlat = doc.tokens.optDouble("lineHeight", -1.0);
            if (legacyFlat >= 1.0 && legacyFlat <= 3.0) return (float) legacyFlat;
        }
        return BODY_LINE_MULT;
    }

    /** 按用户设置缩放后的扁平正文（工具卡等）字号。 */
    public static float flatBodySp() {
        return FLAT_BODY_SP * org.telegram.ox.OxMode.getBodyScale();
    }

    /** 正文行高倍数。 */
    public static final float BODY_LINE_MULT = 1.5f;

    // ---------- thinking / tool_calling 扁平行 ----------

    /** 扁平行高度。 */
    public static final float FLAT_H = 20f;

    /** 扁平行标签字号。 */
    public static final float FLAT_LABEL_SP = 12f;

    /** 扁平行标签字重。 */
    public static final float FLAT_LABEL_WEIGHT = 500f;

    /** 扁平行标签字距。 */
    public static final float FLAT_LABEL_LETTER_SPACING = 0.24f;

    /** 扁平行 meta 字号。 */
    public static final float FLAT_META_SP = 11f;

    /** 扁平行展开箭头尺寸。 */
    public static final float FLAT_CHEVRON = 13f;

    /** 展开内容的字号。 */
    public static final float FLAT_BODY_SP = 14f;

    /** 展开内容的行高倍数。 */
    public static final float FLAT_BODY_LINE_MULT = 1.5f;

    /** 展开的代码块字号。 */
    public static final float FLAT_CODE_SP = 12f;

    /** 展开的代码块行高倍数。 */
    public static final float FLAT_CODE_LINE_MULT = 1.35f;

    /** 展开内容距标签行的间距。 */
    public static final float FLAT_BODY_GAP = 6f;

    /** 扁平行距下一条消息的间距。设计稿是 14px，比普通行的 20px 小。 */
    public static final float FLAT_ROW_GAP = 14f;

    /** 代码块距正文的间距。 */
    public static final float FLAT_CODE_GAP = 4f;

    // ---------- 回底胶囊（3-5-4）----------

    /** 胶囊高度。 */
    public static final float JUMP_PILL_H = 42f;

    /** 胶囊圆角。 */
    public static final float JUMP_PILL_RADIUS = org.telegram.ox.ui.shell.OxDimens.R_PILL;

    /** 胶囊左右内边距。 */
    public static final float JUMP_PILL_PAD_H = 16f;

    /** 胶囊字号。 */
    public static final float JUMP_PILL_SP = 12f;

    /** 胶囊字重。 */
    public static final float JUMP_PILL_WEIGHT = 600f;

    /** 箭头按钮尺寸。 */
    public static final float JUMP_ARROW = 44f;

    /** 箭头按钮圆角。 */
    public static final float JUMP_ARROW_RADIUS = 22f;

    /** 箭头图标尺寸。 */
    public static final float JUMP_ARROW_ICON = 17f;

    /** 胶囊和箭头之间的间距。 */
    public static final float JUMP_GAP = 10f;

    /** 距右边距。 */
    public static final float JUMP_MARGIN_R = 31f;

    /** 距底边距（相对列表底部）。 */
    public static final float JUMP_MARGIN_B = 15f;

    /** 胶囊阴影：y 偏移。 */
    public static final float JUMP_SHADOW_DY = 4f;

    /** 胶囊阴影：模糊半径。 */
    public static final float JUMP_SHADOW_BLUR = 16f;

    /** 胶囊阴影：透明度。 */
    public static final float JUMP_SHADOW_ALPHA = 0.18f;

    // ---------- 输入区 ----------

    /** 输入区高度。 */
    public static final float COMPOSER_H = 44f;

    /** 输入区左右内边距。 */
    /**
     * 输入区左右内边距。
     *
     * <p>取 12dp：容器边距为 0，控件区宽度 = 1080 - 64 = 1016px，
     * 跟顶栏胶囊同宽，上下两条对齐。
     */
    public static final float COMPOSER_PAD_H = 0f;

    /** 圆形按钮尺寸（加号、发送）。 */
    /** 加号和发送键的直径。跟输入框同高，三个控件视觉一致。 */
    public static final float COMPOSER_BTN = 44f;

    /** 圆形按钮圆角。 */
    public static final float COMPOSER_BTN_RADIUS = org.telegram.ox.ui.shell.OxDimens.R_PILL;

    /** 圆形按钮内图标尺寸。 */
    public static final float COMPOSER_ICON = 15f;

    /** 输入框高度。 */
    public static final float COMPOSER_FIELD_H = 44f;

    /** 输入框圆角。 */
    public static final float COMPOSER_FIELD_RADIUS = 22f;

    /** 输入框左右内边距。 */
    public static final float COMPOSER_FIELD_PAD_H = 16f;

    /** 输入框字号。 */
    public static final float COMPOSER_SP = 14f;

    // ---------- 悬浮底栏 ----------

    /** 底栏胶囊高度。和顶栏一致。 */
    public static final float NAV_H = 44f;
    /** 底栏胶囊圆角。 */
    public static final float NAV_RADIUS = 22f;
    /** 底栏左右外边距。 */
    public static final float NAV_MARGIN_H = 12f;
    /** 底栏距输入区顶部的间距。 */
    public static final float NAV_MARGIN_B = 10f;
    /** 底栏内边距。 */
    public static final float NAV_PAD_H = 6f;
    /** 导航项图标尺寸。 */
    public static final float NAV_ICON = 20f;
    /** 导航项文字字号。 */
    public static final float NAV_LABEL_SP = 10f;
    /** 导航项图标到文字的间距。 */
    public static final float NAV_ICON_GAP = 2f;
    /** 导航项最小触控宽度。 */
    public static final float NAV_ITEM_MIN_W = 56f;
    /** 底栏阴影：y 偏移。 */
    public static final float NAV_SHADOW_DY = 3f;
    /** 底栏阴影：模糊半径。 */
    public static final float NAV_SHADOW_BLUR = 14f;
    /** 底栏阴影：透明度。 */
    public static final float NAV_SHADOW_ALPHA = 0.10f;

    /** 输入框占位文字。 */
    // ---------- 浮层处理 ----------
    //
    // 列表铺满整个区域，顶栏和输入区浮在它上面。浮层底下的消息怎么处理，
    // 两种做法，用户可以在微调里选：
    //
    //   FADE：顶栏底部和输入区顶部各加一段渐变，消息滚到边缘时淡出。
    //   BLUR：浮层用半透明底 + 背景模糊，消息在后面模糊可见。
    //
    // 默认 FADE。BLUR 在 API 30 以下降级成半透明纯色。

    /** 浮层处理：边缘渐隐。 */
    public static final int OVERLAY_FADE = 0;
    /** 浮层处理：半透明模糊。 */
    public static final int OVERLAY_BLUR = 1;

    /** 当前浮层处理方式。默认边缘渐隐。 */
    public static int overlayForm = OVERLAY_FADE;

    /** 渐隐区高度。 */
    public static final float FADE_H = 16f;

    // ---------- 输入区形态 ----------
    //
    // 两种形态，用户可以在微调里选：
    //
    //   SPLIT（默认）：加号、输入框、发送键各自独立悬浮，三个圆各自带底和描边。
    //   CAPSULE：三个控件包在一条胶囊里，整条悬浮。
    //
    // 两种都浮在消息列表上方，列表底部让出的高度一样。

    /** 形态：三个控件各自悬浮。 */
    public static final int COMPOSER_SPLIT = 0;
    /** 形态：三个控件包在一条胶囊里。 */
    public static final int COMPOSER_CAPSULE = 1;

    /** 当前形态。默认三个各自悬浮。 */
    public static int composerForm = COMPOSER_SPLIT;

    // ---------- 消息形态 ----------
    //
    // 两种形态，用户可以在排版页里选：
    //
    //   LINE（默认）：3-7 布局——左侧竖线 + 头像 + 文字，没有气泡底。
    //   BUBBLE：用户消息带气泡底和圆角，助手消息保持无底。
    //
    // 气泡样式走 OxMessageCardStyle.bubbleFor，圆角 / 透明度 / 描边统一。

    /** 形态：竖线 + 头像 + 文字，无气泡底。 */
    /**
     * 气泡正文最大宽度占屏幕宽度的比例。
     *
     * <p>气泡按内容收缩但不超过这个比例，避免长句铺满整行。
     */
    public static final float BUBBLE_MAX_WIDTH_FRACTION = 0.78f;

    public static final int BUBBLE_NONE = 0;
    /** 形态：用户消息带气泡底。 */
    public static final int BUBBLE_ON = 1;

    /** 当前消息形态。默认无气泡。 */
    public static int bubbleForm = BUBBLE_NONE;

    /** 输入框独立悬浮时的圆角。高度 38 的一半，做成完整胶囊。 */
    public static final float COMPOSER_FIELD_RADIUS_FLOAT = 22f;
    /** 输入框独立悬浮时的描边宽度。 */
    public static final float COMPOSER_FIELD_STROKE = 1f;

    // ---------- 悬浮输入区 ----------
    //
    // 输入区整条做成悬浮胶囊：左右留边距，四角圆，带阴影，浮在消息列表上方。
    // 消息列表从它下面穿过去。

    /**
     * 悬浮输入区左右外边距。
     *
     * <p>取 0：容器撑满屏幕宽，内部靠 COMPOSER_PAD_H 留白。
     * 这样控件区比顶栏胶囊宽，三个控件不贴屏幕边。
     */
    public static final float COMPOSER_MARGIN_H = 16f;
    /** 悬浮胶囊距底边距。 */
    public static final float COMPOSER_MARGIN_B = 15f;
    /** 悬浮胶囊圆角。高度 61 的一半取整，做成完整胶囊。 */
    public static final float COMPOSER_RADIUS = org.telegram.ox.ui.shell.OxDimens.R_PILL;
    /** 悬浮胶囊阴影高度。 */
    public static final float COMPOSER_SHADOW_DY = 4f;
    /** 列表底部给悬浮胶囊留的空隙。 */
    public static final float COMPOSER_GAP = 10f;

    /**
     * 输入框提示文字。
     *
     * <p>{name} 会替换成当前对话的 Agent 名字。用户在微调里选中输入框后
     * 可以改这段文字，改完存本地。
     */
    public static String composerHint = "\u7ed9 {name} \u53d1\u6d88\u606f";

    /** 顶栏标题。用户在微调里选中标题后可以改，改完存本地。 */
    public static String headerTitle = "";

    /**
     * F-01：附件/表情面板占的高度。
     *
     * <p>微信/Telegram 的做法是面板高度等于输入法高度，两者无缝切换。
     * 拿不到真实 IME 高度时（首帧、部分 ROM）退回这个默认值——约等于
     * 常见输入法在 1080p 上的高度。
     */
    public static final float PANEL_H_FALLBACK = 260f;

    /** F-01：面板顶部圆角。 */
    public static final float PANEL_RADIUS = org.telegram.ox.ui.shell.OxDimens.R_CARD;
}
