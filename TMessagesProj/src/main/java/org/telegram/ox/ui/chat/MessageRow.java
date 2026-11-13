package org.telegram.ox.ui.chat;

import android.content.Context;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.icon.OxIconDrawable;
import org.telegram.ox.ui.icon.OxIcons;
import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.SkinEngine;

/**
 * 一行消息。严格按设计稿 3-7-3 C 版画。
 *
 * <p>结构（左右内边距 16dp）：
 * <pre>
 *   | 竖线 3dp | 11dp | 内容
 * </pre>
 *
 * <p>内容是两段：
 * <ul>
 *   <li>头像行：头像 28dp + 9dp + 名字，时间靠右；出向时头像和名字靠右</li>
 *   <li>正文：16sp / 行高 1.7；出向右对齐</li>
 * </ul>
 *
 * <p>thinking 和 tool_calling 走扁平行：竖线 + 标签 + meta + 展开箭头，
 * 点一下展开具体内容。两种行的结构完全一样，只有颜色和标签不同。
 *
 * <p>消息没有气泡背景，这是设计稿的明确选择。
 */
final class MessageRow extends FrameLayout {

    /** 长按回调。 */
    interface OnLongPress {
        void onLongPress(@NonNull ChatMessage msg, @NonNull View anchor);
    }

    /**
     * F-04：点助手名。入向消息（助手说的）名字可点，点了弹改昵称的输入框。
     *
     * <p>出向消息（用户自己说的）不触发——改自己的名字应该去账户设置，
     * 不是点消息。
     */
    interface OnNameClick {
        void onNameClick(@NonNull ChatMessage msg, @NonNull View anchor);
    }

    /** 展开状态变化回调，用来让 RecyclerView 重新量高度。 */
    interface OnExpandChanged {
        void onExpandChanged();
    }

    @Nullable private OnLongPress longPress;
    @Nullable private OnNameClick nameClick;
    @Nullable private OnExpandChanged expandChanged;
    @Nullable private ChatMessage bound;

    @NonNull private final LinearLayout root;
    @NonNull private final BarView bar;
    @NonNull private final LinearLayout content;
    @NonNull private final LinearLayout headRow;
    @NonNull private final TextView avatar;
    @NonNull private final TextView name;
    @NonNull private final TextView time;
    @NonNull private final TextView body;
    /** 结构化阅读视图。只有正文需要排版时才占位，纯文本仍走 body。 */
    @NonNull private final RichTextView rich;
    @NonNull private final OxAttachmentView attachment;
    @NonNull private final TextView plainTime;
    @NonNull private final TextView delivery;
    @NonNull private final LinearLayout flatRow;
    @NonNull private final TextView flatMark;
    @NonNull private final TextView flatLabel;
    @NonNull private final TextView flatMeta;
    @NonNull private final android.widget.ImageView flatChevron;
    @NonNull private final LinearLayout flatBody;
    @NonNull private final TextView flatBodyText;
    @NonNull private final TextView flatCode;
    @NonNull private final LinearLayout flatActions;
    @NonNull private final TextView copyOutput,copySource;
    @NonNull private final TextView previewStatus,openOutput;
    @Nullable private ToolPresentation toolPresentation;
    @Nullable private android.app.Dialog outputDialog;

    private boolean expanded;

    /**
     * 头像是否独立成列。
     *
     * <p>3-3 是独立列（竖线 2dp + 头像 30dp + 内容），
     * 3-7 是头像在内容行内（竖线 3dp + 内容，头像在内容里）。
     * 默认 3-7。
     */
    private boolean avatarInColumn;

    /**
     * 纯文本模式（3-4）：没有竖线、没有头像、没有名字，只有正文和时间。
     *
     * <p>设计稿 3-4 的消息从 x=20 起，宽 371，正文 16sp，
     * 时间 11sp 在正文下方。
     */
    private boolean plainMode;

