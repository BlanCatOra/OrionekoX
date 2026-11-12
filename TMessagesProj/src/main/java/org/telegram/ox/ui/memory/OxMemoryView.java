package org.telegram.ox.ui.memory;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.icon.OxIconDrawable;
import org.telegram.ox.ui.icon.OxIcons;
import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.SkinEngine;

/**
 * 记忆页。按设计稿 D1 定稿 8-1。
 *
 * <p>自上而下：顶栏 52dp / 上下文环 + 数字 / 主摘要卡 / 最新活动 / 生活日记 / 记忆浮现。
 * 主摘要卡和每个板块的「查看全部」行用暖色底，其余是 surface。
 */
public class OxMemoryView extends FrameLayout {

    // ---------- 规格（dp / sp）----------

    /** 状态栏高度。系统绘制。 */
    private static final float STATUS_BAR_H = 48f;
    /** 手势条高度。 */
    private static final float GESTURE_BAR_H = 24f;

    /** 顶栏高度。 */
    private static final float HEADER_H = 52f;
    /** 顶栏图标按钮尺寸。 */
    private static final float HEADER_BTN = 40f;
    /** 顶栏左右内边距。 */
    private static final float HEADER_PAD_H = 8f;
    /** 顶栏标题字号。 */
    private static final float HEADER_SP = 20f;

    /** 内容区左右内边距。 */
    private static final float PAD_H = 16f;

    /** 上下文区高度。 */
    private static final float CTX_H = 80f;
    /** 上下文区顶部内边距。 */
    private static final float CTX_PAD_TOP = 16f;
    /** 环尺寸。 */
    private static final float RING = 64f;
    /** 环的线宽。 */
    private static final float RING_STROKE = 7f;
    /** 环内文字字号。 */
    private static final float RING_SP = 13f;
    /** 环到文字的间距。 */
    private static final float RING_GAP = 14f;
    /** 「上下文」字号。 */
    private static final float CTX_LABEL_SP = 11f;
    /** 「上下文」行高。 */
    private static final float CTX_LABEL_H = 16f;
    /** 数字字号。 */
    private static final float CTX_NUM_SP = 19f;
    /** 数字行高。 */
    private static final float CTX_NUM_H = 25f;
    /** 说明字号。 */
    private static final float CTX_SUB_SP = 11f;
    /** 说明行高。 */
    private static final float CTX_SUB_H = 16f;

    /** 卡片圆角。 */
    private static final float CARD_RADIUS = 16f;
    /** 列表卡圆角。 */
    private static final float LIST_RADIUS = 14f;
    /** 卡片左右外边距。 */
    private static final float CARD_MARGIN_H = 16f;
    /** 卡片内边距。 */
    private static final float CARD_PAD = 16f;
    /** 主摘要卡左侧色条宽度。 */
    private static final float ACCENT_BAR_W = 3f;
    /** 主摘要卡顶部间距。 */
    private static final float SUMMARY_GAP = 14f;
    /** 主摘要卡高度。 */
    private static final float SUMMARY_H = 137f;

    /** 板块标题字号。 */
    private static final float SECTION_SP = 11f;
    /** 板块标题行高。 */
    private static final float SECTION_H = 16f;
    /** 板块标题到卡片的间距。 */
    private static final float SECTION_GAP = 9f;
    /** 板块之间的间距。 */
    private static final float BLOCK_GAP = 20f;

    /** 列表行高度。 */
    private static final float ROW_H = 60f;
    /** 列表行左右内边距。 */
    private static final float ROW_PAD_H = 16f;
    /** 圆点尺寸。 */
    private static final float DOT = 6f;
    /** 圆点到文字的间距。 */
    private static final float DOT_GAP = 10f;
    /** 列表主文字字号。 */
    private static final float ROW_TITLE_SP = 14f;
    /** 列表副文字字号。 */
    private static final float ROW_SUB_SP = 11f;
    /** 列表分隔线左右内边距。 */
    private static final float ROW_DIVIDER_PAD = 16f;

    /** 「查看全部」行高度。 */
    private static final float MORE_H = 44f;
    /** 「查看全部」字号。 */
    private static final float MORE_SP = 13f;

    /** 返回回调。 */
    public interface OnBack {
        void onBack();
    }

    /** 板块点击回调。 */
    public interface OnSection {
        void onSection(@NonNull String id);
    }

    /** 单条记忆点击回调。 */
    public interface OnEntryClick {
        void onEntryClick(@NonNull org.telegram.ox.OxMemoryOntology.Entry entry);
    }

    @Nullable private OnBack onBack;
    @Nullable private OnSection onSection;
    @Nullable private Runnable onSwitchAgent;
    @Nullable private Runnable onAddMemory;
    @Nullable private OnEntryClick onEntryClick;

    @NonNull private final LinearLayout root;
    @NonNull private final LinearLayout content;
    @NonNull private final LinearLayout ctxRow;
    @NonNull private final LinearLayout sectionsHost;
    @NonNull private final RingView ring;
    @NonNull private final TextView ringLabel;
    @NonNull private final TextView ctxLabel;
    @NonNull private final TextView ctxNum;
    @NonNull private final TextView ctxSub;
    @NonNull private final LinearLayout summaryCard;
    @NonNull private final TextView summaryTitle;
    @NonNull private final TextView summaryTime;
    @NonNull private final TextView summaryBody;
    @NonNull private final TextView summaryFoot;
    @NonNull private final TextView summaryMore;
    @NonNull private final TextView title;
    @NonNull private final TextView addBtn;

    /** 顶栏「更多」回调。 */
    @Nullable private Runnable onMore;

    public void setOnMore(@Nullable Runnable r) {
        this.onMore = r;
    }

    public OxMemoryView(@NonNull Context context) {
        super(context);

        root = new LinearLayout(context);
        root.setOrientation(LinearLayout.VERTICAL);
        // 状态栏由 Activity 的 fitsSystemWindows 处理，View 里不再加 padding。

        // ---------- 顶栏 ----------
        LinearLayout header = new LinearLayout(context);
        header.setOrientation(LinearLayout.HORIZONTAL);
        header.setGravity(Gravity.CENTER_VERTICAL);
        header.setPadding(dp(HEADER_PAD_H), 0, dp(HEADER_PAD_H), 0);

        ImageView back = new ImageView(context);
        back.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        back.setImageDrawable(new OxIconDrawable(OxIcons.get("back")));
        back.setTag("back");
        // 去掉系统给可点击 ImageView 的默认灰底
        back.setBackground(null);
        header.addView(back, new LinearLayout.LayoutParams(dp(HEADER_BTN), dp(HEADER_BTN)));

        title = new TextView(context);
        title.setText("\u8bb0\u5fc6");
        title.setTextSize(TypedValue.COMPLEX_UNIT_SP, 17f);
        title.setTypeface(OxFonts.medium(context));
        title.setIncludeFontPadding(false);
        title.setSingleLine(true);
        title.setEllipsize(android.text.TextUtils.TruncateAt.END);
        title.setGravity(Gravity.CENTER);
        title.setTag("memoryAgentTitle");
        title.setClickable(true);
        title.setFocusable(true);
        title.setMinHeight(dp(40));
        title.setOnClickListener(v -> {
            if (onSwitchAgent != null) onSwitchAgent.run();
        });
        org.telegram.ox.ui.motion.OxMotion.press(title);
        header.addView(title, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        // M5.1：顶栏「＋」新增记忆入口
        addBtn = new TextView(context);
        addBtn.setText("\uff0b");
        addBtn.setTextSize(TypedValue.COMPLEX_UNIT_SP, 20f);
        addBtn.setTypeface(OxFonts.medium(context));
        addBtn.setIncludeFontPadding(false);
        addBtn.setGravity(Gravity.CENTER);
        addBtn.setTag("addMemory");
        addBtn.setClickable(true);
        addBtn.setFocusable(true);
        addBtn.setContentDescription("\u65b0\u589e\u8bb0\u5fc6");
        addBtn.setOnClickListener(v -> {
            if (onAddMemory != null) onAddMemory.run();
        });
        org.telegram.ox.ui.motion.OxMotion.press(addBtn);
        header.addView(addBtn, new LinearLayout.LayoutParams(dp(HEADER_BTN), dp(HEADER_BTN)));

        // 右侧「更多」：跳设置·记忆子页。
        ImageView more = new ImageView(context);
        more.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        more.setImageDrawable(new OxIconDrawable(OxIcons.get("more")));
        more.setTag("more");
        more.setBackground(null);
        more.setClickable(true);
        more.setContentDescription("更多选项");
        more.setFocusable(true);
        more.setOnClickListener(v -> {
            if (onMore != null) onMore.run();
        });
        org.telegram.ox.ui.motion.OxMotion.press(more);
        header.addView(more, new LinearLayout.LayoutParams(dp(HEADER_BTN), dp(HEADER_BTN)));

        root.addView(header, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(HEADER_H)));

        // ---------- 滚动区 ----------
        ScrollView scroll = new ScrollView(context);
        scroll.setFillViewport(false);
        content = new LinearLayout(context);
        content.setOrientation(LinearLayout.VERTICAL);

        // 上下文 / L3 常驻预算区
        LinearLayout ctx = new LinearLayout(context);
        ctxRow = ctx;
        ctx.setOrientation(LinearLayout.HORIZONTAL);
        ctx.setGravity(Gravity.CENTER_VERTICAL);
        ctx.setPadding(dp(PAD_H), dp(CTX_PAD_TOP), dp(PAD_H), 0);

        // 环
        FrameLayout ringWrap = new FrameLayout(context);
        ring = new RingView(context);
        ringWrap.addView(ring, new FrameLayout.LayoutParams(dp(RING), dp(RING)));

        ringLabel = new TextView(context);
        ringLabel.setTextSize(TypedValue.COMPLEX_UNIT_SP, RING_SP);
        ringLabel.setTypeface(OxFonts.medium(context));
        ringLabel.setIncludeFontPadding(false);
        ringLabel.setGravity(Gravity.CENTER);
        ringWrap.addView(ringLabel, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));