    MessageRow(@NonNull Context context) {
        super(context);

        root = new LinearLayout(context);
        root.setOrientation(LinearLayout.HORIZONTAL);
        // 底部间距按消息类型在 bind 里设，这里先给普通行的值
        root.setPadding(dp(OxChatSpec.LIST_PAD_H), 0,
                dp(OxChatSpec.LIST_PAD_H), dp(OxChatSpec.ROW_GAP));

        // 竖线：自绘。高度由 BarView 自己按整行算，见 onDraw
        bar = new BarView(context);
        LinearLayout.LayoutParams barLp = new LinearLayout.LayoutParams(
                dp(OxChatSpec.BAR_W), ViewGroup.LayoutParams.MATCH_PARENT);
        barLp.rightMargin = dp(OxChatSpec.BAR_GAP);
        root.addView(bar, barLp);

        // 内容列
        content = new LinearLayout(context);
        content.setOrientation(LinearLayout.VERTICAL);
        root.addView(content, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        // ---------- 头像行 ----------
        headRow = new LinearLayout(context);
        headRow.setOrientation(LinearLayout.HORIZONTAL);
        headRow.setGravity(Gravity.CENTER_VERTICAL);
        headRow.setPadding(0, dp(OxChatSpec.HEAD_ROW_PAD_TOP), 0,
                dp(OxChatSpec.HEAD_ROW_PAD_BOTTOM));

        avatar = new TextView(context);
        avatar.setGravity(Gravity.CENTER);
        avatar.setTextSize(TypedValue.COMPLEX_UNIT_SP, OxChatSpec.AVATAR_SP);
        avatar.setTypeface(OxFonts.regular(context));
        avatar.setIncludeFontPadding(false);
        int av = dp(OxChatSpec.AVATAR);
        LinearLayout.LayoutParams avLp = new LinearLayout.LayoutParams(av, av);
        avLp.rightMargin = dp(OxChatSpec.AVATAR_GAP);
        headRow.addView(avatar, avLp);

        name = new TextView(context);
        name.setTextSize(TypedValue.COMPLEX_UNIT_SP, OxChatSpec.NAME_SP);
        name.setTypeface(OxFonts.medium(context));
        name.setSingleLine(true);
        name.setIncludeFontPadding(false);
        headRow.addView(name, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        View spacer = new View(context);
        headRow.addView(spacer, new LinearLayout.LayoutParams(0, 1, 1f));

        time = new TextView(context);
        time.setTextSize(TypedValue.COMPLEX_UNIT_SP, OxChatSpec.TIME_SP);
        time.setSingleLine(true);
        time.setIncludeFontPadding(false);
        time.setTypeface(OxFonts.mono());
        headRow.addView(time, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        content.addView(headRow, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // ---------- 正文 ----------
        body = new TextView(context);
        // 字号跟用户设置走（Q03）。原来写死 BODY_SP，排版页改字号
        // 聊天正文看不到任何变化。
        body.setTextSize(TypedValue.COMPLEX_UNIT_SP, OxChatSpec.bodySp());
        body.setTypeface(OxFonts.body(context));
        body.setIncludeFontPadding(false);
        body.setLineSpacing(0, OxChatSpec.BODY_LINE_MULT);
        content.addView(body, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // 结构化阅读：跟 body 同一个位置，二选一显示。
        rich = new RichTextView(context);
        rich.setVisibility(GONE);
        content.addView(rich, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        attachment=new OxAttachmentView(context);
        LinearLayout.LayoutParams attachmentLp=new LinearLayout.LayoutParams(-1,-2);
        attachmentLp.topMargin=dp(12);
        content.addView(attachment,attachmentLp);

        // 3-4 纯文本模式专用：时间单独一行，放在正文下面
        plainTime = new TextView(context);
        plainTime.setTextSize(TypedValue.COMPLEX_UNIT_SP, OxChatSpec.TIME_SP);
        plainTime.setTypeface(OxFonts.mono());
        plainTime.setIncludeFontPadding(false);
        plainTime.setVisibility(GONE);
        LinearLayout.LayoutParams ptLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(14));
        ptLp.topMargin = dp(6);
        content.addView(plainTime, ptLp);

        delivery = new TextView(context);
        delivery.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12);
        delivery.setTypeface(OxFonts.regular(context));
        delivery.setIncludeFontPadding(false);
        org.telegram.ox.OxTextMetrics.apply(delivery, org.telegram.ox.OxTextMetrics.META);
        LinearLayout.LayoutParams deliveryLp = new LinearLayout.LayoutParams(-1, -2);
        deliveryLp.topMargin = dp(8);
        content.addView(delivery, deliveryLp);

        // ---------- 扁平行（thinking / tool_calling）----------
        flatRow = new LinearLayout(context);
        flatRow.setOrientation(LinearLayout.HORIZONTAL);
        flatRow.setGravity(Gravity.CENTER_VERTICAL);
        flatRow.setMinimumHeight(dp(48));
        flatRow.setPadding(dp(10),dp(8),dp(10),dp(8));

        flatMark = new TextView(context);
        flatMark.setTextSize(TypedValue.COMPLEX_UNIT_SP, OxChatSpec.FLAT_META_SP);
        flatMark.setTypeface(OxFonts.regular(context));
        flatMark.setIncludeFontPadding(false);
        LinearLayout.LayoutParams markLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        markLp.rightMargin = dp(4);
        flatRow.addView(flatMark, markLp);

        flatLabel = new TextView(context);
        flatLabel.setTextSize(TypedValue.COMPLEX_UNIT_SP, OxChatSpec.FLAT_LABEL_SP);
        flatLabel.setTypeface(OxFonts.medium(context));
        flatLabel.setLetterSpacing(OxChatSpec.FLAT_LABEL_LETTER_SPACING
                / OxChatSpec.FLAT_LABEL_SP);
        flatLabel.setIncludeFontPadding(false);
        flatRow.addView(flatLabel, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        flatMeta = new TextView(context);
        flatMeta.setTextSize(TypedValue.COMPLEX_UNIT_SP, OxChatSpec.FLAT_META_SP);
        flatMeta.setTypeface(OxFonts.mono());
        flatMeta.setIncludeFontPadding(false);
        flatMeta.setSingleLine(true);
        flatMeta.setEllipsize(android.text.TextUtils.TruncateAt.END);
        LinearLayout.LayoutParams metaLp = new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT,1f);
        metaLp.leftMargin = dp(10);
        metaLp.rightMargin=dp(10);
        flatRow.addView(flatMeta, metaLp);

        flatChevron = new android.widget.ImageView(context);
        flatChevron.setImageDrawable(new OxIconDrawable(OxIcons.get("chevron")));
        int ch = dp(20);
        flatRow.addView(flatChevron, new LinearLayout.LayoutParams(ch, ch));

        content.addView(flatRow, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // 展开内容
        flatBody = new LinearLayout(context);
        flatBody.setOrientation(LinearLayout.VERTICAL);
        flatBody.setVisibility(GONE);
        int fbTop = dp(OxChatSpec.FLAT_BODY_GAP);
        flatBody.setPadding(dp(12), fbTop, dp(12), dp(12));

        flatBodyText = new TextView(context);
        flatBodyText.setTextSize(TypedValue.COMPLEX_UNIT_SP, OxChatSpec.FLAT_BODY_SP);
        flatBodyText.setTypeface(OxFonts.regular(context));
        flatBodyText.setIncludeFontPadding(false);
        flatBodyText.setLineSpacing(0, OxChatSpec.FLAT_BODY_LINE_MULT);
        flatBody.addView(flatBodyText, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        flatCode = new TextView(context);
        flatCode.setTextSize(TypedValue.COMPLEX_UNIT_SP, OxChatSpec.FLAT_CODE_SP);
        flatCode.setLineSpacing(0, OxChatSpec.FLAT_CODE_LINE_MULT);
        flatCode.setTypeface(OxFonts.mono());
        flatCode.setIncludeFontPadding(false);
        LinearLayout.LayoutParams codeLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        codeLp.topMargin = dp(OxChatSpec.FLAT_CODE_GAP);
        flatCode.setHorizontallyScrolling(false);
        flatCode.setPadding(0,dp(8),0,dp(8));
        flatBody.addView(flatCode, codeLp);
        previewStatus=new TextView(context);previewStatus.setTextSize(12);org.telegram.ox.OxTextMetrics.apply(previewStatus, org.telegram.ox.OxTextMetrics.DIALOG);
        previewStatus.setPadding(0,dp(8),0,dp(8));flatBody.addView(previewStatus,new LinearLayout.LayoutParams(-1,-2));
        openOutput=new TextView(context);openOutput.setText("查看完整输出");openOutput.setTextSize(12);
        openOutput.setContentDescription("查看完整工具输出");
        flatBody.addView(openOutput,new LinearLayout.LayoutParams(-2,-2));
        openOutput.setOnClickListener(v->{if(toolPresentation!=null&&outputDialog==null)outputDialog=ToolOutputReader.show(getContext(),toolPresentation.body,()->outputDialog=null);});
        org.telegram.ox.ui.motion.OxMotion.press(openOutput);
        flatActions=new LinearLayout(context);
        flatActions.setOrientation(LinearLayout.HORIZONTAL);
        flatActions.setBaselineAligned(false);
        flatActions.setGravity(Gravity.END|Gravity.CENTER_VERTICAL);
        flatActions.setPadding(0,dp(12),0,0);
        copyOutput=new TextView(context);copyOutput.setText("复制输出");
        copySource=new TextView(context);copySource.setText("复制记录");
        for(TextView action:new TextView[]{copyOutput,copySource}){
            action.setTextSize(12);action.setTypeface(OxFonts.medium(context));
            LinearLayout.LayoutParams actionLp=new LinearLayout.LayoutParams(-2,-2);
            actionLp.leftMargin=dp(8);
            flatActions.addView(action,actionLp);
            org.telegram.ox.ui.motion.OxMotion.press(action);
        }
        copyOutput.setOnClickListener(v->copyTool(false));
        copySource.setOnClickListener(v->copyTool(true));
        flatBody.addView(flatActions,new LinearLayout.LayoutParams(-1,-2));

        content.addView(flatBody, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        addView(root, new LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // 点扁平行展开 / 收起
        flatRow.setOnClickListener(v -> toggleExpanded());
        org.telegram.ox.ui.motion.OxMotion.press(flatRow);
    }

    /** 切换成 3-3 的布局：头像独立成列。 */
    void setAvatarInColumn(boolean inColumn) {
        avatarInColumn = inColumn;
        applyAvatarLayout();
    }

    /** 切换成 3-4 的布局：纯文本，无竖线无头像。 */
    void setPlainMode(boolean plain) {
        plainMode = plain;
    }

    /** F-04：设置名字点击回调。 */
    void setNameClick(@Nullable OnNameClick l) {
        nameClick = l;
    }

    void setLongPress(@Nullable OnLongPress l) {
        this.longPress = l;
    }

    void setOnExpandChanged(@Nullable OnExpandChanged l) {
        this.expandChanged = l;
    }

    private void toggleExpanded() {
        expanded = !expanded;
        // The full content height comes from the next real layout, including large
        // fonts and action padding; do not freeze an early measured height.
        flatBody.getLayoutParams().height=ViewGroup.LayoutParams.WRAP_CONTENT;
        // 展开和收起都要有动效（B06）。
        //
        // 原来只有展开走 fadeSlideIn，收起是 setVisibility(GONE) 硬切——
        // 同一个开关两个方向，一个渐变一个瞬消，手感不对称。
        // 收起用 fadeSlideOut，减少动态时两个方向都直接到位。
        if(expanded){
            flatBody.setVisibility(VISIBLE);
            org.telegram.ox.ui.motion.OxMotion.fadeSlideIn(flatBody,0);
        }else{
            org.telegram.ox.ui.motion.OxMotion.fadeSlideOut(flatBody,0);
            flatBody.setVisibility(GONE);
        }
        rotateChevron();
        updateExpandDescription();
        if (expandChanged != null) expandChanged.onExpandChanged();
    }

    @Nullable String boundId(){return bound==null?null:bound.id;}

    /**
     * 当前消息的作用域（2026-11-12，UI-14）。
     *
     * <p><b>为什么需要这个方法</b>：ChatMessage.scope 从 2026-11-11 就算出来了
     * （ScopeKey.ofMessage(dialogId, agentId, messageId)），但 MessageRow 里
     * 所有 SkinEngine.resolve(...) 的第 4 个参数都硬编码 null——等于永远用
     * ScopeKey.GLOBAL。
     *
     * <p>结果：七层合并链的第 5-7 层（会话 / agent / 单条消息）在渲染路径上
     * 是死代码。用户给某个 agent 单独配色，界面上不会有任何变化。
     *
     * <p>这个方法把 bound 的 scope 接进解析调用。bound 为 null 时回落 GLOBAL
     * （resolve 内部会把 null 当 GLOBAL，所以直接返回 null 也安全）。
     */
    @Nullable
    private org.telegram.ox.ui.skin.ScopeKey scopeOf() {
        return bound == null ? null : bound.scope;
    }

    boolean isExpanded(){return expanded;}

    /**
     * M4.1：静默折叠——用于「单展开」把其它已展开的组收起来。
     *
     * <p>不播动画、不回调 {@link #expandChanged}，避免在 adapter 的展开回调里
     * 再触发一轮回调造成循环。
     */
    void collapseQuietly() {
        if (!expanded) return;
        expanded = false;
        if (flatBody != null) {
            flatBody.getLayoutParams().height = ViewGroup.LayoutParams.WRAP_CONTENT;
            flatBody.setVisibility(GONE);
        }
        rotateChevron();
        updateExpandDescription();
    }
    private void updateExpandDescription(){
        flatRow.setContentDescription(flatLabel.getText()+" · "+flatMeta.getText()+" · "+(expanded?"收起详情":"展开详情"));
    }
    private void copyTool(boolean raw){
        if(toolPresentation==null)return;
        android.content.ClipboardManager clipboard=(android.content.ClipboardManager)getContext().getSystemService(Context.CLIPBOARD_SERVICE);
        if(clipboard!=null)clipboard.setPrimaryClip(android.content.ClipData.newPlainText(raw?"tool record":"tool content",raw?toolPresentation.source:toolPresentation.body));
    }

    private void rotateChevron() {
        org.telegram.ox.ui.motion.OxMotion.rotate(flatChevron, expanded ? 90f : 0f);
    }

    /**
     * 按模式重排头像位置。
     *
     * <p>3-3 模式：头像从内容行里拿出来，放到 root 里竖线之后。
     * 3-7 模式：头像回到内容行里，和名字并列。
     */
    private void applyAvatarLayout() {
        if (avatarInColumn) {
            // 从内容行里移除
            if (avatar.getParent() == headRow) headRow.removeView(avatar);
            // 加到 root 里，竖线之后（入向在左，出向在右，见 placeAvatar）
            if (avatar.getParent() == null) {
                LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                        dp(30), dp(30));
                lp.rightMargin = dp(10);
                lp.topMargin = dp(2);
                root.addView(avatar, 1, lp);
            }
            // 竖线改 2dp
            LinearLayout.LayoutParams barLp =
                    (LinearLayout.LayoutParams) bar.getLayoutParams();
            barLp.width = dp(2);
            barLp.rightMargin = dp(10);
            bar.setLayoutParams(barLp);
        } else {
            // 从 root 里移除
            if (avatar.getParent() == root) root.removeView(avatar);
            // 竖线改回 3dp
            LinearLayout.LayoutParams barLp =
                    (LinearLayout.LayoutParams) bar.getLayoutParams();
            barLp.width = dp(OxChatSpec.BAR_W);
            barLp.rightMargin = dp(OxChatSpec.BAR_GAP);
            bar.setLayoutParams(barLp);
        }
    }

    /**
     * 3-3 模式下把头像放到正确的一侧。
     *
     * <p>设计稿：入向头像在左（x=28），出向头像在右（x=365）。
     * root 里是「竖线 + 头像 + 内容」三段，出向时头像挪到最后。
     */
    /**
     * 摆竖线。
     *
     * <p>Agent 消息的竖线在左，自己的消息在右。竖线是 root 的第一个子 View，
     * 换边靠改它的 LayoutParams 和 root 的排列方向。
     */
    private void placeBar(boolean out) {
        LinearLayout.LayoutParams lp = (LinearLayout.LayoutParams) bar.getLayoutParams();
        if (out) {
            // 自己：竖线靠右，右边距归零，左边距给内容留空
            lp.rightMargin = 0;
            lp.leftMargin = dp(OxChatSpec.BAR_GAP);
            root.setLayoutDirection(android.view.View.LAYOUT_DIRECTION_LTR);
            // 竖线是第一个子 View，要挪到最后才靠右
            root.removeView(bar);
            root.addView(bar, lp);
        } else {
            // Agent：竖线靠左
            lp.leftMargin = 0;
            lp.rightMargin = dp(OxChatSpec.BAR_GAP);
            root.removeView(bar);
            root.addView(bar, 0, lp);
        }
    }

    private void placeAvatar(boolean out) {
        if (!avatarInColumn) return;
        if (avatar.getParent() != root) return;

        root.removeView(avatar);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                dp(30), dp(30));
        lp.topMargin = dp(2);
        if (out) {
            lp.leftMargin = dp(10);
            root.addView(avatar, lp);          // 末尾
        } else {
            lp.rightMargin = dp(10);
            root.addView(avatar, 1, lp);       // 竖线之后
        }
    }

    /**
     * 绑定正文：能结构化就结构化，否则回退到原来的单 TextView。
     *
     * <p>回退不是降级：纯文本、超长正文和解析预算用完的情况都走 body，
     * 显示的字跟原来完全一样。结构化只改变同一批字符怎么排。
     */
    private void bindBody(@NonNull ChatMessage msg, boolean attachmentOnly) {
        boolean shown = !attachmentOnly;
        if (!shown) {
            body.setVisibility(GONE);
            rich.setVisibility(GONE);
            return;
        }
        boolean structured = rich.bind(msg.text());
        if (structured) {
            body.setVisibility(GONE);
            rich.setVisibility(VISIBLE);
        } else {
            rich.setVisibility(GONE);
            body.setVisibility(VISIBLE);
            // B05：纯文本路径也要去掉首尾无语义的空行。
            // 模型回复常以空行开头或结尾，直接 setText 会在消息上下
            // 各留一截空白，看起来像排版错误。中间的空行保留——那是
            // 作者的分段意图。
            //
            // 中文与西文之间加半角空格，读起来更透气。
            // 用 panguSafe 跳过代码块 / 行内代码 / URL——那些地方加空格会破坏内容。
            body.setText(org.telegram.ox.OxText.panguSafe(
                    org.telegram.ox.OxTextMetrics.collapseBlankLines(trimBlankEdges(msg.text()))));
        }
    }

    /**
     * 去掉首尾空行，保留中间空行。
     *
     * <p>只处理换行与空白字符，不动正文内容；全是空白时返回空串，
     * 由调用方按空消息处理。
     */
    @NonNull
    private static String trimBlankEdges(@Nullable String source) {
        if (source == null || source.isEmpty()) return "";
        int start = 0;
        int end = source.length();
        // 头部：跳过所有前导空白行
        while (start < end) {
            char c = source.charAt(start);
            if (c == '\n' || c == '\r') {
                start++;
            } else if (c == ' ' || c == '\t') {
                // 行首空格：只有整行都是空白才跳过
                int probe = start;
                while (probe < end && (source.charAt(probe) == ' ' || source.charAt(probe) == '\t')) probe++;
                if (probe < end && source.charAt(probe) != '\n' && source.charAt(probe) != '\r') break;
                start = probe;
            } else {
                break;
            }
        }
        // 尾部：跳过所有尾随空白行
        while (end > start) {
            char c = source.charAt(end - 1);
            if (c == '\n' || c == '\r') {
                end--;
            } else if (c == ' ' || c == '\t') {
                int probe = end;
                while (probe > start && (source.charAt(probe - 1) == ' ' || source.charAt(probe - 1) == '\t')) probe--;
                if (probe > start && source.charAt(probe - 1) != '\n' && source.charAt(probe - 1) != '\r') break;
                end = probe;
            } else {
                break;
            }
        }
        return start >= end ? "" : source.substring(start, end);
    }

    void bind(@NonNull ChatMessage msg,@Nullable Boolean savedExpanded) {
        bound = msg;
        // F-11：给气泡本身设无障碍语义，TalkBack 念「谁说的、什么类型、内容摘要」。
        //
        // 原来只有子 View 的零散 contentDescription，TalkBack 会把整块
        // 念一遍，听不出「谁说的」。现在整行一句话。
        setContentDescription(org.telegram.ox.ui.chat.OxMessageA11y.describe(
                msg.isOut(),
                msg.sender(),
                org.telegram.ox.ui.chat.OxMessageA11y.fromChatKind(msg.kind.name()),
                msg.text(),
                msg.entry.fileName,
                formatTime(msg.ts())));
        String status = deliveryLabel(msg.entry.delivery);
        delivery.setText(status);
        delivery.setVisibility(status.isEmpty() ? GONE : VISIBLE);
        delivery.setGravity(msg.isOut() ? Gravity.END : Gravity.START);

        View.OnLongClickListener lp = v -> {
            if (longPress != null) {
                longPress.onLongPress(msg, v);
                return true;
            }
            return false;
        };
        setOnLongClickListener(lp);
        body.setOnLongClickListener(lp);
        rich.setOnLongClickListener(lp);
        attachment.bind(msg.kind==ChatMessage.Kind.IMAGE||msg.kind==ChatMessage.Kind.FILE?msg.entry:null,lp);

        boolean out = msg.isOut();
        boolean flat = msg.kind == ChatMessage.Kind.TOOL || msg.kind == ChatMessage.Kind.WORKING;
        boolean media = msg.kind == ChatMessage.Kind.IMAGE || msg.kind == ChatMessage.Kind.FILE;
        boolean attachmentOnly = media && (msg.text().isEmpty() ||
                (msg.kind == ChatMessage.Kind.FILE && msg.text().equals("📎 " + msg.entry.fileName)));

        // 3-4 纯文本模式：隐藏竖线和头像行，正文左对齐，时间在下方
        if (plainMode&&!flat) {
            bar.setVisibility(GONE);
            headRow.setVisibility(GONE);
            bindBody(msg, attachmentOnly);
            flatRow.setVisibility(GONE);
            flatBody.setVisibility(GONE);
            body.setGravity(Gravity.START);
            root.setPadding(dp(20), 0, dp(20), dp(12));
            // 时间单独一行放在正文下面（headRow 隐藏了，时间不能放那里）
            plainTime.setText(formatTime(msg.ts()));
            plainTime.setVisibility(VISIBLE);
            reapplyStyle();
            return;
        }

        // 头像行：出向靠右，入向靠左
        headRow.setGravity(out ? (Gravity.CENTER_VERTICAL | Gravity.END)
                : (Gravity.CENTER_VERTICAL | Gravity.START));

        String sender = msg.sender();
        avatar.setText(sender.isEmpty() ? "?" : sender.substring(0, 1));
        name.setText(sender);
        time.setText(formatTime(msg.ts()));

        // F-04：入向消息的名字可点，点了弹改昵称的输入框。
        //
        // 只给入向（助手说的）挂——出向是用户自己，改名字该去账户设置，
        // 不该点消息。点击目标加下划线提示可点（Material 的做法）。
        if (!out && nameClick != null) {
            final ChatMessage bound = msg;
            name.setOnClickListener(v -> nameClick.onNameClick(bound, v));
            name.setPaintFlags(name.getPaintFlags()
                    | android.graphics.Paint.UNDERLINE_TEXT_FLAG);
            name.setClickable(true);
        } else {
            name.setOnClickListener(null);
            name.setPaintFlags(name.getPaintFlags()
                    & ~android.graphics.Paint.UNDERLINE_TEXT_FLAG);
            name.setClickable(false);
        }

        // 3-3 模式下头像独立成列，不参与内容行的重排
        if (avatarInColumn) {
            placeAvatar(out);
            headRow.removeAllViews();
            headRow.addView(name, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
            View sp = new View(getContext());
            headRow.addView(sp, new LinearLayout.LayoutParams(0, 1, 1f));
            headRow.addView(time, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
            headRow.setGravity(out ? (Gravity.CENTER_VERTICAL | Gravity.END)
                    : (Gravity.CENTER_VERTICAL | Gravity.START));
        } else if (out) {
            headRow.removeAllViews();
            headRow.addView(time, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
            View sp = new View(getContext());
            LinearLayout.LayoutParams spLp = new LinearLayout.LayoutParams(0, 1, 1f);
            headRow.addView(sp, spLp);
            headRow.addView(name, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
            LinearLayout.LayoutParams avLp = new LinearLayout.LayoutParams(
                    dp(OxChatSpec.AVATAR), dp(OxChatSpec.AVATAR));
            avLp.leftMargin = dp(OxChatSpec.AVATAR_GAP);
            headRow.addView(avatar, avLp);
        } else {
            headRow.removeAllViews();
            LinearLayout.LayoutParams avLp = new LinearLayout.LayoutParams(
                    dp(OxChatSpec.AVATAR), dp(OxChatSpec.AVATAR));
            avLp.rightMargin = dp(OxChatSpec.AVATAR_GAP);
            headRow.addView(avatar, avLp);
            headRow.addView(name, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
            View sp = new View(getContext());
            headRow.addView(sp, new LinearLayout.LayoutParams(0, 1, 1f));
            headRow.addView(time, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        }

        plainTime.setVisibility(GONE);

        if (flat) {
            body.setVisibility(GONE);
            flatRow.setVisibility(VISIBLE);
            bindFlat(msg,savedExpanded);
        } else {
            bindBody(msg, attachmentOnly);
            flatRow.setVisibility(GONE);
            flatBody.setVisibility(GONE);
            // 消息气泡靠右或靠左由布局参数决定；气泡内文字统一左对齐。
            // 按方向设置 gravity 会让用户消息的每一行都右对齐，多行中文行首参差。
            body.setGravity(Gravity.START);
        }

        // 扁平行没有头像行，隐藏
        headRow.setVisibility(flat ? GONE : VISIBLE);

        // 两种消息都画竖线：Agent 消息在左，自己的消息在右。
        // 位置在 placeBar 里按方向摆。
        //
        // M5.17：设置里的「消息引导线」开关此前没有消费方——竖线永远显示。
        // 现在按开关控制；关闭时只是不画竖线，排布与间距不变，避免布局跳动。
        bar.setVisibility(org.telegram.ox.OxMode.isShowRail() ? VISIBLE : GONE);
        placeBar(out);

        // 底部间距：扁平行 14dp，普通行 20dp
        root.setPadding(dp(OxChatSpec.LIST_PAD_H), 0, dp(OxChatSpec.LIST_PAD_H),
                dp(flat ? OxChatSpec.FLAT_ROW_GAP : OxChatSpec.ROW_GAP));

        reapplyStyle();
    }

    /** Keep protocol facts separate from the decorative legacy message body. */
    private void bindFlat(@NonNull ChatMessage msg,@Nullable Boolean savedExpanded) {
        boolean tool = msg.kind == ChatMessage.Kind.TOOL;
        String text = msg.text();

        if (tool) {
            toolPresentation=ToolPresentation.of(msg.entry);
            flatMark.setText(toolPresentation.mark());
            flatLabel.setText(toolPresentation.label());
            flatMeta.setText(toolPresentation.name);
        } else {
            toolPresentation=null;
            flatMark.setText("");
            flatLabel.setText("思考中");
            flatMeta.setText(extractThinkDuration(text));
        }

        // 展开内容
        String title = msg.flatTitle == null ? "" : msg.flatTitle;
        String bodyText = msg.flatBody == null ? "" : msg.flatBody;
        String code = msg.flatCode == null ? "" : msg.flatCode;
        if(toolPresentation!=null){
            title=toolPresentation.name;
            bodyText=toolPresentation.section()+(toolPresentation.identity.isEmpty()?"":" · "+toolPresentation.identity);
            if(!toolPresentation.explanation.isEmpty())bodyText+="\n\n"+toolPresentation.explanation;
            code=toolPresentation.body;
            copyOutput.setText(toolPresentation.copyLabel());
            copyOutput.setContentDescription(copyOutput.getText());
            copySource.setContentDescription("复制工具原始记录");
        }
        flatActions.setVisibility(tool?VISIBLE:GONE);

        flatBodyText.setText(bodyText);
        flatBodyText.setVisibility(bodyText.isEmpty() ? GONE : VISIBLE);
        int previewEnd=TextChunks.end(code,0,4096);
        boolean preview=tool&&previewEnd<code.length();
        flatCode.setText(preview?code.substring(0,previewEnd):code);
        previewStatus.setText(preview?"预览前 "+previewEnd+" / "+code.length()+" 字符；复制保留完整内容。":"");
        previewStatus.setVisibility(preview?VISIBLE:GONE);openOutput.setVisibility(preview?VISIBLE:GONE);
        flatCode.setVisibility(code.isEmpty() ? GONE : VISIBLE);

        // 标题只在 tool_calling 用，加粗小一号
        if (!title.isEmpty()) {
            flatBodyText.setText(title + (bodyText.isEmpty() ? "" : "\n" + bodyText));
            flatBodyText.setVisibility(VISIBLE);
        }

        // 默认展开状态
        expanded = savedExpanded==null?msg.defaultExpanded:savedExpanded;

        flatBody.setVisibility(expanded ? VISIBLE : GONE);
        flatChevron.setRotation(expanded ? 90f : 0f);
        updateExpandDescription();
    }

    /** 从 "thinking 2.4s" 里取出 "2.4s"。 */
    @NonNull
    private static String extractThinkDuration(@NonNull String text) {
        String t = text.trim();
        if (t.startsWith("thinking")) {
            return t.substring("thinking".length()).trim();
        }
        return "";
    }

    /** 皮肤变了只重取样式，不重建视图。 */
    void reapplyStyle() {
        if (bound == null) return;

        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, scopeOf());
        int text = page.color("foreground", 0xFF0A251F);
        int secondary = page.color("secondary", 0xFF4C5C4F);
        int muted = page.color("muted", 0xFF666D60);
        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) {
            boolean dark = SkinEngine.isDark();
            text = org.telegram.ox.ui.shell.OxMaterial.foreground(dark);
            secondary = org.telegram.ox.ui.shell.OxMaterial.muted(dark);
            muted = dark ? 0xFF9A9EA6 : 0xFF72767F;
        }

        // 字号和字体在每次 bind 时重设。
        //
        // MessageRow 是复用的：setTextSize 只在构造时调一次，用户改了
        // 字号后旧行不会跟着变（Q03 实测：改成「特大」聊天正文行高不变）。
        // reapplyStyle 每次 bind 都跑，把字号和字体放这里才对。
        org.telegram.ox.ui.skin.ScopeKey rowScope = scopeOf();
        body.setTextSize(TypedValue.COMPLEX_UNIT_SP, OxChatSpec.bodySp(rowScope));
        body.setLineSpacing(0, OxChatSpec.bodyLineMult(rowScope));
        body.setTypeface(OxFonts.body(getContext()));

        // 2026-11-12（UI-14）：正文走 RichTextView 时，它自己 resolve 颜色与字号。
        rich.setScope(rowScope);

        name.setTextColor(secondary);
        time.setTextColor(muted);
        body.setTextColor(text);

        // 2026-11-12（UI-14）：消息形态——竖线 / 气泡。
        //
        // 默认 BUBBLE_NONE 是 3-7 布局（竖线 + 头像 + 文字），没有气泡底。
        // 选 BUBBLE_ON 后，用户消息带气泡底和圆角，助手消息保持无底
        // （OxMessageCardStyle.bubbleFor 对入向返回 null）。
        if (org.telegram.ox.ui.chat.OxChatSpec.bubbleForm
                == org.telegram.ox.ui.chat.OxChatSpec.BUBBLE_ON) {
            android.graphics.drawable.GradientDrawable bubble =
                    OxMessageCardStyle.bubbleFor(
                            bound.isOut(),
                            SkinEngine.isDark(),
                            page.color("accentText", 0xFF567500),
                            getResources().getDisplayMetrics().density);
            body.setBackground(bubble);
            int padH = Math.round(12 * getResources().getDisplayMetrics().density);
            int padV = Math.round(8 * getResources().getDisplayMetrics().density);
            body.setPadding(padH, padV, padH, padV);
            // 气泡要按内容收缩，不能铺满整行。
            // body 原本是 MATCH_PARENT（3-7 布局正文占满宽度），
            // 直接加背景会变成整行底色，看起来不像气泡。
            body.setMaxWidth((int) (getResources().getDisplayMetrics().widthPixels
                    * OxChatSpec.BUBBLE_MAX_WIDTH_FRACTION));
            android.widget.LinearLayout.LayoutParams lp =
                    (android.widget.LinearLayout.LayoutParams) body.getLayoutParams();
            if (lp != null) {
                lp.width = android.view.ViewGroup.LayoutParams.WRAP_CONTENT;
                lp.gravity = bound.isOut()
                        ? android.view.Gravity.END : android.view.Gravity.START;
                body.setLayoutParams(lp);
            }
        } else {
            body.setBackground(null);
            body.setPadding(0, 0, 0, 0);
            body.setMaxWidth(Integer.MAX_VALUE);
            android.widget.LinearLayout.LayoutParams lp =
                    (android.widget.LinearLayout.LayoutParams) body.getLayoutParams();
            if (lp != null) {
                lp.width = android.view.ViewGroup.LayoutParams.MATCH_PARENT;
                lp.gravity = android.view.Gravity.START;
                body.setLayoutParams(lp);
            }
        }

        rich.restyle();
        flatMeta.setTextColor(muted);
        flatBodyText.setTextColor(secondary);
        previewStatus.setTextColor(secondary);
        flatCode.setTextColor(secondary);

        // 竖线颜色按消息类型
        int barColor;
        if (bound.kind == ChatMessage.Kind.TOOL) {
            barColor=toolPresentation!=null&&toolPresentation.failure()
                    ?org.telegram.ox.ui.shell.OxAction.ink(org.telegram.ox.ui.shell.OxAction.Role.DANGER,SkinEngine.isDark())
                    :toolPresentation!=null&&toolPresentation.state==ToolPresentation.State.CALL
                    ?org.telegram.ox.ui.shell.OxAction.ink(org.telegram.ox.ui.shell.OxAction.Role.PRIMARY,SkinEngine.isDark()):secondary;
            // 标签画在卡片底上，不是画在 surface 上。OxAction.ink 按 surface
            // 算的对比度在这里不够：浅色皮肤的卡片底比 surface 暗，实测有
            // 26 项低于 4.5。这里按真实卡片底再提一次。
            barColor = legibleOnCard(barColor, SkinEngine.isDark());
            flatMark.setTextColor(barColor);
            flatLabel.setTextColor(barColor);
        } else if (bound.kind == ChatMessage.Kind.WORKING) {
            barColor = legibleOnCard(page.color("warning", 0xFF8A5A00), SkinEngine.isDark());
            flatMark.setTextColor(barColor);
            flatLabel.setTextColor(barColor);
        } else {
            barColor = page.color("accentText", 0xFF567500);
        }

        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) {
            boolean dark = SkinEngine.isDark();
            if (bound.kind == ChatMessage.Kind.WORKING) barColor = dark ? 0xFFD4BC88 : 0xFF826523;
            else if(bound.kind!=ChatMessage.Kind.TOOL)barColor = dark ? 0xFFC7E99A : 0xFF4E6D2C;
        }
        bar.setBarColor(barColor);
        flatCode.setTextColor(text);
        flatBodyText.setTextColor(secondary);
        // E-02：走统一的卡片材质。原来这里 0x14 / 0x28 两个 alpha，
        // 加上附件卡的 0x0C，同屏三种透明度——用户说「模糊度比其他卡片高」。
        flatRow.setBackground(OxMessageCardStyle.flatBackground(
                SkinEngine.isDark(), barColor,
                getResources().getDisplayMetrics().density));
        flatBody.setBackground(OxMessageCardStyle.flatInnerBackground(
                SkinEngine.isDark(),
                page.color("background", SkinEngine.isDark()?0xFF101318:0xFFFFFFFF),
                getResources().getDisplayMetrics().density));
        org.telegram.ox.ui.shell.OxAction.apply(copyOutput,org.telegram.ox.ui.shell.OxAction.Role.SECONDARY);
        org.telegram.ox.ui.shell.OxAction.apply(copySource,org.telegram.ox.ui.shell.OxAction.Role.SECONDARY);
        org.telegram.ox.ui.shell.OxAction.apply(openOutput,org.telegram.ox.ui.shell.OxAction.Role.SECONDARY);

        // 头像：入向用 surface，出向用 accentSoft
        ResolvedStyle av = SkinEngine.resolve("avatar", null, SkinEngine.STATE_DEFAULT, scopeOf());
        int avBg = bound.isOut() ? page.color("accentSoft", 0xFFF6F0DC)
                : av.color("background", 0xFFFFFCF3);
        int avFg = bound.isOut() ? page.color("accentText", 0xFF567500)
                : av.color("foreground", 0xFF4C5C4F);
        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) {
            avBg = SkinEngine.isDark() ? 0xFF30362A : 0xFFE7EDD9;
            avFg = org.telegram.ox.ui.shell.OxMaterial.foreground(SkinEngine.isDark());
        }
        GradientDrawable avDraw = new GradientDrawable();
        // 2026-11-12：头像形状可调（UI-05/06/14）。
        //
        // 三档：circle（默认，OVAL）/ rounded（圆角方形）/ square（方形）。
        String shape = org.telegram.ox.OxMode.getAvatarShape();
        if ("rounded".equals(shape)) {
            avDraw.setShape(GradientDrawable.RECTANGLE);
            // 2026-11-12 修：半径不能用 AVATAR_RADIUS（14dp）。
            //
            // 头像只有 27dp，半径 14dp 已经超过一半——GradientDrawable 会
            // 自动钳制，看起来还是圆形。真机实测：设了 rounded，头像没变。
            // 改成头像尺寸的 30%（27 × 0.3 ≈ 8dp），视觉上才是圆角方形。
            avDraw.setCornerRadius(dp(OxChatSpec.AVATAR * 0.30f));
        } else if ("square".equals(shape)) {
            avDraw.setShape(GradientDrawable.RECTANGLE);
            avDraw.setCornerRadius(0);
        } else {
            avDraw.setShape(GradientDrawable.OVAL);
        }
        avDraw.setColor(avBg);
        avatar.setBackground(avDraw);
        avatar.setTextColor(avFg);

        plainTime.setTextColor(muted);
        String status = bound.entry.delivery;
        boolean failed = "failed".equals(status) || "interrupted".equals(status);
        delivery.setTextColor(failed ? (SkinEngine.isDark() ? 0xFFFFB4AB : 0xFFA32B22) : muted);
        flatChevron.setColorFilter(muted);
        attachment.restyle();
    }

    /**
     * 把标签色提到在工具卡片底上也能读。
     *
     * <p>卡片底是 barColor 的 0x14(深)/0x0A(浅) 叠在页面底上，比
     * {@code OxMaterial.surface} 更接近页面底。{@code OxAction.ink}
     * 按 surface 算出来的颜色在这里会差一截，所以按真实卡片底再提。
     */
    private static int legibleOnCard(int color, boolean dark) {
        // 2026-11-12：这里保持 null（= GLOBAL）。
        //
        // 这个方法是 static，拿不到 bound 的 scope。它只用来把标签色提到
        // 在卡片底上能读——卡片底是页面底色的 0x14/0x0A 叠加，作用域对
        // 它的影响远小于对正文的影响。为了一处可读性调整把整个方法改成
        // 实例方法，代价大于收益。
        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
        int bg = page.color("background", dark ? 0xFF101318 : 0xFFFFFFFF);
        int alpha = dark ? 0x14 : 0x0A;
        int card = blendOver(color, alpha, bg);
        int out = color;
        int target = dark ? 0xFFFFFF : 0x000000;
        for (int i = 0; i < 16; i++) {
            if (org.telegram.ox.ui.skin.Contrast.ratio(out, card) >= 4.5) break;
            out = org.telegram.ox.ui.skin.Contrast.blend(out, target, 0.10f);
        }
        return out | 0xFF000000;
    }

    /** 把 {@code fg} 按 {@code alpha} 叠到 {@code bg} 上。 */
    private static int blendOver(int fg, int alpha, int bg) {
        float a = (alpha & 0xFF) / 255f;
        int r = Math.round(((fg >> 16) & 0xFF) * a + ((bg >> 16) & 0xFF) * (1 - a));
        int g = Math.round(((fg >> 8) & 0xFF) * a + ((bg >> 8) & 0xFF) * (1 - a));
        int b = Math.round((fg & 0xFF) * a + (bg & 0xFF) * (1 - a));
        return 0xFF000000 | (r << 16) | (g << 8) | b;
    }

    private static String deliveryLabel(String delivery) {
        if (delivery == null) return "";
        switch (delivery) {
            case "queued": return "等待发送 · 长按可取消";
            case "sending": return "正在回复 · 长按可取消";
            case "partial": return "部分成员未完成 · 长按可重试";
            case "failed": return "发送未完成 · 长按可重试";
            case "interrupted": return "上次发送已中断 · 长按可重试";
            case "cancelled": return "已取消 · 长按可重试";
            default: return "";
        }
    }

    void release() {
        if(outputDialog!=null){outputDialog.dismiss();outputDialog=null;}
        rich.bind(null);
        attachment.release();
        toolPresentation=null;
        bound = null;
    }

    @Override protected void onDetachedFromWindow(){
        if(outputDialog!=null){outputDialog.dismiss();outputDialog=null;}
        super.onDetachedFromWindow();
    }

    @NonNull
    private static String formatTime(long ts) {
        if (ts <= 0) return "";
        java.text.SimpleDateFormat f =
                new java.text.SimpleDateFormat("HH:mm", java.util.Locale.getDefault());
        return f.format(new java.util.Date(ts));
    }

    private int dp(float v) {
        return Math.round(TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, v, getResources().getDisplayMetrics()));
    }

    /**
     * 竖线。
     *
     * <p>自己画而不是用背景色，因为要上下各内缩 2dp：
     * 设计稿里竖线比内容矮 4dp，用布局改高度会在测量阶段打架。
     */
    private final class BarView extends View {

        @NonNull private final android.graphics.Paint paint = new android.graphics.Paint();
        @NonNull private final android.graphics.RectF rect = new android.graphics.RectF();
        private final float inset;
        private final float radius;

        BarView(@NonNull Context context) {
            super(context);
            paint.setAntiAlias(true);
            paint.setStyle(android.graphics.Paint.Style.FILL);
            inset = dp(2);
            radius = dp(OxChatSpec.BAR_RADIUS);
        }

        void setBarColor(int color) {
            paint.setColor(color);
            invalidate();
        }

        @Override
        protected void onDraw(@NonNull android.graphics.Canvas canvas) {
            super.onDraw(canvas);
            float w = getWidth();
            // 竖线高度跟内容列一致，上下各内缩 2dp
            float contentH = content.getHeight();
            if (contentH <= 0) contentH = getHeight();
            float top = inset;
            float bottom = contentH - inset;
            if (bottom <= top) return;
            rect.set(0, top, w, bottom);
            canvas.drawRoundRect(rect, radius, radius, paint);
        }
    }
}