        LinearLayout.LayoutParams ringLp = new LinearLayout.LayoutParams(dp(RING), dp(RING));
        ringLp.rightMargin = dp(RING_GAP);
        ctx.addView(ringWrap, ringLp);

        // 右侧三行文字
        LinearLayout ctxText = new LinearLayout(context);
        ctxText.setOrientation(LinearLayout.VERTICAL);

        ctxLabel = new TextView(context);
        ctxLabel.setText("\u4e0a\u4e0b\u6587");
        ctxLabel.setTextSize(TypedValue.COMPLEX_UNIT_SP, CTX_LABEL_SP);
        ctxLabel.setTypeface(OxFonts.regular(context));
        ctxLabel.setIncludeFontPadding(false);
        ctxText.addView(ctxLabel, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, dp(CTX_LABEL_H)));

        ctxNum = new TextView(context);
        ctxNum.setTextSize(TypedValue.COMPLEX_UNIT_SP, CTX_NUM_SP);
        ctxNum.setTypeface(OxFonts.medium(context));
        ctxNum.setIncludeFontPadding(false);
        ctxText.addView(ctxNum, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, dp(CTX_NUM_H)));

        ctxSub = new TextView(context);
        ctxSub.setTextSize(TypedValue.COMPLEX_UNIT_SP, CTX_SUB_SP);
        ctxSub.setTypeface(OxFonts.regular(context));
        ctxSub.setIncludeFontPadding(false);
        ctxText.addView(ctxSub, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, dp(CTX_SUB_H)));

        ctx.addView(ctxText, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        content.addView(ctx, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(CTX_H)));

        // ---------- 主摘要卡 ----------
        LinearLayout summaryWrap = new LinearLayout(context);
        summaryWrap.setOrientation(LinearLayout.VERTICAL);
        summaryWrap.setPadding(dp(CARD_MARGIN_H), dp(SUMMARY_GAP), dp(CARD_MARGIN_H), 0);

        summaryCard = new LinearLayout(context);
        summaryCard.setOrientation(LinearLayout.VERTICAL);
        summaryCard.setTag("summary");

        // 左侧色条 + 内容
        LinearLayout summaryInner = new LinearLayout(context);
        summaryInner.setOrientation(LinearLayout.VERTICAL);
        summaryInner.setPadding(dp(CARD_PAD), dp(CARD_PAD), dp(CARD_PAD), dp(CARD_PAD));

        // 标题行：主摘要 + 今天 09:41
        LinearLayout summaryHead = new LinearLayout(context);
        summaryHead.setOrientation(LinearLayout.HORIZONTAL);
        summaryHead.setGravity(Gravity.CENTER_VERTICAL);

        summaryTitle = new TextView(context);
        summaryTitle.setText("\u4e3b\u6458\u8981");
        summaryTitle.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13);
        summaryTitle.setTypeface(OxFonts.medium(context));
        summaryTitle.setIncludeFontPadding(false);
        summaryHead.addView(summaryTitle, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        summaryTime = new TextView(context);
        summaryTime.setTextSize(TypedValue.COMPLEX_UNIT_SP, 11);
        summaryTime.setTypeface(OxFonts.mono());
        summaryTime.setIncludeFontPadding(false);
        summaryHead.addView(summaryTime, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        summaryInner.addView(summaryHead, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(16)));

        // 正文
        summaryBody = new TextView(context);
        summaryBody.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
        summaryBody.setTypeface(OxFonts.regular(context));
        summaryBody.setIncludeFontPadding(false);
        // 设计稿行高 25.9dp = 14sp × 1.85。Android 的 multiplier 是相对
        // 字体自身行高（DM Sans 约 1.17 × 字号），换算后是 1.85 / 1.17 ≈ 1.58。
        summaryBody.setLineSpacing(0, 1.58f);
        // 正文高度完全按内容走。
        //
        // 原来固定 52dp：只有一行字时下面留一大片空白。改成 wrap_content
        // 后仍留空，因为 setMinLines(2) 强制两行。去掉最小行数，一行就
        // 占一行——卡片高度跟着内容走，不留无意义的空白。
        summaryBody.setMinLines(1);
        LinearLayout.LayoutParams bodyLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        bodyLp.topMargin = dp(9);
        summaryInner.addView(summaryBody, bodyLp);

        // 底部行：上次更新 + 查看完整
        LinearLayout summaryFootRow = new LinearLayout(context);
        summaryFootRow.setOrientation(LinearLayout.HORIZONTAL);
        summaryFootRow.setGravity(Gravity.CENTER_VERTICAL);

        summaryFoot = new TextView(context);
        summaryFoot.setTextSize(TypedValue.COMPLEX_UNIT_SP, 11);
        summaryFoot.setTypeface(OxFonts.regular(context));
        summaryFoot.setIncludeFontPadding(false);
        summaryFootRow.addView(summaryFoot, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        summaryMore = new TextView(context);
        summaryMore.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12);
        summaryMore.setTypeface(OxFonts.medium(context));
        summaryMore.setIncludeFontPadding(false);
        // 「查看完整」必须真的能点开。原来只设了文字，没有点击监听，
        // 点了毫无反应（M02 实测）。
        summaryMore.setClickable(true);
        summaryMore.setFocusable(true);
        summaryMore.setOnClickListener(v -> {
            if (onSection != null) onSection.onSection("summary");
        });
        org.telegram.ox.ui.motion.OxMotion.press(summaryMore);
        summaryFootRow.addView(summaryMore, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        LinearLayout.LayoutParams footLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(16));
        footLp.topMargin = dp(12);
        summaryInner.addView(summaryFootRow, footLp);

        // 左侧 3dp 绿条 + 右侧内容自适应高度（不用 FrameLayout MATCH_PARENT 子项，避免在 ScrollView 中被撑满整屏）
        LinearLayout summaryFrame = new LinearLayout(context);
        summaryFrame.setOrientation(LinearLayout.HORIZONTAL);

        View accentBar = new View(context);
        accentBar.setTag("summaryBar");
        summaryFrame.addView(accentBar, new LinearLayout.LayoutParams(
                dp(ACCENT_BAR_W), ViewGroup.LayoutParams.MATCH_PARENT));

        summaryFrame.addView(summaryInner, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        summaryCard.addView(summaryFrame, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        summaryWrap.addView(summaryCard, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        content.addView(summaryWrap, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        sectionsHost = new LinearLayout(context);
        sectionsHost.setOrientation(LinearLayout.VERTICAL);
        sectionsHost.setPadding(0, 0, 0, dp(28));
        sectionsHost.addView(buildSection("l3", "\u5e38\u9a7b\u6838\u5fc3\u8bb0\u5fc6\uff08L3\uff09",
                new String[][]{{"\u6682\u65e0\u5e38\u9a7b\u6838\u5fc3\u8bb0\u5fc6", "\u53ef\u5c06\u91cd\u8981 L2 \u8bb0\u5fc6\u664b\u7ea7\u4e3a\u5e38\u9a7b\uff08\u4e0a\u9650 20 \u6761 \u00b7 2000 tok\uff09"}}, null));
        sectionsHost.addView(buildSection("l2", "\u7ed3\u6784\u5316\u8bb0\u5fc6\uff08L2 \u00b7 memory.md\uff09",
                new String[][]{{"\u6682\u65e0\u7ed3\u6784\u5316\u8bb0\u5fc6", "\u70b9\u53f3\u4e0a\u89d2 \uff0b \u624b\u52a8\u6dfb\u52a0\uff0c\u6216\u5728\u5bf9\u8bdd\u4e2d\u8bb0\u5f55"}}, null));
        content.addView(sectionsHost, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        ctx.setVisibility(GONE);

        scroll.addView(content, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        root.addView(scroll, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f));

        // 手势条占位
        root.addView(new View(context), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(GESTURE_BAR_H)));

        addView(root, new LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));

        back.setOnClickListener(v -> {
            if (onBack != null) onBack.onBack();
        });
        org.telegram.ox.ui.motion.OxMotion.press(back);

        setSummary("主摘要", "", "还没有主摘要。记忆会在对话中逐步积累。", "", "查看完整 ›");
        summaryBody.setMaxLines(2);
        summaryBody.setEllipsize(android.text.TextUtils.TruncateAt.END);

        applyStyle();
    }

    // ---------- 对外 ----------

    public void setOnBack(@Nullable OnBack l) {
        this.onBack = l;
    }

    public void setOnSection(@Nullable OnSection l) {
        this.onSection = l;
    }

    public void setOnSwitchAgent(@Nullable Runnable r) {
        this.onSwitchAgent = r;
    }

    public void setOnAddMemory(@Nullable Runnable r) {
        this.onAddMemory = r;
    }

    public void setOnEntryClick(@Nullable OnEntryClick l) {
        this.onEntryClick = l;
    }

    public void setAgentHeader(@NonNull String agentName) {
        title.setText("\u8bb0\u5fc6 \u00b7 " + agentName + " \u25be");
        title.setContentDescription("\u5f53\u524d Agent\uff1a" + agentName + "\uff0c\u70b9\u51fb\u5207\u6362");
    }

    /** 设置真实的 L3 常驻预算与存储目录状态并显示顶部环形概览（M5.1 / R01）。 */
    public void setL3BudgetStatus(int count, int maxCount, int tokens, int maxTokens,
                                  @NonNull String storageDesc) {
        ctxRow.setVisibility(VISIBLE);
        int pctCount = maxCount > 0 ? Math.round(count * 100f / maxCount) : 0;
        int pctTok = maxTokens > 0 ? Math.round(tokens * 100f / maxTokens) : 0;
        int pct = Math.min(100, Math.max(pctCount, pctTok));
        ctxLabel.setText("L3 \u5e38\u9a7b\u9884\u7b97");
        ring.setPercent(pct);
        ringLabel.setText(pct + "%");
        ctxNum.setText(count + "/" + maxCount + " \u6761 \u00b7 " + tokens + "/" + maxTokens + " tok");
        ctxSub.setText(storageDesc);
    }

    /** 渲染真实 L3 常驻与 L2 结构化记忆条目列表（每行可点击编辑/晋级/回源/删除）。 */
    public void setMemoryLayers(
            @NonNull java.util.List<org.telegram.ox.OxMemoryOntology.Entry> l3,
            @NonNull java.util.List<org.telegram.ox.OxMemoryOntology.Entry> l2) {
        sectionsHost.removeAllViews();
        sectionsHost.addView(buildEntrySection(
                "l3",
                "\u5e38\u9a7b\u6838\u5fc3\u8bb0\u5fc6\uff08L3 \u00b7 \u6bcf\u6b21\u5bf9\u8bdd\u6ce8\u5165 \u00b7 " + l3.size() + " \u6761\uff09",
                l3,
                6,
                "\u6682\u65e0\u5e38\u9a7b\u6838\u5fc3\u8bb0\u5fc6",
                "\u70b9\u51fb\u65b0\u589e\u6216\u4ece\u4e0b\u65b9 L2 \u8bb0\u5fc6\u664b\u7ea7\uff08\u4e0a\u9650 20 \u6761 / 2000 tok\uff09",
                l3.size() > 6 ? ("\u67e5\u770b\u5168\u90e8 L3 (" + l3.size() + ")") : null));

        sectionsHost.addView(buildEntrySection(
                "l2",
                "\u7ed3\u6784\u5316\u8bb0\u5fc6\uff08L2 \u00b7 memory.md \u4e8b\u5b9e\u6e90 \u00b7 " + l2.size() + " \u6761\uff09",
                l2,
                8,
                "\u6682\u65e0 L2 \u7ed3\u6784\u5316\u8bb0\u5fc6",
                "\u70b9\u51fb\u624b\u52a8\u6dfb\u52a0\u4e00\u6761\u8bb0\u5fc6\uff0c\u6216\u5728\u5bf9\u8bdd\u4e2d\u81ea\u52a8\u63d0\u70bc",
                l2.isEmpty() ? null : ("\u67e5\u770b\u5168\u90e8\u4e0e\u641c\u7d22 (" + (l2.size() + l3.size()) + ")")));
        applyStyle();
    }

    @NonNull
    private View buildEntrySection(
            @NonNull String sectionId,
            @NonNull String heading,
            @NonNull java.util.List<org.telegram.ox.OxMemoryOntology.Entry> entries,
            int maxInline,
            @NonNull String emptyTitle,
            @NonNull String emptySub,
            @Nullable String moreLabel) {
        LinearLayout block = new LinearLayout(getContext());
        block.setOrientation(LinearLayout.VERTICAL);
        block.setPadding(dp(CARD_MARGIN_H), dp(BLOCK_GAP), dp(CARD_MARGIN_H), 0);

        TextView head = new TextView(getContext());
        head.setText(heading);
        head.setTextSize(TypedValue.COMPLEX_UNIT_SP, SECTION_SP);
        head.setTypeface(OxFonts.regular(getContext()));
        head.setIncludeFontPadding(false);
        head.setTag("sectionTitle");
        block.addView(head, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(SECTION_H)));

        LinearLayout card = new LinearLayout(getContext());
        card.setOrientation(LinearLayout.VERTICAL);
        card.setTag("sectionCard");
        LinearLayout.LayoutParams cardLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        cardLp.topMargin = dp(SECTION_GAP);

        if (entries.isEmpty()) {
            View emptyRow = buildRow(emptyTitle, emptySub);
            emptyRow.setClickable(true);
            emptyRow.setFocusable(true);
            emptyRow.setOnClickListener(v -> {
                if (onAddMemory != null) onAddMemory.run();
            });
            org.telegram.ox.ui.motion.OxMotion.press(emptyRow);
            card.addView(emptyRow);
        } else {
            int limit = Math.min(maxInline, entries.size());
            for (int i = 0; i < limit; i++) {
                if (i > 0) {
                    View line = new View(getContext());
                    line.setTag("rowDivider");
                    LinearLayout.LayoutParams lineLp = new LinearLayout.LayoutParams(
                            ViewGroup.LayoutParams.MATCH_PARENT, dp(1));
                    lineLp.leftMargin = dp(ROW_DIVIDER_PAD);
                    lineLp.rightMargin = dp(ROW_DIVIDER_PAD);
                    card.addView(line, lineLp);
                }
                final org.telegram.ox.OxMemoryOntology.Entry item = entries.get(i);
                String text = item.content == null ? "" : item.content.trim();
                String secTag = (item.section != null && !item.section.isEmpty())
                        ? ("[" + sectionShortLabel(item.section) + "] ") : "";
                String warn = item.sourceDeleted ? "\u26a0 \u539f\u5bf9\u8bdd\u5df2\u5220\u00b7\u5f85\u6838\u5b9e \u00b7 " : "";
                String sub = warn + secTag + "v" + Math.max(1, item.version) + " \u00b7 "
                        + org.telegram.ox.memory.OxMemoryLayers.humanSourceLabel(item.source);
                View r = buildRow(text, sub);
                r.setClickable(true);
                r.setFocusable(true);
                r.setOnClickListener(v -> {
                    if (onEntryClick != null) onEntryClick.onEntryClick(item);
                });
                org.telegram.ox.ui.motion.OxMotion.press(r);
                card.addView(r);
            }
        }

        if (moreLabel != null) {
            View line = new View(getContext());
            line.setTag("rowDivider");
            LinearLayout.LayoutParams lineLp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, dp(1));
            lineLp.leftMargin = dp(ROW_DIVIDER_PAD);
            lineLp.rightMargin = dp(ROW_DIVIDER_PAD);
            card.addView(line, lineLp);

            TextView more = new TextView(getContext());
            more.setText(moreLabel + "  \u203a");
            more.setTextSize(TypedValue.COMPLEX_UNIT_SP, MORE_SP);
            more.setTypeface(OxFonts.medium(getContext()));
            more.setIncludeFontPadding(false);
            more.setGravity(Gravity.CENTER);
            more.setClickable(true);
            more.setFocusable(true);
            more.setTag("sectionMore");
            more.setOnClickListener(v -> {
                if (onSection != null) onSection.onSection(sectionId);
            });
            org.telegram.ox.ui.motion.OxMotion.press(more);
            card.addView(more, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, dp(MORE_H)));
        }

        block.addView(card, cardLp);
        return block;
    }

    @NonNull
    private static String sectionShortLabel(@NonNull String sec) {
        switch (sec) {
            case "ABOUT_USER": return "\u5173\u4e8e\u6211";
            case "ABOUT_AGENT": return "\u5173\u4e8e\u52a9\u624b";
            case "CURRENT": return "\u5f53\u524d\u4e8b\u9879";
            case "CORE": return "\u6838\u5fc3";
            default: return sec;
        }
    }

    /** 设置上下文环。 */
    public void setContext(int percent, @NonNull String used, @NonNull String total,
                           @NonNull String sub) {
        ring.setPercent(percent);
        ringLabel.setText(percent + "%");
        ctxNum.setText(used + "  " + total);
        ctxSub.setText(sub);
    }

    /** 设置主摘要。 */
    public void setSummary(@NonNull String title, @NonNull String time, @NonNull String body,
                           @NonNull String foot, @NonNull String more) {
        summaryTitle.setText(title);
        summaryTime.setText(time);
        summaryBody.setText(body);
        summaryFoot.setText(foot);
        summaryMore.setText(more);
    }

    public void onSkinChanged() {
        applyStyle();
    }

    // ---------- 内部 ----------

    @NonNull
    private View buildSection(@NonNull String id, @NonNull String heading,
                              @NonNull String[][] rows, @Nullable String moreLabel) {
        LinearLayout block = new LinearLayout(getContext());
        block.setOrientation(LinearLayout.VERTICAL);
        block.setPadding(dp(CARD_MARGIN_H), dp(BLOCK_GAP), dp(CARD_MARGIN_H), 0);

        // 板块标题
        TextView head = new TextView(getContext());
        head.setText(heading);
        head.setTextSize(TypedValue.COMPLEX_UNIT_SP, SECTION_SP);
        head.setTypeface(OxFonts.regular(getContext()));
        head.setIncludeFontPadding(false);
        head.setTag("sectionTitle");
        block.addView(head, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(SECTION_H)));

        // 卡片
        LinearLayout card = new LinearLayout(getContext());
        card.setOrientation(LinearLayout.VERTICAL);
        card.setTag("sectionCard");
        LinearLayout.LayoutParams cardLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        cardLp.topMargin = dp(SECTION_GAP);

        for (int i = 0; i < rows.length; i++) {
            if (i > 0) {
                View line = new View(getContext());
                line.setTag("rowDivider");
                LinearLayout.LayoutParams lineLp = new LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT, dp(1));
                lineLp.leftMargin = dp(ROW_DIVIDER_PAD);
                lineLp.rightMargin = dp(ROW_DIVIDER_PAD);
                card.addView(line, lineLp);
            }
            card.addView(buildRow(rows[i][0], rows[i][1]));
        }

        // 查看全部
        if (moreLabel != null) {
            TextView more = new TextView(getContext());
            more.setText(moreLabel + "  \u203a");
            more.setTextSize(TypedValue.COMPLEX_UNIT_SP, MORE_SP);
            more.setTypeface(OxFonts.medium(getContext()));
            more.setIncludeFontPadding(false);
            more.setGravity(Gravity.CENTER);
            more.setClickable(true);
            more.setContentDescription("更多选项");
            more.setFocusable(true);
            more.setTag("sectionMore");
            more.setOnClickListener(v -> {
                if (onSection != null) onSection.onSection(id);
            });
            org.telegram.ox.ui.motion.OxMotion.press(more);
            card.addView(more, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, dp(MORE_H)));
        }

        block.addView(card, cardLp);
        return block;
    }

    @NonNull
    private View buildRow(@NonNull String title, @NonNull String sub) {
        LinearLayout row = new LinearLayout(getContext());
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setPadding(dp(ROW_PAD_H), 0, dp(ROW_PAD_H), 0);
        row.setTag("row");

        View dot = new View(getContext());
        dot.setTag("rowDot");
        LinearLayout.LayoutParams dotLp = new LinearLayout.LayoutParams(dp(DOT), dp(DOT));
        dotLp.rightMargin = dp(DOT_GAP);
        row.addView(dot, dotLp);

        LinearLayout col = new LinearLayout(getContext());
        col.setOrientation(LinearLayout.VERTICAL);
        col.setGravity(Gravity.CENTER_VERTICAL);

        TextView t = new TextView(getContext());
        t.setText(title);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, ROW_TITLE_SP);
        t.setTypeface(OxFonts.regular(getContext()));
        t.setIncludeFontPadding(false);
        t.setSingleLine(true);
        t.setTag("rowTitle");
        col.addView(t, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        TextView s = new TextView(getContext());
        s.setText(sub);
        s.setTextSize(TypedValue.COMPLEX_UNIT_SP, ROW_SUB_SP);
        s.setTypeface(OxFonts.regular(getContext()));
        s.setIncludeFontPadding(false);
        s.setSingleLine(true);
        s.setTag("rowSub");
        LinearLayout.LayoutParams subLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        subLp.topMargin = dp(3);
        col.addView(s, subLp);

        row.addView(col, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        row.setMinimumHeight(dp(ROW_H));
        return row;
    }

    private void applyStyle() {
        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
        int bg = page.color("background", 0xFFF6F2E9);
        int fg = page.color("foreground", 0xFF0A251F);
        int muted = page.color("muted", 0xFF666D60);
        int surface = page.color("surface", 0xFFFFFCF3);
        int warm = page.color("accentSoft", 0xFFF6F0DC);
        int accent = page.color("accent", 0xFFC8EF6A);
        int accentText = page.color("accentText", 0xFF567500);
        int divider = page.color("divider", 0xFFE3E1D6);

        root.setBackgroundColor(bg);
        title.setTextColor(fg);
        addBtn.setTextColor(accentText);
        View backView = root.findViewWithTag("back");
        if (backView instanceof ImageView) ((ImageView) backView).setColorFilter(fg);
        View moreView = root.findViewWithTag("more");
        if (moreView instanceof ImageView) ((ImageView) moreView).setColorFilter(fg);

        // 上下文
        ctxLabel.setTextColor(muted);
        ctxNum.setTextColor(fg);
        ctxSub.setTextColor(muted);
        ring.setColors(accent, divider);
        ringLabel.setTextColor(fg);

        // 主摘要卡：暖底 + 左侧 3dp 绿条
        GradientDrawable cardDraw = new GradientDrawable();
        cardDraw.setShape(GradientDrawable.RECTANGLE);
        cardDraw.setColor(warm);
        cardDraw.setCornerRadius(dp(CARD_RADIUS));
        summaryCard.setBackground(cardDraw);

        View summaryBar = summaryCard.findViewWithTag("summaryBar");
        if (summaryBar != null) {
            GradientDrawable barDraw = new GradientDrawable();
            barDraw.setShape(GradientDrawable.RECTANGLE);
            barDraw.setColor(accent);
            barDraw.setCornerRadii(new float[]{
                    dp(CARD_RADIUS), dp(CARD_RADIUS), 0, 0, 0, 0,
                    dp(CARD_RADIUS), dp(CARD_RADIUS)});
            summaryBar.setBackground(barDraw);
        }

        summaryTitle.setTextColor(accentText);
        summaryTime.setTextColor(accentText);
        summaryBody.setTextColor(fg);
        summaryFoot.setTextColor(muted);
        summaryMore.setTextColor(accentText);

        // 板块：按 tag 找，不靠 instanceof 猜
        styleSections(content, surface, warm, divider, fg, muted, accentText);
    }

    /**
     * 给三个板块上色。
     *
     * <p>按 tag 找元素，不靠 instanceof 判断类型：
     * LinearLayout 也是 View，先判断 View 会把整行涂成分隔线颜色。
     */
    private void styleSections(@NonNull View rootView, int surface, int warm, int divider,
                               int fg, int muted, int accentText) {
        // 板块标题
        java.util.List<View> titles = findAll(rootView, "sectionTitle");
        for (View v : titles) ((TextView) v).setTextColor(muted);

        // 卡片底
        java.util.List<View> cards = findAll(rootView, "sectionCard");
        for (View v : cards) {
            GradientDrawable d = new GradientDrawable();
            d.setShape(GradientDrawable.RECTANGLE);
            d.setColor(surface);
            d.setCornerRadius(dp(LIST_RADIUS));
            v.setBackground(d);
        }

        // 分隔线
        java.util.List<View> lines = findAll(rootView, "rowDivider");
        for (View v : lines) v.setBackgroundColor(divider);

        // 圆点
        java.util.List<View> dots = findAll(rootView, "rowDot");
        for (View v : dots) {
            GradientDrawable d = new GradientDrawable();
            d.setShape(GradientDrawable.OVAL);
            d.setColor(accentText);
            v.setBackground(d);
        }

        // 行文字
        for (View v : findAll(rootView, "rowTitle")) ((TextView) v).setTextColor(fg);
        for (View v : findAll(rootView, "rowSub")) ((TextView) v).setTextColor(muted);

        // 「查看全部」行：透明底 + 强调色居中（M03）。
        //
        // 原来是暖色底 + 底部圆角，整行像一块按钮压在卡片上，跟卡片本身
        // 的边框和按压不一致。按要求改成透明底，只留强调色文字。
        for (View v : findAll(rootView, "sectionMore")) {
            v.setBackground(null);
            ((TextView) v).setTextColor(accentText);
        }
    }

    /** 递归找所有带指定 tag 的 View。 */
    @NonNull
    private static java.util.List<View> findAll(@NonNull View rootView, @NonNull String tag) {
        java.util.List<View> out = new java.util.ArrayList<>();
        collect(rootView, tag, out);
        return out;
    }

    private static void collect(@NonNull View v, @NonNull String tag,
                                @NonNull java.util.List<View> out) {
        Object t = v.getTag();
        if (tag.equals(t)) out.add(v);
        if (v instanceof ViewGroup) {
            ViewGroup g = (ViewGroup) v;
            for (int i = 0; i < g.getChildCount(); i++) {
                collect(g.getChildAt(i), tag, out);
            }
        }
    }

    private int dp(float v) {
        return Math.round(TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, v, getResources().getDisplayMetrics()));
    }

    /**
     * 上下文环。
     *
     * <p>底环用浅色画整圈，进度环用强调色画一段。
     * 从 12 点方向开始顺时针。
     */
    private static final class RingView extends View {

        @NonNull private final Paint trackPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        @NonNull private final Paint progressPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        @NonNull private final RectF oval = new RectF();
        private int percent;
        private final float stroke;

        RingView(@NonNull Context context) {
            super(context);
            trackPaint.setStyle(Paint.Style.STROKE);
            progressPaint.setStyle(Paint.Style.STROKE);
            stroke = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, RING_STROKE,
                    getResources().getDisplayMetrics());
            trackPaint.setStrokeWidth(stroke);
            progressPaint.setStrokeWidth(stroke);
            trackPaint.setStrokeCap(Paint.Cap.ROUND);
            progressPaint.setStrokeCap(Paint.Cap.ROUND);
        }

        void setPercent(int p) {
            percent = Math.max(0, Math.min(100, p));
            invalidate();
        }

        void setColors(int progress, int track) {
            progressPaint.setColor(progress);
            trackPaint.setColor(track);
            invalidate();
        }

        @Override
        protected void onDraw(@NonNull Canvas canvas) {
            super.onDraw(canvas);
            float half = stroke / 2f;
            oval.set(half, half, getWidth() - half, getHeight() - half);
            canvas.drawArc(oval, 0, 360, false, trackPaint);
            canvas.drawArc(oval, -90, 360f * percent / 100f, false, progressPaint);
        }
    }
}
